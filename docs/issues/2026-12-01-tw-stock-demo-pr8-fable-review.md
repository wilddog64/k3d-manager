# tw-stock-demo PR #8 (v0.0.7) — Fable blind review

**Date:** 2026-12-01 · **Reviewer:** Fable (blind, read-only) · **Head:** `7746042` · **Verdict:** APPROVE

Diff `main...v0.0.7` (one commit, 4 files, +91/-3). Fable ran: `make test` 31 passed / 3 skipped; `make test-sql` 3 passed;
6 mutants on `test_dashboard_v005_polish` (unit `percentunit`, decimals 1, P/E matcher `pb`, `defaults.unit` added,
`fieldConfig` removed, `transformations: []` added), all red, with a no-op re-serialisation control passing. Grafana
v12.4.15 read at the tag: `byName` matches `field.name` (`nameMatcher.ts`), `toPercent` prints the value with `%`
(no ×100). Spec match confirmed: placement, literal constant, docs and CHANGELOG wording, only the four listed files.

## Findings and dispositions

1. **nit** — override list equality is order-sensitive (`tests/test_assets.py:268`); strict but safe, already noted in
   the spec. **No action.**
2. **nit** — v0.0.7 assertions live in `test_dashboard_v005_polish` (spec-mandated). **No action.**
3. **open point** — `percent` is right only if TWSE `DividendYield` is already a percentage. **Resolved by Claude** from
   the live hub data (V6A-E4 capture): 2317 鴻海 `3.15`, 2330 台積電 `0.96`, 2454 聯發科 `1.34` — realistic yields in percent
   (as fractions they would mean 315 %, 96 %, 134 %). The V7-E2 screenshot confirms the rendering.
