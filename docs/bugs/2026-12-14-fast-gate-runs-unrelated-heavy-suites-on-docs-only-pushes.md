# Fast gate runs unrelated heavy suites on every docs-only push

**Status:** LIVE-VERIFIED — 2026-12-14 (FG-E2: memory-bank docs push ran 3 static + doc-links + 2 path-named suites, gate 5 s; was 14 extra suites, ~15 min)
**Fix commit:** 64d0e205
**Live evidence:** 2026-12-14 · run prepush-4c94586f · env m4-air-k3d-manager-v1.51.0 · scenario memory-bank-docs-push-5s-6-checks · commit 64d0e20588fc46e3a42352242ecb0c5352b8cf2f · proves fix
**Priority:** P2 (every push and land on m4 is degraded; workaround: wait 10-15 minutes)
**Introduced by:** abcde772 (v1.43.13, file-name patterns in `scripts/ci/fast_gate.sh`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-11-24-fast-gate-sshd-suite-exceeds-900s-under-load.md` (by name) — read, different root cause (that suite is slow under load; this bug is why it is selected at all for docs pushes)

## Symptom

2026-12-14 evening, m4 (load average about 5): every push of `k3d-manager-v1.51.0` took 10-15 minutes, though the
commits changed only `docs/`, `memory-bank/`, `README.md` and agent docs. The push of 39 changed docs files ran 14
selected suites plus the 3 static ones, among them `test_vectordb_bug_metrics.py` (2,350 lines, pulled in by
`progress.md`), `web_console_sshd.bats` (1,823 lines, by `docs/roadmap.md`), `test_promote_mover.py` (by one bug doc's
path) and `machine_setup_acceptance.bats` (clones the whole repository per test, by `README.md`: the changed files were
`docs/captures/*/README.md`, no top-level README). None of them tests
anything those commits changed. Pushes queued behind each other, so memory-bank commits were held back and the
operator waited on the dashboard.

## Cause

`scripts/ci/fast_gate.sh:179-182` adds both the path and the bare file name (`${file##*/}`) of every changed file to
a `grep -F` pattern list, and `:184-187` runs every test whose text contains any of them, up to 40 extra. Common names
(`README.md` in 6 tests, `CLAUDE.md` 6, `roadmap.md` 3, `progress.md` 2, `activeContext.md` 1) match tests that only
mention those names as fixtures or strings.

## Change

**Reviews:** Fable (blind, 2026-12-14): READY WITH FIXES, B1-B4 and S1-S5 folded in below. Neon (blind, dispatch
`fast-gate-docs-review-neon`, 2026-12-14): READY WITH FIXES, 0 blocking; it rechecked coverage over all tracked docs and
found no dropped reader; its 2 SHOULD and 3 NIT are folded into Tests and FG-4/FG-E2.

### 1. Pattern loop (`scripts/ci/fast_gate.sh:179-182`)

Replace the single `printf` with a `case` on the changed file, in this order (the test-file `continue` at `:180` stays
first; in bash `case`, `*` also matches `/`, so `*/*.md` must come before `*.md`):

```
*/*.md) printf '%s\n' "$file" >> "$work/patterns" ;;   # full path only, never the bare name
*.md)   ;;                                              # top-level doc: no pattern
*)      printf '%s\n%s\n' "$file" "${file##*/}" >> "$work/patterns" ;;   # unchanged
```

### 2. Doc-tests table (`scripts/etc/fast-gate/doc-tests.list`, new)

Lists tests that read a real repository doc but do not contain its full path as one literal string (they join it from
parts, or the doc is top-level). Format: one `<doc path> <test path>` pair per line, single spaces, blank lines and lines
starting with `#` ignored, several rows per doc allowed. Contents:

```
README.md scripts/tests/bin/machine_setup_acceptance.bats
CLAUDE.md scripts/tests/bin/test_check_agent_docs.py
CLAUDE.md scripts/tests/bin/hub_deploy.bats
AGENTS.md scripts/tests/bin/test_check_agent_docs.py
GEMINI.md scripts/tests/bin/test_check_agent_docs.py
docs/architecture/webhook-server.md scripts/tests/hermes/test_docs_drift.py
docs/architecture/cloud-bridge.md scripts/tests/hermes/test_docs_drift.py
docs/architecture/vector-store.md scripts/tests/hermes/test_docs_drift.py
docs/architecture/hermes-phase1-monitoring-scope.md scripts/tests/hermes/test_docs_drift.py
docs/guides/grafana-dashboards/shared-operations.md scripts/tests/bin/test_cni_ipam_dashboard.py
docs/guides/grafana-dashboards/k3dm-host-cni-ipam.md scripts/tests/bin/test_cni_ipam_dashboard.py
```

