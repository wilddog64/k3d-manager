# Bug: `npx --yes wrangler` runs the newest version, with our Cloudflare token

**Status:** LIVE-VERIFIED 2026-12-26 — `f4fdc891` on `k3d-manager-v1.51.2`, 2026-12-25 (Luna; Claude: 53 tests in bash 5 and 3.2, 12 of 12 deliberate faults found); WR-E2 passed after the hub deploy. Spec rev 2 after Neon's blind review (READY WITH FIXES, all five findings taken in, `docs/reviews/2026-12-25-wrangler-pin-spec-neon.md`); intents approved
**Live evidence:** 2026-12-26 · run v1512-wr-e2 · env hub · scenario WR-E2 · commit e5c290d2 · proves fix
**Evidence file:** [`docs/assets/2026-12-26-wrangler-live-wr-e2.txt`](../assets/2026-12-26-wrangler-live-wr-e2.txt)
**Fix commit:** `f4fdc891` (branch `k3d-manager-v1.51.2`)
**Priority:** P2 (a security finding is never below P2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Approval:** operator, 2026-12-25: "yes" to "Do you approve this plan, with version 4.177.0 and the 7-day wait for updates?"
**Prior art:** exact-slug search of `docs/bugs/`, `docs/issues/` and `docs/plans/` for `wrangler`: only `docs/bugs/2026-10-04-hermes-approvals-kv-tests-copy-bound-wrangler-toml.md`, other topic; similarity search not available on the m4 (login keychain locked for this session)
**Intent approval words:** "approved" (operator, 2026-12-25, to "Do you approve all four intents (WR-E1, WR-E2, CN-E1, CN-E2), so that Luna can start both builds?")
**Intent approved:** operator, 2026-12-25
**Release:** v1.51.2
**Branch:** `k3d-manager-v1.51.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch start`; **Verifier:** Claude.
**Risk:** medium (the program gets the Cloudflare token and the webhook key)

## Problem

The calls name no version, so `npx --yes` takes what the npm registry offers as the newest version and starts it without a question. The program gets the Cloudflare token in its environment and a secret on its input. A bad release of `wrangler`, or of one of the packages below it, would get both. Our rule (Supply chain, A08) forbids versions that are not pinned.

## Facts (Claude, m4, 2026-12-25; Node 26.15.1)

1. Ten calls: `bin/rotate-webhook-token:56`; `bin/k3dm-worker-setup:129`, `:130`, `:131`; `Makefile:1109`, `:1110`, `:1111`, `:1499`, `:1528`, `:1538`. The workflow `deploy-worker.yml:30` uses `cloudflare/wrangler-action` v3.15.0, which brings a version of its own.
2. `npm install --ignore-scripts` of `wrangler` 4.177.0 in an empty folder: 101 entries in the lock file, all from `registry.npmjs.org`, all with a sha512 value. `npm audit`: 0 findings. Three packages have an install script (`esbuild`, `workerd`, `fsevents`).
3. Without those scripts `wrangler --version` prints `4.177.0` and `deploy --dry-run` ends with 0. `secret put` with a made-up token starts and is refused by the service. A `secret put` that is accepted is not tried yet: WR-E2.
4. `npm ci` a second time, from the cache of npm: under one second. The folder has 228 MB.
5. `wrangler` 4.177.0 wants Node 22.19 or newer. The hub has 26.15.0.
6. `.gitignore` has the lines `node_modules/` and `package-lock.json` for the whole repository. Without an exception the lock file is never committed, and nobody sees it.
7. The callers give the secret on standard input and `CLOUDFLARE_API_TOKEN` in the environment.

## Change

1. **`workers/slack-relay/package.json`** (new): `name` `k3dm-slack-relay`, `private: true`, `devDependencies` with `"wrangler": "4.177.0"`, no `^` or `~`, no `scripts`, no `type`. **`workers/slack-relay/package-lock.json`** (new): made by `npm install --package-lock-only --ignore-scripts`. **`.gitignore`**: after `package-lock.json` the line `!workers/slack-relay/package-lock.json`.
2. **`bin/k3dm-wrangler`** (new, bash 3.2 and 5, `set +x` and `set -euo pipefail`):
   1. `dir="${K3DM_WRANGLER_DIR:-<repo>/workers/slack-relay}"`. It needs `node`, `npm` and both files; if one is missing it names it and ends with 1. The current folder of the caller does not change.
   2. The wanted mark is the sha256 of `package-lock.json` (`shasum -a 256`, if it is missing `sha256sum`, first field; neither there: name it, exit 1), a space, and `uname -sm`. The mark of the installed copy is in `node_modules/.k3dm-wrangler-lock`.
   3. If the marks differ, or `node_modules/wrangler/bin/wrangler.js` is missing: remove the mark, then `(cd "$dir" && env -u CLOUDFLARE_API_TOKEN -u CLOUDFLARE_API_KEY npm ci --ignore-scripts --no-audit --no-fund)` with standard input from `/dev/null` and all its output kept back. Good: write the mark last, print nothing. Bad: print the kept output to standard error, `[k3dm-wrangler] ERROR: the pinned wrangler could not be installed; nothing was sent`, and end with 1.
   4. `--prepare` as the only argument: do 1 to 3 and end with 0.
   5. Else `exec node "$dir/node_modules/wrangler/bin/wrangler.js" "$@"`.
   6. It never calls `npx` and never falls back to another `wrangler`.
3. **`bin/rotate-webhook-token`**: `node` and `npm` replace `npx` in the list of programs. After that list and before the first Keychain read: `"$REPO_ROOT/bin/k3dm-wrangler" --prepare || _err 'the pinned wrangler could not be installed'`. Line 56 calls `"$REPO_ROOT/bin/k3dm-wrangler"` in place of `npx --yes wrangler`.
4. **`bin/k3dm-worker-setup`**: `"${SCRIPT_DIR}/k3dm-wrangler" --prepare` before the first Keychain or GitHub write; the three calls use the script by its full path.
5. **`Makefile`**: the six calls use the full path of the script, `$(CURDIR)/bin/k3dm-wrangler`, because the recipes change the folder first. In each of the four targets `--prepare` runs after the checks of the input (`[ -t 0 ]` at `:1510`, `APPROVERS` at `:1535`, `APPROVALS_KV already bound` at `:1496`) and before the first `_kc_read`; for `hermes-approvals-kv` the check at `:1496` moves before the Keychain read. `deploy-worker` has no `set -e`: there it is `--prepare || exit 1`.
6. **`.github/workflows/deploy-worker.yml`**: `cloudflare/wrangler-action` goes. Two steps in place of it: `bin/k3dm-wrangler --prepare` without any secret in its environment; then, in `workers/slack-relay` and with exactly the three secrets of today in `env` (`CLOUDFLARE_API_TOKEN` from `secrets.CLOUDFLARE_API_TOKEN`, `WEBHOOK_TOKEN` from `secrets.K3DM_WEBHOOK_TOKEN`, `SLACK_SIGNING_SECRET` from `secrets.SLACK_SIGNING_SECRET`; `make gh-secret` reads these names from the workflow, `Makefile:1126`), `printf '%s' "$WEBHOOK_TOKEN" | ../../bin/k3dm-wrangler secret put WEBHOOK_TOKEN`, the same for `SLACK_SIGNING_SECRET`, then `deploy`. An empty secret stops the step before the first call. The Node of `ubuntu-latest` is used; if it is too old, `wrangler` says so and the job fails.
7. **`.github/dependabot.yml`**: one more entry, `npm`, `/workers/slack-relay`, weekly, `cooldown: default-days: 7`, limit 2, prefix `fix(worker)`.
8. **`docs/howto/slack-slash-commands.md:110`**: `npm` in place of `npx`, and three lines: where the version stands, how it is renewed, that the first call after a renewal installs it.

## Acceptance

```yaml
must:
  - every call of wrangler in bin, scripts, Makefile and the workflows runs the version of the lock file
  - the secret on standard input reaches wrangler unchanged, also when the same call installs first
  - a changed lock file is installed before the next call
must_not:
  - another version of wrangler starts when the install fails, or a place is changed after a failed install in rotate-webhook-token
  - npm gets CLOUDFLARE_API_TOKEN, or an install script of a package runs
  - an output of npm is in the standard output of a good call
  - the lock file is ignored by Git
evidence:
  - id: WR-E1
    kind: offline
    proves: all of must and must_not, with stub programs
    intent: Every call uses the fixed version of wrangler; when it cannot be installed, the command stops and changes nothing.
  - id: WR-E2
    kind: live
    proves: must, on the hub, run by the operator
    intent: After the deploy, make rotate-webhook-token RESYNC=1 on the M5 gives renewed at every place, with wrangler 4.177.0 from our lock file, and a Slack command works.
interface:
  - bin/k3dm-wrangler [--prepare | <wrangler arguments>]
```

## Tests (each by this name)

`scripts/tests/bin/k3dm_wrangler.bats`, new. `K3DM_WRANGLER_DIR` is a scratch folder with copies of the two real files; stubs of `npm` and `node` on `PATH` log their arguments and environment names. The `npm` stub prints one marked line on standard output and one on standard error, reads all of its standard input into a file, and makes `node_modules/wrangler/bin/wrangler.js`. `setup` asserts that both are the stubs and that the folder is not the real one.
1. `the first call installs and hands the secret on unchanged` (secret without a newline at its end; the file of the `npm` stub is empty)
2. `the second call installs nothing`
3. `a changed lock file is installed again`
4. `a failed install starts nothing and says so` (exit 1, no `node` call, the text of npm on standard error; also a stub `npx` and a stub `wrangler` on `PATH` stay unused; the next call tries again)
5. `an install that was cut off is done again` (no mark, folder there)
6. `npm sees no Cloudflare token and gets --ignore-scripts`; positive control: `node` sees the token
7. `a good call prints only what wrangler prints`
8. `the version is exact and the lock file agrees` (real files: `wrangler` is `^[0-9]+\.[0-9]+\.[0-9]+$`, the lock has the same one, every entry has `integrity` with sha512 and `resolved` at `https://registry.npmjs.org/`)
9. `git does not ignore the lock file` (`git check-ignore -q` ends with 1; positive control: `git check-ignore -q some/package-lock.json` ends with 0)
10. `nobody starts wrangler with npx` (`git grep` in `bin`, `scripts` without `scripts/tests` and `scripts/lib/foundation`, `Makefile`, `.github`, for `npx` with `wrangler` on the same line and for `wrangler-action`; positive control: the same pattern with `git grep --no-index` finds a line in a scratch file)

`rotate_webhook_token.bats`: new `rotation changes nothing when the pinned wrangler cannot be installed`.

**Existing tests that change:** each stub `npx` becomes a stub `npm` (does what it does in the new file) and a stub `node` (does what `npx` did: log, standard input, exit code), with `K3DM_WRANGLER_DIR` at a scratch folder: `rotate_webhook_token.bats` (setup, the list of programs at `:110`, the grep at `:148`), `status_webhook_secret_argv.bats:92`, `:105`, `:126`, `makefile_hermes_approvals.bats:33`, `:94`, `:101`, `:114`, `:128`, `:142`, `makefile_keychain_read.bats:28`, `:43`. `k3dm_worker_setup.bats:7` looks for `k3dm-wrangler" deploy`. If a stub of `node` must also start the real Node for another program of the test, it hands on every call whose first argument is not the scratch `wrangler.js`.

**Mutants (Claude):** `npx` again at one place; install failure ignored; standard input not from `/dev/null`; token not removed; no `--ignore-scripts`; mark written before the install; mark without the lock file; no `--prepare` in the rotation; `^` before the version; no exception in `.gitignore`.

## Files

| File | Change |
|---|---|
| `bin/k3dm-wrangler` | new, mode 0755 |
| `.github/dependabot.yml`, `.github/workflows/deploy-worker.yml` | 6, 7 |
| `bin/rotate-webhook-token`, `bin/k3dm-worker-setup`, `Makefile` | 3, 4, 5 |
| `docs/howto/slack-slash-commands.md` | 8 |
| `scripts/tests/bin/k3dm_wrangler.bats` | new |
| `scripts/tests/bin/rotate_webhook_token.bats`, `scripts/tests/bin/status_webhook_secret_argv.bats`, `scripts/tests/bin/makefile_hermes_approvals.bats`, `scripts/tests/bin/makefile_keychain_read.bats`, `scripts/tests/bin/k3dm_worker_setup.bats` | as named above |

**Already in the branch (`52cdb733`):** `workers/slack-relay/package.json`, `workers/slack-relay/package-lock.json` and the line in `.gitignore`. The worker does not touch them. So tests 8 and 9 are green before the change; their proof is the mutants (`^`, no exception).

## Contract readers

- **`wrangler`** (starters): the ten calls and the workflow of fact 1. `scripts/libexec/k3dm-promote-daemon.py:430` and `docs/howto/promote-authority.md:14` print a command for a person; they start nothing and do not change. `scripts/tests/tripwire.sh:18` refuses a real `wrangler` in tests; it stays.
- **Dependabot #175** (a newer `wrangler-action`) has no use after change 6; the operator closes it.

## Limits

- The mark says which lock file was installed. It does not find a file that somebody changed in `node_modules` later.
- Two installs at the same time in one checkout can make one of them fail. It then starts nothing.

## What NOT to do

- No `cf`. No second pin in lib-foundation: only this repository uses `wrangler`. No change of `workers/slack-relay/index.js` or `wrangler.toml`. No real `npm ci`, `wrangler` or `security` in a test.

## Follow-up, 2026-12-26: CI was red after the landing

`scripts/tests/bin/test_ci_supply_chain.py::test_outside_actions_name_a_full_commit` wants a minimum number of outside actions, so that an empty search cannot pass. This fix removed `cloudflare/wrangler-action`, so 7 are left and the minimum was 8. CI run 51883557722 and later: one test red, all others green. The minimum is 7 now; the check of the full commits did not change. The landing ran only the tests of the touched files, so it did not see this; nobody looked at CI until 2026-12-26.
