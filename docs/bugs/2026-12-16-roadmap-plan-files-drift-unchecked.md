# Release plan files drift from the roadmap unchecked: moved plans keep their old prefix, orphan specs go unnoticed

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** spec review — since 2026-12-16
**Prior art:** `docs/bugs/2026-11-19-plan-dashboard-counts-child-specs-as-plans.md` (not scored) — read, different defect (child specs counted as plans); `docs/bugs/2026-11-07-forecast-milestones-drift-and-folded-releases.md` (not scored) — read, different defect (milestones JSON vs roadmap headings; notes it ignores plan file names); `make find-similar-docs` not run (m4)

## What happened

2026-12-16, on m4, branch `k3d-manager-v1.51.0` (`02e20779`): Claude counted release plans by `docs/plans/vX.Y.Z-*.md`
file names and told the operator v1.52.0 held 7 plans, then 6. `docs/roadmap.md` ("Candidate milestone — v1.52.0":
"Full at 5 of 5 plans") lists 5. The operator nearly moved a plan on the wrong number.

- `docs/plans/v1.52.0-engineering-work-tracking.md`: moved to v1.53.0 on 2026-12-14 (roadmap), file prefix unchanged.
- `docs/plans/v1.52.0-gemini-operational-contract-verifier.md`: in **no** roadmap section and no backlog position (orphan).
- `docs/plans/v1.50.0-node-tunnel-fault-drill.md`: in v1.53.0 per the roadmap, still `v1.50.0-`.
- `docs/plans/v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md`: a bug-fix spec counted as a plan by the plans metric
  (`bin/k3dm-vectordb-metrics`), same morning.

Nothing checks that every `docs/plans/vX.Y.Z-*.md` file is named in that release's roadmap section (or is a child or fix
spec of one), nor that every roadmap plan has a file.

## Fix options (for triage)

1. A check run by `make test-pytest` and pre-commit: each plan file maps to a roadmap entry of the same release (by
   link), or declares `**Parent plan:**` / a bug-fix `**Release:**` line; each roadmap plan link resolves. Fails on
   orphans and stale prefixes.
2. Rename moved plan files as part of every move (`git mv`, links updated), enforced by option 1.
3. The plans metric reads release membership from the roadmap links, not file prefixes.

## Operator decisions (2026-12-16)

- Fix now, outside triage: "then we should have it fixed" (after Claude explained the dashboard's plan counts read
  file prefixes too).
- Membership source, verbatim choice: "Roadmap Plans line (Recommended)" — one `**Plans (N of 5):**` line per release
  section in `docs/roadmap.md`.
- Enforcement, verbatim choice: "Pre-commit + tests (Recommended)" — blocks the commit that introduces drift (only when
  `docs/plans` or `docs/roadmap.md` change); `make test-pytest` and CI also run it.

## Fix spec (rev 2, 2026-12-16, Claude; intents pending)

Rev 1 was **not ready** from both reviewers: Neon (`docs/reviews/2026-12-16-roadmap-plans-line-fix-rev1-neon.md`) and
Duet (`docs/reviews/2026-12-16-roadmap-plans-line-fix-rev1-duet.md`). It was written from how the roadmap is meant to
look; rev 2 starts from a census of what is there (F6-F9, run on m4 at `04802bcf`).

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix; no plan slot)
**Intent approved:** (pending)

### Facts

