# Bug: release tracking dashboard counts child specs as plans and shows no plan dependencies

**Status:** OPEN — capture
**Priority:** P2 (raised 2026-12-16: the table asks the operator to approve dispatches that do not exist)
**Classified:** P3 by gemini-4-argon-medium, 2026-11-29 — Cosmetic and hygiene issue in release tracking dashboard metrics; child specs overcount plans and plan dependencies are unparsed, with no runtime or functional impact.
**Introduced by:** pre-existing (child-spec header conventions drifted from what the parser reads)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** spec review — since 2026-12-16
**Branch:** `k3d-manager-v1.51.0`
**Triage:** carry → v1.51.0, fix now — operator, 2026-12-16 ("I think that this dashboard has been long in this state. I'd like it to be fixed quickly, maybe in this release instead of push off"); earlier: patch → v1.50.2 (2026-12-13), v1.48.0 — not fixed in either
**Prior art:** not run (`make find-similar-docs` vector store unavailable: k3d cluster context absent); exact-slug glob found none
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

## Fix spec (rev 1, Claude, 2026-12-16)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (one metrics script; the dashboard JSON and its queries unchanged)
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (to E1 and E2 as written in rev 1)

### Change (`bin/k3dm-vectordb-metrics`, plan section only)

1. **Child detection** (`:381-385`): a file is a child when it has `**Parent plan:**`, `**Parent:**` or `**Parents:**`
   naming a `docs/plans/` file (backticked or a Markdown link), or a Status containing `child of`, or the existing
   `**Release:** … plan N part`. Record the parent stem(s) it names.
2. **Parent roll-up:** a plan with at least one child gets `children_total` and `children_landed` (child execution
   `implemented`). Its row: when all children are implemented, `execution` is `implemented` and `blocked_by` is `-`;
   otherwise it is not dispatchable and `blocked_by` is `children: <landed> of <total> landed`, `dispatch_approval`
   `n/a`. A child naming an unknown parent stays its own row (as today) so nothing disappears.
3. **Spec approval column:** when `**Intent approved:**` is present, the column is `approved` if it matches the existing
   dated form (`_plan_intent_approved`) and `pending` otherwise; when absent, today's `**Approval:**` logic stays.
4. **Intent blocker:** an `**Intent approved:**` line present and not approved counts as needing approval
   (`intents need approval`), whatever the Filed date.
5. **Waiting on:** a plan's `**Waiting on:** <words>` line, when its first word is not `dispatch`, is added to
   `blocked_by` as `waiting on <words up to " — since">` (cleaned, 80 characters), and then "ready on your go" is not shown.

No new metric names, no label renamed; `k3dm_plan_child_docs` keeps counting children.

### Files

| File | Change |
|---|---|
| `bin/k3dm-vectordb-metrics` | Change 1-5 |
| `scripts/tests/bin/test_vectordb_bug_metrics.py` | tests 1-8 below; existing plan tests stay green |

### New tests (`scripts/tests/bin/test_vectordb_bug_metrics.py`, fixtures inline as the existing plan tests do)

1. `test_plan_child_header_forms_fold_under_parent`: `**Parent:**` (backticked), `**Parent:**` (Markdown link), `**Parents:**`,
   and Status `SPEC — child of …` are each folded (no own row; `k3dm_plan_child_docs` counts them). Positive control: a
   plan without any of these keeps its row. Red on pre-fix for the three new forms.
2. `test_parent_with_all_children_landed_is_implemented`: parent `READY`, two `**Parent:**` children `LANDED` → parent row
   `execution="implemented"`, `blocked_by="-"`, no "needs your decision". Red on pre-fix (the 3a case).
3. `test_parent_with_open_children_reports_progress`: one of two landed → `blocked_by="children: 1 of 2 landed"`,
   `dispatch_approval="n/a"`.
4. `test_child_with_unknown_parent_keeps_its_row`.
5. `test_spec_approval_reads_intent_approved`: `Intent approved: pending (…)` with an `**Approval:**` line → `approval="pending"`
   (red on pre-fix: `approved`); `Intent approved: operator, 2026-12-15` → `approved`; no Intent line → today's result.
6. `test_pending_intent_blocks_without_filed_date`: Filed 2026-10-13, `Intent approved: pending` → `intents need approval`
   in `blocked_by` (red on pre-fix).
7. `test_waiting_on_line_is_a_blocker`: `**Waiting on:** captures C1-C8 — since 2026-12-15` → `waiting on captures C1-C8`
   and not "ready on your go" (red on pre-fix); `**Waiting on:** dispatch` → unchanged (control).
8. `test_real_v151_plan_headers` (regression, from the 2026-12-16 branch): the header blocks of the 3a parent and both
   children, the M2 parent and children, and the CVE parent copied verbatim as fixtures → the expectations of the table
   in "Recurrence" above.

### What NOT to do

- Do not change the dashboard JSON (`grafana-dashboard-bugs.yaml`), metric names or label names.
- Do not edit any plan file to make the parser pass.

### Contract readers

`k3dm_plan_info` labels `execution`, `approval`, `dispatch_approval`, `blocked_by` are read by the Release plans panel
in `scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml` and asserted by `scripts/tests/bin/test_dashboard_queries.py`
and `scripts/tests/plugins/grafana_dashboard_bugs.bats` (values only; no label is added or removed). Writers of the
headers read: every `docs/plans/*.md` (Parent forms, Intent approved, Waiting on).

## Acceptance

```yaml
must:
  - id: M1
    text: A parent plan shows its children's progress and is never offered for dispatch; when all its children have landed it shows as done.
  - id: M2
    text: The spec approval column and the blockers follow the plan's Intent approved line, and a plan's Waiting on line appears as its blocker.
must_not:
  - id: N1
    text: A child spec written with Parent, Parents or "child of" shows as a plan of its own.   # red on pre-fix: test 1
  - id: N2
    text: A plan whose intents are pending shows as approved or ready on your go.   # red on pre-fix: tests 5, 6
  - id: N3
    text: A plan waiting on something other than dispatch shows "ready on your go".   # red on pre-fix: test 7
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude on m4 - test_vectordb_bug_metrics.py, test_dashboard_queries.py and grafana_dashboard_bugs.bats (both shells), pre-fix red, mutants per must_not, and the script run against the real v1.51.0 plan files
    intent: "On my Mac, Claude runs the dashboard's plan reader against small test plans and against today's real v1.51.0 plans. Before the fix, the remote-promote plan asks for your dispatch decision although both its parts have landed, the CVE plan shows as approved although its intents are pending, and the M2 runner shows as ready although it waits on captures. After the fix, the parent shows its parts as landed, the CVE plan shows its intents as pending, and the M2 runner shows what it is waiting on."
  - id: E2
    kind: live
    proves: [M1, M2]
    command: after the operator's next hub promote, the operator or Claude opens the release plans table for v1.51.0
    intent: "After the next hub update, the v1.51.0 plans table no longer asks you to approve the finished remote-promote parent, shows the CVE plan's intents as pending, and shows the M2 runner waiting on its captures."
```
