# wcb-capture sitting-2/3 fixes — Luna: rootd, root-checks, recorder, supervisor

**Status:** spec rev 2, 2026-11-28 — parents `docs/bugs/2026-11-28-wcb-capture-root-checks-c7-up-without-down-kills-rootd.md`,
`docs/bugs/2026-11-28-wcb-capture-c5-exit-never-writes-done-marker.md`, `docs/bugs/2026-11-28-wcb-capture-operator-path-papercuts.md`
(items 1, 2, 3, 5, 7)
**Intent approved:** operator, 2026-11-28
**Intent approval words:** "intents approved"
**Review:** rev 1 Fable + Neon blind (both NEEDS FIXES; all findings folded, see Dispositions)
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`
**Agent:** Luna (`codex gpt-6-luna`)

## Context (inlined; read the parents for the live record)

The capture kit (`scripts/lib/wcb_capture/`) drives a root daemon `rootd.py` through numbered request files; each
request is one verb (`up-<profile>`, `down`, `install-c7-key`, …) and rootd logs events to `root-steps.log`.
`recorder.py` runs as sshd's ForceCommand for every profile (`rootd.py:196`). `supervisor.py` (`browser-up`) walks the
browser profiles; `rootchecks.py` (`root-checks`) runs C13 and C7 with the local `ssh` client. `isolation.Refused`
subclasses `ValueError` (`isolation.py:10`) and every `rootd.command()` runs `_guard()` (`rootd.py:95-100,139-144`).
Sitting 2/3 on m4-air 2026-11-28 found:

1. `rootchecks.py:72-74` submits `up-c7` with the c13 sshd still up; `rootd.up` raises
   `ValueError('daemon already running')` (`rootd.py:268-269`); `run()` (`:347-367`) lets it end the daemon.
2. `rootchecks._wait` (`:79-85`) matches anywhere in the log and its False return is ignored; the c13 switch logs
   `c13 pid before X after Y` (`rootd.py:252`, logged before the pid-equality check), never `up c13-ca2`.
3. `rootchecks.generate_user` (`:20-26`) runs `ssh-keygen -f <path>` on an existing key on a second run: it prompts
   `Overwrite (y/n)?` on an inherited stdin with captured stdout (hang or exit 1; Fable checked, OpenSSH 10.2). The live
   scratch already holds `c13_user1`, `c13_user2`, `c7_key`.
4. Local profiles `c7`, `c13-*` go through the browser recorder flow (attended start `recorder.py:143-151`, previous
   question `:153-159`); the recorder has **no `c7` branch**, so the plan's C7 commands (captures plan
   `docs/plans/v1.45.0-web-console-b-captures.md` §C7) never run. After the CA swap sshd still runs `recorder.py c13-ca1`,
   whose `done-c13-ca1` exists (`O_EXCL` fails). C13 runs no logins after the swap back, and `run()` returns 0 always
   (`return 0 if c7 == 0 or c13 else 3`, `c13` a non-empty list).
5. `recorder.py:160-161` returns 3 for c5-exit before the done marker; the supervisor waits its 1 h timeout.
6. Control keys: `raw_window` does one `select` + one `read` (`:93-99`), window 10 s (`:183`): a person pressing three
   keys in turn records only the first; the rest leak into the next window.
7. Previous label from a fixed order (`:156-158`).
8. `supervisor.run` (`:184-188`) skips silently; `_watch_profile` (`:55-66`) accepts a `result` buffered on stdin before
   any login (a line meant for the previous round closed c4-login2).

## Changes

### rootd.py
- New `class RequestRefused(Exception)` in `rootd.py` (not a `ValueError`/`RuntimeError` subclass), raised only by the
  **pre-mutation** request-state checks: `daemon already running` (`:269`), `c13 daemon not running` (`:248,:265`),
  `unknown profile` (`:259`). These checks keep their position (before any file or launchd change).
- Catch only `RequestRefused`, in `poll()` around `self.act(verb)` (later requests in the same listing still run in
  order): log `<verb> refused <reason>` (the fixed reason string, never `str(exc)` of anything else), print the same line
  to stderr, and **leave the running daemon untouched** (no `down()`).
- Everything else ends the daemon exactly as today (`finally: down(); exit error`): `isolation.Refused` (`_guard`,
  `_safe`), `readback mismatch`, `port busy`, `listener pid or owner mismatch`, `c13 pid changed`,
  `capture port remains occupied`, `command failed`, `OSError`, `UnicodeError`.

### rootchecks.py
- `generate_user`: `check_write`, unlink the key and `.pub` if present, run `ssh-keygen` with `stdin=subprocess.DEVNULL`.
- `_wait(path, pattern, offset, timeout=60)`: regex over bytes after `offset` only; raise `isolation.Refused` at once if
  the slice contains ` refused `; raise `Refused('<pattern> not seen')` on timeout. Record the offset before every submit.
- Waits: first `up-c13-ca1` → `c13 pid before none after \d+`; each switch → `c13 pid before (\d+) after (\d+)` with equal
  pids; `down` → `^\[root [^\]]+\] down$`-style line after the offset; `up-c7` → `up c7`; `install-c7-key` →
  `install-c7-key ok`.
- C13: three login pairs (CA-1 u1,u2; CA-2 u2,u1; CA-1 again u1,u2); print `c13 ca<N> user<M> exit=<code>`; expected
  pattern 0/255, 255/0... i.e. accepted iff the user's cert matches the current CA; mismatch → final return 3.
- Between C13 and `up-c7`, and at the end: submit `down`, wait for it. `run()` in `try/finally` that submits `down`.
- Both ssh argv add `-o StrictHostKeyChecking=accept-new` (scratch `known_hosts` only).
- Return 0 only if the C13 pattern matched and C7's login returned 0; else 3.

### recorder.py
- **Local profiles** (`c7`, `c13-ca1`, `c13-ca2`): no attended start, no previous question, no done marker.
  `c13-*` writes `accepted` (the parent plan's word) and exits 0. `c7` runs the captures plan's C7 commands with fixed
  argv through `command_runner`, stdout/stderr discarded, and writes one line per command with the exit code only:
  `/usr/bin/security find-generic-password -s k3dm-cloudflare-api-token` (never `-w`),
  `/usr/bin/security show-keychain-info <HOME>/Library/Keychains/login.keychain-db`,
  `/bin/ls -ld <root>/denied`, `/bin/ls <root>/denied` (`<root>` = the recorder's own directory),
  `/bin/launchctl print gui/<uid>`; then `accepted`, exit 0.
- **c5-exit:** write `exit 3`, close the stream, create `done-c5-exit` (same `O_EXCL|O_NOFOLLOW` path), return 3; drop
  the dead `elif self.profile == 'c5-exit': pass` (`:191-192`).
- **Control keys:** window 30 s; prompt `Press Ctrl-C, Ctrl-Z, Ctrl-\ now (30 s)`; read until 3 bytes or the deadline
  (other raw windows unchanged).
- **Previous label:** candidates are `done-*` and `result-*` whose content is `accepted`, `refused` or `other`,
  restricted to browser-flow names (`c5` … `c15-b`, `c8`, `c9-hold`), excluding the current profile (so `not run` and
  a pre-login c15 `void` never count); newest by `(st_mtime_ns, name)` wins; none → `previous`.

### supervisor.py
- Print `skipping <name> (<done|result word>)` for each skipped round.
- Drain stdin (`termios.tcflush(TCIFLUSH)` when stdin is a tty, else read-and-discard what is ready) before `log in now`.
- `result <word>` is accepted when the round's `sshd.log` bytes since `before` contain `Connection from`; otherwise
  print `no login has reached sshd for <name>; type 'result <name> <word>' to record anyway`, and accept
  `result <name> (accepted|refused|other)` only when `<name>` is the current profile, recording `<word> (no connection)`
  (covers a refusal at the Access edge or a tunnel failure before sshd, and the c4-login1 `refused → void` rule still
  applies). On accept print `recorded <name> = <word>`. `skip`/`stop` unchanged.
  Keep the `_watch_profile(name)` signature (offset on `self`; three tests monkeypatch it with one argument). The guard
  is necessary, not sufficient: a stale tab reconnecting also puts `Connection from` in the slice.
- After a `done-*` marker, wait up to 2 s for the sshd slice to grow (session close lines) before slicing and `down`.
- `profile()`: fail fast when `root-steps.log` after the offset has `up-<name> refused` (record `not run`, stop).

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/rootd.py` | `RequestRefused`, caught in `poll()` |
| `scripts/lib/wcb_capture/rootchecks.py` | keygen, waits, C13 pairs/pattern, down, accept-new |
| `scripts/lib/wcb_capture/recorder.py` | local profiles, C7 commands, c5-exit marker, control window, previous label |
| `scripts/lib/wcb_capture/supervisor.py` | skip line, stdin drain, result guard, slice wait, refused fail-fast |
| `scripts/tests/bin/test_wcb_capture_root.py` | rootd + root-checks tests |
| `scripts/tests/bin/test_wcb_capture_browser.py` | recorder + supervisor tests; update assertions that encoded old behaviour (e.g. `test_recorder_interprets_input_as_data` `prev c4-login1`, `:127`), each removed assert marked `# agent-audit: allow assert-removed <reason>` |

