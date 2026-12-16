# Fable blind review — plans table fix spec rev 1 (2026-12-16)

Spec: `docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md` (Fix spec rev 1). Verdict: **not ready**.
Measured on the real `docs/plans/`: 519 files, 502 rows, 17 folded today; the spec adds 99 child candidates (87 `Parent:`, 1 `Parents:`, 11 "child of"), 38 parents.

| # | Severity | Finding | Fix |
|---|---|---|---|
| B1 | blocker | Real `**Parent:**` lines name several plan files (siblings, callers, "split from") or a `docs/bugs/` parent; read literally, rows vanish or fold under siblings (hermes-repair-offers a/b, node-tunnel-fault-drill a/b, alert-intake child a, slack-agent-dispatch a1/a2, cloud-bridge 0c) | parent = first path token only (all for `Parents:`), basename-matched to scanned plans, never self; bug-doc or unresolved → keeps its row; cycle guard; must_not "no file is neither a row nor a counted child" |
| B2 | blocker | 9 children name a parent that is itself a child; nesting undefined | roll up to the top-most non-child ancestor; middle nodes no row; test |
| B3 | blocker (operator) | "all children landed ⇒ parent done" gives false done: 8 parents flip today (host-control-plane split parent, multi-project-records with unwritten parts) | operator question; also state verification value, never downgrade implemented/cancelled/deferred parents, exclude cancelled children, no-Status children |
| B4 | blocker | M2 runner files have no `Waiting on:` line: after the fix it shows "0 of 2 landed", not "waiting on captures"; intents E1/E2 false; test 8 has no expected values; `captures` not a Waiting-on word | reword intents; per-row expected values; list word |
| B5 | blocker | "needs your decision" is `dispatch_approval="unknown"`, untouched by changes 4/5 | set `dispatch_approval` (`n/a`) under a non-dispatch blocker; assert in tests 5-7 |
| S1 | should-fix | blocker order between children / spec stage / intents / Waiting on | state order and combination |
| S2 | should-fix (operator) | folding hides children, which are the real dispatch units, and their ledger state (panel joins `k3dm_dispatch_plan_state` on plan) | show the next child and its state in the parent's `blocked_by`, or accept the loss |
| S3 | should-fix | `k3dm_plan_release_docs` counted before roll-up (`:426`) | count after |
| S4 | should-fix | strict `_plan_intent_approved` gives false "pending" on 4 real approved lines | pending only for `pending`/`(pending)`/`no`; approved when dated; else Approval |
| S5 | should-fix | headers matched anywhere; body templates exist | header block only (before first `## `) |
| S6 | should-fix | Waiting-on only for dispatchable rows; `operator decision` exempt like `dispatch`?; cut at first ` — ` | state |
| S7 | should-fix | tests 6/7 pass with the bug in a bare tmp_path (`branch not cut`) | git-init fixture |
| S8 | should-fix | missing tests: multi-path Parent, bug-doc parent, cycle, grandchild, cross-release child, two Parents, `plan N part` child, release-docs count, cancelled child | add |
| S9 | should-fix | `Parent plan:` is folded unconditionally today; "as today" is wrong | pick one |
| S10 | should-fix | contract readers missing Status-lags stat, release-docs stats, child-docs, `codex-dispatch land` as Status writer | add |
| S11 | should-fix | panel description (dashboard `:2179`) becomes false | allow description-only edit |
| S12 | should-fix | Acceptance lacks `interface` | add |
| nits | | line refs; `spec review` not a Waiting-on word; Prior art missed the 2026-11-19 doc; outline items 2-3 silently dropped; risk understated | |
