# Release plan files drift from the roadmap unchecked: moved plans keep their old prefix, orphan specs go unnoticed

**Status:** LANDED — `35722737` (Luna, correction round 1; verified by Claude 2026-12-16: 214 pytest, bats 53/53 bash 5 + 3.2, lint, pre-fix red, 11/11 mutants; land fast gate with operator-approved K3DM_PAPERCUT_BUDGET_MS=80); PL-E2 live owed after the next hub promote; was: OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-16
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
- Membership source, verbatim choice: "Roadmap Plans line (Recommended)" — one Plans line per release in
  `docs/roadmap.md` (format refined in rev 2-3 to `**Plans vX.Y.Z (N of 5):**`, one per open version).
- Enforcement, verbatim choice: "Pre-commit + tests (Recommended)" — blocks the commit that introduces drift (only when
  `docs/plans` or `docs/roadmap.md` change); `make test-pytest` and CI also run it.

## Fix spec (rev 4, 2026-12-16, Claude; intents approved)

Rev 4 (after Luna's first run stopped on it): rule 5(c) checks a child's name only when the name carries a
version. The unversioned web console part B capture kit (`web-console-b-capture-kit.md` and its six children, parent
`v1.51.0-web-console-b-captures.md`) inherits v1.51.0 and keeps its names. Rule 5's scope now names the children it
reaches. Intents unchanged.

Rev 1: not ready (Neon, Duet). Rev 2 (census-based): ready after fixes from both — Neon
(`docs/reviews/2026-12-16-roadmap-plans-line-fix-rev2-neon.md`, 6 blockers) and Duet
(`docs/reviews/2026-12-16-roadmap-plans-line-fix-rev2-duet.md`, 1 blocker). Both blockers they share (the `v2.x` themes)
and Neon's four repo-specific ones (test collection, archive pathspec, 2-part versions in the metric, prep gaps) were
re-checked by Claude on m4 at `bf006a84` before this revision.

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix; no plan slot)
**Intent approved:** operator, 2026-12-16
**Scope exception:** operator 2026-12-16, "approved": one-line fixture stubs in `scripts/tests/bin/test_check_bug_status.py` and `scripts/tests/plugins/precommit_bug_priority.bats` (the hook now runs on `docs/bugs/*.md`); and the clock pin of `docs/bugs/2026-12-17-legacy-open-history-test-date-bombed.md` in `test_project_legacy_open_history` (correction round 1)
**Intent approval words:** "approved" (PL-E1 and PL-E2 as written below, sent in chat verbatim; prep diff shown and approved in the same message)

## Facts

| # | Fact | Proof |
|---|---|---|
| F1 | `_plan_metrics` (`bin/k3dm-vectordb-metrics:382-470`) takes a plan's release from its file name (`_PLAN_FILE_RE` `:30`, 3-part only; `:393` `"v"+".".join(groups()[:3])`, `:408` title strip and `:448` parent match also assume 3 parts); parents from `**Parent plan:**`, `**Parent:**`, `**Parents:**`, `**Status:** … child of …` (`:429-433`) and legacy `**Release:** … plan N part` (`:393-398`, no parent named); `_release_order` (`:684-688`) feeds `$release` (`grafana-dashboard-bugs.yaml:64-66`) | code |
| F2 | `make check-release-milestones` (`Makefile:1699-1714`) runs only `test_release_milestones_drift.py::test_release_milestones_stay_in_sync_with_roadmap`; pre-commit runs it on staged `docs/roadmap.md`, `docs/release-milestones.json`, `docs/plans/*.md` (`.githooks/pre-commit:79-91`), staged mode `RELEASE_MILESTONES_STAGED=1`; "open" = newer than the newest `vX.Y.Z` tag (`:27,38`) | code |
| F3 | `make test-pytest` collects only `scripts/tests/hermes` and `scripts/tests/bin/test_*.py` (`Makefile:1822`) | code |
| F4 | `git ls-files -- 'docs/plans/*.md'` (used at `test_release_milestones_drift.py:32`) also lists 178 files under `docs/plans/archive/`; `':(glob)docs/plans/*.md'` lists none (as `.githooks/pre-commit:135` uses) | m4, 2026-12-16 |
| F5 | CI pytest jobs use `fetch-depth: 0` (`.github/workflows/ci.yml:55,170,207`) | code |
| F6 | Release heading forms: `Candidate milestone — vX.Y.Z` (incl. "(patch)", "(special release…)"), `Candidate milestones — vA and vB` (v1.63.0, v1.64.0), `Candidate major — vX.Y.Z` (v2.0.0, v3.0.0), `Patch release — vX.Y.Z`, two-part/`.x` milestones `v2.2` (`:1307`), `v2.7.x` (`:1500`). **Not releases:** six `Candidate theme — v2.x: …` (`:1260,1331,1550,1592,1618,1650`) and `Post-v3.0.0 candidate — …` | census; rev 2's F6 was wrong about the themes |
| F7 | Newest tag v1.50.0. Open versions with a section: v1.51.0-v1.59.0, v1.63.0, v1.64.0, v2.0.0, v2.2.0, v2.5.0, v2.6.0, v2.7.0, v3.0.0. Open plan files: 51 versioned + 3 `v2.2-*.md`; v1.60.0 (2 files) and v1.62.0 (1) have no section; the two `v2.0.0-*.md` files are not mentioned anywhere in the roadmap | census |
| F8 | Some planned items have no file (v1.53.0 Mac workstation protection; v1.56.0 two items) | roadmap prose |

