# tw-stock-demo v0.0.11a — the 最低 label sits beside its arrow, never on the date row

**Status:** READY rev 1 — awaiting operator intent approval (Fable + Neon review first)
**Intent approved:** pending
**Approval:** operator, 2026-12-03 — answering "A, B or both" with "Be sure you have fable/argon reviewed and send me intents" (Argon retired; Neon reviews). Triage of the bug to this patch is confirmed with the intents.
**Bug:** `docs/tw-stock-demo/bugs/2026-12-03-tw-stock-demo-kline-low-label-overlaps-axis-labels.md` (proposed P2; unreadable on a phone)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.11a` cut from `main` `44da033a` (v0.0.11 merge)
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

Local Grafana, the share dashboard with real TAIEX rows pulled from the public share's query API (201 rows,
2026-02-02..12-03), Playwright at 402 px wide (the operator's phone) and 1400 px:

| Render | Result | Evidence (`docs/tw-stock-demo/evidence/`) |
|---|---|---|
| `main` kline.js, 402 px | low label printed over `09/17` and `11/16` — the phone bug reproduced | `2026-12-03-v0.0.11a-proof-low-label-before-phone.png` |
| change below, 402 px, low in right half (11/23) | `最低 35,442.41(11/23)` to the left of the arrow, clear of the dates | `...-after-phone.png` |
| change below, 1400 px | same, clear | `...-after-desktop.png` |
| change below, 402 px, synthetic rows, low in left half (10/14) | label to the right of the arrow, clear; high at the right edge still inside | `...-after-phone-left-half.png` |

## Change

In `mark()` (kline.js), the low marker's label becomes: `position: 'left'` when the low's index `chosen` is in the right
half (`chosen > dates.length / 2`), otherwise `position: 'right'`; `distance: 6`; no `align` (ECharts aligns side labels
itself). The high marker's label keeps `position: 'top'`, `distance: 8`, `align` exactly as now. Arrow symbol, rotation,
offset, size and colour are unchanged for both. The prototype used:

```js
label: { show: true, formatter: (params) => params.data.value, color, ...(direction === 'max' ? { position: 'top', distance: 8, align } : { position: chosen > dates.length / 2 ? 'left' : 'right', distance: 6 }) }
```

Copy the new stripped kline.js text into the three panels' `getOption`. Update `tests/test_echarts_scripts.py`: the low
marker's label is `left` for a low in the right half and `right` for a low in the left half (two fixtures), never
`bottom`, and has no `align`; the high marker assertions stay as they are. `CHANGELOG.md`: a `## v0.0.11a (unreleased)`
line.

## Files

| File | Change |
|---|---|
| `dashboards/echarts/kline.js` | low label position as above |
| `dashboards/tw-stock-demo.json`, `dashboards/tw-stock-taiex.json` | sync `getOption` of main panels 1, 8 and share panel 1 only |
| `tests/test_echarts_scripts.py` | low label side tests (both halves); high unchanged |
| `CHANGELOG.md` | v0.0.11a line |

## What NOT to do

- Do not change bars.js, SQL, panel ids, `gridPos`, titles, descriptions, uids, the high marker, axis or grid options.
- Do not add npm dependencies, CI steps or any banned name; keep no state between calls.
- Do not edit the frozen run spec; report a needed change to an unlisted file.

## Contract readers

- `options.getOption` of main panels 1, 8 and share panel 1 (writer: this change; reader: Business Charts in viewers'
  browsers; `tests/test_assets.py` equality check). Panels 7, 9 and share 2 use bars.js and do not change.
- The hub serves whatever tw-stock-demo commit k3d-manager pins in
  `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (`targetRevision`). After the PR merges, Claude bumps that pin
  to the merge commit on the open k3d-manager release branch, and the operator runs `make hub-deploy` (v0.0.11 missed
  this step; it is listed here so it is not missed again).

## Acceptance

```yaml
must:
  - id: M1
    text: The low marker label is position "left" when the low is in the right half of the dates and "right" when it is in the left half, with no align.
  - id: M2
    text: The high marker label, both arrows' symbol/rotation/offset/size/colour, and every other option are unchanged.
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
    command: make test-all (REQUIRE_NODE=1); Claude runs the new tests against 44da033a's kline.js (red) and the N2 mutant
    intent: "Proves before release that the low label is moved beside its arrow on both sides of the chart, and that nothing else in the chart changed."
  - id: E2
    kind: live
    proves: [M1]
    command: after merge, pin bump and hub-deploy, Claude renders the friend's public share at 402 px and 1400 px (Playwright) and checks the 最低 label is clear of the date labels; operator glances at the main dashboard on the phone
    intent: "Shows on the real site, at phone width, that the 最低 label can be read and no longer covers the dates."
```

## Worker environment

No network (no PyPI, no npm). Node is on PATH for the script tests. Postgres SQL tests are skipped in the sandbox
(Claude runs them). Gate: `make test-all` with `REQUIRE_NODE=1`.
