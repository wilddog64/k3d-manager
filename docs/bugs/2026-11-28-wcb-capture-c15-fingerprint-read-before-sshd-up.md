# wcb-capture: c15 rounds void before they run (host-key fingerprint read before sshd is up)

**Status:** LIVE-VERIFIED 2026-11-28 — `69a88458` (Luna); F-E2 live: after rekey, c15-b comparison read after sshd up, 'comparison matched', round offered and done 16:15 PST
**Fix commit:** 69a88458
**Live evidence:** 2026-11-28 · run sitting2-c15b-1612-1615PST · env m4-air+iPad-Safari · scenario rekey-then-c15b-compare · commit de37f116 · proves fix
**Priority:** P1 (both C15 captures void silently and are then skipped on every rerun; sitting 2 is under way)
**Introduced by:** capture kit a2 (`7ddd5b52`, supervisor)
**Should have been caught by:** offline test (the fingerprint stub answers regardless of whether `up` ran)
**Introducing change reviewed:** yes (both)
**Prior art:** none (exact slug); found by Neon (blind review of the principals spec, unrelated finding), confirmed by Claude
**Approval:** operator 2026-11-28: "approved" (dispatch to Luna: logic change)

## Cause

`scripts/lib/wcb_capture/supervisor.py:69-82`: for `c15-*`, `profile()` calls `self.fingerprint()` (`ssh-keyscan -p
42723 … 127.0.0.1`) before `requests.submit('up-' + name)` at `:87`. The previous round always ends with `down`
(`:118-121`, and the port is checked free), so the keyscan finds no listener, `served` is `None`, `served == expected`
is false, the round is recorded `void` (`_write_result`) and `run()` skips it from then on (`:179-183`).

## Fix (child D, Flash)

In `profile()`, move the c15 fingerprint check (and the `hash_a` / comparison-file handling) to just after the
`up <name>` event is seen (after `wait_for` at `:88` succeeds, before `log in now:`). If it is not valid: record `void`,
then do the same `down` + port-free check as the normal path, and return `True`. Behaviour for every other profile
unchanged. `c15-b` still requires `served != hash_a` (rekey ran between).

## Acceptance

```yaml
must:
  - id: F-M1
    text: "for c15-a and c15-b, ssh-keyscan runs only after the 'up <name>' event; with a listener whose key matches host_key.pub the round proceeds to 'log in now'"
  - id: F-M2
    text: "a mismatching fingerprint after up records void, submits down, checks the port free, and returns True"
must_not:
  - id: F-N1
    text: "c15 is recorded void when sshd would have served the matching key (fingerprint read with no listener)"
  - id: F-N2
    text: "any other profile's request order changes"
evidence:
  - id: F-E1
    proves: [F-M1, F-M2, F-N1, F-N2]
    kind: offline
    intent: "Shows the two host-key rounds check the fingerprint only after sshd has started, so they can actually run instead of being written off."
    how: "new file scripts/tests/bin/test_wcb_capture_c15.py (reuse the capture fixture pattern from test_wcb_capture_browser.py without editing that file) with a fake runner whose ssh-keyscan returns a key only after 'up-c15-a' was submitted (red on pre-fix code); request-order assertion for c5 unchanged"
  - id: F-E2
    proves: [F-M1]
    kind: live
    intent: "In sitting 2 the c15 rounds ask you to log in and answer the fingerprint question, instead of printing 'c15 fingerprint void'."
    how: "operator sitting 2 rounds c15-a, c15-b"
interface:
  - "Supervisor.profile(name) -> bool and fingerprint() signatures unchanged"
```

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/supervisor.py` | `profile()` only |
| `scripts/tests/bin/test_wcb_capture_c15.py` | new: F-E1 tests (do not edit test_wcb_capture_browser.py; child C owns it) |

**Intent approved:** operator, 2026-11-28