## Contract readers

- `rootd.py:22` `FILES` / `stage.py`: `rootd.py`, `recorder.py` change → operator reruns `stage`, new window-1 line.
- `supervisor.py:74` waits for `up <name>` — gains the refused fail-fast (above).
- `c8c9.py:95,151-157` (`up c8` matched anywhere), `:197-199` (`up-c9-hold`/`c9-stop` with no wait) — same defect class;
  fixed with the c8 work (`docs/plans/wcb-fix-c8-no-token-probe.md`), not here.
- `bin/k3dm-wcb-capture:62-67` `status` lists `done-*` — local profiles no longer write one; intended (status is for
  browser rounds).
- `collect.py` / `filters.py`: no line allow-list; new lines pass (Fable checked).
- `docs/plans/web-console-b-capture-kit.md` (§4 table, attended-start text `:250-255`, log events `:405,417`): amended by
  Claude at landing (local profiles skip attended start; `<verb> refused <reason>` event; c7 output).
- `scripts/tests/bin/test_wcb_capture_e2e.py` stubs `_wait` with `*_args` (`:131`); survives; run it in the land test.

## What NOT to do

No change to verbs, profile names, sshd config, readback, `isolation.py`, `stage.py`, templates. No `security -w`,
`dump-keychain`, or any output but exit codes from C7 commands. Do not catch `BaseException` or a bare `Exception` in
rootd. Do not drop the log for local profiles.

