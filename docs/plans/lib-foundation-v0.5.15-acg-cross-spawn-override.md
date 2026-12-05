# lib-foundation v0.5.15 — pin the ACG tooling's transitive cross-spawn to a fixed version (P1 CVE)

**Status:** SPEC — 2026-12-05; Neon review next, then intents
**Source:** `docs/bugs/2026-12-05-acg-node-deps-cross-spawn-critical-cve.md` (P1, operator 2026-12-05: "go with P1 as you said")
**Operator request (2026-12-05):** "write the lib-foundation P1 spec, and have neon/fable review then send me the intents"
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/lib-foundation`, new branch `release/v0.5.15` from `origin/main` @ `a094ce5` (v0.5.14 shipped 2026-12-01, PR #98)
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (one npm `overrides` entry, three lockfile fields, one guard test; dev-only tooling)
**Follow-up (not this spec):** subtree-pull lib-foundation v0.5.15 into k3d-manager `k3d-manager-v1.49.0`, which clears the four Dependabot alerts there. The P1 blocks the k3d-manager v1.49.0 release PR until then.

## Context (inlined; proven 2026-12-05, m4, node v26.14.0, npm 11.21.3, scratch copy, not the checkout)

`scripts/lib/acg/package.json` (identical on `origin/main` and `release/v0.5.14`): dependencies `playwright ^1.58.2`;
devDependencies `@playwright/test ^1.58.2`, `jest ^29.7.0`; no `overrides`. The lock pins `cross-spawn 7.0.6` and
`glob 7.2.3`.

- **Path:** `jest@29.7.0 → @jest/core → jest-changed-files → execa@5.1.1 → cross-spawn@7.0.6` (dev only).
  `glob@7.2.3` comes from `@jest/reporters`, `test-exclude` (via `babel-plugin-istanbul`), `jest-config`, `jest-runtime`.
- **Advisories** (`npm audit`): cross-spawn 7.0.0–7.1.0, critical GHSA-ghv9-86vm-4v8m, high GHSA-m6qr-m48x-3xhh, high
  GHSA-w3gc-668g-rf8f, **all Windows-only** (command/argument injection when spawning on Windows). glob ≤ 14.0.5,
  moderate GHSA-c6wh-w8c3-cv3g: an absolute `ignore` pattern is bypassed when `root`/`cwd` contains braces.
- **Fix proven:** `"overrides": {"cross-spawn": "^7.1.1"}` → `npm install` resolves `cross-spawn@7.1.2`; the lockfile diff
  is exactly one entry (`node_modules/cross-spawn`: version, resolved, integrity); `npm ci` rc 0; `npm run check` rc 0;
  `npx jest` 8/8 suites, 85/85 tests; `npx jest --coverage` works; `npm audit`: critical and both highs gone.
- **Control:** override in `package.json` with the **old** lock → `npm ci` rc 1. CI (`.github/workflows/ci.yaml`
  `acg (node)`: `npm ci`, `npm run check`, `npm test`) therefore refuses a half-done change.
- **glob is not overridden:** `"glob": "^14.0.6"` resolves and plain `jest` passes, but `jest --coverage` crashes
  (`TypeError: [BABEL]: The "original" argument must be of type function` in `babel-plugin-istanbul`, written for the
  glob 7 API). The glob moderate is accepted until jest moves off glob 7.

## Change

1. `scripts/lib/acg/package.json`: add a top-level key after `devDependencies`:
   ```json
     "overrides": {
       "cross-spawn": "^7.1.1"
     },
   ```
2. `scripts/lib/acg/package-lock.json`: in the `"node_modules/cross-spawn"` entry only, change three values (the worker has
   no network; these are the values `npm install` produced in the proof):
   - `"version": "7.0.6"` → `"version": "7.1.2"`
   - `"resolved": "https://registry.npmjs.org/cross-spawn/-/cross-spawn-7.0.6.tgz"` →
     `"resolved": "https://registry.npmjs.org/cross-spawn/-/cross-spawn-7.1.2.tgz"`
   - `"integrity": "sha512-uV2QOWP2nWzsy2aMp8aRibhi9dlzF5Hgh5SHaB9OiTGEyDTiJJyx0uy51QXdyWbtAHNua4XJzUKca3OzKUd3vA=="` →
     `"integrity": "sha512-8BPK2r+sKWC8sDinRwLwrFMq2lXTBBwzYYEB9LiCznfMurOi4FOvQflq3XOLGG+HPdMSVpe+k/s96+AtDEOgPg=="`
   Nothing else in the lockfile changes (its `dependencies`, `engines`, `dev`, `license` stay as they are).
3. New `scripts/lib/acg/tests/providers/dependency_pins.test.js` (matches the `jest.testMatch`), using only Node's `fs`
   and `path`: read `../../package.json` and `../../package-lock.json` relative to the test file and assert
   - `pkg.overrides["cross-spawn"] === "^7.1.1"`;
   - the lock's `packages["node_modules/cross-spawn"].version` is `>= 7.1.1` (compare numeric major/minor/patch; do not
     add a semver dependency);
   - the lock's cross-spawn `resolved` URL ends with `cross-spawn-<that version>.tgz` and `integrity` starts with `sha512-`;
   - there is no `glob` key in `pkg.overrides` (the coverage break above).
4. `CHANGE.md`: under `## [Unreleased]`, `### Security` with one bullet: ACG tooling overrides the transitive
   `cross-spawn` to `^7.1.1` (7.1.2), clearing GHSA-ghv9-86vm-4v8m (critical) and GHSA-m6qr-m48x-3xhh /
   GHSA-w3gc-668g-rf8f (high), all Windows-only; `glob` stays at 7.2.3 (moderate GHSA-c6wh-w8c3-cv3g accepted: glob 14
   breaks `jest --coverage` under jest 29).

