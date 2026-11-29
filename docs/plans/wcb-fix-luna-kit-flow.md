# wcb-capture sitting-2/3 fixes — Luna: rootd, root-checks, recorder, supervisor

**Status:** spec rev 1, 2026-11-28 — parents `docs/bugs/2026-11-28-wcb-capture-root-checks-c7-up-without-down-kills-rootd.md`,
`docs/bugs/2026-11-28-wcb-capture-c5-exit-never-writes-done-marker.md`, `docs/bugs/2026-11-28-wcb-capture-operator-path-papercuts.md`
(items 1, 2, 3, 5, 7)
**Intent approved:** pending
**Review:** pending (Fable + Neon blind)
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`
**Agent:** Luna (`codex gpt-6-luna`)

## Context (inlined; read the parents for the live record)

The capture kit (`scripts/lib/wcb_capture/`) drives a root daemon `rootd.py` through numbered request files; each
request is one verb (`up-<profile>`, `down`, `install-c7-key`, …) and rootd logs events to `root-steps.log`.
`recorder.py` runs as sshd's ForceCommand for every profile (`rootd.py:196`). `supervisor.py` (`browser-up`) walks the
browser profiles; `rootchecks.py` (`root-checks`) runs C13 and c7 with the local `ssh` client. Sitting 2/3 on m4-air
2026-11-28 found:

1. `rootchecks.py:72-74` submits `up-c7` with the c13 sshd still up; `rootd.up` raises
   `ValueError('daemon already running')` (`rootd.py:268-269`); `run()` (`:347-367`) lets it end the daemon
   (`finally: down(); exit error`). Window 1 printed `driver refused: daemon already running`; c7 never ran.
2. `rootchecks._wait` (`:79-85`) matches the event anywhere in the whole log (an old `up c13-ca1` line satisfies the
   swap-back wait) and its False return is ignored; the c13 switch logs `c13 pid before X after Y` (`rootd.py:252`), never
   `up c13-ca2`, so that wait always times out after 60 s and the code carries on blind.
3. Local profiles `c7`, `c13-ca1`, `c13-ca2` go through the browser recorder flow: attended start (`recorder.py:143-151`)
   and the previous-session question (`:153-159`). The operator had to press Return and type `other` per login; one
   accepted CA-2 login sat 2 min and exited 3 (abandoned), which root-checks prints as an exit code like a refusal. After
   the CA swap sshd still runs `recorder.py c13-ca1`, whose `done-c13-ca1` already exists, so `O_EXCL` fails.
4. `recorder.py:160-161` returns 3 for `c5-exit` before the done marker (`:194-198`); the supervisor ends a round only
   on `done-*`, `abandoned-*` or a typed command (`supervisor.py:152-157`), so browser-up waited for its 1 h timeout.
5. Control-key window is 10 s (`recorder.py:183`); missed on the iPad.
6. Previous-session label comes from a fixed order (`recorder.py:156-158`): after a skipped round it names the wrong one.
7. `supervisor.run` (`:184-188`) skips rounds with `done-*`/`result-*` silently; two timeout `not run` markers hid c5
   and c5-exit.
8. `_watch_profile` (`supervisor.py:55-66`) accepts `result …` before any connection reached sshd; a line meant for the
   previous round closed c4-login2 with an empty sshd slice.

## Changes

- **rootd.py `run()`:** catch `ValueError` and `RuntimeError` raised by `act(verb)` only: log `<verb> refused <message>`,
  call `self.down()`, keep polling. Everything else (verify, lock, scratch open, signals, `OSError`) still ends the
  daemon as today. `act()` and every verb's checks are unchanged.
- **rootchecks.py:** `_wait(path, event, offset, timeout=60)` reads only bytes after `offset` and the caller raises
  `isolation.Refused('<event> not seen')` on False. Every submit records the log size first. The c13 switches wait for
  `c13 pid before`; between `c13()` and `up-c7`, and at the end, submit `down` and wait for `down`.
- **recorder.py, local profiles** (`c7`, `c13-ca1`, `c13-ca2`): no attended start, no previous-session question, no
  done marker; write `login ok <profile>` to the log and exit 0. (So the local `ssh` exit code is 0 accepted / 255
  refused.)
- **recorder.py, c5-exit:** write `exit 3`, then create `done-c5-exit` (same `O_EXCL|O_NOFOLLOW` code path), then return 3.
- **recorder.py, control keys:** window 30 s; prompt `Press Ctrl-C, Ctrl-Z, Ctrl-\ now (30 s)`.
- **recorder.py, previous label:** the newest (`st_mtime`) `done-*` or `result-*` file in the browser directory, other
  than this profile's, names the previous round; none → `previous`.
- **supervisor.py, skips:** print `skipping <name> (<done|result word>)` for each skipped round.
- **supervisor.py, result before login:** a typed `result …` is accepted only if the profile's `sshd.log` bytes since
  `before` contain `Connection from`; otherwise print `no login has reached sshd for <name>; ignored` and keep watching.
  `skip` and `stop` are unchanged.

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/rootd.py` | `run()` refusal handling |
| `scripts/lib/wcb_capture/rootchecks.py` | offsets, waits, down before c7 |
| `scripts/lib/wcb_capture/recorder.py` | local profiles, c5-exit marker, control window, previous label |
| `scripts/lib/wcb_capture/supervisor.py` | skip line, result guard |
| `scripts/tests/bin/test_wcb_capture_root.py` | rootd + root-checks tests |
| `scripts/tests/bin/test_wcb_capture_browser.py` | recorder + supervisor tests; update any assertion that encoded the old behaviour, each with `# agent-audit: allow assert-removed <reason>` where an assert is removed |

