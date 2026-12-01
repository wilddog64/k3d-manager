# tw-stock-demo v0.0.3a — use the nested last trade (`trade.z`) before the midpoint (PR #4 review fix)

**Status:** LIVE-VERIFIED — tw-stock-demo@880c079d (tag v0.0.3); hub 2026-11-30 18:35 PST; intents approved
**Tracked:** tw-stock-demo (OOB repo); child of [`tw-stock-demo-v0.0.3-live-price-between-trades.md`](tw-stock-demo-v0.0.3-live-price-between-trades.md) (no slot)
**Approval:** operator 2026-11-30 — "can you fix the bug then release?" (Fable stands in for Argon on reviews)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.3` (head `69d9443`, PR #4 open to `main`)
**Risk:** low (poller parsing only)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "Approved" (V3A-E1, V3A-E2 as shown)

## Why

Fable's blind review of PR #4, verified by Claude in the intraday fixture and a live MIS probe (2026-12-01T01:54Z):
every MIS row carries a nested `trade` object whose `z` is the real last trade price even when the top-level `z` is
`"-"` (fixture 2330: `trade.z` `2305.0000` at `09:46:25`, while the midpoint gives 2307.5). The real last trade is
the better live price. Also: the `> 0` guards are untested, and two conditionals are dead.

## Change

1. `stockdemo/parse.py` `parse_mis`, new order within one snapshot: top-level `z` (`price_source="trade"`) → `trade.z` when `trade` is a dict and its `z` is a number (`"last_trade"`) → bid/ask midpoint (`"mid"`) → one side (`"bid"`/`"ask"`) → None. Keep the `> 0` guards. Remove the dead `if bid_values` / `if ask_values` conditionals (`str.split` never returns an empty list).
2. Tests:
   - intraday fixture: every code now yields `price_source == "last_trade"` with hard-coded prices 2330 → 2305, 2317 → 227.5, 2454 → 4085, 0050 → 98.3, 6488 → 609, and hard-coded `change_percent` for 2330 ((2305-2280)/2280*100, compare as Decimal);
   - keep the midpoint and one-side cases using rows WITHOUT a `trade` key, and assert their `change_percent` values;
   - a row with top-level numeric `z` and a different `trade.z` uses the top-level `z`;
   - zero-leading bid: `z="-"`, no `trade`, `b="0.0000_2300_"`, `a="2310_"` yields the ask (2310) with `price_source == "ask"`;
   - kept price with `prev_close` missing yields `change_percent is None` and still `poll_once()` True, `errors == 0`.
3. Docs: wherever the order "trade → midpoint → one side → kept" is written (docs/architecture.md, docs/data-model.md, docs/data-sources.md, docs/development.md, docs/operations.md), insert the nested last trade (`trade.z`) after the top-level `z`. In docs/data-sources.md describe `trade` as the last trade object (`t`, `v`, `z`). README.md milestone table: add a v0.0.3 row "live price between trades" done.
4. CHANGELOG v0.0.3 line: mention the nested last trade.

## What NOT to Do

- Do not change metric names, the dashboard, manifests, SQL, the poll interval or market-hours logic.
- Do not edit either fixture. No network calls in tests.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | edit |
| `tests/test_parse.py` | edit |
| `tests/test_live.py` | edit |
| `docs/architecture.md` | edit |
| `docs/data-model.md` | edit |
| `docs/data-sources.md` | edit |
| `docs/development.md` | edit |
| `docs/operations.md` | edit |
| `README.md` | edit |
| `CHANGELOG.md` | edit |

## Contract readers

Same as the parent: metric names and labels are unchanged; `parse_mis` is called only by `stockdemo/live.py`. Claude
bumps the k3d-manager ApplicationSet pin (`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`) after this lands.

## Acceptance

```yaml
must:
  - id: V3A-M1
    text: between trades every stock reports its real last trade price (trade.z) before any midpoint
must_not:
  - id: V3A-N1
    text: a midpoint or one-side price is reported while the snapshot carries a numeric trade.z
  - id: V3A-N2
    text: a zero best bid or ask is averaged into the price
evidence:
  - id: V3A-E1
    proves: [V3A-M1, V3A-N1, V3A-N2]
    kind: offline
    command: make test && make lint (worker and Claude, outside the sandbox)
    intent: >-
      Using the real snapshot from market hours, each stock shows the price of its actual last trade, not an estimate
      from the bid and ask.
  - id: V3A-E2
    proves: [V3A-N1, V3A-N2]
    kind: offline
    command: Claude mutants (a) skip trade.z, (b) midpoint before trade.z, (c) drop the > 0 guards; each must fail make test
    intent: >-
      I break each rule on purpose and confirm a test catches it.
interface:
  - python -m stockdemo.live
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. The worktree `.git` is read-only:
do not commit; list the changed files in your last message.
