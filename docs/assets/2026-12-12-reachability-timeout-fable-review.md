# Fable blind review: Hermes reachability timeout, fix spec rev 1 (2026-12-12, condensed by Claude)

**Verdict: READY WITH FIXES** (1 blocking, 1 should, 1 nit)

- **BLOCKING:** a request that received a status line and then failed counts as healthy. Stub `printf 200; exit 28`, both shells: old script `200000`, unhealthy, exit 2; rev 1 `200`, healthy, exit 0. Fix: `code="$(curl ...)" || code=000`, plus a test and a mutant.
- **SHOULD:** a job that prints no line becomes a silent false outage (`ok:0`, `codes:[]`, exit 1); the old script died with 137, read as `unknown`. Fix: count lines per round, else exit 3.
- **NIT:** the existing test file hardcodes `bash`, so its 3.2 run needs a `PATH` shim.

Ran in a scratch copy under bash 5.3.20 and 3.2.57: rev 1 tests 5/5, hosts test 1/1, pre-fix red on 1 and 4, all six mutants red as listed, 8 repeats under 3.2 stable, 150 hosts x 3 rounds with no mismatch, stub hang with real sleep 23 s and 24 s. Checked and found fine: 3.2 process substitution and `wait`, `set -e`, line integrity, readers, line references, parallel load, intents. Not run: pytest.