## Contract readers

- `rootd.py:22` `FILES` / `stage.py` hash list: `rootd.py` and `recorder.py` change → the operator reruns `stage` and
  gets a new window-1 line (expected; no code change in `stage.py`).
- `supervisor.py:152-157` `_outcome` reads `done-*` — now also satisfied by c5-exit; unchanged.
- `collect.py` / `filters.py` read `browser/*.log`, `done-*`, `result-*`: new log line `login ok <profile>` and the
  `skipping` output (stdout only) — check `filters.py` has no allow-list that drops or refuses them.
- `docs/howto/web-console-b-captures*.md`: updated by the Flash child, not here.

## What NOT to do

No change to verbs, profiles, sshd config, readback, `isolation.py`, `stage.py`, templates or browser profile flow
other than the listed lines. Do not catch `BaseException`/`OSError` in rootd. Do not make local profiles skip the log.

## Acceptance

```yaml
must:
  - id: K-M1
    text: "rootd: a request whose act() raises ValueError or RuntimeError logs '<verb> refused <message>', runs down(), and the next request in the same run is processed"
  - id: K-M2
    text: "root-checks submits down and waits for its event after c13 and before up-c7, and again at the end; with a real RootDriver.act loop (stub commands) the full request order up-c13-ca1, up-c13-ca2, up-c13-ca1, down, up-c7, install-c7-key, down completes with no refusal"
  - id: K-M3
    text: "rootchecks._wait matches only text written after the given offset, the c13 switch waits for 'c13 pid before', and a missing event raises Refused"
  - id: K-M4
    text: "recorder for c7, c13-ca1, c13-ca2 reads no input, writes 'login ok <profile>', exits 0 and creates no done-* file"
  - id: K-M5
    text: "recorder c5-exit writes 'exit 3', creates done-c5-exit, and returns 3"
  - id: K-M6
    text: "control-key window is 30 s and its prompt contains 'now'"
  - id: K-M7
    text: "previous-session label names the newest done-/result- marker other than the current profile"
  - id: K-M8
    text: "supervisor prints 'skipping <name> (<word>)' for each skipped round"
  - id: K-M9
    text: "supervisor ignores 'result …' (prints the ignored line, keeps watching) until the round's sshd.log slice contains 'Connection from', then accepts it"
must_not:
  - id: K-N1
    text: "one refused request ends rootd (red on pre-fix: up-c7 while up ends run())"
  - id: K-N2
    text: "root-checks submits up-c7 while the c13 daemon is up (red on pre-fix)"
  - id: K-N3
    text: "a local c7/c13 login blocks on operator input or exits 3 when accepted (red on pre-fix)"
  - id: K-N4
    text: "c5-exit ends with no marker the supervisor accepts (red on pre-fix)"
  - id: K-N5
    text: "supervisor records a result for a round no login reached (red on pre-fix)"
  - id: K-N6
    text: "rootd keeps running after a verify, lock, scratch or OSError failure, or after a stop signal (mutant: catch Exception in run() — the existing failure tests must go red)"
evidence:
  - id: K-E1
    proves: [K-M1, K-M2, K-M3, K-N1, K-N2, K-N6]
    kind: offline
    intent: "Shows root-checks can go from the CA-swap test to the c7 test without crashing the root window, and a bad request no longer kills it."
    how: "pytest scripts/tests/bin/test_wcb_capture_root.py: real RootDriver.act loop with stubbed commands and root-checks' request order; refusal case; _wait offset cases; red on pre-fix"
  - id: K-E2
    proves: [K-M4, K-M5, K-M6, K-M7, K-N3, K-N4]
    kind: offline
    intent: "Shows the local logins finish by themselves with a clear accepted/refused result, and the exit-3 round finishes without you typing in window 2."
    how: "pytest scripts/tests/bin/test_wcb_capture_browser.py recorder cases under a pty (existing fixture), short timeouts; red on pre-fix"
  - id: K-E3
    proves: [K-M8, K-M9, K-N5]
    kind: offline
    intent: "Shows window 2 tells you when it skips a finished round, and ignores a 'result' you type before your login arrives."
    how: "pytest scripts/tests/bin/test_wcb_capture_browser.py supervisor cases with stub rootd and a fixture sshd.log; red on pre-fix"
  - id: K-E4
    proves: [K-M2, K-M4]
    kind: live
    intent: "In the next sitting, root-checks runs C13 and c7 end to end with no Return presses and no 'driver refused' in window 1."
    how: "operator runs stage, window 1, then root-checks on m4; Claude reads root-steps.log (down before up c7; no 'refused') and the window-2 exit lines"
interface:
  - "rootd verbs, profiles and log event names unchanged except the new '<verb> refused <message>' line"
  - "recorder CLI 'recorder.py <profile>' unchanged"
```
