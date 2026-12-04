# tw-stock-demo v0.0.14 — 多空訊號評分表 with historical hit rates (stub)

**Status:** STUB — not specced; friend's question relayed by the operator 2026-12-04
**Approval:** operator, 2026-12-04 — "sounds good" (to filing this as its own release, v0.0.14, after v0.0.13)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.14` (to be cut from `main` after v0.0.13)
**Source:** friend, relayed 2026-12-04: "要預測下一根K線走勢的多空, 只要 price 跟 MA5 就可以, 還是要提供更多的判斷依據"
(asked while looking at the TAIEX dashboard's `均線趨勢 MA5 (加權指數)` tile showing 偏多)

## Position agreed with the operator (2026-12-04)

No indicator reliably predicts the next candle; daily direction is close to random. The panel therefore shows a
**reading of the current trend from several signals plus each signal's historical hit rate**, never a single forecast.
The "delayed data for demonstration" label stays. Wording on the panel: 訊號 / 偏多 / 偏空 / 中性 / 過去準確率, never 預測.

## Data available (read-only check, tw-stock-demo `v0.0.12` @ `4ff983d`, `sql/schema.sql`)

- `daily_bar` (stocks) and `index_bar` (TAIEX): open, high, low, close, volume, value. `index_bar.volume` is nullable,
  so the volume signal may be unavailable for TAIEX — check the stored rows.
- Existing trend tiles: `均線趨勢 MA5 (加權指數)` (`dashboards/tw-stock-taiex.json`) and `均線趨勢 (MA20)` /
  `均線趨勢 ${code:text}` (`dashboards/tw-stock-demo.json`).
- `inst_flow` (三大法人): TWSE-listed codes only and thin history (v0.0.11 stub) — out of scope until that gap is fixed.

## Candidate signals (pick in the spec)

| Signal | 偏多 when | Computable in Grafana SQL? |
|---|---|---|
| Close vs MA5 | close > MA5 | yes (window function) |
| MA5 vs MA20 | MA5 > MA20; cross up = 黃金交叉 | yes |
| MA5 slope | MA5 today > MA5 yesterday | yes |
| Volume vs 5-day average | up day and volume > 5-day average (價量配合) | yes (stocks; TAIEX if volume stored) |
| KD (9,3,3) | K > D and K < 80 | recursive smoothing — likely the collector (Python) |
| RSI (14) | 50 ≤ RSI ≤ 70 | Wilder smoothing is recursive — collector, or a simple-average RSI in SQL (say which) |
| Candle body | close in the top third of the day's range and close > open | yes |
| MACD | out of scope here (EMA; collector work) | — |

## Panel shape

One row per signal: name, today's reading (多 / 空 / 中性), and **過去準確率** = over the stored history, of the days
the signal read 多 (or 空), the share where the next trading day closed up (or down), with the sample size shown. A
summary line: "N 多 / M 空". Hit rates are computed over whole history, not tuned; a signal at ~50% is shown as is.

## Open questions for the spec

1. Which signals (the table above), and SQL vs collector for KD and RSI.
2. Both dashboards (TAIEX and per-stock) or TAIEX first?
3. How much history is stored per code (hit rates on a few months are noisy — show the sample size and a minimum).
4. Must work inside the external share link the friend uses (no variables on the shared dashboard).
