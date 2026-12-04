# tw-stock-demo v0.0.16 — child A: PR #18 review fixes (test contracts)

**Status:** LIVE-VERIFIED — tw-stock-demo PR #18 merge `dc2bbfc0` via deploy/hub `17d10f44`: Claude E2 at 402/1400 px and operator phone check ("Pass"), 2026-12-04
**Parent:** `docs/plans/tw-stock-demo-v0.0.16-pr17-review-followups.md` (rev 2); follows `tsd-v0016-review-followups` (landed `2424c03`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Approved" (parent I1-I2, E1-E2). These fixes make the landed tests meet the parent's approved lines (Change §3, M3); no new intent.
**Source:** blind Neon review of PR #18 (`tsd-pr18-neon-review`), NEEDS FIXES, 2 medium findings and 2 nits, all test-only; all four checked by Claude against `2424c03` and confirmed. Finding 1.1 is a regression that Claude's verify missed.
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.16` (head `2424c03`)
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (tests only)

## Context (inlined; the worker cannot read the parent)

`dashboards/tw-stock-taiex.json` is a Grafana public dashboard. Panel 3 (id 3) is a table with exactly two
`fieldConfig.overrides`, both `byName`: `item` with one property `{"id": "custom.width", "value": 56}`, and `text`
with four properties in this order: `custom.wrapText` true, `custom.cellOptions` `{"type": "color-background"}`,
`mappings` (one-element list), `thresholds`. Its SQL reads only `index_bar`. Panel 5 (id 5) has exactly four overrides,
all `byName`: `signal`, `bull_rate`, `bear_rate` each with only a `displayName`; `reading` with `displayName`,
`custom.cellOptions`, `mappings`, `thresholds`. Grafana applies every override in the list, so a duplicate override for
the same column (or a duplicate property id) changes the rendered table even though a dict keyed by column name hides
it. The dashboard itself is correct and must not change.

## Changes

1. **`tests/test_assets.py` `test_taiex_explanation_panel_contract` (`:414-435`):**
   - assert `len(p["fieldConfig"]["overrides"]) == 2` before building the dict;
   - replace the item checks (`:421-422`) with `assert overrides["item"] == [{"id": "custom.width", "value": 56}]`;
   - assert `len(overrides["text"]) == 4` (keep the four exact element checks);
   - restore `assert "FROM index_bar" in sql` (removed in `2424c03`; it was at `1016f1e:tests/test_assets.py:423`).
2. **`tests/test_assets.py` `test_taiex_scorecard_panel_contract` (`:385-411`):**
   - assert `len(p["fieldConfig"]["overrides"]) == 4` before building the dict;
   - assert no override has a duplicate property id: `all(len(o["properties"]) == len({x["id"] for x in
     o["properties"]}) for o in p["fieldConfig"]["overrides"])`;
   - remove the redundant `>=` check at `:401` (the exact set check at `:398` covers it).
3. **`tests/test_sql.py` (`:296-298`), nit:** the `round_rebound_three_decimals` property asserts also check `c > ma`
   and `_ma5_round(c) != _ma5_round(out)`.
4. **`tests/test_sql.py` `compare_scorecard` (`:888`), nit:** the assertion message names both outputs:
   `f"{case_name}: expected {expected!r}, owner {actual!r}, grafana_ro {reader!r}"`.

## Files

| File | Change |
|---|---|
| `tests/test_assets.py` | 1, 2 |
| `tests/test_sql.py` | 3, 4 |

## What NOT to do

- Do not change `dashboards/`, `CHANGELOG.md`, `docs/` or any production file; do not weaken or delete any other
  assertion.
- Do not edit the frozen run spec; report a needed change to an unlisted file. Do not commit.

## Acceptance

```yaml
must:
  - id: M1
    text: The panel 3 contract asserts exactly two overrides, the exact item property list, four text properties, and that its SQL reads FROM index_bar; the panel 5 contract asserts exactly four overrides and no duplicate property id.
  - id: M2
    text: make test-all (Docker test-sql) is green on the unchanged 2424c03 dashboard.
must_not:
  - id: N1
    text: The panel 3 contract never passes when its SQL stops reading index_bar.   # red on a mutant replacing FROM index_bar with FROM secret_table in panel 3 (passes 2424c03's test_assets)
  - id: N2
    text: The panel 3 contract never passes an extra property or override.   # red on mutants appending {"id":"custom.width","value":200} to text, a second custom.width to item, and a third override {"matcher":{"id":"byRegexp","options":"item"},...} (each passes 2424c03)
  - id: N3
    text: The panel 5 contract never passes a duplicate override or duplicate property.   # red on mutants prepending a byName bull_rate override with custom.width 150, and appending a second displayName to signal (each passes 2424c03)
interface:
  - tests/test_assets.py test_taiex_explanation_panel_contract, test_taiex_scorecard_panel_contract
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: make test-all (pyflakes 3.2.0, Docker test-sql) by Claude on the task branch; each mutant proven applied, red under the new tests and green under 2424c03's
    intent: "Proves before release that the explanation and signal-table tests now fail on any extra, duplicate or wrong setting and on a query that stops reading the stored index rows."
```

## Worker environment

No network and no Docker; `tests/test_sql.py` skips its database part. Worker gate: `make lint && REQUIRE_PROMTOOL=1
REQUIRE_NODE=1 python3 -m pytest -q -rs tests` (pyflakes may be missing; then run the pytest part and say so).
