# Webhook agent spawn timeout sends SIGTERM, then waits without bound

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** operator decision — since 2026-12-15 (Q1, intents)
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

## Fix spec (rev 1, Claude, 2026-12-15)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (one helper; same signature and return tuple; normal-exit path unchanged)
**Intent approved:** pending

### Change (`scripts/lib/webhook/proc.py`, `_spawn_capture_text` only)

1. Add a module constant `_KILL_GRACE_SECONDS = 2`.
2. Replace the timeout branch (`:63-72`): `killpg(child_pid, SIGTERM)`; poll `waitpid(child_pid, WNOHANG)` every 0.1 s
   for up to `_KILL_GRACE_SECONDS`; if the child has not been reaped, `killpg(child_pid, SIGKILL)` and poll again for up
   to `_KILL_GRACE_SECONDS`; then return whatever was reaped. `ProcessLookupError`/`OSError` from `killpg` and
   `ChildProcessError` from `waitpid` are ignored as today. The call never blocks without a bound.
3. After the child is reaped on the timeout path, also send `SIGKILL` to the group once (ignore errors), so a member that
   ignored SIGTERM does not outlive the call.
4. On a timeout the returned `rc` is `124`, whatever status was reaped. A child that exits by itself before the deadline
   keeps today's rc rules (`WEXITSTATUS`, `-WTERMSIG`, else 1).
5. Normal exit (child finished before the deadline): **unchanged** pending open question Q1.

### Open question (policy, asked of the operator before the spec is finished)

**Q1. Should a call that finishes normally also kill what the child left running in its process group?**
Facts (corrected 2026-12-15 after Fable's review, each checked by Claude): every child runs in its own session
(`proc.py:48`, `setsid=True`). Slack's cluster refresh runs `bin/cluster-refresh` through this helper with a 300 s limit
(`scripts/lib/webhook/lifecycle.py:81`, used for it at `:594-601`). `bin/cluster-refresh:62-65` starts a `kubectl`
port-forward with `&` and `disown` on purpose, so it keeps running after the refresh ends. It stays in the child's process
group, so a group kill on normal exit would stop it. (Rev 1 cited `pkill -f autossh` at `lifecycle.py:160`; that was weak
evidence, because autossh is managed by launchd, `scripts/plugins/tunnel.sh:124-130`.) Make targets run through other
paths (`lifecycle.py:165-193`) and are not affected. Recommendation: **no**, timeout path only in this fix; an agent's
leftover background process (the bug's second paragraph) goes to a follow-up that applies the group kill only to agent
spawns (`agent.py:392`), and this bug doc stays open for it. If the answer is yes, M2 and test 5 flip.

### Files

| File | Change |
|---|---|
| `scripts/lib/webhook/proc.py` | Change 1-4 |
| `scripts/tests/bin/test_webhook_proc_timeout.py` | new, tests 1-5 |

### New tests (`scripts/tests/bin/test_webhook_proc_timeout.py`, pytest)

Each call runs in a daemon thread joined with a watchdog (`join(10)`), and the test asserts the thread finished, so a hang
is a failure, never a stuck suite. Children are `["/bin/bash", "-c", <script>]`, `timeout=1`. Each test kills its own
leftovers by process group in a `finally`.

1. `test_timeout_bounds_term_ignoring_child`: child `trap '' TERM; sleep 30`. Asserts: the call returns within
   `1 + 2 * _KILL_GRACE_SECONDS + 1` s; `timed_out is True`; `rc == 124`; afterwards `os.killpg(pid, 0)` raises
   `ProcessLookupError` (find the pid by having the child print `$$` first and reading it from the output).
2. `test_timeout_kills_group_member_that_ignores_term`: child `(trap '' TERM; exec sleep 30) & echo $$; sleep 30`.
   Asserts: returns in bound; `timed_out is True`; no process remains in the group (`os.killpg(pid, 0)` raises
   `ProcessLookupError`).
3. `test_timeout_term_honouring_child_returns_promptly` (positive control for 1): child `sleep 30`. Asserts: returns in
   under `1 + _KILL_GRACE_SECONDS` s, `timed_out is True`, `rc == 124`.
4. `test_normal_exit_unchanged`: child `echo hi; exit 3`. Asserts: `rc == 3`, `"hi" in output`, `timed_out is False`,
   returns in under 1 s.
5. `test_normal_exit_leaves_background_child` (pins Q1's "no"): child `(exec sleep 30) & echo $$; exit 0`. Asserts:
   `timed_out is False`, and the group still exists right after return (`os.killpg(pid, 0)` does not raise); the
   `finally` then kills it.

### Contract readers

The signature and the `(rc, output, timed_out)` tuple are unchanged; only `rc` on a timeout changes (`0` → `124`). Every
caller reads `timed_out` before or alongside `rc` (grep `_spawn_capture_text(`, 2026-12-15):
`bin/k3dm-webhook:167,441,460,526,536,547,578,2179`; `bin/k3dm-cloud-request:27`; `bin/k3dm-cloud-bridge:298,452`;
`scripts/lib/webhook/auth.py:24,41`; `bug_count.py:90,122,129`; `agent.py:132,392`; `lifecycle.py:81,160,161`;
`status.py:140,490` (via `vault_status.collect`, which checks `timed_out` first, `vault_status.py:48,115,119`);
`smoke.py:65`. Test stubs replace the function (`scripts/lib/acceptance/live.py:63-79`) and are unaffected.
No writer besides `proc.py`.

### What NOT to do

- Do not change the normal-exit path, the signature, the spawn flags or the output capture.
- Do not use `subprocess` (the module exists to avoid `fork()` on macOS, `proc.py:17-19`).
- Do not touch any caller.

## Acceptance

```yaml
must:
  - id: M1
    text: A spawned command that outlives its timeout and ignores SIGTERM is killed, and the call returns within timeout plus about four seconds, with timed_out true and rc 124.
  - id: M2
    text: A command that finishes before its timeout returns exactly as today (rc, output, timed_out false), and anything it left running in the background is left alone.
must_not:
  - id: N1
    text: A call waits without a bound after its timeout.   # red on pre-fix: test 1
  - id: N2
    text: A process of a timed-out command's group survives the call.   # red on pre-fix: test 2
  - id: N3
    text: A timed-out call reports rc 0.   # red on pre-fix: test 3
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude on m4 - the new test file and the existing webhook suites that stub or call the helper, pre-fix red for tests 1-3, mutants (no SIGKILL; blocking final waitpid; kill the pid instead of the group; rc not forced to 124)
    intent: "On my Mac, Claude runs the webhook's command helper against small test programs that refuse to stop when asked. Before the fix the helper waits for them forever, which is how two stuck /ask commands can block every later /ask until the webhook restarts. After the fix it forces them to stop and returns within a few seconds of its time limit, and nothing they started is left running. Commands that finish normally behave exactly as today. No real /ask or hub command is involved."
  - id: E2
    kind: live
    proves: [M2]
    command: after the operator's next hub promote, Claude read-only - one /ask and one Slack status command answer normally, and the webhook log shows no new timeout errors
    intent: "After the next hub update, a normal /ask and a status command in Slack still answer as usual. Nobody makes a command hang on the hub for this, so it does not show a real stuck command being stopped; the offline check covers that."
interface:
  - scripts/lib/webhook/proc.py _spawn_capture_text (same signature and tuple; rc is 124 on every timeout)
```