Evidence for each row, checked 2026-12-14: `machine_setup_acceptance.bats:382-384` greps `$SRC/README.md`;
`test_check_agent_docs.py:17-18` reads the three agent docs; `hub_deploy.bats:716` greps `$REPO/CLAUDE.md`;
`test_docs_drift.py:62-64` builds `docs/architecture/{doc}`; `test_cni_ipam_dashboard.py:90,147` joins
`GUIDE_PATH.parent / "grafana-dashboards" / <name>`. Every other test that names `README.md`, `progress.md` or
`activeContext.md` writes a fixture file of that name (`ask_bash_scope.bats:10`, `test_prior_art.py:122`,
`test_check_plan_status.py:46`, `precommit_bug_priority.bats:11`) or names a different file.

### 3. Reading the table (in `fast_gate.sh`, after the static list loop at `:168-175`)

- If `scripts/etc/fast-gate/doc-tests.list` does not exist, there are no entries and nothing fails (existing fixtures
  copy only `fast_gate.sh`).
- Otherwise read it with `while IFS=' ' read -r doc test _ || [[ -n "$doc" ]]`, skipping blank and `#` lines. For
  **every** row (not only changed docs, so a stale row is caught at once): if `$test` is not an existing file, print
  `FAIL <test> 0s (doc-tests entry missing)` and set `failed=1`; if it exists but `add_test` would not accept it (outside
  `scripts/tests/*.bats|scripts/tests/test_*.py|scripts/tests/*/test_*.py`, or under `scripts/tests/host/`), print
  `FAIL <test> 0s (doc-tests entry not a test)` and set `failed=1`.
- For a row whose `$doc` equals a line of `$work/changed` (exact string match), call `add_test "$test"`.
- bash 3.2: no associative arrays and no `mapfile`; a nested `while read` or `grep -qxF -- "$doc" "$work/changed"` is fine.

### 4. Unchanged

The doc-links check for changed `*.md` files, the 40-test cap, `static.list`, timeouts, worker code, output line formats
and the pre-push refs logic. A changed top-level doc with no row (for example `CHANGELOG.md`) gets the doc-links check
only; that is intended.

### Accepted limits (CI runs every suite, so none is a loss of coverage overall)

- A moved doc (`--diff-filter=ACMR`) no longer selects tests that grep its old path by bare name; deleted docs were never
  selected.
- Tests that glob a directory of docs (`test_release_milestones_drift.py:35` `docs/plans/v*.md`, `test_ask_docs.py:30`)
  are not selected by a doc change today either.
- `codex_land_pending.bats` and `test_ask_docs.py` name `memory-bank/progress.md` / `activeContext.md` as fixture paths
  and are still selected on memory-bank pushes; `web_console_sshd.bats:126` reads `docs/roadmap.md` for real and is still
  selected when the roadmap changes. Narrowing those is out of scope.

Measured on the 2026-12-14 push `2ad76cb9..c3b96263` (39 docs files): 14 selected suites today, 6 with this change
(simulated by Claude and by Fable).

## Files

| File | Change |
|---|---|
| `scripts/ci/fast_gate.sh` | pattern loop (section 1); table reading (section 3) |
| `scripts/etc/fast-gate/doc-tests.list` | new, the rows in section 2 |
| `scripts/tests/lib/fast_gate.bats` | the new tests below; existing tests unchanged |
| `docs/howto/fast-gate.md` | line 5: say markdown matches by full path only, and top-level or path-joined docs use `doc-tests.list` |

## Contract readers

`scripts/ci/fast_gate.sh` (its test selection) is read by `.githooks/pre-push:71,73`, `Makefile:1780` (`make
fast-gate`) and `bin/k3dm-codex-dispatch:1704-1706` (land fast gate). None of them parses the selection; each only
runs the script and reads its exit code and output lines, which keep their format. `.github/` has no fast-gate
reference: CI runs the full suites. Writers of `doc-tests.list`: this change only. Readers: `fast_gate.sh` only.

## Tests (new, in `scripts/tests/lib/fast_gate.bats`, using the existing fixture)

