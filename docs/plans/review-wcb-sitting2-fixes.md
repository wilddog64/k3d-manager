# Blind review brief — wcb-capture sitting-2/3 fixes

**Status:** review brief, 2026-11-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.47.0`, read only
**Intent approved:** operator, 2026-11-28
**Intent approval words:** "can you have Fable/Neon review those bugs and have me review intents. after dispatch bugs between Flash, and Luna"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

Bugs (start here): `docs/bugs/2026-11-28-wcb-capture-root-checks-c7-up-without-down-kills-rootd.md`,
`docs/bugs/2026-11-28-wcb-capture-c5-exit-never-writes-done-marker.md`,
`docs/bugs/2026-11-28-wcb-capture-c8-cannot-send-a-request-without-a-jwt.md`,
`docs/bugs/2026-11-28-wcb-capture-operator-path-papercuts.md`.

Fix specs: `docs/plans/wcb-fix-luna-kit-flow.md` (Luna), `docs/plans/wcb-fix-flash-c14-and-card.md` (Flash),
`docs/plans/wcb-fix-c8-no-token-probe.md` (design note, not dispatchable yet).

Code: `scripts/lib/wcb_capture/rootd.py` (`run`, `act`, `up`, `_c13_switch`), `rootchecks.py`, `recorder.py` (`run`,
`raw_window`, `line`), `supervisor.py` (`_watch_profile`, `profile`, `run`, `_outcome`), `c8c9.py` (`main_c8`, verdicts),
`bin/k3dm-wcb-capture` (`_c14_plain`), `filters.py`, `collect.py`; tests `scripts/tests/bin/test_wcb_capture_*.py`;
parent plan `docs/plans/web-console-b-capture-kit.md`; operator docs `docs/howto/web-console-b-captures*.md`.

## Files

| File | Change |
|---|---|
| the four bug docs above | read only |
| `docs/plans/wcb-fix-luna-kit-flow.md` | read only |
| `docs/plans/wcb-fix-flash-c14-and-card.md` | read only |
| `docs/plans/wcb-fix-c8-no-token-probe.md` | read only |
| `scripts/lib/wcb_capture/*.py`, `bin/k3dm-wcb-capture` | read only |

## Questions

1. **Root safety:** is letting rootd log-and-continue on `ValueError`/`RuntimeError` from `act()` safe? Which of those
   exceptions (readback mismatch, listener pid/owner mismatch, c13 pid changed, port busy) should still end the
   daemon? Does `down()` after a refusal leave a known state?
2. **Correctness:** do the root-checks waits (offset, `c13 pid before`, `down`) cover every step? Does dropping the
   attended start for `c7`/`c13-*` weaken any capture (C7 Keychain/denied check, C13 swap)? Is the c5-exit marker order
   right? Does the "previous label from newest marker" rule pick the right round in the resumed/skipped cases seen?
3. **Supervisor guard:** is "`Connection from` in the round's sshd slice" the right test before accepting `result`?
   Any round where a valid result arrives with no connection (e.g. c4-login2 refused before connect, c5-notty)?
4. **Acceptance:** every `must_not` red on pre-fix as stated? Tests prove the claims? Missing contract reader
   (`filters.py`/`collect.py` allow-lists, `stage.py`)? Flash/Luna file split really disjoint?
5. **Docs (Flash):** anything in the card that is wrong, missing, or leaks personal detail?
6. **c8 design note:** answer its three questions; is the probe the right next step?

## Output

A verdict per spec (APPROVE / NEEDS FIXES / REJECT), then numbered findings, each with severity (blocker / should /
nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.
