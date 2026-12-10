# Blind spec review brief — lib-foundation v0.5.15 cross-spawn override (P1 CVE)

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind)
**Repo:** read k3d-manager `k3d-manager-v1.49.0` (the spec) and lib-foundation `origin/main` @ a094ce5 (the target), read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "write the lib-foundation P1 spec, and have neon/fable review then send me the intents"
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/lib-foundation-v0.5.15-acg-cross-spawn-override.md`; `docs/bugs/2026-12-05-acg-node-deps-cross-spawn-critical-cve.md`; lib-foundation `scripts/lib/acg/package.json`, `scripts/lib/acg/package-lock.json` (cross-spawn entry), `.github/workflows/ci.yaml`, `Makefile`, `CHANGE.md`, `scripts/lib/acg/tests/providers/` | read only |

## Questions

1. Is hand-editing three lockfile fields safe given `npm ci`'s consistency check, and is the proof in Context sufficient?
   Any lock field the spec missed (e.g. a root `overrides` record, peer metadata)?
2. Does the guard test catch what it claims (N1, N2) and avoid vacuous assertions? Will it go red on a094ce5?
3. Is accepting the glob moderate justified by the evidence? Is the P1 still right given every cross-spawn advisory is
   Windows-only and the path is dev-only jest tooling, or should it be lower?
4. Are Files and Contract readers complete (Dependabot #99/#100, the k3d-manager subtree, CI)?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
