# tw-stock-demo: the collector's tests pass only while Taiwan's market is open

**Status:** VERIFIED — 2026-12-14, tw-stock-demo `5a4d162`: all 20 collector tests pass at 21:44 Taipei time (market closed); `collector/` and `deploy/` unchanged
**Priority:** P2
**Introduced by:** 17575485 (tw-stock-demo)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Intent approved:** operator, 2026-12-14
**Intent approval words:** "approve the fix to collector's test", to: the test gets its own clock, its tests pass at any hour, and the collector is not changed
**Prior art:** none by name (`ls docs/bugs`, 2026-12-14); similarity search not run (not available on this Mac)

## Symptom

`make test-collector` fails after 15 passes with `child did not serve state live`. CI runs the same target, so every push outside market hours, or on a weekend, goes red.

## Cause (proven 2026-12-14)

`SigtermLogsOut` and `NothingSecretLeaks` (`tests/collector/CoreTest.cs:815`, `:829`) start the real collector program, whose `SystemClock` (`collector/Core.cs:73`) is the real time in Taipei. Outside the session the collector rightly opens no connection.
Proof, in a copy with a shifted clock: Taipei 10:00 and 12:26 pass all 20 tests; 20:00 fails as above. The other 18 tests use a fake clock.

## Change

Only the test build changes. `collector/Core.cs` stays byte for byte the same.

1. New `tests/collector/TestClock.cs`: `namespace KgiCollector`, `static class TestClock` with `public static DateTime Now`, which is Tuesday 2026-12-15 10:00:00 plus the time since the program started (a `Stopwatch`).
2. `Makefile`, `test-collector`: before the child program is compiled, copy `/src/collector/Core.cs` to `/tmp/Core.test.cs` with the one text `DateTime.UtcNow.AddHours(8)` replaced by `TestClock.Now`. The target fails with a clear message unless that text stands in `Core.cs` exactly once and is gone from the copy. Compile the child program from the copy plus `TestClock.cs`. The unit test program (`-main:CoreTest`) is still compiled from the real `Core.cs`.

## Files

| File | Change |
|---|---|
| `tests/collector/TestClock.cs` | new |
| `Makefile` | target `test-collector` |
| `tests/test_kgi_collector.py` | one new test |

## Tests

1 `test_collector_child_uses_the_test_clock_and_the_product_does_not` in `tests/test_kgi_collector.py`: `collector/` and `deploy/` hold no `TestClock`; `collector/Core.cs` holds `DateTime.UtcNow.AddHours(8)` exactly once; the `test-collector` recipe compiles the child from the copy and the unit tests from `/src/collector/Core.cs`.
2 `make test-collector`: all 20 tests pass at any hour. Docker is not available in your sandbox: say so, Claude runs it.

## What NOT to do

- No change under `collector/` or `deploy/`. No clock setting, environment variable or compiler switch in the product. No longer waits. No skipped test.
- Do not edit `CHANGELOG.md` (held by child J; Claude adds the line).

## Acceptance

```yaml
must:
  - id: CC-1
    text: The collector's tests pass outside market hours and on weekends.
must_not:
  - id: CC-N1
    text: The result of the collector's tests depends on the time of day.
  - id: CC-N2
    text: The collector's own code changes.
evidence:
  - id: CC-E1
    proves: [CC-1, CC-N1]
    kind: offline
    intent: Show that all 20 collector tests pass while Taiwan's market is closed, when they fail today.
    command: make test-collector, run outside 08:45 to 13:35 Taipei time
  - id: CC-E2
    proves: [CC-N2]
    kind: offline
    intent: Show that the program you run on the VM is the same as before.
    command: git diff --stat 17575485 -- collector deploy prints nothing
interface:
  - make test-collector
```
