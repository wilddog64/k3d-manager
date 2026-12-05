# lib-foundation v0.5.15 — pin the ACG tooling's transitive cross-spawn to a fixed version (P2 CVE)

**Status:** RELEASED v0.5.15 (PR #101 merged a4a55f8e, tag pushed 2026-12-05); subtree-pulled into k3d-manager a34af283; E2 after v1.49.0 merges to main; LANDED lib-foundation@d10197dd; verify pending); 12-05 (Luna, slug lf-v0515-cross-spawn); SPEC REV 2 — Neon (`lf-v0515-cross-spawn-spec-neon`) NEEDS FIXES, all six findings taken; intents next
**Source:** `docs/bugs/2026-12-05-acg-node-deps-cross-spawn-critical-cve.md` (P2: operator 2026-12-05 "go for P2 and dispatch to Luna", after the Windows-only finding; was P1)
**Operator request (2026-12-05):** "write the lib-foundation P1 spec, and have neon/fable review then send me the intents"
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "go for P2 and dispatch to Luna" (E1, E2 as presented 2026-12-05)
**Repo / branch:** `wilddog64/lib-foundation`, new branch `release/v0.5.15` from `origin/main` @ `a094ce5` (v0.5.14 shipped 2026-12-01, PR #98)
**Review:** Neon (blind, 2026-12-05): NEEDS FIXES — (1) guard test crashed (TypeError) on pre-fix instead of failing, hoisted-only lookup, weak value checks, no 7.1.0 boundary → three guarded test blocks, scan every cross-spawn entry, exact resolved/integrity, boundary mutants; (2) E2 is live → `kind: live`; (3) N2 unenforced for package.json → package.json diff in E1; (4) readers `bin/cluster-up:49`, `bin/cluster-refresh:20`, Makefile, dependabot.yml → added; (5) proof on npm 11, CI on Node 20 → E1 runs `npm ci` under node:20; (6) P1 over-classified (Windows-only, dev-only; prior art rated similar P3) → put to the operator.
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (one npm `overrides` entry, three lockfile fields, one guard test; dev-only tooling)
**Follow-up (not this spec):** subtree-pull lib-foundation v0.5.15 into k3d-manager `k3d-manager-v1.49.0`, which clears the three cross-spawn Dependabot alerts there. As a P2 it does not block the k3d-manager v1.49.0 release PR.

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
3. New `scripts/lib/acg/tests/providers/dependency_pins.test.js` (matches `jest.testMatch`), Node `fs` and `path` only.
   Load both files with `path.resolve(__dirname, '..', '..', 'package.json')` / `'package-lock.json'` (never
   `process.cwd()`). **Three separate `test()` blocks**, each first asserting its fixture target:
   `expect(pkg.name).toBe('lib-foundation-acg')` and `expect(lock.name).toBe('lib-foundation-acg')`:
   1. **override:** `expect(pkg.overrides?.['cross-spawn']).toBe('^7.1.1')` (optional chaining, so a missing `overrides`
      fails the assertion instead of throwing).
   2. **every resolved cross-spawn is fixed:** collect `Object.entries(lock.packages)` whose key matches
      `/(^|\/)node_modules\/cross-spawn$/`; `expect(entries.length).toBeGreaterThanOrEqual(1)`; for each entry assert
      `/^\d+\.\d+\.\d+$/.test(version)`, then numeric `[major, minor, patch]` compared lexicographically `>= [7, 1, 1]`
      (patch counts: 7.1.0 is vulnerable), `resolved === 'https://registry.npmjs.org/cross-spawn/-/cross-spawn-' +
      version + '.tgz'`, and `integrity` matches `/^sha512-[A-Za-z0-9+/]{86}==$/`.
   3. **glob is not overridden:** no key of `pkg.overrides ?? {}` equals `glob` or starts with `glob@`, and no nested
      override object contains such a key (walk the object).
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

`scripts/lib/acg/package.json` and `package-lock.json` are read by CI `.github/workflows/ci.yaml:53-74` (`acg (node)`,
Node 20: `npm ci`, `npm run check`, `npm test` — the lock must satisfy the override), `Makefile:27` (`setup`: `npm ci &&
npx playwright install chromium`), `Makefile:30` (`check`), `Makefile:33` (`test`: Playwright, unaffected), and the
`npm install` guidance strings in `scripts/lib/acg/acg.sh:375,450`, `gcp.sh:70`, `cdp.sh:164,195` (text only,
unaffected). **Writer:** Dependabot, `.github/dependabot.yml:3-9` (npm, `/scripts/lib/acg`, weekly): PRs #99/#100 edit
the same two files; whichever merges second rebases, and the override is a separate key. **Downstream:** k3d-manager's
subtree copy `scripts/lib/foundation/scripts/lib/acg/` is installed by `bin/cluster-up:49` and `bin/cluster-refresh:20`
(`npm --prefix "${_ACG_DIR}" ci`); `overrides` needs npm ≥ 8.3 — the hub (m5) has npm 11.20.0, m4 11.21.3. Updated by
the follow-up subtree pull, not here. The other subtree consumers named in lib-foundation `CLAUDE.md:3`, `rigor-cli`
and `shopping-carts`, carry no ACG `package.json` (checked 2026-12-05): unaffected. jest reads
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
    command: by Claude (network) on the task branch - npm ci under both npm 11 (m4) and node:20 (docker, matching CI), npm run check, npx jest, npx jest --coverage, npm audit (critical/high gone), npm ls cross-spawn = 7.1.2; a lockfile diff against a094ce5 showing only the cross-spawn entry, and a package.json diff showing only the added overrides block (dependencies and devDependencies byte-identical); on a094ce5's package files tests 1 and 2 fail by assertion (not TypeError) and test 3 passes; mutants - override removed, lock version 7.0.6, lock version 7.1.0, resolved host changed, integrity truncated, glob override added (each red); control - override with the old lock makes npm ci fail
    intent: "Proves before release that the ACG tooling no longer installs the vulnerable cross-spawn, that nothing else in its dependencies moved, and that its tests and coverage still run."
  - id: E2
    kind: live
    proves: [M1]
    command: after the v0.5.15 release and the k3d-manager subtree pull, Claude lists k3d-manager's open Dependabot alerts (gh api, read-only) - the three cross-spawn alerts are closed and only the accepted glob moderate remains
    intent: "Shows on GitHub that the critical and high alerts on k3d-manager are actually cleared once the fix reaches it."
```

## Worker environment

No network. Worker gate: `cd scripts/lib/acg && npx jest` using the existing `node_modules` in the worktree if present;
if `node_modules` is absent, run `node --test`-free static checks only (`node -e` JSON parse of both files and the new
test file's syntax via `node --check`) and report jest as not run — Claude runs the full E1 with network.
