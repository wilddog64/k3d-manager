# tw-stock-demo: 近10個交易日 Close and MA5 drop a trailing zero (`40,474.3` instead of `40,474.30`)

**Status:** CLOSED — won't fix (operator, 2026-12-05: "as there is no risk for option 3 so I will go with it"): keep `unit: locale` (thousands separator) and accept the dropped trailing zero; upstream grafana/grafana#77180; reopen if a Grafana upgrade includes that fix; was: OPEN — captured 2026-12-05
**Priority:** P3 (cosmetic: the value is right, only its last decimal is missing)
**Introduced by:** tw-stock-demo v0.0.10 (`7a86cda`, TAIEX share dashboard: panel 4 Close/MA5 `unit: locale`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** won't fix (operator, 2026-12-05) — option 3 of three (1 drop the unit: `40474.30`; 2 format in SQL: `40,474.30` as text; 3 leave as is: `40,474.3`)
**Prior art:** none — exact slug glob `docs/tw-stock-demo/bugs/*trailing-zero*`: no match; `make find-similar-docs` not run (vector store unavailable 2026-12-04)
**Fix spec:** `docs/plans/tw-stock-demo-v0.0.19-recent-days-two-decimals.md`

## What happened

On the TAIEX share dashboard (`dashboards/tw-stock-taiex.json`), panel 4 "近10個交易日" shows Close and MA5 with
`decimals: 2` and `unit: locale`. A value whose second decimal is 0 loses it: the v0.0.17 live capture
(m4 Playwright on the TAIEX public share, Grafana 12.4.15, 2026-12-04T21:25Z,
`~/.local/share/k3d-manager/worktrees/v0.0.17/tsd-v0017-phone-tables.run/v0017-e2-live.txt`) has the row
`"40,474.3","均線上","往上","偏多"`. Other rows show two decimals, so the column looks ragged.

Cause, from Grafana's source at tag `v12.4.15` (read 2026-12-05 with `gh api repos/grafana/grafana/contents/...`):
`packages/grafana-data/src/valueFormats/valueFormats.ts:174-179`, `locale()` returns
`value.toLocaleString(undefined, { maximumFractionDigits: decimals })`. It sets a maximum number of decimals and no
minimum, so a trailing zero is always dropped. The default formatter used when a field has no unit (`toFixedUnit('')`
via `getValueFormat`, same file) uses `toFixed(decimals)` and keeps it.

The main dashboard's 均線趨勢 (MA20) table (`dashboards/tw-stock-demo.json` panel 10) already sets Close/MA20 to
`decimals: 2` with no unit and shows `40963.46` (operator desktop screenshot, 2026-12-05).

## Decision (operator, 2026-12-05)

Grafana has no unit that gives a thousands separator and fixed decimals without a currency symbol. The `locale`
formatter is unchanged in the latest release, v13.3.2 (`packages/grafana-data/src/valueFormats/baseFormatters.ts`,
`maximumFractionDigits` only). Upstream issue grafana/grafana#77180 ("Units: Locale format does not preserve trailing
zeros for configured decimals") has been open since 2023-10-25 (`triage/needs-confirmation`). Options offered: drop
the unit (`40474.30`, no separator); format in SQL (`40,474.30` as right-aligned text); leave as is. The operator chose
to leave it: the comma stays, an occasional value shows one decimal short, no change and no risk.

**Reopen when:** a hub Grafana upgrade ships the #77180 fix (check its `locale()` for `minimumFractionDigits`), or the
operator wants fixed decimals after all; the parked spec `docs/plans/tw-stock-demo-v0.0.19-recent-days-two-decimals.md`
(rev 2, Fable-reviewed) is ready for option 1.
