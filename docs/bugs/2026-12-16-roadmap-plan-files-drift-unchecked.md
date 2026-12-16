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

## Fix spec (rev 1, 2026-12-16, Claude; not reviewed; intents pending)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix; no plan slot)
**Intent approved:** (pending)

### Facts

| # | Fact | Proof |
|---|---|---|
| F1 | `_plan_metrics` (`bin/k3dm-vectordb-metrics:382-470`) takes each plan's release from its file name (`_PLAN_FILE_RE`, `:30`); children are found by `**Parent plan:**`/legacy `**Release:** … plan N part` | code |
| F2 | The pre-commit guard `make check-release-milestones` (`.githooks/pre-commit:79-91`) already runs on staged `docs/roadmap.md`, `docs/release-milestones.json`, `docs/plans/*.md`, via `scripts/tests/bin/test_release_milestones_drift.py` (staged mode `RELEASE_MILESTONES_STAGED=1`) | code |
| F3 | Roadmap release sections are `### Candidate milestone — vX.Y.Z` / `### Patch release — vX.Y.Z`; their prose links plans for history too (the v1.51.0 section links 10 plan files for 5 plans; v1.53.0 links 2 of its 4). The ordered backlog is `### Ordered backlog of written plans` | `docs/roadmap.md`, 2026-12-16 |
| F4 | Untagged candidate sections today: v1.51.0 … v1.59.0, v2.2, v2.5.0, v2.6.0, v2.7.x (newest tag v1.50.0) | `git tag`, roadmap headings |
| F5 | Readers of `k3dm_plan_info{release=…}` / `k3dm_plan_release_docs`: `scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml` | grep |

### Change

1. **Format.** Each untagged `Candidate milestone` section carries exactly one line
   `**Plans (N of 5):** [title](plans/<file>.md), …` (or `**Plans (0 of 5):** none`). N equals the number of links.
2. **Check** (in `test_release_milestones_drift.py`, both normal and staged mode), for untagged releases only:
   - a section without exactly one Plans line, or N ≠ links, or N > 5 → fail naming the section;
   - a linked file that does not exist → fail;
   - a linked file with a version prefix other than its section's → fail ("stale prefix: rename with git mv");
   - a `docs/plans/vX.Y.Z-*.md` file whose X.Y.Z is untagged and which is not linked from a Plans line or from the
     Ordered backlog section, is not a child (`**Parent plan:**` / legacy part line) of a linked plan, and has no
     `**Fixes:** docs/bugs/<file>` header → fail ("orphan plan file");
   - one file linked from two Plans lines → fail.
   Each failure names the file or section and the fix.
3. **Metric** (`_plan_metrics`): for an untagged release, a plan's `release` label comes from the Plans line that links
   it; a file with a `**Fixes:**` header is not a plan row; an orphan gets `release="unplaced"`. Tagged releases keep
   today's prefix rule (history unchanged). The roadmap is read from the same ref as the plan texts.
4. **Docs.** `docs/process/rules.md` (versioning section): plan membership lives on the Plans line; moving a plan =
   edit two Plans lines + `git mv` the file. CHANGELOG line.

### Prep before dispatch (Claude, docs only, operator reviews the diff)

Add the Plans line to each untagged section (F4) from the current roadmap prose; `git mv` the stale files
(`v1.52.0-engineering-work-tracking.md` → `v1.53.0-…`, `v1.50.0-node-tunnel-fault-drill.md` and its children →
`v1.53.0-…`) with links updated; add `**Fixes:**` to `docs/plans/v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md`;
place the orphan `v1.52.0-gemini-operational-contract-verifier.md` (operator decides where).

### Files

| File | Change |
|---|---|
| `scripts/tests/bin/test_release_milestones_drift.py` | Change 2 + tests |
| `bin/k3dm-vectordb-metrics` | Change 3 (`_plan_metrics` and a roadmap reader) |
| `scripts/tests/bin/test_vectordb_bug_metrics.py` (or the file holding `_plan_metrics` tests) | new tests |
| `docs/process/rules.md`, `CHANGELOG.md` | Change 4 |

### Tests (each by this name; fixture repos, as `_fixture_repo` at `test_release_milestones_drift.py:48`)

1. `test_plans_line_required_per_untagged_section` (missing, two lines, N ≠ links, N = 6).
2. `test_plans_line_links_must_exist`.
3. `test_stale_prefix_is_refused` (control: same file renamed passes).
4. `test_orphan_plan_file_is_refused` (controls: linked; in Ordered backlog; child of a linked plan; `**Fixes:**` spec; tagged-release file).
5. `test_file_in_two_plans_lines_is_refused`.
6. `test_precommit_blocks_plans_drift` (staged mode; extends `test_precommit_blocks_drift_and_allows_control`).
7. `test_plan_metric_release_from_plans_line` (moved file counted under its Plans-line release; fix spec not a row; orphan → `unplaced`; tagged history unchanged).
8. `test_real_roadmap_passes` (the repo's own roadmap and plans, after prep).

### Acceptance

```yaml
must:
  - id: PL-1
    text: Each open release's plan list is one roadmap line, and the dashboard, the check and Claude count from it.
must_not:
  - id: PL-N1
    text: A commit leaves a plan file outside every release list, or listed under a release its name contradicts.   # tests 3, 4, 6; mutants: skip the orphan rule; skip the prefix rule
  - id: PL-N2
    text: The dashboard counts a moved plan, a fix spec or an orphan under the wrong release.   # test 7; mutant: release from file name
  - id: PL-N3
    text: A release list holds more than 5 plans without the check failing.   # test 1; mutant: limit 6
evidence:
  - id: PL-E1
    proves: [PL-1, PL-N1, PL-N2, PL-N3]
    kind: offline
    intent: "On my Mac, Claude shows that a commit with a misplaced or orphan plan file is stopped with a message saying how to fix it, and that the plan counts come from the roadmap's plan lines."
    command: by Claude on m4 - pytest scripts/tests/bin/test_release_milestones_drift.py and the plan-metric tests, make test-pytest, make lint-python, pre-fix red, the named mutants
  - id: PL-E2
    proves: [PL-1]
    kind: live
    intent: "After the hub update, the release tracking dashboard shows v1.51.0, v1.52.0 and v1.53.0 with the same plan counts as the roadmap: 5, 5 and 4 or 5."
    command: after make hub-deploy, Claude reads k3dm_plan_info counts per release from hub Prometheus read-only and compares with the Plans lines
interface:
  - docs/roadmap.md "**Plans (N of 5):**" line per untagged release section
  - "**Fixes:** docs/bugs/<file>" header for fix specs in docs/plans
  - k3dm_plan_info release label, value "unplaced"
```
