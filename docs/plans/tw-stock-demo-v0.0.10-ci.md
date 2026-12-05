# tw-stock-demo v0.0.10 — CI: lint, tests and Postgres SQL tests on every PR

**Status:** LANDED — tw-stock-demo@12d20734 (auto: land 2026-12-02; verify pending); intents approved 2026-12-02; dispatch when a WIP slot frees and no file overlaps the TAIEX share dispatch
**Approval:** operator, 2026-12-02 — "Can we setup ci in next run?" (first item for v0.0.10); "can you write the spec and have fable/neon review then send me the intent"
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "intents pproved and QQ1 go with your suggestion" (rev 2 intent lines 1-3, evidence intents E1-E4; OQ1 = keep `review/argon` name)
**Repo / branch:** `wilddog64/tw-stock-demo` (public), `v0.0.10` (cut 2026-12-02 from `main` `3866f608`)
**Filed:** 2026-12-02
**Risk:** medium — first workflow in a public repo; supply-chain pins and token permissions matter
**Implementer:** Luna (codex, OOB). **Verifier:** Claude. **Review:** Fable + Neon blind.

## Why

tw-stock-demo has no CI. PRs #9, #10 and #11 merged on Claude's local `make test-all` alone; nothing on GitHub would
have stopped a PR whose tests fail. `main` protection requires only `review/argon`, a status Claude posts by hand once a
review is addressed (memory `feedback_block_merge_until_review_done`, set up 2026-11-30); it says nothing about tests.

## Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator merging tw-stock-demo PRs and Claude landing to them: every PR shows the same tests Claude runs
   as the land gate, and a failing test blocks the merge without anyone remembering to run it.
2. **Must never:** show a PR green while a test failed, or while any test was skipped other than the three host-step
   SQL tests that the Postgres container step then runs; give the workflow write access, a third-party action, an
   unverified download or a floating top-level tool version (the repo is public).
3. **Done when:** the v0.0.10 PR shows a green `test-all` check that ran lint, every pytest test including the promtool
   ones, and the Postgres SQL tests; a deliberately broken branch shows red; `main` requires the check.

## Change 1 — `.github/workflows/ci.yml` (new)

One job that runs the land gate verbatim, so CI and Claude's local gate cannot drift. The file is exactly:

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [main, 'v*']
permissions:
  contents: read
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
jobs:
  test-all:
    runs-on: ubuntu-24.04
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - uses: actions/setup-python@v7
        with:
          python-version: '3.13'
      - name: Install pinned Python tools
        run: python -m pip install pyflakes==3.2.0 pytest==9.1.1 pyyaml==6.0.2
      - name: Install promtool 3.1.0 (checksum verified)
        run: |
          curl -fsSLo "$RUNNER_TEMP/prom.tgz" https://github.com/prometheus/prometheus/releases/download/v3.1.0/prometheus-3.1.0.linux-amd64.tar.gz
          echo "9a9d1e115d1745826b13aec3f1409780b9fcf1d4206746cb4faee46ca5add70c  $RUNNER_TEMP/prom.tgz" | sha256sum -c -
          tar -xzf "$RUNNER_TEMP/prom.tgz" -C "$RUNNER_TEMP" prometheus-3.1.0.linux-amd64/promtool
          sudo install -m 0755 "$RUNNER_TEMP/prometheus-3.1.0.linux-amd64/promtool" /usr/local/bin/promtool
      - name: Require a kustomize builder
        run: command -v kustomize || command -v kubectl
      - name: make test-all
        run: make test-all
