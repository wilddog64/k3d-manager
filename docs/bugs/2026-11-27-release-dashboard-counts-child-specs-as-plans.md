# Bug: release tracking dashboard counts child specs as plans and shows no plan dependencies

**Status:** LIVE-VERIFIED — fix fdfe7229; live 2026-12-16 on hub 38e092f8 (pushgateway rows and the operator's Plans table screenshots match E2)
**Live evidence:** 2026-12-16 · run pushgateway-0638 · env hub-m5-air-deploy/hub-38e092f8 · scenario v151-plans-table · commit 38e092f8 · proves E2
**Live evidence file:** `docs/assets/2026-12-16-plans-table-live.txt`
**Fix commit:** `fdfe7229`
**Priority:** P2 (raised 2026-12-16: the table asks the operator to approve dispatches that do not exist)
**Classified:** P3 by gemini-4-argon-medium, 2026-11-29 — Cosmetic and hygiene issue in release tracking dashboard metrics; child specs overcount plans and plan dependencies are unparsed, with no runtime or functional impact.
**Introduced by:** pre-existing (child-spec header conventions drifted from what the parser reads)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Branch:** `k3d-manager-v1.51.0`
**Triage:** carry → v1.51.0, fix now — operator, 2026-12-16 ("I think that this dashboard has been long in this state. I'd like it to be fixed quickly, maybe in this release instead of push off"); earlier: patch → v1.50.2 (2026-12-13), v1.48.0 — not fixed in either
**Prior art:** `docs/bugs/2026-11-19-plan-dashboard-counts-child-specs-as-plans.md` (by name, 2026-12-16) — LANDED d1bc155f, added the `Parent plan:` and `plan N part` forms this doc extends; vector search not run (k3d context absent)
**Filed:** 2026-11-27, Claude, from operator question ("why release tracking dashboard look to have more than 5 plans?")
**Operator scope decision:** 2026-11-27 — "plan-level dependencies on the dashboard" (include part 3 below)

## Evidence

- `bin/k3dm-vectordb-metrics:383-386` treats a spec as a child only on `**Release:** vX.Y.Z plan N part` or
  `**Parent plan:**`. v1.46.0 children use other forms, so each is counted as a plan:
  - `**Parent:**` — `cloud-approval-a/b/b1/c/d/e` (6)
  - `**Parents:**` — `model-experiment` (1)
  - Status "SPEC — child of …" with no header — `p2a`–`p2e` (5), `p3a`–`p3d` (4), `tailscale-break-glass-p7a/p7b` (2)
- 18 child specs appear as plans on top of the 5 umbrella plans.
- `**Depends on:**` exists on `p2b`, `p2c`, `p2d`, `p2e`, `p3d`, `travel-bundle-ipad-ssh` but is never read;
  `blocked_by` is published only per release (`k3dm_release_milestone_info`), not per plan. The `cloud-approval-*`,
  `p3a`–`p3c`, `p7a`/`p7b` children record order only in the parent's prose.

## Fix outline (for the spec)

1. Child detection accepts `**Parent plan:**`, `**Parent:**`, `**Parents:**` and a Status containing "child of";
   children roll up under their parent (part count and landed count) instead of counting as plans.
2. One canonical header for new child specs (`**Parent plan:**`); a spec check refuses other spellings
   (contract: writers = specs, reader = `bin/k3dm-vectordb-metrics`).
3. Plan-level dependencies: parse `**Depends on:**` into a per-plan metric (plan → depends-on plan, satisfied or
   not), and show "waiting on <plan>" on the release tracking dashboard.

Tests: fixtures for each header form (red on current code for the three unrecognized forms), a dependency fixture
with one satisfied and one unsatisfied edge, and a positive control that a top-level plan is still counted.

## Recurrence, 2026-12-16 (operator screenshot of the v1.51.0 release plans table)

Checked by Claude against each plan's header the same day:

| Row | Table | Plan header | Cause |
|---|---|---|---|
| Remote promote 3a (parent) | `ready`, dispatch "needs your decision", spec approval `none` | `READY rev 4`; both children `**Parent:** …3a-cloud-request-card.md` LANDED (`ff06f1ff`, `4a166123`) and marked offline_tested; `**Intent approved:** operator, 2026-12-15`; no `**Approval:**` | C1, C2, C3 |
| M2 test runner (parent and two children) | three rows, each "ready on your go" | children carry `**Parent:**`; next step is captures C1-C8, not dispatch | C1, C4 |
| Verify CVE elimination (parent) | spec approval `approved` | `**Intent approved:** pending (…)`; `**Approval:** explicit 2026-10-13 …` (approval to *file* the spec) | C3 |

Causes in `bin/k3dm-vectordb-metrics` (read 2026-12-16 on the branch):
- **C1** (this bug's original cause, still open): child detection (`:381-385`) knows only `**Release:** … plan N part` and
  `**Parent plan:**`; `**Parent:**` children are rows of their own, and the parent knows nothing of them.
- **C2:** a parent plan is "dispatchable" from its own Status (`:500`), so a parent whose children have all landed asks
  for a dispatch decision that has no task behind it.
- **C3:** the "Spec approval" column is `_plan_approval` (`:285-291`), which reads `**Approval:**` (approval to write the
  plan), never `**Intent approved:**`. `intent_required` (`:422-424`) is true only for `Filed >= 2026-11-08` or an
  `Intent approved: no`, so `Intent approved: pending (…)` on an older plan raises no "intents need approval" blocker.
- **C4:** a plan's own `**Waiting on:**` line (the bug-doc convention, used on plans since 2026-12) is never read, so a
  plan waiting on captures or an operator decision shows "ready on your go".

## Fix spec (rev 2, Claude, 2026-12-16)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium: child detection changes about 99 rows across all releases (Fable's count); one dashboard transformation added
**Reviews:** rev 1 blind by Fable and Neon, both not ready: `docs/reviews/2026-12-16-plans-table-fix-spec-rev1-fable.md`, `docs/reviews/2026-12-16-plans-table-fix-spec-rev1-neon.md`. Rev 2 folds every blocker and should-fix (map at the end).
**Policy answers (operator, 2026-12-16, verbatim "Q1. (b) Q2. (b)"):**
- Q1 "Should a parent show done just because all its child files have landed?" → **(b) yes, show it as done automatically** (accepted: about 8 parents with unwritten or split-off parts read done today).
- Q2 "Once children fold under their parent … where should you see them?" → **(b) children keep their own rows as well, shown indented under the parent.**
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (to rev 2 E1 and E2 as written; rev 1 intents superseded)
**Descoped from the original outline:** item 2 (a check refusing non-canonical parent headers) is left for an ideas row; item 3 (plan dependencies) already shipped (`Depends on` column, `bin/k3dm-vectordb-metrics:398-404`).

### Definitions

- **Header block:** the lines before the first `## ` heading. `Parent`, `Parents`, `Parent plan`, `Intent approved` and `Waiting on` are read from the header block only (body lines such as templates are ignored).
- **Child link:** a plan file is a child when its header block has `**Parent plan:**`, `**Parent:**` or `**Parents:**`, or its Status contains `child of`. Its parent is the **first** path token on that line (backticked path or Markdown link target; for `**Parents:**` every token, each counted), reduced to its basename and matched against the scanned plan files of any release. A token that is a `docs/bugs/` file, names the file itself, or matches no scanned plan file is not a parent: the file is **not** a child and keeps an ordinary row. `**Release:** … plan N part` files stay folded as today (no parent named, no roll-up).
- **Top plan:** follow child links upward until a file that is not a child; that is the top plan. A cycle (a file reached twice) breaks the chain: every file on the cycle is treated as not a child (ordinary rows). Children are counted toward their top plan only.

### Change (`bin/k3dm-vectordb-metrics`, plan section, and one dashboard transformation)

1. **Child rows (Q2):** a child keeps a `k3dm_plan_info` row. Its `title` starts with `↳ ` (one per level below the top plan), and the new label `sort_key` is `<top release>/<top plan stem>/<child path stems joined by />`; an ordinary or top plan has `sort_key="<release>/<stem>"`. A child is still counted in `k3dm_plan_child_docs` and **not** in `k3dm_plan_release_docs` (it is not a plan of its release). A child row's own blockers, dispatch state and approval are computed exactly as for any plan (it is the dispatch unit).
2. **Top-plan roll-up (Q1):** for a top plan with at least one counted child, the children counted are its descendants whose execution is not `cancelled` or `deferred`; a child with no Status (`unknown`) counts as not landed.
   - If the top plan's own execution is `implemented`, `cancelled` or `deferred`, it is never changed.
   - Else if every counted child is `implemented`: `execution="implemented"`, `verification` = the weakest of the children (`unknown` < `verified` < `live_verified`), `blocked_by="-"`, `dispatch_approval="approved"`.
   - Else: not dispatchable; `blocked_by="children: <landed> of <total> landed"`, `dispatch_approval="n/a"`; its own execution is kept.
   - `k3dm_plan_release_docs` is counted **after** the roll-up.
3. **Spec approval column:** when the header block has `**Intent approved:**`, `approval` is `pending` if the value starts with `pending`, `(pending)` or `no`; `approved` if it contains a `YYYY-MM-DD` date; otherwise today's `**Approval:**` logic. Without the line, today's logic (including `n/a` before v1.43.2) is unchanged.
4. **Intent blocker:** an `**Intent approved:**` line whose `approval` (change 3) is `pending` adds `intents need approval`, whatever the Filed date.
5. **Waiting on:** on a dispatchable row only (`proposed` or `ready`), a header-block `**Waiting on:**` whose first word is one of `fix running`, `live check`, `scheduled run`, `investigation` adds `waiting on <value up to the first " — ">` (cleaned, 80 characters). `dispatch` and `operator decision` add nothing (they mean "waiting for your go", which "ready on your go" already says).
6. **Blocker order:** children roll-up (change 2) replaces all other blockers on a top plan. On any other dispatchable row, blockers are listed in this order and joined with `; `: spec stage, branch not cut, dependency, wave note, intents need approval, waiting on, file wait; `dispatched` still replaces all.
7. **Dispatch approval under a blocker:** on a dispatchable row with any blocker other than `dispatched`, a `dispatch_approval` of `unknown` becomes `n/a`, so the table shows no "needs your decision" while something else must happen first.
8. **Dashboard (`scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml`, Plans panel id 107):** add a `sortBy` on `sort_key` (ascending), hide `sort_key` in `organize`, and update the panel description's two sentences that become false ("Spec approval comes from the plan Approval header", "Execution … from plan Status only") to name the Intent approved header and the children roll-up. No other panel changes.

## Files

| File | Change |
|---|---|
| `bin/k3dm-vectordb-metrics` | changes 1-7 |
| `scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml` | change 8 only |
| `scripts/tests/bin/test_vectordb_bug_metrics.py` | tests 1-14; existing plan tests stay green |
| `scripts/tests/plugins/grafana_dashboard_bugs.bats` | test 15 (sortBy and hidden `sort_key`; description text) |
| `scripts/tests/bin/test_dashboard_queries.py` | only if an existing assert reads the changed description |

## New tests

Every test that asserts "ready on your go" or its absence builds the git-init fixture with a cut release branch, as `test_plan_intent_no_needs_approval_without_filed_date` does (`scripts/tests/bin/test_vectordb_bug_metrics.py:282-289`), so `branch not cut` cannot mask the result.

1. `test_plan_child_header_forms_link_to_parent`: with the parent file present, `**Parent:**` (backticked), `**Parent:**` (Markdown link, relative), `**Parents:**` (two parents) and Status `SPEC — child of [..](x.md)` each give a child row (`↳ ` title, `sort_key` under the parent) and are counted in `k3dm_plan_child_docs`, not in `k3dm_plan_release_docs`. Control: a plan with none keeps an ordinary row. Red on pre-fix.
2. `test_parent_line_first_plan_token_only`: a `**Parent:**` naming the parent then a sibling links to the parent only; a line whose first token is a `docs/bugs/` file, or the file itself, or an unknown file → ordinary row. Control: `**Parent plan:**` naming a known parent still links.
3. `test_parent_cycle_keeps_rows`: A names B, B names A → both ordinary rows, no exception.
4. `test_grandchild_rolls_up_to_top_plan`: top ← mid ← leaf; leaf counted under top, `sort_key` `rel/top/mid/leaf`, title `↳ ↳ `; mid's own children are not double-counted.
5. `test_top_plan_with_all_children_landed_is_implemented`: parent `READY`, two children `LANDED` (one with a `verified` mark state in its Status, one `LANDED`) → parent `execution="implemented"`, `verification="unknown"`, `blocked_by="-"`, `dispatch_approval="approved"`. Red on pre-fix.
6. `test_top_plan_with_open_children_reports_progress`: one of two landed → `blocked_by="children: 1 of 2 landed"`, `dispatch_approval="n/a"`; a third child `CANCELLED` is left out of the total; a child with no Status counts as not landed.
7. `test_rollup_never_changes_finished_or_cancelled_parent`: parent `LANDED` with an open child stays `implemented`; parent `CANCELLED` stays `cancelled`.
8. `test_release_docs_counted_after_rollup`: the rolled-up parent is counted in `k3dm_plan_release_docs{execution="implemented"}` and the children are not counted there.
9. `test_cross_release_child_counts_under_parent`: a v1.44.2 child naming a v1.45.0 parent counts under the parent; its row's `sort_key` starts `v1.45.0/`.
10. `test_spec_approval_reads_intent_approved`: `Intent approved: pending (…)` with an `**Approval:**` line → `approval="pending"` (red on pre-fix: `approved`); `operator, 2026-12-15` → `approved`; `operator 2026-11-17` (no comma) → `approved`; no Intent line → today's value; an Intent line only in the body → ignored.
11. `test_pending_intent_blocks_and_clears_dispatch_decision`: Filed 2026-10-13, `Intent approved: pending`, branch cut → `blocked_by` contains `intents need approval`, `dispatch_approval="n/a"` (red on pre-fix: `unknown`).
12. `test_waiting_on_line_is_a_blocker`: branch cut; `**Waiting on:** investigation — since 2026-12-15 (x)` → `blocked_by="waiting on investigation"`, `dispatch_approval="n/a"` (red on pre-fix); `**Waiting on:** dispatch` and `operator decision` → `ready on your go` (controls); a LANDED plan with `live check` → unchanged; a `**Waiting on:**` line only in the body → ignored.
13. `test_blocker_order_and_join`: DRAFT plan with pending intents and a Waiting on line → `spec not reviewed; intents need approval; waiting on investigation`.
14. `test_real_v151_plan_headers`: header blocks copied verbatim from the branch on 2026-12-16 into a scratch tree with the same file names (the 3a parent and both children; the M2 parent and both children; the CVE parent and both children), branch cut, empty ledger. Expected rows:

| File | execution | approval | dispatch_approval | blocked_by | title prefix |
|---|---|---|---|---|---|
| `v1.51.0-remote-promote-3a-cloud-request-card` | `implemented` | `approved` | `approved` | `-` | none |
| `…3a-child-a-evaluate-op`, `…3a-child-b-bridge-card` | `implemented` | `approved` | `approved` | `-` | `↳ ` |
| `v1.51.0-console-mac-test-runner` | `proposed` | `approved` | `n/a` | `children: 0 of 2 landed` | none |
| `…console-mac-test-runner-child-a-m2-job-server`, `…child-b-m4-client` | `proposed` | `approved` | `unknown` | `ready on your go` | `↳ ` |
| `v1.51.0-cve-post-remediation-rescan-verification` | `proposed` | `pending` | `n/a` | `children: 0 of 2 landed` | none |
| `v1.51.0-cve-rescan-a-…`, `v1.51.0-cve-rescan-b-…` | `proposed` | `pending` | `n/a` | `spec not reviewed; intents need approval` | `↳ ` |

   (The 3a children's `approval` is `approved` from their `Intent approved` lines; the worker confirms each expected value against the copied headers before writing the test and stops if one differs.)
15. bats `grafana_dashboard_bugs.bats`: the Plans panel has a `sortBy` on `sort_key` and hides it; its description names `Intent approved`.

## What NOT to do

- Do not rename a metric or remove or rename a label; the only new label is `sort_key`.
- Do not edit any plan file to make the parser or a test pass.
- Do not change any dashboard panel other than id 107, and in it only change 8.

## Contract readers

| Reader | Reads | Change |
|---|---|---|
| Plans panel 107 (`grafana-dashboard-bugs.yaml`) | `k3dm_plan_info` labels | child rows return with `↳ ` titles; new `sort_key` (sorted, hidden); description updated |
| "Status lags dispatch" stat (`grafana-dashboard-bugs.yaml:2140`) | `k3dm_plan_info{execution=~"proposed|ready|in_progress"}` joined to `k3dm_dispatch_plan_state` on `plan` | children are rows again, so their ledger state still joins; rolled-up parents leave this count |
| Release stats panels 101-105 (`:1913-2092`), `$release` variable (`:64`) | `k3dm_plan_release_docs` | children not counted (as intended by this bug); rolled-up parents counted as implemented |
| `k3dm_plan_child_docs` readers | count | now includes the `Parent:`, `Parents:` and "child of" forms |
| `scripts/tests/bin/test_dashboard_queries.py`, `scripts/tests/plugins/grafana_dashboard_bugs.bats` | panel JSON and queries | must stay green; bats gains test 15 |

Writers of the headers read: every `docs/plans/*.md` (Parent forms, Intent approved, Waiting on), and `bin/k3dm-codex-dispatch land`, which rewrites a plan's Status.

## Acceptance

```yaml
interface:
  - bin/k3dm-vectordb-metrics _plan_metrics(root, ref=None, texts=None, repo, ledger=None) -> Prometheus text
  - k3dm_plan_info{...,title,execution,verification,approval,dispatch_approval,blocked_by,sort_key} 1
  - k3dm_plan_release_docs, k3dm_plan_child_docs
  - grafana-dashboard-bugs.yaml panel 107 transformations
must:
  - id: M1
    text: A parent plan whose children have all landed shows as done, a parent with open children shows how many have landed and is not offered for dispatch, and each child still has its own row under its parent.
  - id: M2
    text: The spec approval column follows the plan's Intent approved line; pending intents and a Waiting on line (other than dispatch or operator decision) block the row and clear "needs your decision".
must_not:
  - id: N1
    text: A child written with Parent, Parents or "child of" is counted as a plan of its release.   # red on pre-fix: tests 1, 8
  - id: N2
    text: A parent whose children have all landed is offered for dispatch.   # red on pre-fix: tests 5, 14
  - id: N3
    text: A plan whose intents are pending shows as approved, or with "needs your decision".   # red on pre-fix: tests 10, 11
  - id: N4
    text: A plan waiting on investigation, a fix, a scheduled run or a live check shows "ready on your go".   # red on pre-fix: test 12
  - id: N5
    text: A plan-named file is neither a row nor a counted child.   # guards B1: tests 2, 3 (every scanned plan file appears as exactly one row)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4, N5]
    command: by Claude on m4 - test_vectordb_bug_metrics.py, test_dashboard_queries.py and grafana_dashboard_bugs.bats (bash 5 and bash 3.2), pre-fix red, one mutant per must_not, and the script run against all real docs/plans files (every plan file appears exactly once; the v1.51.0 rows as in test 14)
    intent: "On my Mac, Claude runs the dashboard's plan reader against test plans and against all of today's real plans. Before the fix, the finished remote-promote parent asks for your dispatch decision and the CVE plan shows as approved although its intents are pending. After the fix, the remote-promote parent shows as done with its two parts indented under it, the M2 runner shows 0 of 2 parts landed with its two parts underneath, the CVE plan shows its intents as pending, and no plan file goes missing from the table."
  - id: E2
    kind: live
    proves: [M1, M2]
    command: after the operator's next hub promote, the operator or Claude opens the release plans table for v1.51.0
    intent: "After the next hub update, the v1.51.0 plans table shows the remote-promote parent as done with its parts indented under it, the M2 runner as 0 of 2 parts landed with its parts underneath, and the CVE plan with its intents pending; nothing asks you to approve a dispatch that is not ready."
```

### Review map (rev 1 → rev 2)

Fable B1 → Definitions (first token, bug-doc/self/unknown keep row), tests 2-3, N5. B2 → top plan, test 4. B3 → operator Q1 (b), change 2 guards (finished parents unchanged, cancelled/deferred children excluded, no-Status children not landed, verification weakest), tests 5-7. B4 / Neon E1-E2 and test 8 → intents rewritten, test 14 per-row table, Waiting-on words from the list. B5 → change 7, tests 11-12. S1 → change 6, test 13. S2 → operator Q2 (b), change 1. S3 → change 2, test 8. S4 → change 3, test 10. S5 → header block, tests 10, 12. S6 → change 5. S7 → git-init fixture rule. S8 → tests 2-9. S9 → `Parent plan:` follows the same resolution (test 2 control). S10 → Contract readers table. S11 → change 8. S12 → `interface`. Neon C2 must_not → N2. Nits: line refs updated; Waiting on word fixed; Prior art filled; outline items descoped.
