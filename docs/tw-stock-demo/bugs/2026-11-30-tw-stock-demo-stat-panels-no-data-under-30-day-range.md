# tw-stock-demo: Last price and Change percent stat panels show No data under the 30-day range

**Status:** LIVE-VERIFIED 2026-12-01 — tw-stock-demo v0.0.4 merge `9c3d5255` live on the hub; Last price 2280.00 and Change percent 0.00 % render in Grafana (operator screenshot) and both tile queries return all 5 codes. Was: OPEN — captured 2026-11-30 18:45 PST; fix in tw-stock-demo PR #5 (not merged)
**Priority:** P2 (panels blank or, with two pods in range, unreadable; for up to one query step after any poller restart, and all night after a restart outside market hours; workaround: wait until the new pod is older than one step on the 30-day view; a short range shows values but one tile per pod)
**Introduced by:** tw-stock-demo M1 (`dashboards/tw-stock-demo.json`, stat panels "Last price" and "Change percent" with range queries and no `timeFrom`)
**Should have been caught by:** live check (v0.0.3 was LIVE-VERIFIED from Prometheus queries only, never from the Grafana panel)
**Introducing change reviewed:** yes (Argon, PR #1)
**Live evidence:** 2026-12-01 · run hub-deploy-eddb9488 · env hub · scenario grafana-tw-stock-demo-tiles · commit 9c3d5255c3b33a8ddee169077f4de83a7ed01e74 · proves E4 E5
**Fix spec:** `docs/plans/tw-stock-demo-v0.0.4-taiwan-dashboard.md` (tw-stock-demo repository, `docs/plans/tw-stock-demo-v0.0.4-taiwan-dashboard.md`)
**Prior art:** `docs/bugs/2026-11-13-agent-cost-turns-panel-mostly-blank-under-30-day-range.md` (Pass 1 manual, same family: 30-day range vs short-lived series; fixed there by `timeFrom`) — read, different panel, same mechanism

## What happened

Operator screenshot, 2026-11-30 about 18:40 PST, dashboard range "Last 30 days", code `0050`: "Last price" and
"Change percent" show No data; "Market open" shows 1; K-line (Postgres) renders. "Valuation" and "Institutional net
flows" are empty too, but that is expected until the first daily CronJob at 23:30 PT tonight.

Read-only evidence, hub m5, 2026-11-30 18:41–18:43 PST:

- Poller `/metrics` and hub Prometheus instant query: 5 series each for `tw_stock_last_price` and
  `tw_stock_change_percent` (0050 98.85, +2.01%); `tw_stock_poll_errors_total 0`.
- Deployed ConfigMap `stock-demo/tw-stock-demo-dashboard` matches the repo: `tw_stock_last_price{code="$code"}`,
  datasource uid `prometheus` (same as Market open).
- Prometheus `query_range` over 30 days with the end aligned down to the step, as Grafana does:
  step 3600 and 7200 → `tw_stock_market_open` 1 point at 18:00, `tw_stock_last_price{code="0050"}` **0 points**.
  Unaligned end (now) → 1 point.
- Live pod `stock-demo-live-6d8d5656cb-z7xg5` started 2026-12-01T02:33:55Z (18:33:55 PST); the v0.0.2 pod before it
  exported `tw_stock_market_open` but never `tw_stock_last_price`.

## Cause

The stat panels send a range query over the dashboard's 30 days. Grafana picks a step of an hour or more for that
width and aligns the end down to a step boundary, so the newest evaluated point can be up to one step old. A series
younger than that has no point and the stat shows No data. `tw_stock_last_price` first appeared at 18:34 PST
(v0.0.3); the last aligned point was 18:00.

It recurs after every poller restart. After a restart outside market hours it lasts until the next session, because
`Poller.poll_once` does nothing while the market is closed and the fresh process has no values to export.

## Second symptom: one tile per pod, unreadable (operator screenshot, ~18:45 PST, range "Last 1 hour")

Switching to "Last 1 hour" brings the values back, but each of Last price, Change percent and Market open shows two
series: old pod `stock-demo-live-8459df9749-gp4kk` (v0.0.2, which exported a price only on a trade tick) and new pod
`stock-demo-live-6d8d5656cb-z7xg5`. The `pod`/`instance` labels differ, there is no aggregation and no
`legendFormat`, so the stat prints every full label set as a title and shrinks the numbers. It recurs for every
rollout while both pods' series fall inside the range. The K-line (daily bars) then shows "Data outside time range",
so one dashboard range cannot serve both the daily panels and the live tiles.

## Fix (proposed, for the v0.0.4 dashboard spec)

1. "Last price" and "Change percent" targets: `instant: true`, `range: false`, and the newest-sample expression
   `max by (code) (last_over_time(M{code="$code"}[3d]) and (max_over_time(timestamp(M{code="$code"})[3d:1m]) == on (code) group_left () max by (code) (max_over_time(timestamp(M{code="$code"})[3d:1m]))))`.
   Rev 1 proposed `max by (code)(last_over_time(...))`; Fable's review showed it returns the highest value across pods,
   not the newest (promtool 3.1.0 on m4: 100/+2 instead of 95/−3). Hub Prometheus keeps 3 days, enough for the
   Thursday 21:35 PT close to Sunday 17:00 PT open; long holidays still blank.
2. "Market open": `instant: true`, `max(tw_stock_market_open)`, so all three tiles read "now" as one value.
3. Dashboard range stays daily-sized (30d or more) for the K-line, flows and valuation; the live tiles no longer depend
   on it.
4. Live check for any dashboard change looks at the Grafana panel (screenshot or `/api/ds/query`), not only Prometheus.
   Note: Keychain `k3dm-grafana-viewer-token` returned 401 on 2026-11-30, so the `/api/ds/query` route needs a token renewal first.

## Expected self-heal tonight

With the pod running continuously, the panels should fill once the series is older than one step (by about
19:00–20:00 PST, 2026-11-30).
