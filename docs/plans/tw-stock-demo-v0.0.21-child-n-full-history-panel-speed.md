# tw-stock-demo v0.0.21 child N — panels 3 and 5 stay fast with the full history

**Status:** DRAFT — rev 1, 2026-12-16 (Claude); not reviewed; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; **sibling:** child L (`docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md`) — L and N deploy together (enabling work for L: L's history alone slows these panels)
**Approval:** customer 2026-12-16 "用 b 好了" (panels 3 and 5 use the full history); operator 2026-12-16 "sounds good" to: a measured load-time target, the K-line chart opening on a recent window, and the operator previewing before the customer is told
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: child L's landed head)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (changes how two customer-approved panels compute their numbers; the numbers must not change)

## Goal

With history from 1999, panels 3 (均線趨勢 MA5) and 5 (多空訊號與過去準確率) show exactly the numbers the current SQL
would, and the dashboard opens in under 2 seconds on the demo VM.

## Facts

| # | Fact | Proof |
|---|---|---|
| F1 | Panels 3 and 5 of `dashboards/tw-stock-taiex.json` compute over **all** `TAIEX` rows on every refresh; panels 1, 2, 4 are windowed (time filter or `LIMIT 10`) | the panel SQL at `960e1d5c` |
| F2 | Panel 5 is a `WITH RECURSIVE` walk (KD and RSI need the previous day's value), so its cost grows with every stored day | panel 5 SQL |
| F3 | Panel 5 took 2.1 s on m4 at 7,292 rows; the VM's Postgres is smaller (500m CPU) and `grafana_ro` has a 30 s timeout | Fable review, 2026-12-16 |

## Change (proposed — the reviews decide)

1. **One materialized view per panel's heavy part**, in `sql/schema.sql` (idempotent: `CREATE MATERIALIZED VIEW IF NOT EXISTS`):
   `taiex_ma5_case` (panel 3's per-day `n, trade_date, close, ma5, ma5_prev, next_close, case_name`) and `taiex_signal`
   (panel 5's per-day recursive output). Each built from **the panel's current SQL, moved verbatim**, so the definition
   of every number is unchanged. `roles.sql` grants `SELECT` on both to `grafana_ro`.
2. **Refresh** after every write to `index_bar`: `sql/load.sql` (daily job) and child L's loader end with
   `REFRESH MATERIALIZED VIEW` for both. Child J's live rows are in `index_live`, not `index_bar`, so intraday ticks
   never trigger a refresh.
3. **Panels 3 and 5** read the views instead of recomputing (their final `SELECT`s unchanged).
4. **K-line chart default range** (panel 1): the dashboard opens on a recent window (proposed: the last 6 months); the
   full history stays a zoom-out away. Statistics in panels 3 and 5 still use all rows.

## Tests (each by this name; real Postgres)

1. `test_panel3_numbers_identical_to_current_sql` — golden: on fixtures of 60 rows, 2,500 rows and the full 1999→ shape
   (synthetic, 7,300 rows), the panel's output from the view equals the output of today's SQL, row for row.
2. `test_panel5_numbers_identical_to_current_sql` — same for panel 5.
3. `test_views_refresh_after_daily_load` and `…_after_history_load`.
4. `test_grafana_ro_can_read_views_only` (and still cannot write).
5. `test_panel_queries_fast_at_full_history` — each panel query under 200 ms at 7,300 rows on m4 (median of 5).
6. `test_kline_default_range_is_recent`.

## Acceptance

```yaml
must:
  - id: N-M1
    text: Panels 3 and 5 show exactly the numbers today's SQL gives, on any amount of history.
  - id: N-M2
    text: With the full history, the dashboard opens in under 2 seconds on the demo VM.
must_not:
  - id: N-N1
    text: A number in panel 3 or 5 differs from today's definition.   # tests 1-2 golden; mutant: change ma5 window 5 -> 6
  - id: N-N2
    text: A panel shows stale numbers after the daily or history load.   # test 3; mutant: drop the REFRESH
evidence:
  - id: N-E1
    proves: [N-M1, N-N1, N-N2]
    kind: offline
    intent: "On my Mac, Claude shows that the two statistics panels give exactly the same numbers as today, now read from a table that is refreshed after each day's prices arrive, and that they answer quickly even with 28 years of history."
    command: by Claude on m4 - make test-sql (tests 1-6) in both shells where shell applies, pre-fix red (tests 1-6 new), the named mutants
  - id: N-E2
    proves: [N-M2]
    kind: live
    intent: "After the deploy, you open the dashboard yourself first: it loads in under 2 seconds with the full history, the price chart opens on recent months, and the two statistics panels look as before. Only then do we tell your friend it is ready."
    command: operator opens the dashboard on the demo VM (browser dev tools, or Grafana's query inspector) and Claude reads panel query timings read-only
interface:
  - dashboards/tw-stock-taiex.json panels 3 and 5
  - materialized views taiex_ma5_case, taiex_signal
```

## Open questions (for the reviews and the operator)

- Q1 (design): materialized views (proposed) vs a plain table written by the loaders. Views keep the SQL verbatim; a table
  would need the recursion re-implemented in Python.
- Q2 (customer-visible): default K-line range — last 6 months (proposed), 1 year, or the customer's choice.
