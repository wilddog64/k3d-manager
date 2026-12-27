# Neon: spec for one fixed version of wrangler, 2026-12-25

Blind review of rev 1 (`gemini-4-neon-medium`). All findings are in rev 2.

Review of `2026-12-25-wrangler-runs-without-a-pinned-version.md` against the repository (changed files: none, review only):

1. **Change 6 names "the same four secrets as today", but the workflow only has three.**
   - **Spec:** `## Change`, item 6 (`.github/workflows/deploy-worker.yml`).
   - **Code:** `deploy-worker.yml` uses three secrets: `secrets.CLOUDFLARE_API_TOKEN` (`with.apiToken`, line 32), `secrets.K3DM_WEBHOOK_TOKEN` (`WEBHOOK_TOKEN`, line 38), and `secrets.SLACK_SIGNING_SECRET` (`SLACK_SIGNING_SECRET`, line 39). `Makefile` (`gh-secret`) and `makefile_gh_secret.bats` parse `secrets.*` from `.github/workflows/*.yml`, so guessing a fourth secret (e.g. `CLOUDFLARE_ACCOUNT_ID`) would break both the empty-secret check in CI and `make gh-secret`.
   - **Smallest change:** Replace "the same four secrets as today" with the three explicit entries: `CLOUDFLARE_API_TOKEN` (`secrets.CLOUDFLARE_API_TOKEN`), `WEBHOOK_TOKEN` (`secrets.K3DM_WEBHOOK_TOKEN`), and `SLACK_SIGNING_SECRET` (`secrets.SLACK_SIGNING_SECRET`).

2. **Change 5 does not place `--prepare` after the input/TTY guards in `Makefile`, and `deploy-worker` has no `set -e`.**
   - **Spec:** `## Change`, item 5 (`Makefile`).
   - **Code:** `Makefile` (`hermes-approvers`) validates `APPROVERS` at line 1535 before `_kc_read`, and `makefile_hermes_approvals.bats` asserts that invalid `APPROVERS` fails before any stub runs. `Makefile` (`hermes-drain-token`) checks `[ -t 0 ]` at line 1510 before `_kc_read`. Putting `--prepare` at the top of those recipes would run `npm ci` on invalid `APPROVERS` or unattended runs. In addition, `Makefile` (`deploy-worker`) lacks `set -euo pipefail`, so a bare `--prepare;` without `|| exit 1` would continue after a failed install.
   - **Smallest change:** State in Change 5 that `--prepare` runs after input/TTY guards (`APPROVERS` check at `Makefile:1535`, `[ -t 0 ]` at `Makefile:1510`) and before the first `_kc_read`, with `|| exit 1` in `deploy-worker`.

3. **Change 2.2 does not specify the SHA-256 command across macOS and `ubuntu-latest`.**
   - **Spec:** `## Change`, item 2.1–2.2 (`bin/k3dm-wrangler`).
   - **Code:** `bin/k3dm-wrangler` runs on macOS (built-in `/usr/bin/shasum`, no default `sha256sum`) and on `ubuntu-latest` in `deploy-worker.yml` (`sha256sum` in coreutils). Change 2.1 checks only `node`, `npm`, and both package files. A worker picking `sha256sum` alone breaks on macOS.
   - **Smallest change:** In Change 2.2, specify `shasum -a 256` with fallback to `sha256sum` (taking the first field), exiting 1 if neither is available.

4. **Test 7 (`a good call prints only what wrangler prints`) can pass vacuously if the `npm` stub prints nothing.**
   - **Spec:** `## Tests` (`k3dm_wrangler.bats` setup and test 7) for `must_not: an output of npm is in the standard output of a good call`.
   - **Code:** The setup description requires the `npm` stub to log args/env, read stdin into a file, and create `node_modules/wrangler/bin/wrangler.js`, but does not require it to write any output. A silent `npm` stub would let test 7 pass even when `bin/k3dm-wrangler` leaks `npm` stdout.
   - **Smallest change:** In `## Tests` for `k3dm_wrangler.bats`, specify that the `npm` stub prints a distinct sentinel line to stdout (and stderr) so test 7 fails if `npm` output reaches stdout on a good call.

5. **`.gitignore:11` is already committed on the branch, and Test 10's scratch-file positive control needs `git grep --no-index`.**
   - **Spec:** `## Files`, `## Acceptance` (`must_not: the lock file is ignored by Git`), and `## Tests` (tests 9 and 10).
   - **Code:** `.gitignore` already has `!workers/slack-relay/package-lock.json` from commit `52cdb733` (alongside both `workers/slack-relay/package*.json` files), so the worker has no `.gitignore` edit to make and test 9 is already green on pre-fix HEAD. In test 10, plain `git grep` will not search an untracked scratch file in `${BATS_TEST_TMPDIR}` without `--no-index`.
   - **Smallest change:** Note in `## Files` that `.gitignore:11` is already in the branch with the two package files (so test 9's red check is via the `.gitignore` mutant), and specify `git grep --no-index` for test 10's scratch-file positive control.

VERDICT: READY WITH FIXES
