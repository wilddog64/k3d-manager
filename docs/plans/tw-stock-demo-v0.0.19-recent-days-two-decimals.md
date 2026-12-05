# tw-stock-demo v0.0.19 — 近10個交易日 Close and MA5 always show two decimals

**Status:** SPEC — rev 1, 2026-12-05; Fable blind review next; intents await operator approval
**Source:** `docs/tw-stock-demo/bugs/2026-12-05-tw-stock-demo-taiex-recent-days-drops-trailing-zero.md`
**Operator decision (2026-12-05):** "go ahead to open P3 bug for trailing zero, and have Fable review it. after dispatch to Luna"
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, new branch `v0.0.19` from `main` @ `16d20fe1`
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (two override properties and their test assert)

## Context (inlined)

`dashboards/tw-stock-taiex.json` panel 4 is the table "近10個交易日". Its `fieldConfig.overrides` give `close` and `ma5`
the properties `displayName`, `decimals: 2`, `unit: locale` and `custom.minWidth: 86`, in that order. Grafana 12.4.15's
`locale` formatter (`packages/grafana-data/src/valueFormats/valueFormats.ts:174-179` at tag `v12.4.15`) calls
`toLocaleString(undefined, { maximumFractionDigits: decimals })`: no minimum, so `40474.30` shows as `40,474.3`
(live capture 2026-12-04T21:25Z). A field with no unit uses the default `toFixedUnit('')` formatter, which calls
`toFixed(decimals)` and always shows two decimals, without a thousands separator. The main dashboard's 均線趨勢 (MA20)
table (`dashboards/tw-stock-demo.json` panel 10) already does this for Close/MA20 (`decimals: 2`, no unit) and shows
`40963.46`. Only `currency:financial:<symbol>` would keep the separator and force two decimals, and it needs a currency
symbol, which an index value does not have.

Column widths: the phone-fit test (`tests/test_assets.py:394`, `test_tables_fit_phone_or_freeze_first_column`) reads
`custom.width` / `custom.minWidth`, not the cell text, and `minWidth` stays 86. Without the separator the text is
one character shorter, so nothing can newly clip.

## Change

1. `dashboards/tw-stock-taiex.json` panel 4: remove the property `{"id": "unit", "value": "locale"}` from the `close`
   override and from the `ma5` override. Keep the other properties and their order. Nothing else in either dashboard
   changes (main panel 2's `unit: locale` stays: it shows whole numbers, which `locale` formats correctly).
2. `tests/test_assets.py`, `test_taiex_recent_trading_days_field_config` (`:378-392`): the `close` and `ma5` entries of
   `expected` (`:384-385`) drop the same property. Add, in the same test, `assert "unit" not in json.dumps(panel["fieldConfig"])`
   so no unit can come back on this table.
3. `CHANGELOG.md`: new `## v0.0.19 (unreleased)` at the top: "近10個交易日 shows Close and MA5 with two decimals
   (40474.30, not 40,474.3), like the main dashboard's MA20 table."

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex.json` | 1 |
| `tests/test_assets.py` | 2 |
| `CHANGELOG.md` | 3 |

## What NOT to do

- Do not change any other panel, override, width, query or the main dashboard. Do not add a currency or custom unit.
- Do not weaken or delete any other assertion. Do not edit the frozen run spec. Do not commit.

## Contract readers

Panel 4's `close` / `ma5` overrides are read by `tests/test_assets.py:378-392` (exact `fieldConfig`) and `:394`
(phone fit, widths only). `docs/data-model.md:81` describes panel 4 without a number format, so it does not change;
`:61` mentions `locale` for main panel 2 (Institutional net flows), which keeps its unit. The hub reads the dashboard through the ArgoCD pin (k3d-manager
`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`, bumped after merge).

## Acceptance

```yaml
must:
  - id: M1
    text: TAIEX panel 4's close and ma5 overrides carry decimals 2 and no unit; every other property, panel and the main dashboard are unchanged from 16d20fe1.
  - id: M2
    text: make test-all (pyflakes 3.2.0, Docker test-sql) is green.
must_not:
  - id: N1
    text: The 近10個交易日 table's Close or MA5 can drop a trailing zero (a unit on its fieldConfig).   # red on 16d20fe1 (unit locale) under the new test
interface:
  - dashboards/tw-stock-taiex.json panel 4 fieldConfig
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1]
    command: make test-all by Claude on the task branch; 16d20fe1's dashboard under the new test (red); a dashboard diff against 16d20fe1 shows only the two removed unit properties; mutant - put unit locale back on ma5 only (red)
    intent: "Proves before release that the 近10個交易日 table will show Close and MA5 with two decimals and that nothing else on either dashboard changed."
  - id: E2
    kind: live
    proves: [M1]
    command: after merge, pin bump and hub-deploy, Claude reads the TAIEX share with Playwright at 402 and 1400 px (every Close/MA5 cell has two decimals) and the ConfigMap's panel 4 overrides; the operator's verdict on the share
    intent: "Shows on the live TAIEX page that every Close and MA5 value has two decimals, on phone and desktop width."
```

## Worker environment

No network and no Docker. Worker gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`
(pyflakes may be missing; then run the pytest part and say so).
