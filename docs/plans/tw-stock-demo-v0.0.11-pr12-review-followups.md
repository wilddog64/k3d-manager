# tw-stock-demo v0.0.11 — PR #12 review follow-ups (stub)

**Status:** STUB — not specced; carried from PR #12's Neon review
**Approval:** operator, 2026-12-02 — "Merge now, nits → v0.0.11"
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.11` (to be cut from `main` after PR #12 merges)
**Source:** blind Neon review of PR #12 (`docs/plans/review-tw-stock-demo-pr12.md`), 2026-12-02: APPROVE WITH NITS, 6 findings, all confirmed by Claude

| # | Finding | Claude's check | Plan |
|---|---|---|---|
| 1 | `actions/checkout@v7`, `setup-python@v7` are mutable tags, not commit SHAs | Valid hardening; repo rule A08 allows tag pins and the v0.0.10 spec chose tags | Decide: SHA-pin with a `# v7` comment and update `EXPECTED_WORKFLOW` |
| 2 | pip installs pin top-level versions only; transitive deps unpinned, no hashes | Valid known gap | Decide: committed requirements file with `--require-hashes` |
| 3 | Guard does not reject an extra file in `.github/workflows/`; `test_ci_workflow.py:77` repeats the path constant (tautology) | Confirmed | Assert the directory holds only `ci.yml`; drop the tautology |
| 4 | `CHANGELOG.md:6` says "PostgreSQL target data sources"; Prometheus targets and the Low annotation changed too | Confirmed | Reword to "panel and annotation target data sources" |
| 5 | `tests/test_assets.py:371` nested sweep checks `type` only; `not isinstance(v, dict)` is dead | Partly: panels and targets are already compared to the full `{type, uid}` dict; only the nested sweep is loose | Compare `(type, uid)` in the sweep; drop dead code |
| 6 | `docs/development.md` test table lacks `tests/test_ci_workflow.py`; README has both "Dashboards:" (`:6`) and "Dashboard:" (`:11`) bullets | Confirmed | Add the row; merge the bullets |

## Also for v0.0.11 (found 2026-12-03, not a PR #12 finding)

- **Institutional net flows: "No data" for TPEx stocks.** Read-only count on the hub (2026-12-03): `inst_flow` has 0 rows
  for 6488 (環球晶, TPEx), rows for only 9 codes in total, and 2 days of history for 2330. The panel query and data
  source are unchanged by PR #12. Likely cause, to confirm from the parser: the collector reads only TWSE's
  institutional report, which excludes TPEx-listed codes. Decide: add the TPEx source, or say "TWSE-listed only" in the
  panel description.
- **Shareable main dashboard (operator 2026-12-03):** friends would rather see the main dashboard; external sharing refuses it because of the `code` variable. Option: a variable-free copy with fixed panels for chosen stocks.
- **Friend's X-axis request (2026-12-03, relayed screenshot):** "這樣很好，就剩下 X 軸的資料 … 要根據 DATA 中的日期資料，每筆資料都有
  Date, Price, Volume 等數值." Likely meaning (to confirm with the friend): the X-axis should step through the trading dates in
  the data (no weekend/holiday gaps, labels from the data's dates). Grafana candlestick/time-series panels only draw a
  calendar time axis. Options: (1) bar charts with the date as a string field (category axis) for turnover/volume;
  (2) a category-axis K-line via the Business Charts (ECharts) plugin — third-party plugin on the hub Grafana: pin,
  review, and prove it renders inside an external share first; (3) keep the time axis, improve date labels/tooltip.
  **Confirmed (friend, 2026-12-03 05:05, relayed):** "X軸用資料裡的日期就不會有空格了" — trading days only, one slot per
  date in the data, no weekend/holiday gaps. **Specced 2026-12-03:**
  `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` (proof on Grafana 12.4.15 inside a public share done).

## Next release (after v0.0.11)

- **Swing-low markers (friend, 2026-12-03, relayed):** "有是最好, 不是每根K線都顯示, 只顯示波段低點, 沒有也沒關係" — nice to
  have: mark each swing low (波段低點), not every candle. v0.0.11 marks only the single period low
  (`docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` D4). Needs a definition (window N bars each side, minimum
  spacing, ties) and script tests. Low priority: the friend said it is fine without.
  Friend, same thread: "可顯示波段低點的話應該也可以顯示高點" — swing highs too, by the same rule.
- **Copilot review instructions (operator, 2026-12-03, "next release is fine"):** tw-stock-demo has no
  `.github/copilot-instructions.md` (nor `AGENTS.md`/`CLAUDE.md`), so Copilot reviews PRs with no repo context (first
  requested on PR #13). Add one, modelled on k3d-manager's, covering: what the repo is (delayed TWSE/TPEx demo data, not
  investment advice); dashboard contracts (`dashboards/echarts/*.js` text must equal each panel's `getOption`; share
  dashboard panels mirror main 8/9; panel ids and the `tw-stock-taiex` uid are stable because the public share keys on
  them); the chart-script threat model (no `fetch`/`XMLHttpRequest`/`WebSocket`/`document.`/`window.`/`eval`/`Function(`,
  no HTML from data, stateless label formatters); SQL rules (`$__timeFilter` in the outer select after window functions,
  qualified `ORDER BY`, `n >= k` MA guards); Taiwan colours (red up, green down); test gates (`REQUIRE_NODE`,
  `REQUIRE_PSQL`, `REQUIRE_PROMTOOL`, `make test-all`); pinned Actions and images; no secrets in fixtures.
- **Rename `review/argon` to `review/blind` (operator, 2026-12-03):** tracked as one cross-repo change (tw-stock-demo,
  dirused, hoverfocus) in `docs/ideas.md` per v0.0.10 CI spec OQ1; the tw-stock-demo part is its `main` protection and
  `docs/development.md:50`.
