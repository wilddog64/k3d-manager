# tw-stock-demo v0.0.17 — child A: PR #19 review fixes (test contracts, one doc line)

**Status:** LANDED — tw-stock-demo@040b1f47 (land 2026-12-04, Claude verified: test-all green, 4 mutants red under new tests and green under 0795ab37's)
**Parent:** `docs/plans/tw-stock-demo-v0.0.17-phone-width-tables.md` (rev 2); follows `tsd-v0017-phone-tables` (landed `0795ab37`)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Approved" (parent E1-E2). These fixes make the landed tests and docs meet the parent's approved lines (Change §6, §7, M4); no new intent.
**Source:** blind Neon review of PR #19 (`tsd-pr19-neon-review`), NEEDS FIXES, 1 medium and 2 nits, all checked by Claude against `0795ab37` and confirmed; finding 1 is a spec item the worker dropped and Claude's verify missed.
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.17` (head `0795ab37`)
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (tests and one doc line)

## Context (inlined; the worker cannot read the parent)

`dashboards/tw-stock-demo.json` panel 10 (`均線趨勢 (MA20)`, a table) has `"options": {"showHeader": true,
"frozenColumns": {"left": 1}}`, the same as `dashboards/tw-stock-taiex.json` panel 4. The parent spec required an exact
assert on panel 10's `options`; only panel 4's exists (`tests/test_assets.py:390`). The dashboards are correct and must
not change.

`test_tables_fit_phone_or_freeze_first_column` (`tests/test_assets.py:395-418`) mirrors Grafana's column widths. Every
table override on both dashboards uses the `byName` matcher. In Python `True == 1` and `isinstance(True, int)`, so JSON
`true` currently passes where the test means the number 1 or a pixel width.

## Changes

1. **`tests/test_assets.py` `test_dashboard_v009_trend`:** directly after the `table["gridPos"]` assert (`:314`) add
   `assert table["options"]=={"showHeader":True,"frozenColumns":{"left":1}}`.
2. **`tests/test_assets.py` `test_tables_fit_phone_or_freeze_first_column`:**
   - assert every override in the panel uses `{"id": "byName", ...}` as its matcher id (before building `actual_names`);
   - build `by_name` only from `byName` overrides;
   - the frozen check becomes: `left = panel.get("options", {}).get("frozenColumns", {}).get("left")`;
     `frozen = type(left) is int and left == 1`;
   - the first-column width check rejects booleans: `isinstance(first, (int, float)) and not isinstance(first, bool)
     and 0 < first <= 176`;
   - add the missing second blank line before `def _walk_dicts` (`:420`).
3. **`docs/data-model.md:81`:** `| 4 | Ten latest stored trading days with MA5 readings; dates as MM/DD; the date stays
   in view on a phone |`.

## Files

| File | Change |
|---|---|
| `tests/test_assets.py` | 1, 2 |
| `docs/data-model.md` | 3 |

## What NOT to do

- Do not change `dashboards/`, `tests/test_sql.py`, `CHANGELOG.md` or any production file; do not weaken or delete
  any other assertion.
- Do not edit the frozen run spec; report a needed change to an unlisted file. Do not commit.

## Acceptance

```yaml
must:
  - id: M1
    text: test_dashboard_v009_trend asserts panel 10's exact options; the phone-fit test reads only byName overrides, requires every table override to be byName, and accepts only the integer 1 for frozenColumns.left and a non-boolean number for the first-column width.
  - id: M2
    text: make test-all (pyflakes 3.2.0, Docker test-sql) is green on the unchanged 0795ab37 dashboards.
must_not:
  - id: N1
    text: The MA20 table contract never passes changed options.   # red on mutants setting panel 10 options to {"showHeader": false, "frozenColumns": {"left": 1}} and to {"showHeader": true, "frozenColumns": {"left": 1}, "extra": 1} (each passes 0795ab37's test_assets)
  - id: N2
    text: The phone-fit test never passes a boolean freeze or width, or a non-byName override.   # red on a mutant setting panel 10 frozenColumns.left to true and its code custom.width to true, and on a mutant appending a byRegexp override for "code" with only a displayName to Valuation, which hides the byName width from the current dict (each passes 0795ab37's fit test)
interface:
  - tests/test_assets.py test_dashboard_v009_trend, test_tables_fit_phone_or_freeze_first_column
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    command: make test-all (pyflakes 3.2.0, Docker test-sql) by Claude on the task branch; each mutant proven applied, red under the new tests and green under 0795ab37's
    intent: "Proves before release that the MA20 table test now fails on any change to its settings, and that the phone-fit test cannot be fooled by a true/false value or a differently matched override."
```

## Worker environment

No network and no Docker; `tests/test_sql.py` skips its database part. Worker gate: `make lint && REQUIRE_PROMTOOL=1
REQUIRE_NODE=1 python3 -m pytest -q -rs tests` (pyflakes may be missing; then run the pytest part and say so).
