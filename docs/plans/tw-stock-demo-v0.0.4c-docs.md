# tw-stock-demo v0.0.4c — docs for the Taiwan dashboard

**Status:** VERIFIED 2026-12-01 — tw-stock-demo@6c2fe442, offline_tested mark recorded; offline-only scope (no live evidence), shipped in PR #5 merge `9c3d5255`. Was: LANDED — tw-stock-demo@6c2fe442 (auto: land 2026-11-30; verify pending); rev 2 (Fable review applied); intents re-shown before dispatch
**Parent:** [`tw-stock-demo-v0.0.4-taiwan-dashboard.md`](tw-stock-demo-v0.0.4-taiwan-dashboard.md); runs in parallel with sibling a (dashboard JSON). Everything you need is in this file; do not read or edit the dashboard JSON.
**Approval:** operator 2026-11-30 — "split plan up and dispatch across Luna and Flash" (Flash unavailable; Luna)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.4`
**Risk:** low (docs only)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (rev 2 intents as shown 18:57 PST; rev 1 "intents approve")

## What the dashboard becomes (facts to document)

- uid `tw-stock-demo` (stable link); default range last 6 months; timezone Asia/Taipei; shared crosshair.
- Variable `code`: `SELECT code || CASE WHEN name <> code THEN ' ' || name ELSE '' END AS __text, code AS __value FROM ticker ORDER BY code`
  — shows `2330 台積電` once the daily job has written names, the bare code before that.
- Panels: **K-line** (candlestick, red up / green down, Taiwan convention; MA5, MA10, MA20, MA60 lines from window
  averages over `close`), **Volume** (bars under the K-line, red on up days, green on down days; flat counts as up),
  **Low** annotation (vertical line on the K-line at the lowest low in the visible range, hover text `Low <price>`),
  **Institutional net flows** (unchanged), **Valuation** (unchanged, latest row for every code — not filtered by the
  picker), **Last price** and **Change percent** (instant queries: the newest sample per code within the last 3 days,
  merged across poller pods; change percent green below 0, red at or above 0), **Market open** (Open / Closed).
- Tests: `tests/test_assets.py` checks the dashboard structure; `tests/test_sql.py` also runs the dashboard's own SQL
  against real Postgres (`make test-sql`); `tests/test_promql.py` (new) evaluates the live-tile expressions with
  `promtool` when it is installed.

## Change

1. `docs/data-model.md`, section "Dashboard (`dashboards/tw-stock-demo.json`)": rewrite the variable line and the panel
   table to the facts above; add uid, default range and timezone; keep the datasource-uid sentence.
2. `README.md:10`: Dashboard bullet → K-line with red-up / green-down candles and MA5/MA10/MA20/MA60, a volume pane,
   a low-point marker, institutional flows, valuation and live price tiles.
3. `docs/development.md:16` (test list): `test_assets.py` covers dashboard structure (colors, panels, live-tile
   queries, layout); `test_sql.py` also runs the dashboard SQL; add `test_promql.py` (skipped without `promtool`).
4. `docs/operations.md` troubleshooting table (near line 62): add a row — "Last price / Change percent blank after the
   market was closed more than 3 days (long holiday)": the tiles read the last 3 days (hub Prometheus retention);
   values return at the next session's first poll.
5. `CHANGELOG.md`: add `## v0.0.4 (unreleased)` above `## v0.0.3 (2026-11-30)` with one line: Taiwan K-line colors,
   MA10, volume pane, low marker, Chinese names in the picker, fixed uid, live tiles readable on any range.

## What NOT to Do

- Touch only the five files below. Do not edit `dashboards/`, `tests/`, `stockdemo/`, `sql/`, `deploy/`.
- Do not describe features beyond the facts above.

## Files

| File | Change |
|---|---|
| `docs/data-model.md` | edit |
| `README.md` | edit |
| `docs/development.md` | edit |
| `docs/operations.md` | edit |
| `CHANGELOG.md` | edit |

## Acceptance

```yaml
must:
  - id: V4C-M1
    text: data-model.md, README, development.md, operations.md and CHANGELOG describe the v0.0.4 dashboard as listed above
must_not:
  - id: V4C-N1
    text: the docs still say MA5/MA20/MA60 only, a bare-code picker query, or volume inside the K-line panel
evidence:
  - id: V4C-E1
    proves: [V4C-M1, V4C-N1]
    kind: offline
    command: Claude greps the five files (each new fact present; "MA5/MA20/MA60" and "SELECT code FROM ticker ORDER BY code" absent from docs/data-model.md and README.md, both present on main) and runs make test (doc changes break nothing)
    intent: >-
      The project docs describe the new dashboard — colors, moving averages, volume pane, marker, Chinese picker,
      live tiles — and no longer describe the old one.
interface:
  - docs/data-model.md
```

## Worker definition of done

`make test` green. The worktree `.git` is read-only: do not commit; list the changed files in your last message.