For tests 1, 2 and 3 (every test that commits a `*.md` file), also copy `scripts/check-doc-links.py` (standard library only) into the fixture, since a changed
`*.md` queues the doc-links check (`fast_gate.sh:68,225-228`), and assert its `PASS doc-links (1 files)` line.

1. `fast gate: a nested markdown change selects tests by full path only`: commit `docs/sub/thing.md`; a fixture test
   containing only `thing.md` does not run; one containing `docs/sub/thing.md` runs; doc-links passes.
2. `fast gate: a top-level markdown change selects only its table entries`: fixture table row
   `README.md scripts/tests/lib/readme_reader.bats`, where `readme_reader.bats` does **not** contain the string
   `README.md`; commit `README.md`; `readme_reader.bats` runs; a fixture test containing `README.md` but not in the table
   does not run.
3. `fast gate: a nested doc listed in the table selects its test`: row `docs/sub/joined.md scripts/tests/lib/joiner.bats`,
   `joiner.bats` does not contain `joined.md`; commit `docs/sub/joined.md`; `joiner.bats` runs.
4. `fast gate: a table entry naming a missing test fails`: row naming a missing file; output has
   `FAIL <path> 0s (doc-tests entry missing)` and the gate exits non-zero, even when the row's doc did not change.
   Second case in the same test: a row naming an existing non-test file (`scripts/tests/host/probe.bats`); output has
   `FAIL <path> 0s (doc-tests entry not a test)` and the gate exits non-zero.
5. `fast gate: a code change still selects tests by bare file name` (positive control): commit `scripts/lib/thing.sh`
   (valid shell, for example `#!/usr/bin/env bash` then `: ok`, since a changed `*.sh` also queues shellcheck); a
   fixture test containing only `thing.sh` runs.
6. `fast gate: no doc-tests table behaves as an empty table`: fixture without the table; a non-doc change passes as
   today.
7. `fast gate: every row of the real doc-tests table names an existing doc and test`: reads the repository's own
   `scripts/etc/fast-gate/doc-tests.list` (not a fixture) and asserts each `<doc>` and `<test>` exists.

## What NOT to do

- Do not change matching for non-markdown files, the 40-test cap, `static.list`, timeouts, worker code or the
  pre-push refs logic.
- Do not skip the doc-links check, and do not add a bypass variable.
- Do not add rows to `doc-tests.list` beyond section 2 without the spec changing.

## Acceptance

```yaml
must:
  - id: FG-1
    text: A changed markdown file under a directory selects tests that name its full path and the tests doc-tests.list lists for it, and the doc-links check still runs.
  - id: FG-2
    text: A changed top-level markdown file selects exactly the tests doc-tests.list lists for it.
  - id: FG-3
    text: A changed code file still selects tests that name it only by bare file name.
  - id: FG-4
    text: A doc-tests.list row naming a missing or non-test file fails the gate whether or not its doc changed, and every row of the real table names an existing doc and test.
must_not:
  - id: FG-N1
    text: A docs-only change selects a test that names the changed file only by its bare file name and is not listed for it in doc-tests.list.
  - id: FG-N2
    text: A changed top-level README.md selects a test that is not listed for it in doc-tests.list.
evidence:
  - id: FG-E1
    proves: [FG-1, FG-2, FG-3, FG-4, FG-N1, FG-N2]
    kind: offline
    intent: A push that changes only docs runs the doc-link check plus the tests that really read those docs, not every test that happens to mention a file with the same name; a code change still runs every test that names it; a broken entry in the new table fails the gate instead of being skipped.
    command: bats scripts/tests/lib/fast_gate.bats (bash 5 and bash 3.2)
  - id: FG-E2
    proves: [FG-1, FG-N1]
    kind: live
    intent: The next docs-only push from m4 that touches memory-bank/ or a nested README.md runs only the doc-link check, the static suites and the tests tied to the changed docs; Claude shows that list with the files that changed, next to the 14 suites tonight's push ran.
    command: by Claude, the pre-push output of the first docs-only push after landing, compared with this doc's 14-suite list
interface:
  - scripts/ci/fast_gate.sh
  - scripts/etc/fast-gate/doc-tests.list
```

**Intent approved:** operator, 2026-12-14
**Approval condition:** Neon not differing much from Fable; met (Neon 0 blocking, minor test-spec points folded in).
**Approval:** operator 2026-12-14 ~20:40 PST, verbatim: "if Neon return same as Fable then you have my approval to dispatch tasks; if they are different, depending on how different they are, dispatch work if minor difference. send to me if huge difference. I will review those in the morning"
