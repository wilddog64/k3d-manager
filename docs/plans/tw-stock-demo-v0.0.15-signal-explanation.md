# tw-stock-demo v0.0.15 — explain why the MA5 signal reads what it reads (TAIEX share dashboard)

**Status:** SPEC rev 1 — 2026-12-04; Neon spec review next, then intents, then dispatch
**Source:** operator, 2026-12-04, after panel 3 showed 整理 on TAIEX: "that two words can't make people understand what happen and why"
**Approval:** operator, 2026-12-04 — design choices: "1. looks good but need to be Chinese (short but precise) 2. go with A but need to consider mobile device as well 3. yes 4. let's share dashboard for now"
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.15` cut from `main` (v0.0.14 merge `0f22a5e7`)
**Risk:** medium (panel 3 changes type; two SQL queries; friends read the wording as advice)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.

## Intent lines (for the operator)

- **I1 (offline):** "Proves before release that the explanation's every number, date and word is computed exactly as
  defined, for all five situations, checked by a second implementation written separately."
- **I2 (live):** "Shows on the friend's link, on a phone and on a desktop, why today's MA5 signal reads what it reads,
  fully visible without scrolling inside the panel, and matching a recomputation from the stored data."

## Why

Panel 3 shows one word. On 2026-12-04 it read 整理 and a reader could not tell why: the close (40,963.46) was below
MA5 (41,383.63), but MA5 still rose (from 41,052.55) because today's close replaced the lower 11-27 close (39,308.08) in
the 5-day window. 整理 also covers two situations that behave differently, so each gets its own label and its own
scorecard row.

## Context (inlined; the worker cannot read other specs)

**Data.** `index_bar` holds the TAIEX rows (`code = 'TAIEX'`). `close` is present on every row (`numeric`, 2 decimals).
Order by `trade_date` and number rows `n = 1, 2, …`.

**The share dashboard** is `dashboards/tw-stock-taiex.json` (uid `tw-stock-taiex`), shared as a Grafana **public
dashboard**, so it must have no template variables (public mode does not substitute them; seen live 2026-12-04:
`syntax error at or near "$"`). Time range `now-6M`; panels 3–5 compute over all stored rows (no `$__timeFilter`).
Panels after v0.0.14:
- 1 K-line `{0, 0, 24, 9}`; 2 turnover `{0, 9, 24, 6}`;
- 3 `均線趨勢 MA5 (加權指數)` **stat** `{0, 15, 8, 11}`, one value `signal` (偏多/偏空/整理/資料不足);
- 4 `近10個交易日` table `{8, 15, 16, 11}`;
- 5 `多空訊號與過去準確率 (加權指數) — 僅供參考` table `{0, 26, 24, 10}`, columns `signal`, `reading`, `bull_rate`,
  `bear_rate`; rows 合計 then six signals. Its `reading` column uses `custom.cellOptions` `color-background`, value
  mappings and a transparent threshold so unmapped text gets no colour. Copy that pattern.

**Panel 5's existing rules (unchanged):** per side, a rate shows as `'<pct>% (n=<count>)'` only with count ≥ 30,
otherwise `'樣本不足 (n=<count>)'`; `pct = round(100.0 * hits / n)` (`numeric`, halves away from zero); the newest row is
never counted; an unchanged next close is a miss for both sides. The 合計 row's `bull_rate` is
`'上漲日 <pct>% (n=N)'` over all rows that have a next row.

**Grafana 12.4.15 (deployed on the hub).** The table field config has `custom.wrapText`, `custom.width` and
`custom.cellOptions`; the panel options have `showHeader` (source at tag `v12.4.15`:
`packages/grafana-schema/src/common/common.gen.ts`, `TableFieldOptions` and `TableOptions`; read 2026-12-04). On a
narrow screen Grafana stacks every panel at full width, keeping each panel's height (`gridPos.h`).

## Definitions (shared by panels 3 and 5)

For each row with n ≥ 6:
- `ma5` = `avg(close)` over the row and the 4 before it; `ma5_prev` = the previous row's `ma5`;
- `out_close`, `out_date` = the close and date of the row 5 before (n − 5): the close that left the window.
  Identity: `ma5 − ma5_prev = (close − out_close) / 5`, so MA5 rises exactly when `close > out_close`.
- **price** = 上 when close > ma5, 下 when close < ma5, 平 when equal (unrounded `numeric`).
- **trend** = 升 when ma5 > ma5_prev, 降 when ma5 < ma5_prev, 平 when equal.
- **case**:

| price | trend | case | panel 3 label (colour) |
|---|---|---|---|
| 上 | 升 | 偏多 | 偏多 (red) |
| 下 | 降 | 偏空 | 偏空 (green) |
| 下 | 升 | 回檔 | 整理（回檔） (gray) |
| 上 | 降 | 反彈 | 整理（反彈） (gray) |
| any 平 | | 不明 | 整理 (gray) |

Rows with n < 6 have no case (資料不足). 偏多 and 偏空 are exactly panel 3's current rule; only the 整理 split is new.

**Numbers in text:** `to_char(round(x), 'FM999,999,990')` (thousands separator, no decimals). When two numbers in the
same line round to the same integer but are not equal, both are shown with 2 decimals (`'FM999,999,990.00'`), so a
line never says "41,053→41,053 上升". Dates are `M/D` without leading zeros (`11/27`).

## Change

### 1. Panel 3 becomes a short explanation table (layout A, mobile first)

- `type: "table"`, same id, title and datasource. `gridPos {x 0, y 15, w 10, h 11}`. Panel 4 becomes
  `{x 10, y 15, w 14, h 11}` (nothing else in panel 4 changes).
- Options: `showHeader: false`; no footer, no filtering.
- Columns `item` and `text`. `item`: `custom.width: 56`. `text`: `custom.wrapText: true`, `custom.cellOptions`
  `color-background`, value mappings 偏多 red, 偏空 green, 整理（回檔）/整理（反彈）/整理 gray, 資料不足 transparent, and a
  transparent threshold so the explanation lines get no colour.
- `description` (hover), exactly:
  `5日均線訊號：收盤在均線上且均線上升為偏多，收盤在均線下且均線下降為偏空，其餘為整理。均線升降只看今天收盤與5天前移出的收盤誰高。過去統計不代表未來；僅供示範，非投資建議。`
- **Query output: exactly 5 rows, in this order** (explicit sort key, not returned):

| item | text (n ≥ 6) |
|---|---|
| `訊號` | the panel 3 label from the case table |
| `價格` | 上: `收盤 <close> 高於均線 <ma5>，轉強`; 下: `收盤 <close> 低於均線 <ma5>，轉弱`; 平: `收盤 <close> 等於均線 <ma5>` |
| `均線` | 升: `<ma5_prev>→<ma5> 上升：今收 <close> 高於移出的 <out_date> 收盤 <out_close>`; 降: same with `下降` and `低於`; 平: `<ma5_prev>→<ma5> 持平：今收 <close> 等於移出的 <out_date> 收盤 <out_close>` |
| `原因` | 偏多 `價格與均線都向上`; 偏空 `價格與均線都向下`; 回檔 `價格轉弱但均線仍上升，方向不一致`; 反彈 `價格轉強但均線仍下降，方向不一致`; 不明 `價格或均線持平，方向不明` |
| `過去` | with M = past days of today's case and M ≥ 30: `同樣情況 <M> 次，隔日上漲 <p>%（全部 <b>%）`; M < 30: `同樣情況 <M> 次，樣本不足（需 30 次）` |

  - The 均線 line's rounding pairs are (`ma5_prev`, `ma5`), and (`close`, `out_close`); the 價格 line's pair is
    (`close`, `ma5`).
  - **過去:** counted over rows with n ≥ 6 that have a next row (the newest row is never counted). `p` = share whose
    next close is greater; `b` = panel 5's 合計 baseline percentage (all rows with a next row). Rounding as panel 5.
  - **n < 6 (including zero rows):** `訊號` `資料不足`, and the other four rows `需至少 6 個交易日`.
- **Today's real case, 2026-12-04**, is the literal hand case below; it must render exactly:
  `訊號 整理（回檔）` / `價格 收盤 40,963 低於均線 41,384，轉弱` /
  `均線 41,053→41,384 上升：今收 40,963 高於移出的 11/27 收盤 39,308` /
  `原因 價格轉弱但均線仍上升，方向不一致` / `過去 同樣情況 0 次，樣本不足（需 30 次）`.

### 2. Panel 5 gets two rows for the 整理 cases

- After the six signal rows, add `整理（回檔）` then `整理（反彈）` (9 rows in all). `gridPos` h 10 → 12 (`{0, 26, 24, 12}`).
- `reading`: `今日` when today's case matches the row, otherwise `—` (no colour: unmapped, transparent threshold).
- `bull_rate`: `隔日上漲 <pct>% (n=<M>)`, `bear_rate`: `隔日下跌 <pct>% (n=<M>)`, over the past days of that case
  (definition above; down = next close lower); both `樣本不足 (n=<M>)` when M < 30.
- The 合計 row's `<a> 多 / <b> 空 / <c> 中性` still counts only the six signals. Rows 1–7 are unchanged.
- The 回檔 row's M and up% equal panel 3's 過去 line on a 回檔 day (the same definition, two queries).
- `description` gains one sentence before `Past statistics`: `整理（回檔）＝收盤在均線下但均線仍上升；整理（反彈）＝收盤在均線上但均線仍下降。`
- Dashboard `description`: `TAIEX daily K-line, turnover, an MA5 trend signal with its reasons, and six signals with past hit rates. Delayed data; demo, not investment advice.`

### 3. Tests

- **`tests/test_sql.py`:**
  - **Reference:** extend the existing `Decimal` reference (written from the definitions above, never from the SQL)
    with `ma5_prev`, `out_close`, `out_date`, the case, the 5 panel 3 lines with the rounding-pair rule, and the two new
    panel 5 rows. Compare every cell of panels 3 and 5 against it, on the existing main fixture and on every hand case,
    as owner and as `grafana_ro`.
  - **Replace** the existing panel 3 assertions (`n5`, `n6`, `bearish`, `flat`, `lag1`, now around `:610-619`) with
    literal 5-row expectations on the same data, keeping each case: n = 5 (資料不足), 偏多, 偏空, flat (不明, all equal),
    lag (不明, close below MA5 and MA5 flat).
  - **New hand cases**, each a literal expectation and a reference comparison:
    - `today`: the seven real closes 2026-11-26…12-04 (`39151.81, 39308.08, 41119.55, 41540.04, 41252.01, 42043.09,
      40963.46`; high = low = close): the exact 5 rows above.
    - `rebound`: a case 反彈 newest row, literal 5 rows.
    - `rounding`: a newest row where `ma5_prev` and `ma5` differ by less than 0.5 and round to the same integer: the
      均線 line shows both with 2 decimals.
    - `samples`: a fixture where today's case has ≥ 30 past days (percentage shown, and equal to panel 5's row for that
      case) and a prefix where it has 29 (`樣本不足`).
    - zero rows: panel 3 gives 5 rows (`資料不足` + four `需至少 6 個交易日`); panel 5 gives 9 rows, the new two
      `—` / `樣本不足 (n=0)`.
- **`tests/test_assets.py`:**
  - share contract (`:326-372`): new gridPos for 3, 4, 5; `_disjoint`; ids `[1, 2, 3, 4, 5]`; positions kept; the new
    dashboard description.
  - panel 3 contract (new test): `type: "table"`, `showHeader: false`, the description, the `item` width, the `text`
    `wrapText`, cellOptions, mappings and threshold; its SQL reads only `index_bar`, has no `$`.
  - panel 5 contract (`:386-...`): new gridPos and description; the rest unchanged.
  - `預測` appears nowhere in `tw-stock-taiex.json`.

### 4. Docs

- `CHANGELOG.md`: `## v0.0.15 (unreleased)` line.
- `docs/data-model.md` share section (`:80`): panel 3 row describes the 5-line explanation and the case table; panel 5
  row mentions the two 整理 rows.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex.json` | panel 3 → table + SQL; panel 4 gridPos; panel 5 rows, gridPos, description; dashboard description |
| `tests/test_sql.py` | reference extension; panel 3 assertions replaced; new hand cases |
| `tests/test_assets.py` | share contract; new panel 3 contract; panel 5 contract updates |
| `CHANGELOG.md`, `docs/data-model.md` | as above |

## What NOT to do

- Do not touch `dashboards/tw-stock-demo.json` (operator: share dashboard only for now), the echarts scripts, panels
  1–2, panel 4's SQL or columns, `sql/`, `stockdemo/` or `deploy/`.
- Do not add a dashboard variable, `$__timeFilter`, or any table other than `index_bar`.
- Do not use `預測`, `買`, `賣` or any wording that claims a forecast or gives advice. Do not show a rate from fewer
  than 30 days. Do not lengthen the five lines beyond the templates above.
- Do not change panel 5's six existing signal rows or the 合計 row.
- Do not edit the frozen run spec; report any needed change to an unlisted file. Do not commit.

## Contract readers

- **`tw-stock-taiex.json` panels 3–5 and description.** Writer: this change. Readers:
  - Grafana public dashboard (server-side queries as `grafana_ro` through `tw-stock-pg`);
  - `tests/test_assets.py:326-372` (ids, gridPos at `:339`, description, positions) and `:386-...` (panel 5 gridPos at
    `:390`, description);
  - `tests/test_sql.py:376` (reads panels 3, 4, 5 by id) and the panel 3 assertions at `:610-619` (replaced);
  - `kustomization.yaml` dashboard ConfigMap (whole file, no change); `docs/data-model.md:80`.
- **Read-only role:** `index_bar` is already granted to `grafana_ro`; no grant change.
- **Hub pin:** `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` in k3d-manager (full 40-hex, per
  `scripts/tests/plugins/argocd_tw_stock_demo.bats:11`). After merge Claude bumps it; the operator runs `make hub-deploy`.

## Acceptance

```yaml
must:
  - id: M1
    text: Panel 3 is a header-less table at {0,15,10,11} returning exactly 5 rows (訊號, 價格, 均線, 原因, 過去) whose text follows the templates for all five cases and for n < 6; panel 4 moves to {10,15,14,11} with nothing else changed; panel 5 has 9 rows at {0,26,24,12}; descriptions updated; no overlap; panels 1-2 and panel 4's SQL byte-identical to v0.0.14.
  - id: M2
    text: Every cell of panels 3 and 5 equals the separately written Decimal reference on the main fixture and every hand case, as owner and as grafana_ro, including the 2026-12-04 real case rendering exactly the five literal lines in this spec.
  - id: M3
    text: On a phone (402 px) and a desktop (1400 px) the public share shows panel 3's five lines fully, wrapped, with no clipped or scrolled text inside the panel, and panel 5's nine rows.
