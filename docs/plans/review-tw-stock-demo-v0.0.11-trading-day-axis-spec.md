# Blind spec review brief — tw-stock-demo v0.0.11 trading-day axis (rev 1)

**Status:** review brief, 2026-12-03
**Spec under review:** `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` (this repo)
**Repos:** k3d-manager (this worktree, read only); tw-stock-demo at `https://github.com/wilddog64/tw-stock-demo` `main` `7a86cda` (read with `gh api` or the local clone `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, read only)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "go ahead to write v0.0.11 spec, have neon/fable review them then send me intents" (approves running this review; the spec's own intent lines are Claude's draft and still pending)
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| k3d-manager `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md`, `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, `scripts/tests/plugins/observability_grafana_persistence.bats`, `docs/tw-stock-demo/evidence/2026-12-03-trading-day-axis-proof-public-share.png`; tw-stock-demo `dashboards/tw-stock-demo.json`, `dashboards/tw-stock-taiex.json`, `tests/test_assets.py`, `tests/test_sql.py`, `kustomization.yaml` | read only |

## Questions

1. Is a third-party panel plugin justified here, and is the supply-chain handling right (exact pin, signature check at
   load, Apache-2.0, Grafana Labs publisher)? Is `GF_PLUGINS_PREINSTALL` (async) the right choice over the `_SYNC` form
   and the chart's `plugins:` list, given P5/P6? Anything about the plugin running dashboard-supplied JavaScript
   (`getOption`) in viewers' browsers, including anonymous viewers of the public share, that the spec should address?
2. SQL: does `$__timeFilter` in the outer select keep the MAs right at the left edge, and does the `n >= k` guard still
   mean what it meant? Any problem with `to_char(...) AS trade_date` shadowing the date column in `ORDER BY`/`WHERE`?
3. Are N1-N4 genuinely red on today's code (or, where the spec says so, on a named mutant)? Is the evidence enough to
   show the friend's request is met, and is E5 a sound live check?
4. Scope: six panels across both dashboards plus moving the "Low" annotation into the chart (D4). Too much for one
   child, or missing something (crosshair loss, drag-zoom loss, label crowding at 6 months, year boundary in `MM/DD`
   labels, Node availability in CI for the new script test)?
5. Contract readers: any reader of the panel types, the "Low" annotation or the Grafana values the spec missed (cite
   file:line)?

## Output

Verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
