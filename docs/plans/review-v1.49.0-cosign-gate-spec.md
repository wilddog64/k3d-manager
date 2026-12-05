# Blind spec review brief — v1.49.0 cosign signature gate on (fix A)

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "go with recommended fix A" (the spec's E1/E2 intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-cve-promoter-cosign-gate-on.md`; `docs/bugs/2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob.md`; `scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml`; `scripts/etc/argocd/platform-ops/app-cve-scan.sh` (`:1-40`, `:760-840`, `:925-965`); `scripts/tests/plugins/app_cve_scan.bats`; `docs/howto/image-signing.md` | read only |

## Questions

1. With the change, can the gate break every promotion (cosign missing, wrong PATH, key unreadable as uid 65534,
   network to github.com, init failure mode)? Is failing the init container the right failure mode?
2. Is the init script safe: pinned image, checksum before use, atomic move, no shell injection, non-root?
3. Are Files and Contract readers complete? Does every existing `app_cve_scan.bats` manifest test stay green? Will N1
   go red on pre-fix, and do the mutants cover N2?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
