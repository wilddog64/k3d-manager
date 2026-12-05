# Blind review (fable) — tw-stock-demo v0.0.19 spec (近10個交易日 two decimals)

**Reviewer:** Fable, blind read-only subagent
**Spec:** `docs/plans/tw-stock-demo-v0.0.19-recent-days-two-decimals.md` rev 1 (`d9dc3f74`)
**Captured:** 2026-12-05, summary of the reviewer's output; all 7 findings taken in rev 2

**Priority (bug doc alone):** P3. **Verdict:** APPROVE WITH NITS.

Confirmed against Grafana `v12.4.15`: `locale()` sets only `maximumFractionDigits`; with no unit `getValueFormat('none')`
→ `toFixed` pads `40474.3` → `40474.30`; `canTrimTrailingDecimalZeros` is off when `decimals` is set; N1 red on
`16d20fe1`; nothing weakened; the phone-fit test reads widths only; every line reference matches.

| # | Severity | Finding | Rev 2 |
|---|---|---|---|
| 1 | Medium | Intents do not say the thousands separator goes (`40474.30`, not `40,474.30`) | Trade-off line in spec and bug doc; both intents name it |
| 2 | Low | A whitespace `currency:financial: ` symbol would keep the separator (implementation detail) | Named as rejected in Context |
| 3 | Low | E2 only discriminates while a row ends in 0; `proves` omits N1 | E2 regex `^[0-9]+\.[0-9]{2}$` (no comma), records the 0-ending row, `proves: [M1, N1]` |
| 4 | Low | `40963.46` does not prove trailing-zero behaviour | Cites `displayProcessor.ts:82-85` |
| 5 | Nit | `"unit" not in json.dumps(...)` could trip on any string | Structural assert on defaults and override property ids |
| 6 | Nit | Three unaffected readers unlisted | Added to Contract readers |
| 7 | Nit | M2 needs Docker; the worker has none | Worker environment: report `make test-all` as not run |
