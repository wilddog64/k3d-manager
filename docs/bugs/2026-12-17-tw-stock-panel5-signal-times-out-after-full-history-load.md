# tw-stock: panel 5 (多空訊號與過去準確率) shows No data after the full-history load — query hits grafana_ro's 30 s timeout

**Status:** LANDED — child N `4bd20ace` deployed 2026-12-17 ~19:10 PST; panel 5 shows data again (operator screenshot); load-time check (N-E2) pending
**Priority:** P1 (proposed; Neon classifies) — the friend-facing panel is blank with no workaround
**Introduced by:** tw-stock-demo `11fd63ec` deploy (child L full history, 2026-12-17 08:29 PST) without child N
**Should have been caught by:** deploy step
**Introducing change reviewed:** yes (both)
**Waiting on:** live check — since 2026-12-17
**Prior art:** `ls docs/bugs | grep tw-stock.*(panel|timeout|signal)` — none

## What happened

2026-12-17 ~17:57 PST, operator screenshot: panel 5 on `stock-demo.3ai-talk.org` shows the red warning and "No data".
Read-only Grafana log on kgi-vm (deployer kubeconfig): each panel query ends `status=400 time_ms=30051` (and
`30017`) at 01:56Z and 01:57Z on 2026-12-18. `sql/roles.sql:9` sets `ALTER ROLE grafana_ro SET statement_timeout = '30s'`.
The full TAIEX history (326 months, from 1999-01) was loaded at 08:29 PST; panel 5's recursive KD/RSI CTE over ~7,000
rows now runs past 30 s. Child N moves that work into a concurrently refreshed materialized view; its offline test
measures each panel under 200 ms at 7,300 rows.

## Lesson

Child L (more rows) was deployed ahead of child N (makes the panels cope with more rows). The spec order said L then
N; the deploy should have held L's data load until N was deployed, or measured panel time after the load.

## Fix deployed (2026-12-17 ~19:10 PST)

Operator ran `make demo-host-install HOST=kgi-vm REF=4bd20ace… ARGS="--skip-install"`: checkout, deploy, status PASS.
Correction to an earlier worry: the deploy also re-runs the `stock-demo-backfill` Job, which runs `schema.sql`, so the
views were created and refreshed (`REFRESH MATERIALIZED VIEW` ×2 in its log) without any extra step. Grafana logged no
failed query afterwards; the operator's screenshot shows panel 5's table (合計 n=6925). N-E2 (page and query time) still
to be read from the query inspector.

Data note (not this bug): 價量配合 has n=50/40 because history rows before the daily feed carry no turnover (`value`
NULL), so that signal reads 資料不足 for most of the 1999→ history.
