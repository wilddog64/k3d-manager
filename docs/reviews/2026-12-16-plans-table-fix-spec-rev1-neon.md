# Neon blind review — plans table fix spec rev 1 (2026-12-16)

Verbatim output of `review-plans-table-neon` (gemini-4-neon-medium). Verdict: not ready.

### Blind Spec Review — Release Plans Table Fix (`Fix spec (rev 1)`)

**Machine verified:** `m4-air.local` (read-only review; zero files modified).
**Scope inspected:** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md), [k3dm-vectordb-metrics](../../bin/k3dm-vectordb-metrics), [grafana-dashboard-bugs.yaml](../../scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml), [test_vectordb_bug_metrics.py](../../scripts/tests/bin/test_vectordb_bug_metrics.py), [test_dashboard_queries.py](../../scripts/tests/bin/test_dashboard_queries.py), [grafana_dashboard_bugs.bats](../../scripts/tests/plugins/grafana_dashboard_bugs.bats), and all 519 `vX.Y.Z-*.md` files in `docs/plans/` (out of 1,059 `.md` files).

---

### 1. Child detection & parent roll-up

**Empirical header counts across all 519 `vX.Y.Z-*.md` plan files in `docs/plans/`:**
- `**Parent:**` — **87** total: 35 with `docs/plans/…`, **45 with relative `vX.Y.Z-*.md` links only (no `docs/plans/`)**, 6 pointing to `docs/bugs/…` (or `../bugs/…`), 1 with suffix fragments only (`v1.47.0-cloud-bridge-e2e-sandbox-0c-pr97-review-fixes.md`).
- `**Parent plan:**` — **9** total: 8 with `docs/plans/…`, 1 with relative link only (`v1.13.0-webhook-modularization-phase1.md`).
- `**Parents:**` — **1** total: relative links only (`v1.46.0-model-experiment.md`).
- `**Parent bug:**` / `**Parent bug (k3d-manager):**` — **2** total (both point to `docs/bugs/…`).
- `**Status:**` containing `child of` — **11** total: **all 11** use relative links only (no `docs/plans/`).
- `**Release:** vX.Y.Z plan N part` — **8** total: 6 with `docs/plans/…`, 2 with relative links only (`v1.45.0-web-console-a/c`).

