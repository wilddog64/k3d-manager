# tw-stock-demo v0.0.15 — explain why the MA5 signal reads what it reads

**Status:** STUB — design proposed 2026-12-04; waiting on the operator's choice of wording and layout, then full spec, Neon review, intents
**Source:** operator, 2026-12-04, after panel 3 showed 整理 on TAIEX: "that two words can't make people understand what happen and why"
**Repo / branch:** `wilddog64/tw-stock-demo`, release branch `v0.0.15` from `main` (after v0.0.14 merge `0f22a5e7`)
**Risk:** low to medium (dashboard SQL and text; no data pipeline change)
**Implementer:** Luna (codex). **Verifier:** Claude, from `## Acceptance` only.

## Why

Panel 3 (`均線趨勢 MA5 (加權指數)`, `dashboards/tw-stock-taiex.json` id 3) shows one word: 偏多, 偏空, 整理 or
資料不足. On 2026-12-04 it read 整理, and a reader cannot tell why:

- the close (40,963.46) was **below** MA5 (41,383.63), a bearish sign;
- MA5 still went **up** (from 41,052.55), a bullish sign, because today's close replaced 11-27's lower close (39,308.08)
  in the 5-day window;
- the panel's rule only says 偏多 or 偏空 when both agree, so it said 整理.

整理 also covers two different situations that behave differently (Claude, 2026-12-04, 196 TAIEX days):

| Close vs MA5 | MA5 | Panel | Days | Next day up |
|---|---|---|---|---|
| above | up | 偏多 | 96 | 60% |
| above | down | 整理 | 22 | 45% |
| below | up | 整理 | 19 | 26% |
| below | down | 偏空 | 59 | 54% |
| all | | | 196 | 54% |

Both 整理 cells are under the panel's own n ≥ 30 threshold, so the dashboard must show them as 樣本不足, not as rates.

## Proposed design (for the operator to choose)

Keep the big coloured word, and add a plain-language explanation computed from the same SQL, so it updates every
day and never needs editing. Example of what it would say on 2026-12-04:

> **整理（回檔）— 兩個訊號不一致**
> ① 價格：收盤 40,963 低於 5 日均線 41,384 → 短線轉弱
> ② 均線方向：均線從 41,053 升到 41,384 → 仍往上。今天的收盤 40,963 取代了 5 天前（11/27）的 39,308，進來的比出去的高，所以均線還在反映前幾天的漲勢
> ③ 兩者方向相反，所以是「整理」：漲多後第一次跌破均線
> ④ 過去類似情況 19 次：樣本不足（需 30 次），僅供參考

The four situations get their own label and line ③:

| Close vs MA5 | MA5 | Label | Line ③ |
|---|---|---|---|
| above | up | 偏多 | 價格和均線都往上 |
| below | down | 偏空 | 價格和均線都往下 |
| below | up | 整理（回檔） | 漲多後跌破均線，均線還在反映前幾天的漲勢 |
| above | down | 整理（反彈） | 跌多後站上均線，均線還在反映前幾天的跌勢 |

Line ② always names the close that left the window, because that is what decides MA5's direction:
MA5 change = (today's close − the close 5 trading days ago) ÷ 5.

**Layout options:**
- **A (recommended):** panel 3 becomes the word plus the four lines (a one-row table with wrapped text, or a stat
  panel with the label, plus a table under it). Panel 4 (近10個交易日) narrows to make room.
- **B:** keep panel 3 as is, and add a new full-width panel 「今日訊號說明」 under it.

**Also, optional:** panel 5 (scorecard) splits its MA5 rows so the two 整理 cases each get a row with their own n.

## Open questions for the operator

1. Wording: is the example above what you want people to read? Too long, too short?
2. Layout A or B?
3. Include the panel 5 split in this release, or later?
4. Main dashboard (`tw-stock-demo.json`, per-stock): same explanation there too, or TAIEX share dashboard only?

## Constraints (carry into the full spec)

- Public-dashboard safe: no template variables in the share dashboard (they break public mode; seen live 2026-12-04
  on `7e83d1a6…`, `syntax error at or near "$"`).
- Wording never says 預測 or implies advice. Keep 過去 and 僅供參考.
- Sample counts below 30 show 樣本不足, as panel 5 does.
- Numbers in the text match the panel's own MA5 and close to the displayed precision; an independent recompute
  checks every case (all four situations, the 資料不足 warm-up, a flat MA5, a close equal to MA5).