```

- `make test-all` (Makefile `:7-10`) = `make lint` (pyflakes, fails if absent) + `REQUIRE_PROMTOOL=1 pytest -q -rs
  tests` (promtool test fails instead of skipping, `tests/test_promql.py:13-16`) + `make test-sql` (Docker
  `postgres:17-alpine@sha256:f9cf…`, `REQUIRE_PSQL=1`, `tests/test_sql.py` 3 tests, 0 skips).
- **Expected skips (Fable 3, Neon 1):** the host pytest step has no `REQUIRE_PSQL`, and on ubuntu-24.04 `pg_ctl` and
  `initdb` are not on PATH, so it reports exactly **3 skipped, all `tests/test_sql.py`** (`:14-18`, `:93-97`,
  `:135-139`); the container step runs those 3 with 0 skips. Changing that needs a Makefile edit (out of scope).
- **kustomize step (Fable 4, Neon 2):** `tests/test_assets.py:83-86,118-121` skip silently when neither `kustomize` nor
  `kubectl` is installed; the runner image provides both today, but the image is not pinned, so this step fails the
  job if both disappear. CI then uses standalone kustomize (runner 5.8.3) while m4 uses `kubectl kustomize` (gap below).
- **Concurrency (Neon 5):** only PR runs cancel each other; pushes to `main`/`v*` always finish.
- **Duplicate runs (Fable 11):** a push to `v0.0.10` with an open PR runs twice on one SHA; harmless (`strict: true`),
  and the push trigger is what E3 uses.
- Python 3.13 matches the job image (`deploy/jobs.yaml:34,84`, `python:3.13-slim@sha256:168d…`).
- Proven facts (Claude, 2026-12-02, m4): `actions/checkout` tag `v7` → `3d3c42e5`, latest v7.0.1; `actions/setup-python`
  tag `v7` → `6d4fd22b`, latest v7.1.0 (`gh api repos/<a>/git/ref/tags/v7`); pytest 9.1.1 on PyPI (HTTP 200), pyyaml
  6.0.2 and pyflakes 3.2.0 are the local land-gate versions; promtool sha256 from the v3.1.0 release `sha256sums.txt`;
  promtool 3.1.0 is the version `tests/test_promql.py:10` was captured with. Fable read the runner image readme
  (20261122.23.1): Docker 28.0.4, Python 3.13.18, kustomize 5.8.3, kubectl 1.37.2; repo default workflow permission
  `read`, fork-PR approval `first_time_contributors`.
- Major-tag pins follow the house rule (CLAUDE.md "Actions pinned to a tag (`@v4`)"); never `@main`/`@latest`.

## Change 2 — `tests/test_ci_workflow.py` (new): the workflow's own guard

An **allowlist**, not a denylist (Fable 1, Neon 4): the test holds the expected workflow as one Python dict literal and
asserts the parsed file **equals** it. Any added key (`if`, `env`, `defaults`, `shell`, `working-directory`,
`continue-on-error`, `services`, `container`, job `name`, `permissions` at job level, a filter under `pull_request`),
any removed or reordered step, any changed `runs-on`, trigger, pin or command fails.

- Load with a duplicate-key-rejecting loader (a `yaml.SafeLoader` subclass that raises on a repeated mapping key, as
  `tests/test_assets.py:161-175` does); hard `import yaml` (no `importorskip`, no `pytest.skip` anywhere in the module).
- PyYAML reads the unquoted `on:` key as boolean `True` (YAML 1.1); the expected dict uses the key `True`.
- The path is resolved from `__file__` (`Path(__file__).resolve().parents[1] / ".github/workflows/ci.yml"`), not cwd.
- Fixture rule (CLAUDE.md "fixtures assert their target first"): the first test asserts the resolved path exists, is the
  repo's `.github/workflows/ci.yml`, and has exactly one job, `test-all`.
- Two named tests on top of the equality, so a failure says why: `test_permissions_read_only` and
  `test_promtool_checksum_checked_before_extract` (the `sha256sum -c` line precedes the `tar` line in that step).

## Change 3 — docs

`README.md`: a short "CI" section (what runs, that it equals `make test-all`, how to rerun). `docs/development.md`:
say CI runs `make test-all`; fix the stale Docker command at `:24-25` to match `Makefile:13-14` (Fable 12, Neon 7).
`CHANGELOG.md`: v0.0.10 line.

## Operator steps (after the PR's first green run; outward-facing)

1. Add `test-all` to `main`'s required checks **bound to the GitHub Actions app** (`checks: [{context: test-all,
   app_id: 15368}]`), keeping `review/argon`; otherwise any token with statuses write could post a fake `test-all`
   success (Fable 8). Claude gives the exact `gh api` command and verifies the app id from the first run's check-run
   (`gh api repos/wilddog64/tw-stock-demo/commits/<sha>/check-runs --jq '.check_runs[].app.id'`); the operator runs it.
   Claude reads the protection back after.

## Open question (operator)

- **OQ1 — `review/argon` name. DECIDED (operator, 2026-12-02): keep the name here; rename in tw-stock-demo, dirused and
  hoverfocus together later as one change.** The status is still Claude's "review addressed" gate, but its name says Argon (retired
  2026-12-01), and dirused and hoverfocus require the same context. **Recommendation:** keep the name in this plan;
  rename in all three repos together as a separate small change (ideas row), so the three stay consistent.

## Files

| File | Change |
|---|---|
| `.github/workflows/ci.yml` | new (Change 1) |
| `tests/test_ci_workflow.py` | new (Change 2) |
| `README.md`, `docs/development.md`, `CHANGELOG.md` | Change 3 |
| `Makefile` | read only — `test-all` is the contract; not changed |

## Contract readers

- **`make test-all`** (Makefile `:7-10`) — readers: Claude's land gate (`bin/k3dm-codex-dispatch land --test`), and now
  CI. Unchanged; CI calls it verbatim so the two stay one definition.
- **`main` required status checks** — writer: the operator (`gh api …/branches/main/protection`); readers: GitHub merge.
  Adds `test-all`; `review/argon` (writer: Claude, `gh api …/statuses/<sha>`) unchanged.
- **Pinned versions** (pyflakes, pytest, pyyaml, promtool, Python 3.13) — readers: CI only; the local gate uses the
  operator's venv. Drift between them is a known gap below.
- **"tw-stock-demo has no CI"** — readers: `docs/development.md` (Change 3) and k3d-manager `memory-bank/activeContext.md`
  standing facts (Claude updates at land).

## What NOT to do

- No change to the Makefile, tests other than the new file, dashboards, SQL or deploy manifests.
- No `pull_request_target`, no secrets, no write permissions, no third-party actions, no caching action.
- No `continue-on-error`, `|| true`, or `make test` in place of `make test-all`.

## Acceptance

```yaml
must:
  - id: M1
    text: "on every pull request and every push to main or v*, one job test-all runs make test-all: lint, pytest with REQUIRE_PROMTOOL=1, and test-sql in Postgres"
  - id: M2
    text: "the workflow equals the Change 1 file: contents: read only, only actions/checkout@v7 (persist-credentials false) and actions/setup-python@v7, runs-on ubuntu-24.04, top-level pip packages pinned with ==, promtool sha256-verified before extraction"
  - id: M3
    text: "test-all fails on a lint error, a pytest failure, a missing promtool, a SQL test failure in the container, or a missing kustomize builder"
