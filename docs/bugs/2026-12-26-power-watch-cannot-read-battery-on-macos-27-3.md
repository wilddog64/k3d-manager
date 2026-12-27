# Bug: the battery watch reads nothing on macOS 27.3, on all three Macs

**Status:** LIVE-VERIFIED — `6fdb174b`, checked offline by Claude 2026-12-26, PB-E2 passed on the hub 2026-12-27; was: OPEN — captured 2026-12-26, READY, rev 1 (Claude)
**Fix commit:** `6fdb174b`
**Live evidence:** 2026-12-27 · run power-watch-pb-e2 · env m5 · scenario battery-watch-five-minutes · commit 87b8cbe2 · proves fix
**Live evidence detail:** [`docs/assets/2026-12-27-power-watch-live-pb-e2.txt`](../assets/2026-12-27-power-watch-live-pb-e2.txt)
**Priority:** P2 (proposed: no notice for a pulled cable or a low battery on the hub; the Mac itself still shows its battery)
**Introduced by:** macOS 27.3 (new text form of `ioreg -r`); the parser is from `46c43fce`
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Neon)
**Prior art:** `docs/bugs/2026-12-10-hub-power-watch-points-at-script-missing-from-promoted-checkout.md` (by name) — same program, other cause
**Intent approval words:** the four points hold: code and tests in one commit; no live system; no new choice about access, secrets, money or data loss; repairs a recorded bug
**Intent approved:** standing approval, 2026-12-26
**Release:** v1.51.2 (bug batch, no plan slot)
**Branch:** `k3d-manager-v1.51.2`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

## Symptom

`power-watch.log` gets `k3dm-power-watch: cannot parse battery state` every minute: 12,288 lines on the M5. The state file was last written on
2026-12-17 (M4 19:56, M5 21:08). Since then no Mac sends a notice for a pulled cable or a low battery, no text at 15 percent, no Low Power Mode.

## Cause (read 2026-12-26 on the M4 27.3.1, M5 27.3, M2 27.3.1; all three the same)

`ioreg -rn AppleSmartBattery` now prints a `|` before each line, and `BatteryData` holds `CurrentCapacity` as well:

```
+-o AppleSmartBattery  <class AppleSmartBattery, id 0x100000845, registered, matched, active>
  | {
  |   "ExternalConnected" = Yes
  |   "CurrentCapacity" = 80
  |   "BatteryData" = {"CurrentCapacity"=80,"AppleRawMaxCapacity"=4528,"AppleRawCurrentCapacity"=3510,"DesignCapacity"=4629}
```

`_pw_parse` (`bin/k3dm-power-watch:8-32`) allows only white space before the name, and counts each line that holds the word, so it counts two capacities.

## Change

1. `_pw_parse` looks only at lines whose **own** name is `ExternalConnected` or `CurrentCapacity`: white space and `|` may stand before the name,
   and after the name comes white space, `=`, white space, the value, white space, end. The word inside the value of another name does not count.
2. All other rules stay: exactly one line of each, `Yes` or `No`, a number from 0 to 100, else `cannot parse battery state` and exit 0.
   A line with the own name and a bad value still counts, so that a second, good line does not hide it.

## Files

| File | Change |
|---|---|
| `bin/k3dm-power-watch` | 1, 2 |
| `scripts/tests/bin/power_watch.bats` | tests |

## Acceptance

```yaml
must:
  - the capture above gives plugged and 80 percent, and the old form (macOS 26.5.2, in the tests) still does
  - with the new form, a change from Yes to No sends one notice, and 15 percent sends one text (stubs)
must_not:
  - the capacity inside BatteryData, or another line that only holds the word, is taken as the value or counted
  - two lines with the own name, a missing line, or a value outside 0 to 100 is accepted, in either form
evidence:
  - id: PB-E1
    kind: offline
    proves: every line above with bats in bash 5 and bash 3.2, with stub programs
    intent: The battery watch reads the battery on macOS 27.3 and on the older form, and still refuses text it does not know.
  - id: PB-E2
    kind: live
    proves: on the M4, after the landing, the log gets no new line for five minutes and the state file is written each minute; on the M5 the same after the next hub deploy (Claude, reading only)
    intent: The battery watch really works again on the Macs that use it.
interface: bin/k3dm-power-watch
```

## Tests: red first

Each `must` is red on the code of today. A `must_not` that the code of today keeps is a guard: show it red on a small wrong version of the new code, and say so.

## What NOT to do

- No change to a file that is not in the table. No commit; Claude commits.
- Do not run the real `ioreg`, `pmset`, Slack or iMessage programs in a test.
- No inline comments in shell code, except the line in the tests that names the Mac and the date of a capture. Do not loosen a test that exists.

## Live check PB-E2, first half (M4, macOS 27.3.1)

2026-12-26, Claude, reading only: the last error line is from 17:28:24. The log had 574290 bytes then and the same size at 17:34:53. The state file was written at 17:34:24 with `percent=80`. The second half (M5) follows after the next hub deploy.
