# Fast gate runs unrelated heavy suites on every docs-only push

**Status:** OPEN — captured 2026-12-14
**Priority:** P2 (every push and land on m4 is degraded; workaround: wait 10-15 minutes)
**Introduced by:** abcde772 (v1.43.13, file-name patterns in `scripts/ci/fast_gate.sh`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-14
**Prior art:** `docs/bugs/2026-11-24-fast-gate-sshd-suite-exceeds-900s-under-load.md` (by name) — read, different root cause (that suite is slow under load; this bug is why it is selected at all for docs pushes)

## Symptom

2026-12-14 evening, m4 (load average about 5): every push of `k3d-manager-v1.51.0` took 10-15 minutes, though the
commits changed only `docs/`, `memory-bank/`, `README.md` and agent docs. The push of 39 changed docs files ran 14
selected suites plus the 3 static ones, among them `test_vectordb_bug_metrics.py` (2,350 lines, pulled in by
`progress.md`), `web_console_sshd.bats` (1,823 lines, by `docs/roadmap.md`), `test_promote_mover.py` (by one bug doc's
path) and `machine_setup_acceptance.bats` (clones the whole repository per test, by `README.md`). None of them tests
anything those commits changed. Pushes queued behind each other, so memory-bank commits were held back and the
operator waited on the dashboard.

## Cause

`scripts/ci/fast_gate.sh:181-187` adds both the path and the bare file name (`${file##*/}`) of every changed file to
a `grep -F` pattern list and runs every test whose text contains any of them, up to 40 extra. Common names
(`README.md` in 6 tests, `CLAUDE.md` 6, `roadmap.md` 3, `progress.md` 2, `activeContext.md` 1) match tests that only
mention those names as fixtures or strings.

## Fix direction (for the spec)

- For changed `*.md` files under `docs/` and `memory-bank/`, and top-level `README.md`, `CHANGELOG.md`, agent docs:
  match by full path only, never by bare file name; the docs check still runs.
- Keep file-name matching for code (`*.sh`, `*.py`, `bin/*`): that is where it catches sed-extracted tests
  (`docs/bugs/2026-11-27-fast-gate-misses-sed-extracted-function-tests.md`).
- Positive control: a change to `bin/k3dm-hub-deploy` still selects `hub_deploy.bats`.