must_not:
  - id: N1
    text: "a PR shows test-all green while a test failed, or while any test was skipped other than the three host-step test_sql.py tests"
    red_on_prefix: "pre-fix has no workflow, so a broken test shows no check at all; the real red evidence is E3's three probes (and E1's mutants for the file itself)"
  - id: N2
    text: "the workflow gains write permissions, a third-party or extra action, a self-hosted runner, pull_request_target, a skipped job, an unpinned top-level package or an unverified download"
    red_on_prefix: "test_ci_workflow.py is absent on pre-fix (vacuous); the real red evidence is E1's mutants, each failing the guard"
evidence:
  - id: E1
    proves: [M2, N2]
    kind: offline
    command: "Claude on m4: pytest tests/test_ci_workflow.py and actionlint .github/workflows/ci.yml green; mutants each red, count asserted: permissions contents: write; job-level permissions; checkout@main; actions/cache@v4 step added; persist-credentials removed; runs-on self-hosted; pull_request_target added; paths-ignore under pull_request; job if: false; step if: false; env MAKEFLAGS: -n on the job; job name: other; pip package without ==; checksum line removed; '|| true' after sha256sum; last step make test; continue-on-error on the job and on a step; extra step deleting tests; push.branches without v*; a duplicated mapping key"
    intent: "The workflow file is locked: any change that weakens access, pins, triggers or the test run fails a test before it can merge."
  - id: E2
    proves: [M1, M3]
    kind: live
    command: "Claude: the v0.0.10 PR's first test-all run is green; the log shows pyflakes ran, host pytest -rs reports exactly 3 skipped (all tests/test_sql.py) and the promtool and both test_assets.py manifest tests passed, and the container step reports 3 passed, 0 skipped"
    intent: "On the real PR, GitHub runs the tests Claude runs before landing, and the only skips are the three SQL tests the Postgres step then runs."
  - id: E3
    proves: [M3, N1]
    kind: live
    command: "Claude: push scratch branch v0.0.10-ci-red-probe three times, one break each: an assertion flipped in tests/test_parse.py, one in tests/test_sql.py (container step), an unused import in stockdemo/parse.py (lint); confirm test-all red at the expected step each time, then delete the branch. Missing promtool: offline run of the pytest command with REQUIRE_PROMTOOL=1 and promtool off PATH fails"
    intent: "A broken test, a broken SQL test and a lint error each really turn the check red."
  - id: E4
    proves: [M1]
    kind: live
    command: "operator adds test-all (app_id of GitHub Actions) to main's required checks; Claude reads the protection back: checks include test-all with that app_id, and review/argon"
    intent: "A red check now blocks the merge button, and only GitHub Actions can turn it green."