Findings:
- **[blocker]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:69-71](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 69-71) — **Relative links have no `docs/plans/` prefix.** Change 1 says *"naming a `docs/plans/` file (backticked or a Markdown link)"*. All **6** real `v1.51.0` child specs (3a children a/b, M2 children a/b, CVE children a/b), plus **45/87** `**Parent:**` files, **1/1** `**Parents:**`, and **11/11** `Status: ... child of` files use relative links like ``[`v1.51.0-console-mac-test-runner.md`](../../v1.51.0-console-mac-test-runner.md)`` with **no** `docs/plans/` prefix. If implemented literally (matching `docs/plans/` as [k3dm-vectordb-metrics:408](../../bin/k3dm-vectordb-metrics#L408) does), all 6 `v1.51.0` children will fail to fold. Specify matching `(?:docs/plans/)?(v\d+\.\d+\.\d+-[a-z0-9][a-z0-9-]*\.md)` (and explicitly exclude `docs/bugs/` / `../bugs/`).
- **[blocker]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:71](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 71) — **"Record the parent stem(s) it names" creates sibling cycles and false parents.** Across `docs/plans/`, **9** files have multiple `vX.Y.Z-*.md` filenames on their `**Parent:**` / `**Parent plan:**` line; only `**Parents:**` (`v1.46.0-model-experiment.md`) actually has multiple parents. The other 8 name a single parent first and cite siblings/callers in trailing prose — notably:
  - `v1.50.0-hermes-repair-offers-child-a-offer-snapshot.md` and `...-child-b-what-is-said-and-when.md` both start with `**Parent:** \`docs/bugs/...\`` and then mention each other (`docs/plans/...child-b...` / `...child-a...`). Extracting all `docs/plans/` refs makes A and B each other's parent, folding **both** out of the table!
  - `v1.50.0-node-tunnel-fault-drill-child-a-script.md` and `...-child-b-docs.md` cite each other after the real parent; `v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md` cites `child-b` and `paper-cut-loop-c`.
  - Fix: for `**Parent:**` / `**Parent plan:**` / `Status: child of`, parse only the **first** path/link (and if that first path is `docs/bugs/` or `../bugs/`, treat it as a bug-parented plan, not a plan child); only `**Parents:**` should collect multiple parent stems.
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:72-75](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 72-75) — **Parents of parents (grandparents) and cross-release children are unspecified.**
  - There are **5** real multi-level chains in `docs/plans/` (e.g. `v1.49.0-dispatch-prior-art-a0b1` → `a0b` → `a0` → `v1.49.0-dispatch-prior-art-usage`; `v1.50.0-security-public-exposure-d1` → `d` → `v1.50.0-security-public-exposure`). Because intermediate nodes are themselves children and folded out, the spec must say whether grandchildren roll up to the top-level ancestor or only direct children count (and if intermediate nodes aren't in `by_stem`, grandchildren would see an "unknown parent" and leak as top-level rows!).
  - There is **1** real cross-release parent (`v1.44.2-multi-project-m1-registry-dispatch` → `v1.45.0-multi-project-records`). Specify whether cross-release children roll up into the parent's `children_total`/`children_landed` and which release's `k3dm_plan_child_docs` counts them.
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:72-75](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 72-75) — **Parent roll-up hides parent-level blockers (`intents need approval`, `spec not reviewed`, `waiting on`).** On `v1.51.0-cve-post-remediation-rescan-verification.md`, Change 2 sets `blocked_by` to `"children: 0 of 2 landed"` unconditionally when children are open, which drops `"spec not reviewed"` and `"intents need approval"` from `blocked_by`. Decide whether `"children: X of Y landed"` is prepended/appended to blockers or replaces them (note `M2` says *"the blockers follow the plan's Intent approved line"*).
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:72-75](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 72-75) and [k3dm-vectordb-metrics:545-552](../../bin/k3dm-vectordb-metrics#L545-L552) — **`dispatch_approval` and `verification` on rolled-up parents.**
  - When all children are `implemented`, parent `execution` becomes `"implemented"`, so `:549-550` sets `dispatch_approval="approved"` (if `unknown`), whereas when children are open Change 2 sets `dispatch_approval="n/a"`. Should an all-landed parent also be `n/a` (since a parent is never dispatched) or `approved`? And what if an open parent has `**Dispatch:** needed`?
  - When parent's own status is `READY`, its `verification` is `"n/a"`. Rolling `execution` up to `"implemented"` without also rolling up `verification` (e.g. `"live_verified"` if all children are `live_verified`, `"verified"` if all are `verified`/`live_verified`, else `"unknown"`) leaves the parent as `execution="implemented", verification="n/a"`, which falls into a blind spot on the dashboard stat tiles (see item 2).

---

### 2. Dashboard panel query and transformations

- **[blocker]** [k3dm-vectordb-metrics:426,556-557](../../bin/k3dm-vectordb-metrics#L426) and [grafana-dashboard-bugs.yaml:1961,2000,2048](../../scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml#L1961) — **`k3dm_plan_release_docs` counts will drift from `k3dm_plan_info` unless computed after roll-up.** Currently `counts[(release, order_label, execution, verification)]` is incremented during the first pass (`:426`), before parent roll-up. If parent roll-up mutates `p["execution"]` from `"ready"` to `"implemented"` afterward without rebuilding `counts`, panel 102 (*Not yet implemented*) will still count the 3a parent as not implemented, while panel 107 (*Plans*) shows it as `implemented`. Similarly, panel 103 (*Implemented, unverified*) filters `execution="implemented", verification="unknown"` and panel 104 (*Live-verified*) filters `verification="live_verified"` — so if rolled-up `verification` stays `"n/a"`, the 3a parent disappears from both tiles.
- **[nit]** [grafana-dashboard-bugs.yaml:2193-2483](../../scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml#L2193-L2483) — Panel 107 (*Plans*) itself does **not** filter out `execution="implemented"` rows, and all label values produced by Changes 1–5 (`execution="implemented"`, `approval="approved"|"pending"|"none"|"n/a"`, `dispatch_approval="n/a"|"approved"`, `blocked_by="children: ..."|"waiting on ..."|"-"`) render cleanly through the query's `label_replace` chain and field overrides. (Note: panel 107's description at `:2179` still says *"Spec approval comes from the plan Approval header"*, minor doc drift acceptable given What NOT to do.)

---

### 3. Spec approval, intent blocker, and Waiting on rules

- **[blocker]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:47,108-110,144,149](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 47) — **The real `v1.51.0-console-mac-test-runner.md` (and both its children) have NO `**Waiting on:**` header.** Checking all three M2 runner files in `docs/plans/` shows zero `**Waiting on:**` lines. Therefore, Change 5 cannot make M2 runner show *"waiting on captures"* on today's files, and because M2 runner has two open children, Change 2 will set its `blocked_by` to `children: 0 of 2 landed`. This directly contradicts the Recurrence table (`C4`), Test 8, and Acceptance E1/E2 intents.
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:76-79](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 76-79) and [k3dm-vectordb-metrics:312-313](../../bin/k3dm-vectordb-metrics#L312-L313) — **False positives on older approved plans.** `_plan_intent_approved` (`:313`) uses `$` anchored directly after `YYYY-MM-DD`: `r"(?m)^\*\*Intent approved:\*\*\s*[^,\n]+,\s*\d{4}-\d{2}-\d{2}\s*$"`. Across 184 plans with `**Intent approved:**`, 161 match and 23 fail — including **4 false positives** that *are* approved/delegated but carry trailing notes or omit the comma:
  - `v1.45.0-make-up-app-none.md`: `operator, 2026-11-20 ("approve rev 5 intents"; E1-E3 as listed 12:20)`
  - `v1.48.0-command-ledger-and-cluster-reconciliation.md`: `operator, 2026-12-02 ("Approved", on rev 8 intents and evidence intents E0-E5)`
  - `v1.45.0-multi-project-records.md`: `operator 2026-11-17 ("approved") — ...`
  - `v1.45.0-dispatch-stall-recovery.md`: `per part — this umbrella has no Acceptance of its own...`
  Under Change 3, these flip from `approved` to `pending` (and `v1.45.0-make-up-app-none` gets `intents need approval`). Relaxing `_plan_intent_approved` to allow optional trailing prose/parentheticals after the date (and optional comma, plus `re.IGNORECASE` to match `_plan_header`) fixes the first three without accepting `pending`.
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:80-81](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 80-81) — **Waiting on scope and cleaning edge cases.**
  - Specify that `**Waiting on:**` only adds a blocker when `dispatchable` is `True` (so landed/verified plans with stale `**Waiting on:** live check` or `operator decision` — e.g. 4 older verified plans plus `v1.51.0-remote-promote-3a-cloud-request-card.md` once rolled up — keep `blocked_by="-"`).
  - Specify case-insensitive header/value matching (`dispatch` vs `Dispatch`), stripping backticks/markdown like title cleaning (`_plan_clean(..., 80)` strips `"`, `\`, control chars, but not `` ` `` or `*`), and splitting on `— since` / `– since` / `- since` (or empty value after stripping → ignore).
  - Note: [k3dm-vectordb-metrics:286-287](../../bin/k3dm-vectordb-metrics#L286-L287) returns `"n/a"` for releases `< v1.43.2`; Change 3 should preserve that guard if checked inside `_plan_approval`.

---

### 4. Tests

- **[blocker]** [test_vectordb_bug_metrics.py:144-164](../../scripts/tests/bin/test_vectordb_bug_metrics.py#L144-L164) — **Existing test `test_plan_child_specs_fold_out_of_plan_rows` will break.** Lines 148–149 define `v1.58.0-umbrella-a.md` (`**Release:** v1.58.0 plan 1 part A of A/B (umbrella ...)`) and `v1.58.0-umbrella-2b.md` with **no** parent filename. Under Change 2 (*"A child naming an unknown parent stays its own row"*), if empty/unparsed parent stems are treated as unknown parents, both files will stay as their own rows and break `assert len(rows) == 3` and `k3dm_plan_child_docs ... 3`. Specify that `**Release:** ... plan N part` still folds unconditionally even when no parent filename is given (preserving existing behavior).
- **[blocker]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:108-110](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 108-110) — **Test 8 (`test_real_v151_plan_headers`) is self-contradictory.** Copying the real `v1.51.0` headers verbatim cannot satisfy the Recurrence table's M2 expectations (no `**Waiting on:**` header exists on M2), omits the two CVE children (whose presence changes CVE parent's `blocked_by` under Change 2), and uses relative Markdown links that fail Change 1's `docs/plans/` wording.
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:94-107](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 94-107) — **Pre-fix red / hollow-test risks:**
  - **Test 4** (`test_child_with_unknown_parent_keeps_its_row`) **passes on pre-fix** if written with `**Parent:**` (since pre-fix doesn't fold `**Parent:**` at all). Pair it with a `**Parent plan:**` unknown-parent case (red on pre-fix) and a known-parent positive control.
  - **Tests 6 & 7** (`N2`, `N3`) must initialize a scratch git repo with the release branch `k3d-manager-vX.Y.Z` (as in [test_vectordb_bug_metrics.py:284-289](../../scripts/tests/bin/test_vectordb_bug_metrics.py#L284-L289)); otherwise pre-fix emits `blocked_by="branch not cut"`, making `assert "ready on your go" not in row` pass trivially on pre-fix.
  - **Test 1** (`N1`) must include the referenced parent doc(s) in the fixture so children actually fold under Change 2's unknown-parent rule.
  - **Missing tests:** add tests for (a) `k3dm_plan_release_docs` reflecting rolled-up parent `execution`, (b) `**Parent:**` pointing to `docs/bugs/…` with sibling plan links not creating a cycle, (c) `**Waiting on:**` ignored on `LANDED`/`implemented` plans, and (d) relative-link `**Parent:**` without `docs/plans/`.

---

### 5. Contract readers, Files, What NOT to do, Acceptance intents

- **[blocker]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:144,149](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 144) — **Acceptance E1 and E2 intents promise output the spec cannot produce.** Both E1 and E2 say the M2 runner will show *"what it is waiting on"* / *"waiting on its captures"* on the real `v1.51.0` plans, while What NOT to do (`:115`) forbids editing any plan file and `v1.51.0-console-mac-test-runner.md` has no `**Waiting on:**` header. Either update E1/E2 to expect `children: 0 of 2 landed` (not `ready on your go`), or explicitly add `**Waiting on:**` to the M2 plan outside this PR and decide how `Waiting on` interacts with `children: X of Y landed`.
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:117-122](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 117-122) — **Contract readers is incomplete.** It lists only panel 107 reading `k3dm_plan_info`; it omits panels 101–105 reading `k3dm_plan_release_docs` (`execution`, `verification`), panel 106 (*Status lags dispatch*) reading `k3dm_plan_info{execution=~"proposed|ready|in_progress"}`, and `k3dm_plan_child_docs`.
- **[should-fix]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:132-138](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 132-138) — **`must_not` has no entry for C2 (parent roll-up / dispatch offer).** E1 runs *"mutants per must_not"*, so adding an `N4` (e.g. *"A parent plan whose children have all landed shows as ready or asks for a dispatch decision"*, red on pre-fix: test 2) ensures parent roll-up is covered by mutation testing.
- **[nit]** [2026-11-27-release-dashboard-counts-child-specs-as-plans.md:14,28-35,85-90](../../docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md) (line 14) — The top of the bug doc still lists Fix outline item 2 (canonical header spec check) and `**Operator scope decision:**` for part 3 (dependencies). Add a one-line note in `Fix spec (rev 1)` stating that `Depends on` is already implemented and canonical header enforcement is deferred/out of scope for rev 1.

---

**Files changed:** none (read-only review).

**Verdict:** not ready

