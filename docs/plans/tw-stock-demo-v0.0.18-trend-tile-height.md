# tw-stock-demo v0.0.18 — 均線趨勢 tile back to its v0.0.16 height

**Status:** LANDED — tw-stock-demo@5501d78b (2026-12-04); Claude verify passed, offline_tested mark recorded (evidence `~/.local/share/k3d-manager/worktrees/v0.0.18/tsd-v0018-trend-tile.run/claude-verify-evidence.txt`); PR https://github.com/wilddog64/tw-stock-demo/pull/20 open; blind Neon PR review next
**Source:** `docs/tw-stock-demo/bugs/2026-12-04-tw-stock-demo-trend-tile-stretched-into-red-block.md`
**Operator decision (2026-12-04):** "do A" (tile back to h 3; accept an empty area beside Valuation on desktop)
**Intent approved:** operator, 2026-12-04
**Repo / branch:** `wilddog64/tw-stock-demo`, new branch `v0.0.18` from `main` @ `bd631a04`
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (one gridPos value and its test asserts)

## Context (inlined)

`dashboards/tw-stock-demo.json` panel 11 is a stat tile titled `均線趨勢 ${code:text}` with `colorMode: background`.
Grafana's stat panel sizes its value text to the panel, so a tall tile becomes a large solid-color block. v0.0.17 set its
`gridPos` to `{"x": 8, "y": 34, "w": 16, "h": 7}` to fill desktop space beside Valuation (panel 3,
`{"x": 0, "y": 29, "w": 8, "h": 12}`). Before v0.0.17 it was `h: 3`. The panels right of Valuation are 4, 5, 6 at
y 29–34 and panel 11 at y 34; panel 10 starts at y 41 across the full width, so a shorter tile leaves an empty
16 × 4 area at x 8–24, y 37–41. Grafana does not move panel 10 up (it spans all 24 columns and Valuation occupies
x 0–8 until y 41). Phones stack panels in position order, so the empty area does not show there.

## Change

1. `dashboards/tw-stock-demo.json` panel 11 `gridPos` `{"x": 8, "y": 34, "w": 16, "h": 7}` →
   `{"x": 8, "y": 34, "w": 16, "h": 3}`. Nothing else in either dashboard changes.
2. `tests/test_assets.py`: `expected_grid` (`:224`) entry `11` → `{"x":8,"y":34,"w":16,"h":3}`;
   `test_dashboard_v009_trend` tile assert (`:320`) → `{"x":8,"y":34,"w":16,"h":3}`.
3. `CHANGELOG.md`: new `## v0.0.18 (unreleased)` at the top: "The 均線趨勢 tile is back to its v0.0.16 height (v0.0.17
   stretched it into a large color block)."

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | 1 |
| `tests/test_assets.py` | 2 |
| `CHANGELOG.md` | 3 |

## What NOT to do

- Do not change any other panel, gridPos, option or query; do not move panel 10 or Valuation.
- Do not weaken or delete any other assertion. Do not edit the frozen run spec. Do not commit.

## Contract readers

Panel 11 `gridPos` is read only by `tests/test_assets.py:224` (`expected_grid`, with `_disjoint`) and `:320`.
`docs/data-model.md` does not mention panel heights. The hub reads the dashboard through the ArgoCD pin
(k3d-manager `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`, bumped after merge).

## Acceptance

```yaml
must:
  - id: M1
    text: Main panel 11's gridPos is {x 8, y 34, w 16, h 3}; every other panel on both dashboards is unchanged from bd631a04; the main dashboard's panels stay disjoint.
  - id: M2
    text: make test-all (pyflakes 3.2.0, Docker test-sql) is green.
must_not:
  - id: N1
    text: The 均線趨勢 tile is never taller than 3 grid rows.   # red on bd631a04 (h 7) under the new test_assets
interface:
  - dashboards/tw-stock-demo.json panel 11 gridPos
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1]
    command: make test-all by Claude on the task branch; bd631a04's dashboard under the new tests (red); a dashboard diff against bd631a04 shows only panel 11 gridPos.h
    intent: "Proves before release that the 均線趨勢 tile is back to its old thin size and that nothing else on either dashboard moved."
  - id: E2
    kind: live
    proves: [M1]
    command: after merge, pin bump and hub-deploy, the operator's logged-in desktop and phone views of the main dashboard show the tile as a thin strip; Claude confirms the ConfigMap's panel 11 gridPos h 3
    intent: "Shows on the live dashboard that the 均線趨勢 tile is a thin colored strip again, not a big red block, on desktop and phone."
```

## Worker environment

No network and no Docker. Worker gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`
(pyflakes may be missing; then run the pytest part and say so).
