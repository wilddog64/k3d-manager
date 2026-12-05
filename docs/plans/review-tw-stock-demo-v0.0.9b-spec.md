# Blind spec review brief — tw-stock-demo v0.0.9b (MA lines without points)

**Status:** review brief, 2026-12-02
**Repo / branch:** `tw-stock-demo`, `v0.0.9` (`3c564ef`), read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Approved"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

The spec below (rev 1, inlined). Read the code it touches in this worktree; do not trust the spec's quotes.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json`, `tests/test_assets.py`, `CHANGELOG.md` | read only |

## Questions

1. Is `custom.showPoints: "never"` as a field override the right Grafana 12.x property for the extra fields a
   candlestick panel draws as lines (`includeAllFields: true`)? Would it also hide anything that must stay?
2. Is each `must_not` red on the pre-fix code as stated? Any mutant that passes the proposed test?
3. Anything missing or to cut?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.

---

## The spec (rev 1, inlined)

## tw-stock-demo v0.0.9b — K-line moving averages drawn as lines, without a dot on every day

**Status:** DRAFT rev 1 — awaiting operator intent approval and Neon blind review; not dispatched
**Approval:** operator, 2026-12-02 — "Go for 0.0.10", then "Can we do this at 0.0.9?" (moved from the v0.0.10 stub; ships with the v0.0.9 promote)
**Bug:** [`2026-12-02-tw-stock-demo-taiex-ma-lines-drawn-as-dots.md`](../tw-stock-demo/bugs/2026-12-02-tw-stock-demo-taiex-ma-lines-drawn-as-dots.md) (cause confirmed by the reporter's screenshot)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.9` (`3c564ef`, already merged to main as `2a50ef5`); then PR `v0.0.9` → `main`
**Risk:** low. One display property on eight field overrides; no SQL, no data.
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-02

### Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the people with a hub Grafana login who read the K-line charts (the reporter first).
2. **Must never:** change any price, average or candle; it only changes how the four average lines are drawn.
3. **Done when:** the MA lines on both K-line charts (the selected stock and TAIEX) are plain lines at every zoom,
   with no dot on each trading day.

### Why

Grafana 12.4.15 defaults a line's `showPoints` to `auto`, which draws a marker on every value when the data is sparse
for the panel's width. Neither K-line panel sets it, so zoomed in (and on the wider TAIEX panel even at the 6-month
default) every MA line carries a dot per trading day. Reporter, 2026-12-02: "均線上有一點一點, 可能要改預設值".

### Change 1 — `dashboards/tw-stock-demo.json`

In panel 1 ("K-line ${code:text}") and panel 8 ("TAIEX 加權指數"), each of the four overrides matching `ma5`, `ma10`,
`ma20`, `ma60` today has two properties, `color` and `custom.lineWidth`. Append a third to each, after
`custom.lineWidth`:

```json
{"id": "custom.showPoints", "value": "never"}
```

Eight overrides in all. Keep the file's existing formatting (2-space JSON as written by the repo today); nothing else
changes: no SQL, no other panel, no `defaults`, no layout.

### Change 2 — `tests/test_assets.py`

Add `test_dashboard_v009b_ma_lines_no_points`: for panels 1 and 8 and each of `ma5`, `ma10`, `ma20`, `ma60`, the
override's properties contain `{"id": "custom.showPoints", "value": "never"}`, and its `color` and `custom.lineWidth`
properties are unchanged (`lineWidth` 1; colors `#f2cc0c`, `#8ab8ff`, `#ca95e5`, `#ff9830`). The existing assertion that
panel 8's overrides equal panel 1's (line 301) stays.

### Change 3 — `CHANGELOG.md`

One line under the v0.0.9 entry: "K-line moving averages draw as plain lines (no dot on every trading day)".

### What NOT to do

- No change to any `rawSql`, `stockdemo/`, `sql/`, `deploy/`, fixtures, other panels, or `README.md`/`docs/`.
- Do not set `showPoints` in `fieldConfig.defaults` (candles must not change); overrides only.
- Do not weaken or delete any existing assertion. No network.

### Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | Change 1 |
| `tests/test_assets.py` | Change 2 |
| `CHANGELOG.md` | Change 3 |

### Contract readers

- Panels 1 and 8 field overrides: read by Grafana on the hub (dashboard ConfigMap via the sidecar) and by
  `tests/test_assets.py` (`test_dashboard_v004a_features` colors at :200-203, the panel 8 = panel 1 equality at :301).

### My fill-ins (operator: keep or cut)

1. Both panels, not only TAIEX: the screenshot was zoomed in, and at that zoom 0050's chart draws dots too.
2. `never` rather than `auto` with a smaller point size: the reporter wants plain lines, as in Taiwan charting tools.

### Acceptance

```yaml
must:
  - id: M1
    text: "the ma5, ma10, ma20 and ma60 overrides in panels 1 and 8 each carry custom.showPoints = never"
  - id: M2
    text: "their colors and lineWidth, the panels' SQL, defaults and every other panel are unchanged"
must_not:
  - id: N1
    text: "an MA line on either K-line panel falls back to Grafana's auto points"
    red_on_prefix: "2a50ef5 has no showPoints on any override: the new test fails on all eight"
  - id: N2
    text: "the fix lands on one panel only"
    red_on_prefix: "mutant removing showPoints from panel 8 only: the new test and the :301 equality fail"
  - id: N3
    text: "the fix is applied through defaults, touching the candles"
    red_on_prefix: "invariant on 2a50ef5 (defaults carry no showPoints); pinned by M2 — mutant adding showPoints to panel 1 defaults fails the new test"
evidence:
  - id: E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    command: "Claude on m4, pyflakes 3.2.0 venv: make test-all green; new test red on 2a50ef5; mutants N2, N3 and showPoints=auto each red; git diff limited to the eight overrides, the new test and one CHANGELOG line"
    intent: "The tests fail if any moving-average line on either K-line chart can show a dot on every trading day again, and the candles, prices and averages are untouched."
  - id: E2
    proves: [M1]
    kind: live
    command: "after the operator's v0.0.9 hub-deploy: Claude reads the provisioned dashboard JSON on the hub (read-only) for showPoints=never on the eight overrides; the operator (or the reporter) sends a screenshot of a zoomed-in K-line"
    intent: "On the hub after the v0.0.9 deploy, the moving averages on both K-line charts are plain lines with no dots, even zoomed in."
interface:
  - "dashboard panels 1 and 8 fieldConfig.overrides; tests/test_assets.py; make test-all"
```

### Worker environment

Repo tw-stock-demo, task branch from `v0.0.9`. No network. `make lint` and `make test` offline; `make test-sql` needs
docker and may be unavailable: say so, and Claude runs it.

### Worker definition of done

Changes 1-3 only; `make lint` and `make test` green. Last message: the diff summary, exact commands and counts, and
anything you could not run.