must_not:
  - id: N1
    text: The 均線 line never names a rising MA5 with a moved-out close higher than today's, or a falling one with a lower; the direction word always agrees with close versus out_close.   # red on a mutant taking out_close from lag(close, 4)
  - id: N2
    text: A 過去 line or a 整理 row never shows a percentage from fewer than 30 days.   # red on a mutant with threshold 0
  - id: N3
    text: The newest row is never counted in 過去 or in the 整理 rows.   # red on a mutant counting it
  - id: N4
    text: Two different numbers in one line never display as the same integer.   # red on a mutant dropping the 2-decimal fallback (rounding hand case)
  - id: N5
    text: The share dashboard never reads a variable, $__timeFilter or a table other than index_bar, and never contains 預測.   # red on a mutant adding $__timeFilter(trade_date), and on one adding 預測 to the description
  - id: N6
    text: 整理（回檔） is never shown when price is above MA5, nor 整理（反彈） when below.   # red on a mutant swapping the two case conditions
interface:
  - panel 3 output columns item, text (5 rows); panel 5 output columns unchanged (signal, reading, bull_rate, bear_rate), 9 rows
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4, N5, N6]
    command: Claude runs make test-all (Docker test-sql) outside the sandbox on the task branch; the N1-N6 mutants each proven applied and red; Claude's own independent implementation (Fraction-exact, written separately from the worker's reference) matches panels 3 and 5 cell for cell on the main fixture and every hand case
    intent: "Proves before release that the explanation's every number, date and word is computed exactly as defined, for all five situations, checked by a second implementation written separately."
  - id: E2
    kind: live
    proves: [M1, M3]
    command: after merge, pin bump and hub-deploy, Claude renders the public share at 402 px and 1400 px (Playwright screenshots, 0 page errors), checks panel 3's text cells have scrollHeight <= clientHeight and the panel has no inner scrollbar, reads all TAIEX rows read-only as grafana_ro and its independent implementation reproduces panel 3's five lines and panel 5's two new rows; the operator checks the phone view, pass or fail
    intent: "Shows on the friend's link, on a phone and on a desktop, why today's MA5 signal reads what it reads, fully visible without scrolling inside the panel, and matching a recomputation from the stored data."
```

## Worker environment

No network and no Docker; `psql`, `pg_ctl` and `initdb` may be missing, and then `tests/test_sql.py` skips. Worker
gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`, plus running each new hand case
through the reference standalone. Claude's verify and land gate is `make test-all` with Docker `test-sql`, outside the
sandbox.
