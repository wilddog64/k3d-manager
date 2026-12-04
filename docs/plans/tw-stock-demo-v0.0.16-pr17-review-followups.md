# tw-stock-demo v0.0.16 — PR #17 review follow-ups (stub)

**Status:** STUB — 2026-12-04, from the operator's decision to merge v0.0.15 and defer the review findings
**Source:** [`docs/issues/2026-12-04-tw-stock-demo-pr17-neon-review.md`](../issues/2026-12-04-tw-stock-demo-pr17-neon-review.md) findings 1–5

Scope to spec: strengthen the panel 3 contract test (values, matchers, table list); hoist panel 3's rounding pairs into
one `fmt` CTE and add the missing rounding hand case; compare panel 5 as grafana_ro on every hand case; literal panel 5
rows 8–9 on the samples cases; explicit ROUND_HALF_UP in `_ma5_pair`. Needs Acceptance, intents and a Neon spec review
before dispatch.

**Also (Claude E2 live, 2026-12-04):** at 402 px panel 5's rate columns are cut off and need a sideways scroll inside the
panel (table 600 px wide in a 352 px panel), the same on v0.0.14. Consider a phone-friendly layout (shorter rate text,
narrower columns, or rates on their own line).
