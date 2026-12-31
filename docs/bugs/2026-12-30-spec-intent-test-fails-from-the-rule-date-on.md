# A test of the approval check fails from the first day of its new rule

**Status:** LANDED — with this commit, 2026-12-30 (Claude, test only)
**Priority:** P1: from 2026-12-31 00:00 UTC every CI run of every branch is red, and `make hub-deploy` refuses
**Introduced by:** `cd45d709` (approval source rule, v1.52.1)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-30 (CI on the pushed commit)
**Prior art:** `docs/bugs/2026-11-08-spec-intent-test-unused-import-fails-ci-lint.md` (same test file, other cause)

## What happened

CI run 52868277086, job test-python, 2026-12-31 00:29 UTC: `test_checker_subprocess_without_yaml_dependency` fails with "no plain yes of the operator found". All other tests pass.

The test starts `scripts/lib/spec_intent.py` as a program, and that reads today's date. From `SOURCE_RULE_DATE` (2026-12-31) an approval of the operator needs a recorded yes, and the sample document of the test has none. The other tests give the date to the function. On the Macs the test would fail from local midnight on.

The rule itself is right and did not change.

## Repair

The test sets the rule date in its own copy of the program to a day that never comes; it is only about the import of `yaml`. Shown with `TZ=UTC` after 00:00 UTC: red before, green after.

## Seen on the way, not repaired

With `SPEC_INTENT_CHECKER_BASELINE=1` the test should fail and passes on the M4: `python3 -I` ignores `PYTHONPATH`, so the planted `yaml.py` is never read. The test only works on a Python without `yaml`. P3.
