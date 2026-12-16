# Webhook agent spawn timeout sends SIGTERM, then waits without bound

**Status:** LIVE-VERIFIED — fix 47278c06; live 2026-12-16 on hub 38e092f8 (/ask and /k3dm answered, 0 timeouts in the webhook log). The second paragraph (agent background children on normal exit) stays open as a follow-up (Q1).
**Live evidence:** 2026-12-16 · run 1fe10537 · env hub-m5-air-deploy/hub-38e092f8 · scenario slack-ask-and-k3dm · commit 38e092f8 · proves E2
**Live evidence file:** `docs/assets/2026-12-16-spawn-timeout-live.txt`
**Fix commit:** `47278c06`
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Prior art:** none above threshold — `waitpid`/`SIGTERM` identifier pass hits only unrelated docs (ACG keychain stall, ask subprocess SIGSEGV, agy OAuth URL, sandbox node hang); similarity pass not run (m4)

## What happened

Found by Neon's fourth diff review of P1 (`v149-fix-ask-readonly-diff-neon4`, 2026-12-07), confirmed by Claude in code.
`scripts/lib/webhook/proc.py` `_spawn_capture_text` (about `:54-72`): when the deadline passes it sends
`os.killpg(child_pid, signal.SIGTERM)` and then blocks in `os.waitpid(child_pid, 0)` with no bound and no SIGKILL. A
child that ignores SIGTERM keeps the webhook thread blocked forever. For `/ask` that thread holds an `_ask_semaphore`
slot (two slots), so two such hangs make every later `/ask` answer "Two agent asks are already running" until the
webhook restarts. It applies to every agent spawned through this helper (Claude, codex, Gemini), not only codex.

