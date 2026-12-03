# Blind PR review brief — tw-stock-demo PR #12 (v0.0.10 → main)

**Status:** review brief, 2026-12-02
**Repo / branch:** `wilddog64/tw-stock-demo` at `/Users/cliang/src/gitrepo/personal/tw-stock-demo`; diff `origin/main..origin/v0.0.10` (`ce02251`, `12d2073`). Read only.
**Intent approved:** operator, 2026-12-02
**Intent approval words:** PR review per the merge gate (blind Neon review for repos without Copilot)
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| tw-stock-demo `dashboards/`, `tests/`, `.github/workflows/ci.yml`, `kustomization.yaml`, `README.md`, `docs/`, `CHANGELOG.md` | read only |

## Questions

1. Correctness: does the TAIEX dashboard's MA5 SQL compute the signal right (lags, NULL handling, the 10-row table)? Do panels 1–2 really equal the main dashboard's panels 8–9?
2. Sharing safety: can the public TAIEX dashboard reach any data source or query other than `tw-stock-pg` TAIEX rows?
3. CI: supply chain and token safety for a public repo; does the guard test pin the whole workflow?
4. Anything in README/docs/CHANGELOG that is false.

## Output

Verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES), then numbered findings: severity, file:line, problem, fix. No praise.