## Rules (one module, `scripts/lib/roadmap_plans.py`, used by the check and the metric)

1. **Versions.** Token regex `\bv(\d+)\.(\d+)(?:\.(\d+|x))?\b`: `vX.Y` and `vX.Y.x` → `vX.Y.0`; `vX.Y.Z` as is. `v2.x`
   (one number) is not a version token. Every release label and Plans line uses the normalised `vX.Y.Z`. **Open** =
   greater than the newest `vX.Y.Z` tag. No such tag → the check fails "no release tags: fetch tags (fetch-depth 0)";
   the metric emits `k3dm_plan_roadmap_unavailable{repo="…"} 1` and uses today's file-name rule for everything.
   Roadmap present and readable: the series is `0`. No roadmap file at all (unit tests): series omitted, behaviour
   exactly today's.
2. **Release sections.** A `### ` heading whose text before the first `:` contains one or more version tokens and does
   not start with `Candidate theme` or `Post-`. A section ends at the next `## ` or `### `. A heading with two versions
   holds both. Each open version is named by exactly one section in the whole roadmap.
3. **Plans line.** For each open `.0` version, its section holds exactly one line
   `**Plans vX.Y.Z (N of 5):** <entries>`; the version must be one its heading names. Entries are separated by `; `:
   a link `[text](plans/<file>.md)` (`#anchor` stripped) or `(unwritten) <title>` (no `;` in the title), or the single
   word `none` (N = 0). N = number of entries; entries unique; N ≤ 5.
4. **Plan file names.** One rule for check and metric: `^v\d+\.\d+(\.\d+)?-[a-z0-9][a-z0-9-]*\.md$`, applied to
   top-level `docs/plans/*.md` files whose version is open and to every file linked from an open Plans line; a
   `v<digit>`-named file among them that fails → "bad plan file name".
