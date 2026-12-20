Blind spec review of the **Fix spec** in [2026-12-16-roadmap-plan-files-drift-unchecked.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L43-L132) (read-only; no files changed).

---

### 1. Rules (false failures & false passes)

- **[blocker] "Untagged" != "open / > newest tag" (folded & historical releases fail a correct repo)** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:55,60,62,66](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L55-L66), [roadmap.md:443,476,567,662](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L443-L662), [release-milestones.json:9-10,15,20](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/release-milestones.json#L9-L20), [test_release_milestones_drift.py:27,38](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_release_milestones_drift.py#L27-L38).
  F4 assumes every `<= v1.50.0` version is tagged. In reality, `git tag` does **not** include folded/skipped releases (`v1.43.10`, `v1.43.11`, `v1.43.16`, `v1.46.1`, plus 12 older versions `v1.1.1`..`v1.41.1`). Checking `v not in tags` fails on 4 historical roadmap sections and 31 historical `docs/plans/vX.Y.Z-*.md` files. Match the existing rule in `test_release_milestones_drift.py:27,38`: scope to versions `> newest_tag` (and/or non-folded).

- **[blocker] Child header check misses `**Parent:**` (all 6 real `v1.51.0` children fail as orphans)** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:67](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L67), [k3dm-vectordb-metrics:429-433](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/bin/k3dm-vectordb-metrics#L429-L433).
  Change 2 only allows `**Parent plan:**` / legacy part line, but all 6 real `v1.51.0` child specs (and both `node-tunnel-fault-drill` children) use `**Parent:**`. Align with `_plan_metrics:429-433` (`Parent plan`, `Parent`, `Parents`, `**Status:** ... child of ...`, legacy part line), resolve grandchildren transitively, and also check that a child's version prefix matches its parent's release (otherwise a stale-prefixed child passes).

- **[blocker] Non-standard & v2.x roadmap headings are underspecified and break the check** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:55,60-69](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L55-L69), [roadmap.md:1143,1165,1307,1500](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L1143-L1500), [test_release_milestones_drift.py:30](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_release_milestones_drift.py#L30).
  - `roadmap.md:1143` is `### Candidate milestones — v1.63.0 and v1.64.0` (plural, two versions on one heading; 5 real `v1.63.0`/`v1.64.0` plan files).
  - `roadmap.md:1165` is `### Candidate major — v2.0.0` (not `Candidate milestone`; 2 real `v2.0.0` plan files).
  - `roadmap.md:1307` (`v2.2`) and `:1500` (`v2.7.x`) are not 3-part semver: `test_release_milestones_drift.py:30` ignores them, 3-tuple `int` version comparison crashes on `v2.2` / `v2.7.x`, and `v2.2-*.md` does not match `vX.Y.Z-*.md` (`_PLAN_FILE_RE` at [k3dm-vectordb-metrics:30](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/bin/k3dm-vectordb-metrics#L30)).
  - `### Patch release — vX.Y.Z` sections (`roadmap.md:517,521,551,567`) are omitted by Change 1 ("`Candidate milestone` section"): either require `**Plans (0 of 5):** none` on open patch sections or explicitly forbid `docs/plans/vX.Y.N-*.md` (N≥1) without `**Fixes:**`.

- **[should-fix] Unwritten planned slots vs `N == len(links)`** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:60-64,126](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L60-L64), [roadmap.md:980-981,1029](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L980-L981).
  `v1.53.0` ("4 of 5", Mac workstation protection has no spec file yet) and `v1.56.0` (2 unwritten items + 1 file) have planned items without files. With `N == len(links)` and "linked file must exist", `v1.53.0` can only list `(3 of 5)` (contradicting PL-E2's "4 or 5") unless stubs are written or the grammar specifies how unwritten items are handled.

- **[should-fix] Drift bypasses: duplicate link on the same line, unverified `**Fixes:**`, Ordered backlog stale prefixes** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:66-69](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L66-L69).
  - Change 2 forbids a file on *two* Plans lines, but not the *same* file linked twice on one Plans line.
  - `**Fixes:** docs/bugs/<file>` is not required to be in the header (before first `## `) or to point to an existing bug doc; also specify multi-bug syntax (e.g. `v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md` fixes two bugs).
  - Change 1 should state the exact link pattern (e.g. accepting ``[`title`](plans/<file>.md)`` as used throughout `roadmap.md`, requiring `plans/`).
  - Clarify whether a `vX.Y.Z-*.md` file linked in `Ordered backlog` is allowed to keep a version prefix (today items 2 and 4 at [roadmap.md:1770,1772](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L1770-L1772) still link `v1.51.0-*` files).

---

### 2. Metric (`_plan_metrics` and readers of `release`)

- **[blocker] Child specs become `release="unplaced"` in `_plan_metrics`** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:71-73](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L71-L73), [k3dm-vectordb-metrics:393-398,488-499](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/bin/k3dm-vectordb-metrics#L393-L398).
  Child specs are not on any Plans line (only their parent is). Under Change 3 as written, all 6 `v1.51.0` child specs fall through to `release="unplaced"`, breaking both `k3dm_plan_info` child rows and `k3dm_plan_child_docs{release="v1.51.0"}` (`:491`). Children (both `Parent*` and legacy part specs) must inherit their parent's resolved `release` after parent resolution.

- **[blocker] `_release_order("unplaced")` returns `"9999.9999.9999 unassigned"`, breaking Grafana `$release` selection** — [k3dm-vectordb-metrics:684-688](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/bin/k3dm-vectordb-metrics#L684-L688), [grafana-dashboard-bugs.yaml:64-66,1913-2193,3018](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml#L64-L66).
  The `$release` template variable extracts `<value>` from `release_order` via `/^\S+ (?<value>\S+)$/`. For `release="unplaced"`, `_release_order` emits `"9999.9999.9999 unassigned"`, so the dropdown value is `"unassigned"`, which never matches `release=~"unassigned"` on `release="unplaced"` series. `_release_order("unplaced")` must return `"9999.9999.9999 unplaced"` (keeping `"unassigned"` -> `"9999.9999.9999 unassigned"` for [test_vectordb_bug_metrics.py:1044](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_vectordb_bug_metrics.py#L1044)).

- **[blocker] Missing `docs/roadmap.md` / non-git `root` breaks ~20 existing `_plan_metrics` and dashboard tests** — [test_vectordb_bug_metrics.py:134-598,1898,2346-2365](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_vectordb_bug_metrics.py#L134-L240), [test_dashboard_queries.py:130-138](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_dashboard_queries.py#L130-L138).
  Existing unit tests call `_plan_metrics(tmp_path, texts=docs)` with no `docs/roadmap.md` and no git tags (in `test_dashboard_queries.py:130`, even before `git init` at `:138`). Without an explicit fallback rule when `docs/roadmap.md` is absent (or `roadmap` arg is not provided), every existing test gets `release="unplaced"` and fails.

- **[blocker] Tagged-history boundary & precedence** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:71-73](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L71-L73).
  1. Using `v not in tags` instead of `version_key(v) > newest_tag` flips the 31 historical untagged plan files (`v1.1.1`..`v1.43.11`) to `release="unplaced"`.
  2. State precedence explicitly: check the open Plans-line map **first** (so a moved file still named `v1.50.0-...` linked in `v1.53.0` gets `release="v1.53.0"`), then fall back to filename prefix for `<= newest_tag` (or tagged), and `release="unplaced"` for remaining `> newest_tag` orphans.

- **[should-fix] Reading roadmap at `ref` and `skipped` / `v2.2` behaviour** — [k3dm-vectordb-metrics:30,231-261,389-392](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/bin/k3dm-vectordb-metrics#L231-L261).
  Specify `git -C <root> show <ref>:docs/roadmap.md` when `ref` is set (handling missing `docs/roadmap.md` at `ref` cleanly for [test_vectordb_bug_metrics.py:589-598](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_vectordb_bug_metrics.py#L589-L598)), whether `**Fixes:**` files increment `k3dm_plan_info_skipped` (should not, or state clearly), and whether `v2.2-*.md` remains skipped by `_PLAN_FILE_RE`.

---

### 3. Pre-commit (staged mode & `git mv`)

- **[blocker] `Makefile:1714` runs only `::test_release_milestones_stay_in_sync_with_roadmap`** — [Makefile:1699-1714](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/Makefile#L1699-L1714), [.githooks/pre-commit:81-91](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/.githooks/pre-commit#L81-L91), [2026-12-16-roadmap-plan-files-drift-unchecked.md:84-91,102](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L84-L91).
  `Makefile` is not in `## Files`. If Luna implements the Plans-line check in `test_real_roadmap_passes` instead of calling it from `test_release_milestones_stay_in_sync_with_roadmap`, `make check-release-milestones` and pre-commit will never execute it. State explicitly that `test_release_milestones_stay_in_sync_with_roadmap` runs the Plans-line check (or add `Makefile` to `## Files`).

- **[blocker] Staged mode must read plan file contents and existence from the index, not the working tree** — [test_release_milestones_drift.py:12-35](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_release_milestones_drift.py#L12-L35).
  `git ls-files -- docs/plans/*.md` handles `git mv` correctly (index has the new path, not the old), and `.githooks/pre-commit:82` (`--diff-filter=ACMRD`) triggers on renames. However, checking (a) whether a linked `plans/<file>.md` exists, and (b) whether a plan file has `**Parent:**` / `**Fixes:**` MUST use the index (`git ls-files` + `git show :docs/plans/<file>.md`) when `RELEASE_MILESTONES_STAGED=1`. Reading the working tree would let a staged roadmap link an untracked file on disk or let a staged removal of `**Fixes:**`/`**Parent:**` slip past pre-commit.

---

### 4. Prep list completeness (what else fails `test_real_roadmap_passes` today)

Even after completing everything in [2026-12-16-roadmap-plan-files-drift-unchecked.md:77-82](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L77-L82), `test_real_roadmap_passes` still fails on:
- **[blocker] 5 untagged plan files (`> v1.50.0`) with no `Candidate milestone` section:**
  - `docs/plans/v1.60.0-admin-remote-codex-dispatch-isolated-test-execution.md`
  - `docs/plans/v1.60.0-unfamiliar-app-onboarding.md` (linked in `v2.0.0` prose at [roadmap.md:1247](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L1247), no `v1.60.0` section)
  - `docs/plans/v1.62.0-runtime-intrusion-detection-falco.md`
  - `docs/plans/v2.0.0-ai-usage-observability-and-finops.md` (`v2.0.0` is `### Candidate major`, not `Candidate milestone`)
  - `docs/plans/v2.0.0-ambient-only-retire-sidecar.md`
- **[blocker] 5 plans under the combined plural heading `### Candidate milestones — v1.63.0 and v1.64.0`** ([roadmap.md:1143-1158](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L1143-L1158), omitted from F4): 4 `v1.63.0-saas-sim-*.md` files + `v1.64.0-saas-sim-30-day-run-and-report.md`.
- **[blocker] 4 folded untagged sections (`v1.43.10`, `v1.43.11`, `v1.43.16`, `v1.46.1`) and 31 historical untagged plan files (`v1.1.1`..`v1.43.11`)**, unless the rule is scoped to `> newest_tag`.
- **[blocker] 6 real `v1.51.0` child specs using `**Parent:**`** (see item 1).
- **[should-fix] `v1.53.0` unwritten 4th plan** ([roadmap.md:980-981](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L980-L981)) — only 3 files exist after the prep renames (`claude-usage-one-place`, `engineering-work-tracking`, `node-tunnel-fault-drill`), so the Plans line will be `(3 of 5)` unless a stub is added or `v1.52.0-gemini-operational-contract-verifier.md` is placed in `v1.53.0`.
- **[nit] Ordered backlog still lists `v1.51.0-remote-promote-3a-cloud-request-card.md` and struck-through `v1.51.0-web-console-b-captures.md`** ([roadmap.md:1770,1772](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/roadmap.md#L1770-L1772)).

---

### 5. Tests, `must_not` red on pre-fix, Files, Contract readers, Acceptance

- **[blocker] `## Files` is ambiguous and misses existing test fixture impact** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:84-91](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L84-L91), [test_release_milestones_drift.py:65,106,129](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/scripts/tests/bin/test_release_milestones_drift.py#L65-L129).
  - Row 3 says "`scripts/tests/bin/test_vectordb_bug_metrics.py` (or the file holding `_plan_metrics` tests)" — name `scripts/tests/bin/test_vectordb_bug_metrics.py` unconditionally.
  - `_fixture_repo` (`:65`) and existing tests (`:106,:129`) write `### Candidate milestone — v1.0.2\n` with **no** Plans line; once the new check runs in `test_release_milestones_stay_in_sync_with_roadmap`, both existing tests in `test_release_milestones_drift.py` will fail until `_fixture_repo`/`:106`/`:129` include `**Plans (0 of 5):** none`. Call this out explicitly.

- **[should-fix] `PL-E2` queries the wrong metric (`k3dm_plan_info` includes children)** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:127](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L127), [k3dm-vectordb-metrics:520-521,662,665](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/bin/k3dm-vectordb-metrics#L520-L521).
  `k3dm_plan_info` emits rows for children too (`v1.51.0` will have 11 rows: 5 parents + 6 children). `k3dm_plan_release_docs` counts top-level plans only (`5`). `PL-E2` should compare `sum by (release) (k3dm_plan_release_docs)` against the Plans lines, and reconcile the `v1.53.0` expected count ("4 or 5" vs 3 files).

- **[should-fix] Missing `## Contract readers` section and incomplete reader list** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:56,128-131](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L56).
  Add a `## Contract readers` section listing: `grafana-dashboard-bugs.yaml:64-66` (`release_order` -> `$release`), `grafana-dashboard-bugs.yaml:1913-2193,3018` (`k3dm_plan_release_docs`, `k3dm_plan_info`, `k3dm_plan_undeclared_overlaps`), `test_dashboard_queries.py:130`, `Makefile:1714`, and `.githooks/pre-commit:81-91`.

- **[should-fix] Test & mutant gaps (pre-fix red is good, but positive controls & key paths are missing)** — [2026-12-16-roadmap-plan-files-drift-unchecked.md:93-116](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-plans-line-neon/docs/bugs/2026-12-16-roadmap-plan-files-drift-unchecked.md#L93-L116).
  - Pre-fix red: tests 1, 3, 4, 6, 7 will all fail red on today's code.
  - Test 1 (`PL-N3`): add positive controls (`N = 5` passes; `**Plans (0 of 5):** none` passes).
  - Test 2: add positive control (existing file passes) and staged-mode negative (file exists on disk only, unstaged -> fails).
  - Test 4 (`PL-N1`): test `**Parent:**`, `**Parent plan:**`, legacy part line, and negative control for a child of an unlinked plan or stale-prefixed child.
  - Test 5: also test the same file linked twice on one Plans line.
  - Test 6 (`PL-N1`): add `git mv` rename cases (rename + Plans-line edit passes; rename without Plans-line edit fails; staged removal of `**Fixes:**` fails even if working tree keeps it).
  - Test 7 (`PL-N2`): assert `k3dm_plan_release_docs`, `k3dm_plan_child_docs` (child inherits parent's Plans-line release), `release_order="9999.9999.9999 unplaced"`, and reading `docs/roadmap.md` from `ref` (with a modified working-tree roadmap to kill a disk-read mutant). Add mutants for skipping `**Fixes:**` exclusion and reading roadmap from disk instead of `ref`.
  - `PL-E1`: include `scripts/tests/bin/test_dashboard_queries.py` and `make check-release-milestones`.

---

**Changed files:** none (read-only review).

not ready

