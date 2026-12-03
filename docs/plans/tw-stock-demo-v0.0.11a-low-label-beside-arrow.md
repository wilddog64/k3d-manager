# tw-stock-demo v0.0.12 — the 最低 label sits beside its arrow, never on the date row

**Status:** LANDED — tw-stock-demo@9912a565 (auto: land 2026-12-03; verify pending); Fable + Neon blind reviews folded in (see Review dispositions); awaiting operator intent approval
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "Approved" (operator, 2026-12-03, approving the E1/E2 intent lines sent that day)
**Triage:** patch → tw-stock-demo v0.0.12 (renamed from "v0.0.11a": the dispatcher accepts only vX.Y.Z; confirmed with the intents, 2026-12-03); Known limit: option (a), accept.
**Approval:** operator, 2026-12-03 — answering "A, B or both" with "Be sure you have fable/argon reviewed and send me intents" (Argon retired; Neon reviews). Triage of the bug to this patch is confirmed with the intents.
**Bug:** `docs/tw-stock-demo/bugs/2026-12-03-tw-stock-demo-kline-low-label-overlaps-axis-labels.md` (proposed P2; unreadable on a phone)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.12` cut from `main` `44da033a` (v0.0.11 merge)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude.
**Risk:** low (one chart option, one test, three panel copies)

## Intent lines (for the operator)

- **I1.** On a phone, the 最低 label on the K-line (TAIEX and stocks) can be read: it sits beside its arrow instead of on
  top of the date labels.
- **I2.** Nothing else on the chart changes: the 最高 label, the arrows, the colours, the dates and the other panels stay as
  they are now.

## Context (inlined; the worker cannot read other specs)

v0.0.11 draws the K-line with the Business Charts (ECharts 5.6.0) panel. `dashboards/echarts/kline.js` is the panel
script; each K-line panel's `options.getOption` is the exact stripped text of that file (`tests/test_assets.py` asserts
it): main dashboard `dashboards/tw-stock-demo.json` panels **1** and **8**, share dashboard
`dashboards/tw-stock-taiex.json` panel **1**. `mark()` in kline.js returns the high and low markers: an arrow at the
candle with a label. Today the low label is `position: 'bottom'`, `distance: 8`, so it is drawn under the arrow, and when
the low candle is near the bottom of the plot the label lands on the X-axis date labels. The high marker uses
`position: 'top'`, `distance: 8`, `align` (right near the right edge, left near the left edge, else centre).

Scripts must not use `fetch`, `XMLHttpRequest`, `WebSocket`, `window`, `document`, `globalThis`, `self`, `parent`,
`frames`, `opener`, `constructor`, `locationService`, `eventBus`, `eval`, `Function(`, `import(` (the safety scan in
`tests/test_echarts_scripts.py`). Label logic must stay stateless.

## Proof (Claude, m4, 2026-12-03, Grafana 12.4.15 + Business Charts 7.3.0, the hub's versions)

Local Grafana, the share dashboard with real TAIEX rows pulled from the public share's query API (201 rows loaded,
2026-02-02..12-03; the dashboard's `now-6M` view renders 2026/06/03..12/03), Playwright at 402 px wide (the operator's
phone), 360 px and 1400 px:

| Render | Result | Evidence (`docs/tw-stock-demo/evidence/`) |
|---|---|---|
| `main` kline.js, 402 px | low label printed over `09/17` and `11/16` — the phone bug reproduced | `2026-12-03-v0.0.11a-proof-low-label-before-phone.png` |
| change below, 402 px, low in right half (11/23) | `最低 35,442.41(11/23)` to the left of the arrow, clear of the dates | `...-after-phone.png` |
| change below, 1400 px | same, clear | `...-after-desktop.png` |
| change below, 402 px, synthetic rows, low in left half (10/14) | label to the right of the arrow, clear; high at the right edge still inside | `...-after-phone-left-half.png` |
| change below, synthetic rows, low on the middle candle (11/17, index 44 of 88), 402 px | label just fits to the plot edge | `...-centre-2026-11-17-402.png` |
| same, 360 px, low on index 43 and 44 | label runs past the plot edge and is clipped (see Known limit) | `...-centre-2026-11-16-360.png`, `...-centre-2026-11-17-360.png` |

## Change

In `mark()` (kline.js), the low marker's label becomes: `position: 'left'` when the low's index `chosen` is past the
middle (`chosen > (dates.length - 1) / 2`), otherwise `position: 'right'`; `distance: 6`; no `align` (ECharts aligns
side labels itself). So one candle → `right`; two candles, low on the second → `left`; an odd count's exact middle →
`right`; four candles: index 1 → `right`, index 2 → `left`. The high marker's label keeps `position: 'top'`, `distance: 8`, `align` exactly as now. Arrow symbol, rotation,
offset, size and colour are unchanged for both. The prototype used:

```js
label: { show: true, formatter: (params) => params.data.value, color, ...(direction === 'max' ? { position: 'top', distance: 8, align } : { position: chosen > (dates.length - 1) / 2 ? 'left' : 'right', distance: 6 }) }
```

Copy the new stripped kline.js text into the three panels' `getOption`. Update `tests/test_echarts_scripts.py`:

- Low marker side, one fixture each: 1 candle → `right`; 2 candles, low on index 1 → `left`; 4 candles, low on index 1
  → `right` and on index 2 → `left`; plus today's fixture.
- Pin the whole label and symbol, not just the position (both reviewers: today's asserts would let `align`, `distance`,
  size or colour change unnoticed). Low: `label == {"show": True, "color": "#73bf69", "position": <side>, "distance": 6}`
  with no `align` key (compare everything but the `formatter` function). High: `label` has `show: True`,
  `color: "#f2495c"`, `position: "top"`, `distance: 8`, and `align` `"center"` for a middle high, `"right"` for a high on
  the last candle, `"left"` for a high on the first. Both: `symbol == "arrow"`, `symbolSize == 12`,
  `itemStyle == {"color": <its colour>}`, rotation and offset as today.

`CHANGELOG.md`: a `## v0.0.12 (unreleased)` line.

## Known limit (operator decides with the intents)

When the period low falls on a candle near the middle of the chart, each side has only half the plot. At 402 px (the
operator's phone) the label just fits; at 360 px it runs past the plot edge and is clipped (proof rows above). Lows near
either end, the common case and today's TAIEX, are clear at both widths. Options: (a) accept and record it — the
hover tooltip still shows the value; (b) put the date on a second line (`最低 35,442.41` / `(11/23)`), about 40% narrower,
which fits at 360 px but no longer matches the friend's one-line sample. Claude recommends (a).

## Files

| File | Change |
|---|---|
| `dashboards/echarts/kline.js` | low label position as above |
| `dashboards/tw-stock-demo.json`, `dashboards/tw-stock-taiex.json` | sync `getOption` of main panels 1, 8 and share panel 1 only |
| `tests/test_echarts_scripts.py` | low label side tests (both halves); high unchanged |
| `CHANGELOG.md` | v0.0.12 line |

## What NOT to do

- Do not change bars.js, SQL, panel ids, `gridPos`, titles, descriptions, uids, the high marker, axis or grid options.
- Do not add npm dependencies, CI steps or any banned name; keep no state between calls.
- Do not edit the frozen run spec; report a needed change to an unlisted file.

## Contract readers

- `options.getOption` of main panels 1, 8 and share panel 1 (writer: this change; reader: Business Charts in viewers'
  browsers). Test readers: `tests/test_assets.py:284-301` (getOption equals the stripped script, `markPoint` present),
  `tests/test_assets.py:345-355` (share panel 1 equals main panel 8), `tests/test_echarts_scripts.py:43-51` (marker
  asserts; line 48's `"bottom"` must change). Packaging: `kustomization.yaml:23,30` (ConfigMaps, unchanged). Panels 7, 9 and
  share 2 use bars.js and do not change. `docs/data-model.md:60` and `README.md:11` mention the markers but not their
  label placement: no doc change.
- The hub serves whatever tw-stock-demo commit k3d-manager pins in
  `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (`targetRevision`). After the PR merges, Claude bumps that pin
  to the merge commit on the open k3d-manager release branch, and the operator runs `make hub-deploy` (v0.0.11 missed
  this step; it is listed here so it is not missed again).

## Acceptance

```yaml
must:
  - id: M1
    text: The low marker label is position "left" when chosen > (dates.length - 1) / 2, else "right", with distance 6 and no align (1 candle right; 2 candles index 1 left; 4 candles index 1 right, index 2 left).
  - id: M2
    text: The high marker label (show, colour, top, distance 8, align by position), both markers' symbol, rotation, offset, size 12 and colour, and every other option are unchanged, pinned by full-dict asserts.
  - id: M3
    text: The three K-line panels' getOption equal the stripped kline.js; make test-all green with REQUIRE_NODE=1.
must_not:
  - id: N1
    text: The low marker label is never position "bottom".   # red on 44da033a (test line 48 asserts "bottom" today)
  - id: N2
    text: The low label never falls back to one side for both halves.   # red on a mutant hard-coding position 'left'
interface:
  - getOption text of main panels 1, 8 and share panel 1 (unchanged contract, new label placement)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2]
    command: Claude runs make test-all (with Docker test-sql) outside the sandbox; the new tests against 44da033a's kline.js (red) and the N2 mutant; and the old and new kline.js on the same fixtures through the Node harness, diffing the JSON so the only difference is the low marker's label (position, distance, align removed)
    intent: "Proves before release that the low label is moved beside its arrow on both sides of the chart, and that nothing else in the chart changed."
  - id: E2
    kind: live
    proves: [M1]
    command: after merge, pin bump and hub-deploy, Claude renders the friend's public share at 402 px and 1400 px (Playwright) with 0 console errors and the 最低 label clear of the date labels, the axis labels and the plot edge; live data shows only the side today's low is on (the other side is proven by E1 and the synthetic proof). The operator checks on the phone, pass or fail, main dashboard panel 8 (TAIEX) and panel 1 (2330)
    intent: "Shows on the real site, at phone width, that the 最低 label can be read and no longer covers the dates, on the friend's link and on both main K-line panels."
```

## Worker environment

No network (no PyPI, no npm) and no Docker. Node is on PATH for the script tests. Worker gate:
`make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests` (`tests/test_sql.py` skips without
`psql`). `make test-all` also runs the Docker `test-sql` target, so it is Claude's verify and land gate, outside the
sandbox.

## Review dispositions (rev 1 → rev 2, 2026-12-03)

| # | Finding (reviewer) | Disposition |
|---|---|---|
| 1 | M2/I2 not proven: high `align`/`distance`, sizes, colours unasserted (Fable 1, Neon 2) | Taken: full-dict asserts; E1 adds an old/new JSON diff |
| 2 | Split boundary unpinned; 2 candles put the last-candle low outward (Fable 2, Neon 3) | Taken: `chosen > (dates.length - 1) / 2`, four boundary fixtures |
| 3 | Middle-candle low at phone width unproven (Fable 3, Neon 4) | Taken: rendered at 402 and 360 px; fits at 402, clips at 360; Known limit section, operator chooses |
| 4 | E2 overstates: live shows one side; main panels unnamed (Fable 4, Neon 5) | Taken |
| 5 | Worker gate `make test-all` runs Docker test-sql (Neon 1) | Taken: worker gate is lint + pytest; make test-all is Claude's gate |
| 6 | Proof row range vs `now-6M` (Neon 6) | Taken |
| 7 | Reader citations (Fable 5, Neon 7) | Taken |
