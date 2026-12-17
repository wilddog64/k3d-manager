# adversary-checks slice 3 rev 2 + code 1d3836a9 — adjudication of the 2026-12-17 blind reviews

**Reviews:** [Neon](2026-12-17-adc-slice3-rev2-neon.md) (READY WITH FIXES: 1 B, 3 S, 1 N) and
[Fable](2026-12-17-adc-slice3-rev2-fable.md) (READY WITH FIXES: 1 B, 9 S, 12 N). Both read-only, no test runs
(the 2026-12-15 Neon run hung in a pytest it started). Adjudicated by Claude, 2026-12-17.

**Verdict:** READY WITH FIXES. The production code matches rev 2; neither review found a path to an unlisted or
unapproved server, an address leak, or a code defect that turns a failed look into `pass`. The fixes are test fixes
plus two design questions.

| # | Finding | Neon | Fable | Claude |
|---|---|---|---|---|
| 1 | Test 14 (`tests/test_outside_in.py:516`): `real_run` is bound inside the patch, so it is the mock; recursion ends the run as `error` with no items, and the no-address asserts check an empty result. M9 only red via `cli.py` | B | B | **Accept, BLOCKING** — confirmed by reading `:512-522` |
| 2 | "Before import" guard in tests 18/21 compares `adversary_checks.checks.outside_in`, but `cli.py:129` imports relatively (`.checks.outside_in`), so the guard never fires | — | S5 | **Accept, SHOULD** — confirmed `cli.py:129`, `test_cli.py:210`, `test_scope.py:167` |
| 3 | `test_scope.py` uses `8.8.8.8` with no connection guard (no audit hook in that file) | — | S6 | **Accept, SHOULD** (raise to fix-first: a regression would sweep a third party from the test suite) |
| 4 | Rate limit paces submission, not connection start | S | N | **Accept, SHOULD** — pace inside `_probe` under a lock |
| 5 | Tests 5/6/7 narrower than the spec (overlap, retry outcome, two addresses) | S | S8 | **Accept, SHOULD** |
| 6 | Short network drop between canaries (every 1,000 ports) leaves ports `silent` and passes | — | S1 | **Operator decision** before E3: canary every 100 ports, or record as an accepted limit |
| 7 | Stale home result: an older qualifying file accepted when a newer one ended `error` | — | S2 | **Accept, SHOULD** — judge the newest home result |
| 8 | Partial `control` dict merges with live CONTROL | S | (signature drift N) | **Accept, SHOULD** |
| 9 | Found ports lost on a non-`OSError`; `run()` has no gate of its own; test 10 loop cannot go red; README "35 minutes" vs 22 | — | S3, S4, S7, S9 | **Accept, SHOULD** (S4 defence in depth) |
| 10 | Nits: executor before first canary, tempdir cleanup, second Ctrl-C, argparse echo, future dates, ICMP reject, dead code, audit hook gaps | N | N | **Accept as NIT batch** |

**Next (when adversary-checks resumes; it is paused):** a slice 3 fix spec covering 1-5 and 7-9 (tests first:
1-3 make the existing safety claims real), the operator's answer on 6, then a Terra or Luna build and Claude's
verification with the M9 mutant re-run in `outside_in.py`. No live run (E2/E3) before that fix lands.