Also on normal exit the process group is not killed, so a background child started by the agent survives the ask
(inside the agent's sandbox, where one exists).

## Fix options (for triage)

- In a `finally:` of `_spawn_capture_text`: `killpg` SIGTERM, poll `waitpid(WNOHANG)` for a bounded grace (about 2 s),
  then `killpg` SIGKILL and a bounded final wait; do this on normal exit too.
- Test with a stub child that traps SIGTERM and starts a background sleeper: the call returns within timeout + grace,
  no process of the group remains.

## Proof of external behaviour (m4, 2026-12-15, Python 3.13.6, macOS 26.5.2)

Claude ran the current `_spawn_capture_text` (branch `k3d-manager-v1.51.0`, `9d583ca2`) in a thread with a 6 s watchdog,
`timeout=1`, children run as `/bin/bash -c` (probe script: four cases, read-only, sleepers cleaned up after):

| Case | Child | Result on pre-fix code |
|---|---|---|
| A | `trap '' TERM; sleep 30` | **still blocked after 6 s** (the bug) |
| B | `sleep 30` | returned in 1.1 s, `rc=0`, `timed_out=True` |
| C | `(trap '' TERM; exec sleep 30) & sleep 30` | returned in 1.1 s; the background sleeper **survived** |
| D | `echo hi; exit 3` | returned in 0.1 s, `rc=3`, `timed_out=False` |

Case B shows a second defect in the same lines: on a timeout `rc` is `0`, not the `124` the code intends (`proc.py:78`).
The polling `os.waitpid(child_pid, os.WNOHANG)` returns `(0, 0)` while the child runs, so `status` is `0`, not `None`,
and the result of the final blocking `waitpid` is thrown away. Every caller checks `timed_out` before `rc` (grep below), so
no caller misreads it today, but the tuple is wrong.

## Fix spec (rev 2, Claude, 2026-12-15; rev 1 reviewed blind by Neon and Fable)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (one helper; same signature and return tuple; normal-exit path unchanged)
**Reviews:** `docs/reviews/2026-12-15-spawn-timeout-spec-rev1-fable.md` (Fable), Neon run `review-spawn-timeout-neon`;
both "ready after fixes"; all findings folded in (table at the end).
**Intent approval words:** "approved intents, and yes" (2026-12-15, to Claude's question whether intents E1 and E2 are approved and whether commands that finish normally should leave their background programs running)
**Intent approved:** operator, 2026-12-15

### Change (`scripts/lib/webhook/proc.py`, `_spawn_capture_text` only)

1. Add a module constant `_KILL_GRACE_SECONDS = 2`. New wait loops use `time.monotonic()`; the existing main deadline
   (`:51,54`) also moves to `time.monotonic()`.
2. Replace the timeout branch (`:63-72`) with exactly this order:
   a. `killpg(child_pid, SIGTERM)`.
   b. Poll `waitpid(child_pid, WNOHANG)` every 0.1 s for up to `_KILL_GRACE_SECONDS`. A `ChildProcessError` ends the wait
      as reaped.
   c. `killpg(child_pid, SIGKILL)` **always**, whether or not the leader was reaped in b, so a group member that ignored
      SIGTERM does not outlive the call.
   d. If the leader is not reaped yet, poll again as in b for up to `_KILL_GRACE_SECONDS`.
   e. If it is still not reaped, give up waiting: write one warning line to stderr and return. The call never blocks
      without a bound.
   `ProcessLookupError`/`OSError` from `killpg` is ignored at every step, as today.
3. On a timeout the returned `rc` is `124`, whatever status was reaped. A child that exits by itself before the deadline
   keeps today's rc rules (`WEXITSTATUS`, `-WTERMSIG`, else 1).
4. Normal exit (child finished before the deadline): **unchanged** (Q1).

Pid reuse (Neon finding): step c may run after the leader was reaped. A process group id stays reserved while any member
lives, and an empty group answers `ESRCH`, which is ignored. Hitting another program would need the pid to wrap and be
reused as a new group leader within microseconds; accepted as negligible (Fable agrees).

### Q1 (policy, answered)

**Q1. Should a call that finishes normally also kill what the child left running in its process group?**
**Answer (operator, 2026-12-15):** "yes" to leaving them running — normal exit is unchanged (M2, test 5).
Facts (corrected 2026-12-15 after Fable's review, each checked by Claude): every child runs in its own session
(`proc.py:48`, `setsid=True`). Slack's cluster refresh runs `bin/cluster-refresh` through this helper with a 300 s limit
(`scripts/lib/webhook/lifecycle.py:81`, used for it at `:594-601`). `bin/cluster-refresh:62-65` starts a `kubectl`
port-forward with `&` and `disown` on purpose, so it keeps running after the refresh ends. It stays in the child's process
group, so a group kill on normal exit would stop it. (Rev 1 cited `pkill -f autossh` at `lifecycle.py:160`; that was weak
evidence, because autossh is managed by launchd, `scripts/plugins/tunnel.sh:124-130`.) Make targets run through other
paths (`lifecycle.py:165-193`) and are not affected. Recommendation: **no**, timeout path only in this fix; an agent's
leftover background process (the bug's second paragraph) goes to a follow-up that applies the group kill only to agent
spawns (`agent.py:392`), and this bug doc stays open for it. If the answer is yes, M2 and test 5 flip.

## Files

| File | Change |
|---|---|
| `scripts/lib/webhook/proc.py` | Change 1-3 |
| `scripts/tests/bin/test_webhook_proc_timeout.py` | new, tests 1-7 |
| `scripts/tests/bin/test_proc_spawn_fallback.py` | existing, unchanged; calls the helper on the timeout path (`:132`), must stay green |

### New tests (`scripts/tests/bin/test_webhook_proc_timeout.py`, pytest)

Shared rules for every test:
- Each call runs in a daemon thread joined with a watchdog (`join(10)`); the test asserts the thread finished, so a hang
  is a failure, never a stuck suite.
- The child's pid is recorded by wrapping `proc.os.posix_spawn` with a recorder that stores the returned pid (pattern:
  `test_proc_spawn_fallback.py:37-47`). With `cwd` unset the pid is also the process group id.
- "Group gone" is checked with a poll helper `_wait_group_gone(pgid, 2.0)`: every 0.05 s call `os.killpg(pgid, 0)`;
  only `ProcessLookupError` counts as gone; `PermissionError` (a killed member still a zombie on macOS) counts as not yet
  gone (pattern: `test_proc_spawn_fallback.py:18-32`).
- Children are `["/bin/bash", "-c", <script>]`. A child that must ignore SIGTERM first writes a readiness file
  (`READY`, under `tmp_path`, passed via `env`), and the test asserts the file exists after return, so the test cannot
  pass because the trap was not set yet.
- `finally`: `os.killpg(pid, SIGKILL)` (ignore errors), reap with the real `waitpid`, re-join the thread.
- `G` below is `_KILL_GRACE_SECONDS`.

1. `test_timeout_bounds_term_ignoring_child`: `timeout=1`; child `trap '' TERM; : > "$READY"; sleep 30`. Asserts: returns
   within `1 + 2*G + 1` s; `timed_out is True`; `rc == 124`; `_wait_group_gone` true.
2. `test_timeout_kills_group_member_that_ignores_term`: `timeout=1`; child
   `(trap '' TERM; : > "$READY"; exec sleep 30) & sleep 30`. Asserts: returns in bound; `timed_out is True`;
   `_wait_group_gone` true.
3. `test_timeout_term_honouring_child_returns_promptly` (positive control for 1): `timeout=1`; child `sleep 30`. Asserts:
   returns in under `1 + G + 1` s; `timed_out is True`; `rc == 124`.
4. `test_normal_exit_unchanged`: `timeout=10`; child `echo hi; exit 3`. Asserts: `rc == 3`, `"hi" in output`,
   `timed_out is False`, returns in under 5 s.
5. `test_normal_exit_leaves_background_child` (pins Q1's "no"): `timeout=10`; child `(exec sleep 30) & exit 0`. Asserts:
   `timed_out is False`, and right after return `os.killpg(pid, 0)` does not raise.
6. `test_timeout_bounded_when_kill_has_no_effect`: `timeout=1`; child `sleep 30`; `proc.os.killpg` replaced by a
   recorder that records the signal and does nothing. Asserts: returns within `1 + 2*G + 1` s; `timed_out is True`;
   `rc == 124`; recorded signals start `[SIGTERM, SIGKILL]`. Cleanup uses the real `killpg` and `waitpid`.
7. `test_timeout_gives_term_handler_its_grace`: `timeout=1`; child `trap 'echo cleaned; exit 0' TERM; sleep 30 & wait`.
   Asserts: `"cleaned" in output`; `rc == 124`; returns in under `1 + G + 1` s.

### Mutants (one per must_not and per pin; each applied with a counted string replace, run against its named test)

| Id | Change in `proc.py` | Named test |
|---|---|---|
| X1 | no SIGKILL step (c removed) | 1 |
| X2 | step b replaced by blocking `os.waitpid(child_pid, 0)` | 1, 6 |
| X3 | step d replaced by blocking `os.waitpid(child_pid, 0)` | 6 |
| X4 | `killpg` replaced by `os.kill` (pid only) | 2 |
| X5 | rc not forced to 124 on timeout | 3 |
| X6 | SIGKILL sent at once (no SIGTERM, no grace) | 7 |
| X7 | group SIGKILL also on normal exit | 5 |

## Contract readers

The signature and the `(rc, output, timed_out)` tuple are unchanged; only `rc` on a timeout changes (`0` → `124`). Every
caller reads `timed_out` before or alongside `rc` (grep `_spawn_capture_text(`, 2026-12-15; confirmed independently by
Neon and Fable): `bin/k3dm-webhook:167,441,460,526,536,547,578,2179`; `bin/k3dm-cloud-request:27`;
`bin/k3dm-cloud-bridge:298,452`; `scripts/lib/webhook/auth.py:24,41`; `bug_count.py:90,122,129`; `agent.py:132,392`;
`lifecycle.py:81,160,161`; `status.py:140,490` (via `vault_status.collect`, which checks `timed_out` first, about
`vault_status.py:47,112-121`); `smoke.py:65`. Indirect rc reader: `status.py:549-565` (`include_exit_code=True`, checks
`timed_out` first). Visible change: the log line at `agent.py:136-137` reads `rc=124 timed_out=True` instead of `rc=0`.
`scripts/lib/acceptance/live.py:63-79` replaces the function at acceptance runtime and is unaffected. No writer besides
`proc.py`.

### What NOT to do

- Do not change the normal-exit path, the signature, the spawn flags or the output capture.
- Do not use `subprocess` (the module exists to avoid `fork()` on macOS, `proc.py:17-19`).
- Do not touch any caller.
- Do not touch the two other copies of this pattern, `scripts/lib/webhook/lifecycle.py:186-194` (`_run_make_target._wait`)
  and `bin/k3dm-webhook:1638-1646` (`_posix_spawn_capture`): they are captured separately.
- Do not change `proc.py` to make a test's group check pass; if `_wait_group_gone` fails on correct code, report it.

## Acceptance

```yaml
must:
  - id: M1
    text: A spawned command that outlives its timeout and ignores SIGTERM is killed, and the call returns within timeout plus about four seconds, with timed_out true and rc 124; even if killing has no effect, the call still returns within that bound.
  - id: M2
    text: A command that finishes before its timeout returns exactly as today (rc, output, timed_out false), and anything it left running in the background is left alone.
  - id: M3
    text: A timed-out command gets SIGTERM and a grace period before SIGKILL, so a command that cleans up on SIGTERM can do so.
must_not:
  - id: N1
    text: A call waits without a bound after its timeout.   # red on pre-fix: test 1; mutants X2, X3 (test 6)
  - id: N2
    text: A process of a timed-out command's own process group survives the call.   # red on pre-fix: test 2; mutants X1, X4
  - id: N3
    text: A timed-out call reports rc 0.   # red on pre-fix: test 3; mutant X5
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: by Claude on m4 - test_webhook_proc_timeout.py and test_proc_spawn_fallback.py, pre-fix red for tests 1-3, mutants X1-X7 each proven applied
    intent: "On my Mac, Claude runs the webhook's command helper against small test programs that refuse to stop when asked. Before the fix the helper waits for them forever, which is how two stuck /ask commands can block every later /ask until the webhook restarts. After the fix it forces them to stop and returns within a few seconds of its time limit, a program that tidies up when asked to stop still gets the chance, and nothing is left running in the command's own process group. Commands that finish normally behave exactly as today. No real /ask or hub command is involved."
  - id: E2
    kind: live
    proves: [M2]
    command: after the operator's next hub promote, Claude read-only - one /ask and one Slack status command answer normally, and the webhook log shows no new timeout errors
    intent: "After the next hub update, a normal /ask and a status command in Slack still answer as usual. Nobody makes a command hang on the hub for this, so it does not show a real stuck command being stopped; the offline check covers that."
interface:
  - scripts/lib/webhook/proc.py _spawn_capture_text (same signature and tuple; rc is 124 on every timeout)
```

### Review findings folded in (rev 1 -> rev 2)

| Finding | From | Folded |
|---|---|---|
| Group check right after return gives EPERM on macOS (blocker) | Fable (6/6 on prototype), Neon | `_wait_group_gone` poll, EPERM = not yet; What NOT to do |
| Mutant "blocking final wait" not caught by tests 1-5 (blocker) | Neon, Fable | test 6; mutants X2, X3 split |
| pid read from output unavailable when the call hangs | Neon, Fable | pid recorder on `posix_spawn` |
| `timeout=1` and "under 1 s" flaky for tests 4-5 | Neon, Fable | `timeout=10`, bound 5 s |
| test 2 vacuous if the trap is not set in time | Fable | readiness file |
| Change 2-3 wording ambiguous | Fable | step order a-e |
| `time.time()` in wait loops | Neon, Fable | `time.monotonic()` |
| pid reuse after reap | Neon (Fable: safe in practice) | reasoning recorded under Change |
| Q1 evidence wrong | Fable | facts corrected |
| Same pattern in `lifecycle.py` and `bin/k3dm-webhook` | Neon, Fable | What NOT to do; captured as a follow-up bug |
| `test_proc_spawn_fallback.py` not named | Fable | Files, E1 |
| no test for the SIGTERM grace or normal-exit pin mutant | Fable | test 7; mutants X6, X7 |
| indirect reader, log line change | Fable | Contract readers |
| E1 intent overclaim | Fable | "own process group" |

## Scope exception at land

`docs/architecture/webhook-server.md`, generated `webhook-modules` block only (`proc.py` line count 90 → 114, `make docs-regen`; the pre-commit docs-check refuses a stale block): approved by the operator, 2026-12-16, "1. yes" to Claude's question "Spec A land: approve the generated one-line change in webhook-server.md as out of scope?"