| # | Fact | Proof |
|---|---|---|
| F1 | `_plan_metrics` (`bin/k3dm-vectordb-metrics:382-470`) takes a plan's release from its file name (`_PLAN_FILE_RE`, `:30`, 3-part versions only, slug `[a-z0-9][a-z0-9-]*`); parents are read from `**Parent plan:**`, `**Parent:**`, `**Parents:**`, `**Status:** … child of …` (`:429-433`) and legacy `**Release:** … plan N part` (`:393-398`); `_release_order` (`:684-688`) feeds the dashboard's `$release` variable (`grafana-dashboard-bugs.yaml:64-66`) | code |
| F2 | `make check-release-milestones` (`Makefile:1699-1714`) runs **only** `test_release_milestones_drift.py::test_release_milestones_stay_in_sync_with_roadmap`; pre-commit runs it on staged roadmap/milestones/plans changes (`.githooks/pre-commit:79-91`) in staged mode (`RELEASE_MILESTONES_STAGED=1`); "open" there means newer than the newest `vX.Y.Z` tag (`:27,38`) | code |
| F3 | CI's pytest jobs check out with `fetch-depth: 0` (`.github/workflows/ci.yml:55,170,207`), so tags exist there | code |
| F4 | Existing tests call `_plan_metrics(tmp_path, texts=…)` with no roadmap and no tags (`scripts/tests/bin/test_vectordb_bug_metrics.py`, about 20 tests; `scripts/tests/bin/test_dashboard_queries.py:130`); the drift test fixtures write sections with no Plans line (`test_release_milestones_drift.py:65,106,129`) | code |
| F5 | Dashboard readers: `k3dm_plan_info`, `k3dm_plan_release_docs` (top-level plans per release), `k3dm_plan_child_docs`, `k3dm_plan_undeclared_overlaps` (`grafana-dashboard-bugs.yaml:1913-2193,3018`) | code |
| F6 | Heading forms with a version: `Candidate milestone — vX.Y.Z` (35 incl. "(patch)"/"(special release…)"), `Candidate milestones — vA and vB` (1: v1.63.0 and v1.64.0), `Candidate major — vX.Y.Z` (2: v2.0.0, v3.0.0), `Patch release — vX.Y.Z` (4), `Candidate theme — …` (6, all ≤ v1.50.0), `Post-v3.0.0 candidate — …` (1). Two-part and `.x` versions: `v2.2`, `v2.7.x` | census |
| F7 | Newest tag v1.50.0. Plan files for later versions: 51 (`v1.51.0` 12, `v1.52.0` 7, `v1.53.0` 1, `v1.54.0` 5, `v1.55.0` 5, `v1.56.0` 1, `v1.57.0` 1, `v1.58.0` 5, `v1.59.0` 3, `v1.60.0` 2, `v1.62.0` 1, `v1.63.0` 4, `v1.64.0` 1, `v2.0.0` 2, `v2.5.0` 1) plus 3 `v2.2-*.md`; **v1.60.0 and v1.62.0 have no section** | census |
| F8 | In those files, parent headers are `**Parent:**` (6) — no `Parent plan`, no `Fixes` | census |
| F9 | Some planned items have no file yet (v1.53.0: Mac workstation protection; v1.56.0: two items) | roadmap prose |

### Rules (one definition, shared by the check and the metric — a new module `scripts/lib/roadmap_plans.py`)

1. **Versions.** `vX.Y` → `X.Y.0`; `vX.Y.x` → `X.Y.0`; `vX.Y.Z` as is. **Open** = greater than the newest `vX.Y.Z` tag.
   No `vX.Y.Z` tag at all → the check fails with "no release tags: fetch tags (fetch-depth 0)"; the metric falls back to
   today's file-name rule and emits `k3dm_plan_roadmap_unavailable 1`.
2. **Release sections.** Every `### ` heading whose title before the first `:` contains one or more version tokens and does
   not start with `Post-`; a section ends at the next `## ` or `### ` heading. A heading with two versions is one
   section holding both.
3. **Plans line.** In each section, for each **open** version it names, exactly one line
   `**Plans vX.Y.Z (N of 5):** <entries>` where entries are comma-separated: a link
   `[text](plans/<file>.md)` or `(unwritten) <title>`, or the single word `none` (N = 0). N = number of entries; entries
   are unique; N ≤ 5 for a `.0` release. `Patch release` sections and `X.Y.N` (N ≥ 1) versions need no Plans line.
4. **Plan file names.** One rule for check and metric: `^v\d+\.\d+(\.\d+)?-[a-z0-9][a-z0-9-]*\.md$`. A file in
   `docs/plans/` that starts with `v<digit>` and fails it → fail ("bad plan file name").
5. **Membership** of an open-version file, first match wins: (a) linked from a Plans line → that release; its prefix must
   normalise to the same version, else fail "stale prefix: git mv"; (b) a child (any F1 parent form) of a plan with a
   release → the parent's release; its prefix must match too; (c) linked from the Ordered backlog section (struck-through
   `~~…~~` links ignored) → `backlog`, any prefix; (d) header (before the first `## `) has `**Fixes:**` with one or more
   `docs/bugs/<file>.md` that exist → not a plan; (e) otherwise → fail "orphan plan file" / metric `unplaced`.
   A file both on a Plans line and in the backlog → fail.
