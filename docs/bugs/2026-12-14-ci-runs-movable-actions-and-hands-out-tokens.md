# CI runs movable action versions and leaves tokens where later steps can read them

**Status:** LANDED — `95bb5217`, 2026-12-14; first CI run green (run 49356198177, all 7 jobs); the next Cloudflare deploy is still to be checked
**Priority:** P2
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-14
**Branch:** `k3d-manager-v1.50.0`
**Approval:** operator, 2026-12-14: "Go with you advice", to: do the two CI security changes (exact commits, checkout token) first. Change 3: operator, 2026-12-14: "Approved 1 and 2" (2 = the Copilot token and its installer leave CI).
**Rule file approval:** operator, 2026-12-14: "Yes", to: land the CI changes with the one-phrase edit to `CLAUDE.md`, `AGENTS.md` and `GEMINI.md`
**Intent approved:** operator, 2026-12-14
**Intent approval words:** "Approved 1 and 2", to: tests that read our CI files and fail on an action without its exact commit, a checkout that keeps its token, or the Copilot token (and fail on today's files); and the next CI run passes every check, the Cloudflare deploy being checked at the next deploy
**Risk:** low (same action versions as today, only named exactly; CI itself proves it)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Prior art:** not run (similarity search is not available on this Mac); by name, `docs/security/zero-trust.md` row 7 (waiting period for new versions) is the sibling step
**Origin:** ideas read from `pingdotgg/t3code` (MIT, at `852d5c9d`), which pins outside actions to full commits and drops the checkout token before running build scripts. No code copied.

## Symptom

1. **Movable versions.** All outside actions are named by a major tag (`actions/checkout@v7`, `actions/setup-go@v5`, `azure/setup-kubectl@v5`, `cloudflare/wrangler-action@v3`). Whoever controls the action's repo, or steals its login, can point the tag at other code and our next run executes it. `cloudflare/wrangler-action` gets our Cloudflare token, webhook token and Slack signing secret (`.github/workflows/deploy-worker.yml:27-36`).
2. **Checkout token.** `actions/checkout` leaves the job's GitHub token on disk for later steps. None of the 5 checkouts turns that off, and later steps run pip packages, installers and the whole test suite. The token can only read (`permissions: contents: read`), so the damage today is small.
3. **Copilot token.** The jobs `test` (4 shards) and `test-python` download `https://gh.io/copilot-install`, run it with `VERSION=latest` and have `COPILOT_TOKEN` in the environment of that step and of the whole test run (`.github/workflows/ci.yml:171-209` and `:225-262`). The only test that uses it runs `copilot version` (`scripts/tests/lib/ensure_copilot_cli.bats:100`), which needs no token. Any package or test code in these five jobs could read that token.

## Proof (external behaviour, read 2026-12-14 through the GitHub API)

| Today | Commit behind the tag | Same commit has tag |
|---|---|---|
| `actions/checkout@v7` | `3d3c42e5aac5ba805825da76410c181273ba90b1` | v7.0.1 |
| `actions/setup-go@v5` | `40f1582b2485089dde7abd97c1529aa768e1baff` | v5.6.0 |
| `azure/setup-kubectl@v5` | `bda439f5f36b99b262ebdcd3613869bddb064c8e` | v5.2.0 |
| `cloudflare/wrangler-action@v3` | `9acf94ace14e7dc412b076f2c5c20b8ce93c79cd` | v3.15.0 |

No step after a checkout talks to our remote with the token: `ci.yml` uses `origin/main` and the base commit, which `fetch-depth: 0` already brought; the repo is public and has no submodules. Dependabot keeps updating commits with a version comment, and already covers `/` and `/.github/actions/*`.

## Change

1. Every `uses:` of an outside action in `.github/workflows/*.yml` and `.github/actions/*/action.yml` becomes `<action>@<commit from the table> # <exact version from the table>`. Local actions (`./…`) stay. No version changes.
2. Every `actions/checkout` step gets `persist-credentials: false` under `with:`.
3. In `ci.yml` remove the two `Install Copilot CLI` steps, and `COPILOT_GITHUB_TOKEN` and `K3DM_COPILOT_LIVE_TESTS` from the two test steps. `K3DM_ENABLE_AI` stays. The live test stays in `ensure_copilot_cli.bats` for a Mac and is skipped in CI. In `test_test_shard.py` the assertions that the Copilot step and the token exist become assertions that they do not, with the comment `# agent-audit: allow assert-removed Copilot token leaves CI`.
4. The rule text "Actions pinned to a tag (`@v4`)" becomes "Actions pinned to a full commit with the version in a comment" in `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` (the same words in all three; `bin/k3dm-check-agent-docs` checks it) and, if it says the same, in `docs/process/rules.md`. No other words of these files change.
5. `CHANGELOG.md`: one line under Fixed.

## Files

| File | Change |
|---|---|
| `.github/workflows/ci.yml`, `.github/workflows/deploy-worker.yml` | 1, 2, 3 |
| `.github/actions/setup/action.yml`, `.github/actions/vcluster-e2e-setup/action.yml` | 1 |
| `scripts/tests/bin/test_ci_supply_chain.py` | new, tests below |
| `scripts/tests/bin/test_test_shard.py` | 3 |
| `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/rules.md` | 4 |
| `CHANGELOG.md` | one line |

## Tests (names exact, `scripts/tests/bin/test_ci_supply_chain.py`)

A small checker in the test file takes a directory, so that the same code runs on the real `.github` and on made-up files.

1. `test_outside_actions_name_a_full_commit`: every outside `uses:` is `@` plus 40 hex characters plus ` # v` and three numbers. It first asserts that it found at least 8 outside `uses:` lines and both folders. Controls on made-up files: `@v4`, `@main`, a 12-character commit and a full commit without the comment are each reported; a local action is not; a `uses:` in quotes and one that starts a list item are both seen.
2. `test_every_checkout_drops_its_token`: every checkout step, read with a YAML parser, has `persist-credentials` equal to `false` (the boolean). It first asserts that it found 5. Controls: missing, `true` and the text `"false "` are reported.
3. `test_ci_has_no_copilot_token_and_no_piped_installer`: no job, step or workflow of `ci.yml` names `COPILOT_TOKEN`, and no `run` contains `copilot-install`; control: today's text (kept as a short fixture) is reported.

## Contract readers

- `.github/workflows/*`: read by GitHub, `test_test_shard.py:95-135` (names of steps, changed by 3), Dependabot (`.github/dependabot.yml`, unchanged).
- Secret `COPILOT_TOKEN`: after change 3 it has no reader in this repo (`grep -rn COPILOT_TOKEN .github scripts Makefile bin`); the operator then removes it on GitHub and revokes the token. Writer: the operator, by hand.
- Rule text: `bin/k3dm-check-agent-docs` compares the three files.

## What NOT to do

- No new action versions, no new actions, no change of job names, permissions, triggers or Dependabot settings (the 7-day wait is a separate approved step). Do not touch `scripts/lib/foundation/`. Do not read or print a secret. No git writes.

## Acceptance

```yaml
must:
  - id: CI-1
    text: CI runs the same action versions as today, each named by its full commit.
  - id: CI-2
    text: All CI checks pass without the checkout token on disk.
must_not:
  - id: CI-N1
    text: An outside action named by a tag or branch, or a checkout that keeps its token, gets into the repo unnoticed.
  - id: CI-N2
    text: The Copilot token, or an installer of the newest version, is available to a CI job.
evidence:
  - id: CI-E1
    proves: [CI-1, CI-N1, CI-N2]
    kind: offline
    intent: Tests read our CI files and fail if an outside action is not named by its exact commit, if a checkout keeps its GitHub token, or if the Copilot token comes back. The same tests must fail on today's files.
    command: pytest scripts/tests/bin/test_ci_supply_chain.py scripts/tests/bin/test_test_shard.py; the new tests on the old workflow files
  - id: CI-E2
    proves: [CI-1, CI-2]
    kind: live
    intent: The next CI run on our branch passes every check with the new files. The Cloudflare deploy only runs after a merge to main, so that part is checked at the next deploy.
    command: by Claude, gh run view of the first run with this change; the deploy job after the next merge that touches workers/slack-relay
interface:
  - none; workflow and job names stay
```

## Other repos (not in this change)

`lib-foundation` (4 tag-named uses), `t-rex` (3) and `tw-stock-demo` (2, its one checkout already drops the token) need the same; each in its own repo after 2026-12-17.

## Result (Claude, m4, 2026-12-14)

- Round 1 had the right workflow files but thin tests: 6 of 12 planted faults were missed (a new `.yaml` file, a one-line step, a checkout inside a composite action, and a checkout check without controls). After rounds 2 and 3, 21 of 21 are caught by the named test. The new tests fail on the old workflow files.
- The four commits match their version tags on GitHub.
- The landing gate stopped the first attempt: the pinned `wrangler-action` line is longer than 80 characters and `yamllint` in CI would have failed. Claude added one `yamllint disable-line` comment above it in `deploy-worker.yml`.
- Live, CI part of CI-E2: run 49356198177 on `f619de50`, all 7 jobs passed; its log shows `actions/checkout` and `actions/setup-go` downloaded by the pinned commits, and the live Copilot test skipped. `wrangler-action` runs only in the deploy job, so it is checked at the next merge to main that touches `workers/slack-relay`.
- `COPILOT_TOKEN` has no reader left on this branch, and no other repo of ours has the secret. `main` still has the old `ci.yml` until the release merge; without the token its live test skips itself.
