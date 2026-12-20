# tw-stock: the price label covers the newest candle on the live K-line page

**Status:** OPEN — 2026-12-18: seen in the operator's screenshot after the header fix went live
**Priority:** P3 (proposed: cosmetic; the price is in the header and the tooltip)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Cosmetic chart label overlap; price remains readable in the header and tooltip."
**Introduced by:** tw-stock-demo `1f73684` (script), first shown live with `8d447de4`
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** next tw-stock-demo release → v0.0.21 — operator, groom 2026-12-20: "Next tw-stock release (Recommended)" (check at desktop and phone width)
**Branch:** tw-stock-demo `v0.0.21`
**Waiting on:** dispatch — since 2026-12-20
**Prior art:** docs/bugs/2026-12-18-tw-stock-live-kline-dashboard-json-is-stale-copy-of-js.md — same page; its fix put this label style live

## Symptom

On https://stock-demo.3ai-talk.org/d/tw-stock-taiex-live the red `38,437.38` label of the current-price line sits inside the
plot and hides most of the last one or two candles. The previous version drew it past the right edge, partly cut off.

## Fix idea

Reserve room on the right of the grid and place the label there; check at desktop and phone widths.