interface:
  - "check name test-all (required by branch protection, bound to the GitHub Actions app)"
  - "make test-all unchanged"
```

## Known gaps

- Local land gate (operator venv) and CI pins can drift; a version bump goes in both, reviewed with the pin cadence rule.
- Pinned only at the top level: pytest's transitive packages float (no hashes); `Makefile:14` `apk add` is unpinned;
  `@v7` is a moving major tag (house rule). Hash-pinned requirements and SHA pins are a later hardening option.
- CI builds manifests with standalone kustomize (runner image), m4 with `kubectl kustomize`; both come from the
  unpinned runner image.
- Runner image `ubuntu-24.04` is a label, not a digest; accepted (GitHub-managed, no third-party code).
- A fork PR can edit `ci.yml` and the guard together; review stops that, and the token is read-only with no secrets.
- `apk` fetch and Docker Hub pull are network flake sources; a rerun is the remedy.
- `review/argon` stays manual (OQ1).

## Worker definition of done

Changes 1-3 on `v0.0.10`; `python3 -m pytest -q tests/test_ci_workflow.py` green; `actionlint` if available. The worker
cannot run Docker or reach GitHub: Claude runs `make test-all` and the live evidence. Last message: diff, exact
commands and counts.

## Fable + Neon rev 1 findings (2026-12-02) — verified before applying

Claude checked: `tests/test_sql.py:14-18,93-97,135-139` (skip unless psql/pg_ctl/initdb, REQUIRE_PSQL only in the
container), `tests/test_assets.py:83-86,118-121` (silent kustomize/kubectl skip), PyYAML `on:` → `True` (run locally),
`docs/development.md:5-7,24-25`.

| Finding | Disposition |
|---|---|
| Fable 1 / Neon 4: guard is a denylist (`if: false`, `MAKEFLAGS: -n`, extra steps, filters, job name) | **Applied**: exact-document equality, strict loader, more mutants |
| Fable 2: `runs-on` unguarded (self-hosted on public repo) | **Applied**: in the expected document; mutant |
| Fable 3 / Neon 1: "no skips" false — 3 host SQL skips | **Applied**: intent 2, N1, E2 name the exact expected skips |
| Fable 4 / Neon 2: kustomize/kubectl silent skip | **Applied**: "Require a kustomize builder" step; E2 checks both manifest tests pass; gap noted |
| Fable 5 / Neon 4: mutant set incomplete | **Applied**: E1 lists 21 mutants |
| Fable 6: E3 proves one of four M3 clauses | **Applied**: three probes + offline promtool check |
| Fable 7: red_on_prefix vacuous | **Applied**: says so; names E1/E3 as the red evidence |
| Fable 8: required check not bound to its source | **Applied**: app_id binding in operator step and E4 |
| Fable 9 / Neon 6: intent 2 over-claims pinning | **Applied**: intent narrowed; gaps listed |
| Fable 10 / Neon 3: PyYAML `on` → `True`; hard import; path from `__file__` | **Applied** in Change 2 |
| Neon 5: cancel-in-progress cancels pushes | **Applied**: PR-only cancel |
| Fable 11: duplicate runs on push + PR | **Noted** in Change 1 (kept: E3 needs the push trigger) |
| Fable 12 / Neon 7: `docs/development.md`, activeContext not listed | **Applied**: Change 3, Contract readers |
| Fable 13: fork PR can edit both files; flake sources | **Noted** in Known gaps |