5. **Membership**, first match wins, for every top-level `docs/plans` file that is open-versioned, linked from a
   Plans line or the backlog, or a child (at any depth) of such a file:
   (a) linked from a Plans line → that release; its name must carry that version (normalised), else "stale prefix:
   git mv"; a file on two Plans lines → fail;
   (b) linked from the Ordered backlog (spans `~~[^~\n]*~~` removed first) → `backlog`, any prefix, **for every
   version, closed ones too** (a backlog plan never counts in a release); a file on a Plans line and in the backlog → fail;
   (c) a child (any F1 parent form naming a file, followed through grandparents) → its parent's release (`backlog` if
   the parent is in the backlog); a child whose name has a version prefix must carry that version (else "stale
   prefix: git mv"), an unversioned child keeps its name; a legacy part line names no parent → its own file version;
   (d) header (before the first `## `) has `**Fixes:**` with one or more existing `docs/bugs/<file>.md` (comma-separated)
   → not a plan; an open **patch** version file (`vX.Y.N`, N ≥ 1) must be this kind (patches are bug-fix only);
   (e) closed version → today's file-name rule (history unchanged);
   (f) otherwise → fail "orphan plan file"; metric `unplaced`.
6. **Links.** Every `](plans/<file>)` link anywhere in `docs/roadmap.md` (anchor stripped) resolves to an existing file.
7. **Inputs.** Pure functions over (roadmap text, {top-level plan path: header text}, set of existing `docs/plans` and
   `docs/bugs` paths, tag list). Staged mode builds them from the index: `git ls-files -- ':(glob)docs/plans/*.md'
   ':(glob)docs/bugs/*.md'`, headers via `git cat-file --batch`; the metric from `ref` (`git show <ref>:…`, `git
   ls-tree`), else the working tree.

## Change

1. `scripts/lib/roadmap_plans.py` (new), rules 1-7.
2. `test_release_milestones_drift.py::test_release_milestones_stay_in_sync_with_roadmap` calls it and asserts no
   failures, printing each with its fix (so `make check-release-milestones` and pre-commit run it). `_fixture_repo` also
   copies `scripts/lib/roadmap_plans.py`; existing fixtures gain Plans lines.
3. `.githooks/pre-commit:82`: add `docs/bugs/*.md` to the watched paths (a deleted bug doc can break a `**Fixes:**`).
4. `_plan_metrics`: release from rule 5 (normalised labels, `backlog`, `unplaced`); `:393,408,448` normalise through the
   module (2-part names no longer crash or lose children); `**Fixes:**` files are skipped and not counted in
   `k3dm_plan_info_skipped`; `k3dm_plan_roadmap_unavailable{repo}` per rule 1. `_release_order`: `backlog` →
   `9999.9999.9998 backlog`, `unplaced` → `9999.9999.9999 unplaced` (`unassigned` unchanged).
5. `docs/process/rules.md` (versioning): membership lives on the Plans line; moving a plan = edit two Plans lines and
   `git mv` the file; patch files carry `**Fixes:**`. CHANGELOG line.

## Prep before dispatch (Claude, docs only; the operator sees the diff)

- Plans lines for every open `.0` version in F7, from the roadmap prose, including `none` for v2.6.0, v2.7.0, v3.0.0 and
  `(unwritten)` entries for F8.
- v2.0.0's line lists both `v2.0.0-*.md` files explicitly (they are named nowhere today).
- Sections for v1.60.0 and v1.62.0 (heading + Plans line listing their files).
- `git mv` stale files with every roadmap link updated (Engineering Work Tracking, the node-tunnel fault drill and its
  children → `v1.53.0-…`; the backlog Gemini contract verifier keeps its name — rule 5(b)).
- `**Fixes:**` on `v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md` (both bug docs).
- Backlog position 2 (`v1.51.0-remote-promote-3a-cloud-request-card`, now in v1.51.0) struck through.
- A scratch run of a prototype of rules 1-7 on the prepared tree: zero failures.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `**Plans vX.Y.Z (N of 5):**` line | writer: Claude at grooms and moves; readers: `roadmap_plans.py`, `_plan_metrics`, the drift test |
| `**Fixes:**` header | writers: fix-spec authors; readers: `roadmap_plans.py`, `_plan_metrics` |
| `release` label values (`vX.Y.Z` normalised, `backlog`, `unplaced`) | `grafana-dashboard-bugs.yaml:64-66,1913-2193,3018`; `scripts/tests/plugins/grafana_dashboard_bugs.bats:285,488,554`; `test_vectordb_bug_metrics.py:1040-1046` (`_release_order`) |
| `k3dm_plan_roadmap_unavailable{repo}` | new; no reader yet |
| `make check-release-milestones` | `Makefile:1699-1714` (unchanged), `.githooks/pre-commit:79-91` (Change 3) |
| plan-metric unit tests | `test_vectordb_bug_metrics.py`, `test_dashboard_queries.py:130` (no-roadmap path, unchanged) |

## Files

| File | Change |
|---|---|
| `scripts/lib/roadmap_plans.py` | new |
| `scripts/tests/bin/test_roadmap_plans.py` | new (collected by `make test-pytest`, F3) |
| `scripts/tests/bin/test_release_milestones_drift.py` | Change 2 + tests 14-15 |
| `.githooks/pre-commit` | Change 3 |
| `bin/k3dm-vectordb-metrics` | Change 4 |
| `scripts/tests/bin/test_vectordb_bug_metrics.py` | new tests only |
| `docs/process/rules.md`, `CHANGELOG.md` | Change 5 |

## Tests (each by this name)

`scripts/tests/bin/test_roadmap_plans.py` (pure functions, inline texts):
1. `test_versions_normalise` (`v2.2`, `v2.7.x`, `v1.63.0`; `v2.x` is not a token; open vs closed).
2. `test_release_heading_forms` (each F6 form is a section; `Candidate theme — v2.x` and `Post-` are not; section end; an open version in two sections fails).
3. `test_plans_line_rules` (missing; two lines for one version; version not in heading; N ≠ entries; duplicate entry; `;` splitting with a comma in an unwritten title; `#anchor`; N = 6 fails; N = 5 and `none` pass).
4. `test_two_version_heading_needs_a_line_per_version`.
5. `test_unwritten_entries_count_but_need_no_file`.
6. `test_bad_plan_file_name` (open `v1.53.0-Foo_bar.md` fails; closed oddly named file ignored; unversioned ignored unless linked).
7. `test_stale_prefix_on_plans_line_and_children` (closed or unversioned file on an open Plans line fails; renamed passes).
8. `test_child_forms` (`Parent:`, `Parent plan:`, `Parents:`, `Status … child of`, legacy part → own version; grandchild; child of a backlog plan → backlog; child of an unlisted plan → orphan; an unversioned child and unversioned grandchild of a Plans-line plan → that release and no failure; a versioned child with another version → stale prefix).
9. `test_backlog_membership` (struck spans ignored, including trailing text inside `~~…~~`; closed-version file in the backlog → backlog; on a Plans line and in the backlog → fail).
10. `test_fixes_header` (in body → not exempt; missing bug doc → fail; two bugs pass; open patch file without it → fail, with it → pass).
11. `test_orphan_plan_file` (a control for each rule-5 branch).
12. `test_every_roadmap_plans_link_resolves`.
13. `test_no_tags_fails_loudly`.

`scripts/tests/bin/test_release_milestones_drift.py`:
14. `test_precommit_blocks_plans_drift` (staged: `git mv` + Plans edit passes; `git mv` alone fails; linked file on disk only fails; `**Fixes:**` removed in the index only fails; a deleted bug doc staged alone triggers the hook and fails; an archive file never counted; a 6th plan on a line fails — red on today's code).
15. `test_real_roadmap_passes` (the repo after prep).

`scripts/tests/bin/test_vectordb_bug_metrics.py`:
16. `test_plan_release_from_roadmap` (moved file under its Plans release in `k3dm_plan_release_docs`; child inherits in `k3dm_plan_child_docs`; fix spec neither a row nor skipped; backlog and unplaced values with their `release_order`; `v2.2-*` file → `v2.2.0`, its child linked; closed-version plan keeps its file-name release; roadmap read from `ref`, not a modified working tree; `k3dm_plan_roadmap_unavailable` 1 with no tags, 0 when healthy, absent with no roadmap).
17. `test_plan_metric_without_roadmap_unchanged` (positive control: byte-identical output to the pre-change code for the existing fixtures).

## Acceptance

```yaml
must:
  - id: PL-1
    text: Each open release's plan list is one roadmap line, and the dashboard, the check and Claude count from it.
must_not:
  - id: PL-N1
    text: A commit leaves a plan file outside every release list, or listed under a release its name contradicts.   # tests 7, 8, 11, 14; mutants: skip the orphan rule; skip the prefix rule for closed-prefix files; read staged headers from disk
  - id: PL-N2
    text: The dashboard counts a moved plan, a child, a fix spec or a backlog plan under the wrong release.   # tests 16, 17; mutants: release from file name; children not inheriting; roadmap from disk instead of ref; backlog only for open versions
  - id: PL-N3
    text: A release list holds more than 5 plans, or a release heading form escapes the check.   # tests 2, 3, 4, 14; mutants: limit 6; heading rule without "milestones"; themes treated as releases
  - id: PL-N4
    text: A correct repository fails the check.   # test 15 and the positive controls of 3, 8-11
evidence:
  - id: PL-E1
    proves: [PL-1, PL-N1, PL-N2, PL-N3, PL-N4]
    kind: offline
    intent: "On my Mac, Claude shows that a commit with a misplaced or orphan plan file is stopped with a message saying how to fix it, that our real roadmap passes, and that the plan counts come from the roadmap's plan lines."
    command: by Claude on m4 - pytest scripts/tests/bin/test_roadmap_plans.py scripts/tests/bin/test_release_milestones_drift.py scripts/tests/bin/test_vectordb_bug_metrics.py scripts/tests/bin/test_dashboard_queries.py, bats scripts/tests/plugins/grafana_dashboard_bugs.bats, make check-release-milestones, make test-pytest, make lint-python, pre-fix red, the named mutants
  - id: PL-E2
    proves: [PL-1]
    kind: live
    intent: "After the hub update, the release tracking dashboard shows the same plan counts as the roadmap's plan lines: v1.51.0 5, v1.52.0 5, v1.53.0 3 written plus 1 unwritten."
    command: after make hub-deploy, Claude reads sum by (release) (k3dm_plan_release_docs) from hub Prometheus read-only and compares with the Plans lines (written entries only)
interface:
  - docs/roadmap.md "**Plans vX.Y.Z (N of 5):**" line per open .0 release version
  - "**Fixes:** docs/bugs/<file>.md" header (fix specs; required for open patch-version files)
  - scripts/lib/roadmap_plans.py
  - release label values normalised vX.Y.Z, "backlog", "unplaced"; k3dm_plan_roadmap_unavailable{repo}
```
