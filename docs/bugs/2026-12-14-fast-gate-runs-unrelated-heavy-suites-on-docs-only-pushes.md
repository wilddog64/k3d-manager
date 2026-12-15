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

## Change

In `scripts/ci/fast_gate.sh`, the loop that builds `$work/patterns` (lines 181-184) treats a changed `*.md` file
differently from code:

- a changed `*.md` whose path contains `/` (for example `docs/roadmap.md`, `memory-bank/progress.md`) adds only its
  full path to the patterns, never its bare file name;
- a changed top-level `*.md` (`README.md`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `CHANGELOG.md` and any other) adds
  no pattern; instead each test listed for it in the new table `scripts/etc/fast-gate/doc-tests.list` is added to
  `$work/tests` through `add_test` (so a missing test file is still reported like the static list);
- every other changed file keeps both its path and its bare file name, as today.

`scripts/etc/fast-gate/doc-tests.list`, one `<top-level file> <test path>` pair per line, `#` comments allowed:

```
README.md scripts/tests/bin/machine_setup_acceptance.bats
CLAUDE.md scripts/tests/bin/test_check_agent_docs.py
AGENTS.md scripts/tests/bin/test_check_agent_docs.py
GEMINI.md scripts/tests/bin/test_check_agent_docs.py
```

These are the only tests that read the real top-level file (checked 2026-12-14: `machine_setup_acceptance.bats:382-384`
greps `$SRC/README.md`; `test_check_agent_docs.py` checks the shared blocks). The other tests that name `README.md`
write a fixture file of that name (`ask_bash_scope.bats:10`, `test_prior_art.py:122`, `test_check_plan_status.py:46`,
`precommit_bug_priority.bats:11`) or name a different README (`test_skill_usage.py:98`).

The doc-links check for changed `*.md` files is unchanged. The 40-test cap, static list, timeouts and worker code are
unchanged.

Measured on the 2026-12-14 push of 39 docs files (`2ad76cb9..c3b96263`): 14 selected suites today, 6 with this change
(each of them names the changed doc by full path: `web_console_sshd.bats:126` greps `docs/roadmap.md`,
`codex_land_pending.bats`, `test_ask_docs.py`, `test_check_agent_docs.py`, `test_release_milestones_drift.py`,
`test_promote_mover.py`).

## Files

| File | Change |
|---|---|
| `scripts/ci/fast_gate.sh` | pattern loop as above; read `doc-tests.list` for changed top-level `*.md` |
| `scripts/etc/fast-gate/doc-tests.list` | new, the four lines above |
| `scripts/tests/lib/fast_gate.bats` | the new tests below; existing tests unchanged |

## Contract readers

`scripts/ci/fast_gate.sh` (its test selection) is read by `.githooks/pre-push:71,73`, `Makefile:1780` (`make
fast-gate`) and `bin/k3dm-codex-dispatch:1704-1706` (land fast gate). None of them parses the selection; each only
runs the script and reads its exit code and output lines, which keep their format. CI (`.github/workflows`) does not
call the fast gate; it runs the full suites, so a test the fast gate no longer selects for a docs change still runs in CI.

## Tests (new, in `scripts/tests/lib/fast_gate.bats`, using the existing fixture)

1. `fast gate: a nested markdown change selects tests by full path only`: change `docs/sub/thing.md`; a fixture test
   that contains only `thing.md` does not run; one that contains `docs/sub/thing.md` runs; the doc-links check runs.
2. `fast gate: a top-level markdown change selects only its table entries`: change `README.md`; a fixture test that
   contains `README.md` but is not in `doc-tests.list` does not run; the test the table names for `README.md` runs.
3. `fast gate: a table entry naming a missing test fails like the static list`: table names a missing file; output has
   `FAIL <path> 0s (static suite missing)` and the gate exits non-zero.
4. `fast gate: a code change still selects tests by bare file name` (positive control): change `scripts/lib/thing.sh`;
   a fixture test that contains only `thing.sh` runs.

## What NOT to do

- Do not change matching for non-markdown files, the 40-test cap, `static.list`, timeouts, worker code or the
  pre-push refs logic.
- Do not skip the doc-links check, and do not add a bypass variable.
- Do not add tests to `doc-tests.list` beyond the four lines above without the spec changing.

## Acceptance

```yaml
must:
  - id: FG-1
    text: A changed markdown file under a directory selects only tests that name its full path, and the doc-links check still runs.
  - id: FG-2
    text: A changed top-level markdown file selects exactly the tests doc-tests.list names for it.
  - id: FG-3
    text: A changed code file still selects tests that name it only by bare file name.
must_not:
  - id: FG-N1
    text: A docs-only change selects a test that names the changed file only by its bare file name.
  - id: FG-N2
    text: A changed top-level README.md selects a test that is not listed for it in doc-tests.list.
evidence:
  - id: FG-E1
    proves: [FG-1, FG-2, FG-3, FG-N1, FG-N2]
    kind: offline
    intent: A push that changes only docs runs the doc-link check and the few tests that really read those docs, not every test that happens to mention a file with the same name; code changes still run every test that names them.
    command: bats scripts/tests/lib/fast_gate.bats (bash 5 and bash 3.2)
  - id: FG-E2
    proves: [FG-1, FG-N1]
    kind: live
    intent: The next docs-only push from m4 finishes its pre-push gate in a few minutes and lists only the doc-link check, the static suites and the tests that name the changed docs by path.
    command: by Claude, the pre-push output of the first docs-only push after landing, compared with this doc's 14-suite list
interface:
  - scripts/ci/fast_gate.sh
  - scripts/etc/fast-gate/doc-tests.list
```

**Intent approved:** pending