6. **Links.** Every `](plans/<file>)` link anywhere in `docs/roadmap.md` resolves to an existing file (history links too).
7. **Staged mode** reads the roadmap, the file list (`git ls-files`) and every file's header from the index.

### Change

1. `scripts/lib/roadmap_plans.py` (new): parse sections, Plans lines, backlog, file names, membership; pure functions
   over (roadmap text, {path: header text}, tag list).
2. `test_release_milestones_drift.py::test_release_milestones_stay_in_sync_with_roadmap` calls it (so `make
   check-release-milestones` and pre-commit run it; `Makefile` unchanged) and asserts no failures, listing each with its
   fix. Existing fixtures gain Plans lines.
3. `_plan_metrics`: when the roadmap is readable (from `ref` via `git show <ref>:docs/roadmap.md` when `ref` is set, else
   the working tree), a plan's `release` comes from rule 5 for open versions (`backlog` and `unplaced` as values);
   closed versions keep today's file-name rule; `**Fixes:**` files are skipped (not counted in `k3dm_plan_info_skipped`).
   With no roadmap (all existing unit tests) behaviour is exactly today's. `_release_order`: `backlog` →
   `9999.9999.9998 backlog`, `unplaced` → `9999.9999.9999 unplaced` (`unassigned` unchanged).
4. `docs/process/rules.md` (versioning): membership lives on the Plans line; moving a plan = edit two Plans lines and
   `git mv` the file. CHANGELOG line.

### Prep before dispatch (Claude, docs only; the operator sees the diff)

- Plans lines for every open version (F7), from the roadmap prose; `(unwritten)` entries for F9.
- Sections for v1.60.0 and v1.62.0 (minimal: heading + Plans line listing their files).
- `git mv` stale files to their release's prefix with every link updated (Engineering Work Tracking, the node-tunnel
  fault drill and its children → `v1.53.0-…`); `**Fixes:**` on `v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md`
  (both bug docs).
- Backlog: strike or remove entries now in a release (positions 2 and 4).
- Run the new module from a scratch script on the prepared tree: zero failures before dispatch.

### Contract readers

| Contract | Readers and writers |
|---|---|
| `**Plans vX.Y.Z (N of 5):**` line | writer: Claude at grooms and moves; readers: `roadmap_plans.py`, `_plan_metrics`, the drift test |
| `**Fixes:**` header | writers: fix-spec authors; readers: `roadmap_plans.py`, `_plan_metrics` |
| `release` label values `backlog`, `unplaced` | `grafana-dashboard-bugs.yaml:64-66` (`$release` via `release_order`), `:1913-2193,3018` |
| `make check-release-milestones` | `Makefile:1699-1714`, `.githooks/pre-commit:79-91` (unchanged) |
| plan-metric unit tests | `test_vectordb_bug_metrics.py`, `test_dashboard_queries.py:130` (unchanged; no-roadmap path) |

### Files

| File | Change |
|---|---|
| `scripts/lib/roadmap_plans.py` | new |
| `scripts/tests/bin/test_release_milestones_drift.py` | call + fixtures + new tests |
| `scripts/tests/lib/test_roadmap_plans.py` | new unit tests |
| `bin/k3dm-vectordb-metrics` | Change 3 |
| `scripts/tests/bin/test_vectordb_bug_metrics.py` | new tests only |
| `docs/process/rules.md`, `CHANGELOG.md` | Change 4 |

### Tests (each by this name)