## Files

| File | Change |
|---|---|
| `scripts/lib/acg/package.json` | 1 |
| `scripts/lib/acg/package-lock.json` | 2 |
| `scripts/lib/acg/tests/providers/dependency_pins.test.js` | 3 (new) |
| `CHANGE.md` | 4 |

## What NOT to do

- Do not override `glob`, bump `jest`, `playwright` or `@playwright/test` (Dependabot PRs #99/#100 handle Playwright
  separately), run `npm install`/`npm audit fix`, or change any other lockfile entry or any shell/JS source.
- Do not touch `docs/releases.md` or the version tables (release step). Do not weaken or delete any test. Do not edit the
  frozen run spec. Do not commit.

## Contract readers

`scripts/lib/acg/package.json` and `package-lock.json` are read by CI `.github/workflows/ci.yaml:53-74` (`acg (node)`:
`npm ci`, `npm run check`, `npm test` — the lock must satisfy the override, proven above), `Makefile:27` (`setup`:
`npm ci && npx playwright install chromium` — unaffected, cross-spawn is not used by Playwright), Dependabot (PRs
#99/#100 edit the same two files: whichever merges second rebases; the override is a separate key), and k3d-manager's
subtree copy `scripts/lib/foundation/scripts/lib/acg/` (updated by the follow-up subtree pull, not here). jest reads
`jest.testMatch` (`tests/providers/**/*.test.js`), which picks up the new test. Writers: none besides this spec and
Dependabot.

## Acceptance

```yaml
must:
  - id: M1
    text: The ACG package overrides cross-spawn to ^7.1.1 and its lockfile resolves cross-spawn 7.1.2 with the matching resolved URL and integrity; no other lock entry changes.
  - id: M2
    text: npm ci, npm run check and the jest suite (now 9 suites) pass in scripts/lib/acg, and jest --coverage still runs.
must_not:
  - id: N1
    text: The ACG lockfile resolves a cross-spawn below 7.1.1 or package.json lacks the override.   # red on main a094ce5 under the new test
  - id: N2
    text: glob is overridden, jest or Playwright versions change, or any lockfile entry other than cross-spawn changes.
interface:
  - scripts/lib/acg/package.json overrides
  - scripts/lib/acg/package-lock.json packages["node_modules/cross-spawn"]
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    command: by Claude (network) on the task branch - npm ci, npm run check, npx jest, npx jest --coverage, npm audit (critical/high gone), npm ls cross-spawn = 7.1.2; a lockfile diff against a094ce5 showing only the cross-spawn entry; the new test red on a094ce5's package files; mutants - override removed, lock version back to 7.0.6, glob override added (each red); control - override with the old lock makes npm ci fail
    intent: "Proves before release that the ACG tooling no longer installs the vulnerable cross-spawn, that nothing else in its dependencies moved, and that its tests and coverage still run."
  - id: E2
    kind: offline
    proves: [M1]
    command: after the v0.5.15 release and the k3d-manager subtree pull, Claude lists k3d-manager's open Dependabot alerts (gh api, read-only) - the three cross-spawn alerts are closed and only the accepted glob moderate remains
    intent: "Shows on GitHub that the critical and high alerts on k3d-manager are actually cleared once the fix reaches it."
```

## Worker environment

No network. Worker gate: `cd scripts/lib/acg && npx jest` using the existing `node_modules` in the worktree if present;
if `node_modules` is absent, run `node --test`-free static checks only (`node -e` JSON parse of both files and the new
test file's syntax via `node --check`) and report jest as not run — Claude runs the full E1 with network.