## Acceptance

```yaml
must:
  - id: K-M1
    text: "rootd poll(): RequestRefused from act() (daemon already running, c13 daemon not running, unknown profile) logs '<verb> refused <reason>' and prints it to stderr, leaves the running daemon and profile untouched, and later requests in the same listing are processed"
  - id: K-M2
    text: "with a real RootDriver poll/act loop (stub commands), root-checks' request order up-c13-ca1, up-c13-ca2, up-c13-ca1, down, up-c7, install-c7-key, down completes with no refusal"
  - id: K-M3
    text: "rootchecks._wait matches only after its offset, fails fast on ' refused ', raises Refused on timeout; switches require equal pids; first up waits for 'c13 pid before none after'"
  - id: K-M4
    text: "generate_user run twice on the same path succeeds without reading stdin"
  - id: K-M5
    text: "C13 runs three login pairs, prints 'c13 ca<N> user<M> exit=<code>', returns 3 when the 0/255 pattern does not match; run() submits down in a finally"
  - id: K-M6
    text: "recorder c13-* reads no input, writes 'accepted', exits 0, creates no done-*; recorder c7 runs the five fixed C7 argv via command_runner and logs only their exit codes, then 'accepted'"
  - id: K-M7
    text: "recorder c5-exit writes 'exit 3', creates done-c5-exit, returns 3"
  - id: K-M8
    text: "control-key window is 30 s, prompt contains 'now', and three keys sent 200 ms apart are recorded as 'bytes 031a1c' with the next window empty"
  - id: K-M9
    text: "previous label = newest done-* or result-* (accepted/refused/other) among browser-flow names, excluding self; a skipped round, a timeout 'not run' and a stale done-c13-ca1 are not chosen"
  - id: K-M10
    text: "supervisor prints 'skipping <name> (<word>)', drains stdin before 'log in now', prints 'recorded <name> = <word>' on accept, waits up to 2 s for slice growth after done, fails fast on 'up-<name> refused'"
  - id: K-M11
    text: "supervisor ignores a bare 'result <word>' when no 'Connection from' is in the round's slice, records '<word> (no connection)' for 'result <current-name> <word>', ignores 'result <other-name> <word>', and accepts a bare result at once when a connection is present"
  - id: K-M12
    text: "rootd still ends run() via finally (down, 'exit error') when act() raises OSError, isolation.Refused, readback mismatch, port busy, listener pid or owner mismatch, or c13 pid changed; and verify/acquire/open_scratch failures still end run()"
must_not:
  - id: K-N1
    text: "one pre-mutation refused request ends rootd or stops the running daemon (red on pre-fix)"
  - id: K-N2
    text: "root-checks submits up-c7 while the c13 daemon is up (red on pre-fix)"
  - id: K-N3
    text: "a local c7/c13 login blocks on operator input or exits 3 when accepted (red on pre-fix)"
  - id: K-N4
    text: "c5-exit ends with no marker the supervisor accepts (red on pre-fix)"
  - id: K-N5
    text: "supervisor records a single 'result' for a round no login reached (red on pre-fix)"
  - id: K-N6
    text: "a second root-checks in the same scratch hangs or fails in key generation (red on pre-fix)"
evidence:
  - id: K-E1
    proves: [K-M1, K-M2, K-M3, K-M4, K-M5, K-M12, K-N1, K-N2, K-N6]
    kind: offline
    intent: "Shows root-checks can go from the CA-swap test to the c7 test without crashing the root window, can be run twice, and that real safety failures still stop the root daemon."
    how: "pytest scripts/tests/bin/test_wcb_capture_root.py: real poll/act loop with stub commands and root-checks' request order; RequestRefused vs fatal cases, all driven through run()/poll(); _wait offset/refused/timeout; keygen twice; C13 pattern; red on pre-fix; mutant 'catch Exception in poll()' turns K-M12 red; mutant 'down() in the refusal handler' turns K-M1 red"
  - id: K-E2
    proves: [K-M6, K-M7, K-M8, K-M9, K-N3, K-N4]
    kind: offline
    intent: "Shows the local logins finish by themselves with a clear result, c7 records the Keychain and denied-folder checks as exit codes only, and the exit-3 round finishes without you typing."
    how: "pytest scripts/tests/bin/test_wcb_capture_browser.py recorder cases under a pty (existing fixture), stub command_runner, short timeouts; red on pre-fix"
  - id: K-E3
    proves: [K-M10, K-M11, K-N5]
    kind: offline
    intent: "Shows window 2 tells you when it skips a finished round, ignores a stray typed line, and confirms what it recorded."
    how: "pytest scripts/tests/bin/test_wcb_capture_browser.py supervisor cases with stub rootd and fixture sshd.log; red on pre-fix"
  - id: K-E4
    proves: [K-M2, K-M5, K-M6]
    kind: live
    intent: "In the next sitting, root-checks runs the CA swap and the c7 checks end to end with no Return presses, no host-key question, and no 'driver refused' in window 1."
    how: "operator runs stage, window 1, root-checks on m4; Claude reads root-steps.log (down before up c7; no refused), the c13 exit pattern and the c7 exit-code lines"
interface:
  - "rootd verbs, profiles and event names unchanged except the new '<verb> refused <reason>' line"
  - "recorder CLI 'recorder.py <profile>' unchanged; _watch_profile(name) signature unchanged"
```