`scripts/tests/lib/test_roadmap_plans.py` (pure functions, inline texts):
1. `test_versions_normalise` (`v2.2`, `v2.7.x`, `v1.63.0`; open vs closed against tags).
2. `test_every_release_heading_form_is_a_section` (each F6 form; `Post-` excluded; section end).
3. `test_plans_line_required_count_and_cap` (missing, two lines for one version, N ≠ entries, duplicate entry, N = 6 fails; N = 5 and `none` pass; patch section needs none).
4. `test_two_version_heading_needs_a_line_per_version`.
5. `test_unwritten_entries_count_but_need_no_file`.
6. `test_bad_plan_file_name` (`v1.53.0-Foo_bar.md` fails; unversioned names ignored).
7. `test_stale_prefix_refused_for_plans_and_children` (control: renamed passes).
8. `test_child_forms_inherit_parent_release` (`Parent:`, `Parent plan:`, `Parents:`, `Status … child of`, legacy part; grandchild; child of an unlisted plan is an orphan).
9. `test_backlog_membership_and_both_refused` (struck links ignored).
10. `test_fixes_header_exempts_only_when_valid` (in body → not exempt; missing bug doc → fail; two bugs pass).
11. `test_orphan_plan_file_refused` (controls for each rule-5 branch).
12. `test_every_roadmap_plans_link_resolves`.
13. `test_no_tags_fails_loudly`.

`scripts/tests/bin/test_release_milestones_drift.py`:
14. `test_precommit_blocks_plans_drift` (staged: `git mv` + Plans edit passes; `git mv` alone fails; file on disk only, unstaged, linked → fails; `**Fixes:**` removed in the index only → fails).
15. `test_real_roadmap_passes` (the repo after prep).

`scripts/tests/bin/test_vectordb_bug_metrics.py`:
16. `test_plan_release_from_roadmap` (moved file under its Plans release in `k3dm_plan_release_docs`; child inherits in `k3dm_plan_child_docs`; fix spec not a row; backlog/unplaced values and their `release_order`; roadmap read from `ref`, not a modified working tree).
17. `test_plan_metric_without_roadmap_unchanged` (positive control for the ~20 existing tests: same output as before).

### Acceptance

```yaml
must:
  - id: PL-1
    text: Each open release's plan list is one roadmap line, and the dashboard, the check and Claude count from it.
must_not:
  - id: PL-N1
    text: A commit leaves a plan file outside every release list, or listed under a release its name contradicts.   # tests 7, 8, 11, 14; mutants: skip the orphan rule; skip the prefix rule; read staged headers from disk
  - id: PL-N2
    text: The dashboard counts a moved plan, a child, a fix spec or a backlog plan under the wrong release.   # tests 16, 17; mutants: release from file name; children not inheriting; roadmap from disk instead of ref
  - id: PL-N3
    text: A release list holds more than 5 plans, or a release heading form escapes the check.   # tests 2, 3, 4; mutants: limit 6; heading regex without "milestones"
  - id: PL-N4
    text: A correct repository fails the check.   # test 15 and the positive controls of 3, 8-11; red on pre-fix by construction (new check)
evidence:
  - id: PL-E1
    proves: [PL-1, PL-N1, PL-N2, PL-N3, PL-N4]
    kind: offline
    intent: "On my Mac, Claude shows that a commit with a misplaced or orphan plan file is stopped with a message saying how to fix it, that our real roadmap passes, and that the plan counts come from the roadmap's plan lines."
    command: by Claude on m4 - pytest scripts/tests/lib/test_roadmap_plans.py scripts/tests/bin/test_release_milestones_drift.py scripts/tests/bin/test_vectordb_bug_metrics.py scripts/tests/bin/test_dashboard_queries.py, make check-release-milestones, make test-pytest, make lint-python, pre-fix red, the named mutants
  - id: PL-E2
    proves: [PL-1]
    kind: live
    intent: "After the hub update, the release tracking dashboard shows the same plan counts as the roadmap's plan lines: v1.51.0 5, v1.52.0 5, v1.53.0 3 written plus 1 unwritten."
    command: after make hub-deploy, Claude reads sum by (release) (k3dm_plan_release_docs) from hub Prometheus read-only and compares with the Plans lines (written entries only)
interface:
  - docs/roadmap.md "**Plans vX.Y.Z (N of 5):**" line per open release version
  - "**Fixes:** docs/bugs/<file>.md" header for fix specs in docs/plans
  - scripts/lib/roadmap_plans.py
  - k3dm_plan_info / k3dm_plan_release_docs release values "backlog", "unplaced"; k3dm_plan_roadmap_unavailable
```
