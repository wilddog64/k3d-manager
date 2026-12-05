# tw-stock-demo: the 均線趨勢 ${code} tile became a large solid-color block (v0.0.17)

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.18, PR #20 merge `16d20fe1`, deploy/hub `59255824` (2026-12-05); operator "pass" on desktop and phone; evidence `~/.local/share/k3d-manager/worktrees/v0.0.18/tsd-v0018-trend-tile.run/v0018-e2-live.txt`
**Priority:** P3 (proposed; cosmetic, the signal is still correct and readable)
**Introduced by:** tw-stock-demo v0.0.17 (`bd631a04`, spec `docs/plans/tw-stock-demo-v0.0.17-phone-width-tables.md` §2: tile gridPos h 3 → 7)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon and Fable spec reviews; Neon PR review) — all checked disjointness and gaps, none the stat tile's look
**Triage:** patch → tw-stock-demo v0.0.18 (operator, 2026-12-04: "do A" — tile back to h 3)
**Branch:** tw-stock-demo `v0.0.18`
**Prior art:** none — exact slug: no match; `make find-similar-docs` not run (login keychain locked)
**Fix spec:** `docs/plans/tw-stock-demo-v0.0.18-trend-tile-height.md`

## What happened

Operator desktop screenshot, 2026-12-04, logged-in main dashboard after v0.0.17 went live (deploy/hub `45c2326a`):
panel 11 `均線趨勢 2330 台積電` (stat, `colorMode: background`) fills a 16 × 7 grid area with solid red and a very
large 偏多. v0.0.17 stretched it from h 3 to h 7 to fill the desktop space left beside the taller Valuation table
(h 8 → 12); Grafana's stat panel scales its text to the panel, so the tile became a big color block (on a phone about
266 px of solid color).

## Fix (operator choice A)

Tile back to `{8, 34, 16, 3}`. Desktop then has an empty 16 × 4 area beside Valuation's lower rows; phones stack panels
by position, so the empty area does not show there.