## Dispositions (rev 1 reviews)

Fable 2026-11-28: 1 K-N6 mutant false → K-M12 + new tests (taken). 2 Refused is a ValueError → allow-list, re-raise,
fixed text, catch in poll() (taken). 3 keygen on rerun → unlink + DEVNULL, K-M4/K-N6 (taken). 4 pid-line waits → regex,
equal pids, fail fast (taken). 5 log readers → listed; supervisor fail-fast here, c8c9 with c8 work (taken). 6 C7 not
captured → recorder c7 branch with the plan's commands (taken, option 1). 7 C13 gaps → third pair, pattern, finally,
accept-new (taken). 8 previous rule → filtered candidates (taken). 9 result guard escape, drain, recorded line, signature
(taken). 10 control keys read to 3 bytes (taken). 11 slice wait after done (taken). 12 parent plan reader → Claude edits
at landing; recorder word `accepted` (taken). 13 test update named (taken).
Neon 2026-11-28: 1 catch too wide → dedicated `RequestRefused` for pre-mutation checks only, everything else fatal
(taken; supersedes Fable 2's allow-list). 2 down() after refusal kills a good daemon / re-raises on a foreign listener →
no down() in the handler (taken; supersedes Fable 2's down). 3 C7 not implemented → recorder c7 branch (taken, = Fable
6). 4 K-N6 mutant false → K-M12 via run()/poll() (taken, = Fable 1). 5 catch in poll() (taken). 6 previous rule ignores
`not run`/void, mtime_ns tie-break (taken). 7 result override → `result <name> <word>` instead of Fable's typed-twice
(taken: explicit name blocks a stray line meant for another round); keep `_watch_profile` one-arg (taken). 8 waits,
equal pids, swap-back logins, `return` always 0 (taken, = Fable 4/7). 9 close stream before marker, drop dead branch,
list `_status` (taken).
