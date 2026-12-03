# Blind spec review brief — tw-stock-demo v0.0.10 CI

**Status:** review brief, 2026-12-02
**Repo / branch:** `wilddog64/tw-stock-demo` at `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, branch `origin/v0.0.10` (read with `git show origin/v0.0.10:<path>`); spec in k3d-manager. Read only.
**Intent approved:** operator, 2026-12-02
**Intent approval words:** review requested ("have fable/neon review then send me the intent"); intents themselves not yet approved
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| tw-stock-demo `Makefile`, `tests/`, `deploy/jobs.yaml` | read only |

## Questions

1. Will the workflow as written actually run `make test-all` green on ubuntu-24.04 (Docker for test-sql, python3 from setup-python, promtool on PATH, `-rs` skips)? Anything missing (system packages, PATH, permissions for docker)?
2. Supply chain and token safety for a public repo: permissions, pins, checksum, persist-credentials, triggers (pull_request from forks).
3. Is the guard test (Change 2) strong enough, and do N1/N2 go red as claimed? Are the E1 mutants the right set?
4. Contract readers complete? Anything the spec states that is false?

## Output

Verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES), then numbered findings: severity, file:line, problem, fix. No praise.

---

## tw-stock-demo v0.0.10 — CI: lint, tests and Postgres SQL tests on every PR

**Status:** DRAFT rev 1 — spec written 2026-12-02; Fable + Neon blind reviews; intents not approved
**Approval:** operator, 2026-12-02 — "Can we setup ci in next run?" (first item for v0.0.10); "can you write the spec and have fable/neon review then send me the intent"
**Intent approved:** —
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
2. **Must never:** show a PR green while a test failed or was skipped; give the workflow write access, or run an
   unpinned action, package or download (the repo is public).
3. **Done when:** the v0.0.10 PR shows a green `test-all` check that ran lint, every pytest test including the promtool
   ones, and the Postgres SQL tests; a deliberately broken branch shows red; `main` requires the check.

## Change 1 — `.github/workflows/ci.yml` (new)

One job that runs the land gate verbatim, so CI and Claude's local gate cannot drift:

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
  cancel-in-progress: true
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
      - name: make test-all
        run: make test-all
```

- `make test-all` (Makefile `:7-10`) = `make lint` (pyflakes, fails if absent) + `REQUIRE_PROMTOOL=1 pytest -q -rs
  tests` (promtool test fails instead of skipping, `tests/test_promql.py:13-16`) + `make test-sql` (Docker
  `postgres:17-alpine@sha256:f9cf…`, `REQUIRE_PSQL=1`). Ubuntu runners have Docker, so `test-sql` runs unchanged.
- Python 3.13 matches the job image (`deploy/jobs.yaml:34,84`, `python:3.13-slim@sha256:168d…`).
- Proven facts (Claude, 2026-12-02, m4): `actions/checkout` tag `v7` → `3d3c42e5`, latest v7.0.1; `actions/setup-python`
  tag `v7` → `6d4fd22b`, latest v7.1.0 (`gh api repos/<a>/git/ref/tags/v7`); pytest 9.1.1 on PyPI (HTTP 200), pyyaml
  6.0.2 and pyflakes 3.2.0 are the local land-gate versions; promtool sha256 from the v3.1.0 release `sha256sums.txt`;
  promtool 3.1.0 is the version `tests/test_promql.py:10` was captured with.
- Major-tag pins follow the house rule (CLAUDE.md "Actions pinned to a tag (`@v4`)"); never `@main`/`@latest`.

## Change 2 — `tests/test_ci_workflow.py` (new): the workflow's own guard

Parses `.github/workflows/ci.yml` with PyYAML and asserts (each a separate test, named for what it guards):

- top-level `permissions == {"contents": "read"}` and no job-level `permissions` key;
- every `uses:` is `actions/checkout@v7` or `actions/setup-python@v7` (no `@main`, `@master`, `@latest`, no other action);
- `checkout` has `persist-credentials: false`;
- the pip step pins every package with `==`; the promtool step contains `sha256sum -c` and the exact checksum above;
- the last step's `run` is exactly `make test-all` (not `make test`, no `|| true`, no `continue-on-error` anywhere);
- triggers: `pull_request` present; `push.branches` == `['main', 'v*']`;
- the job id is `test-all` (the check name branch protection will require).

Fixture rule (CLAUDE.md "fixtures assert their target first"): the first assertion of the module is that the file it
parsed is the repo's `.github/workflows/ci.yml` and that it has exactly one job.

## Change 3 — docs

`README.md`: a short "CI" section (what runs, that it equals `make test-all`, how to rerun). `CHANGELOG.md`: v0.0.10 line.

## Operator steps (after the PR's first green run; outward-facing)

1. Add `test-all` to `main`'s required checks, keeping `review/argon` (Claude gives the exact `gh api` command; the
   operator runs it). Claude reads the protection back after.

## Open question (operator)

- **OQ1 — `review/argon` name.** The status is still Claude's "review addressed" gate, but its name says Argon (retired
  2026-12-01), and dirused and hoverfocus require the same context. **Recommendation:** keep the name in this plan;
  rename in all three repos together as a separate small change (ideas row), so the three stay consistent.

## Files

| File | Change |
|---|---|
| `.github/workflows/ci.yml` | new (Change 1) |
| `tests/test_ci_workflow.py` | new (Change 2) |
| `README.md`, `CHANGELOG.md` | Change 3 |
| `Makefile` | read only — `test-all` is the contract; not changed |

## Contract readers

- **`make test-all`** (Makefile `:7-10`) — readers: Claude's land gate (`bin/k3dm-codex-dispatch land --test`), and now
  CI. Unchanged; CI calls it verbatim so the two stay one definition.
- **`main` required status checks** — writer: the operator (`gh api …/branches/main/protection`); readers: GitHub merge.
  Adds `test-all`; `review/argon` (writer: Claude, `gh api …/statuses/<sha>`) unchanged.
- **Pinned versions** (pyflakes, pytest, pyyaml, promtool, Python 3.13) — readers: CI only; the local gate uses the
  operator's venv. Drift between them is a known gap below.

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
    text: "the workflow has only contents: read, uses only actions/checkout@v7 and actions/setup-python@v7 (persist-credentials false), pins every pip package with ==, and verifies the promtool download by sha256"
  - id: M3
    text: "test-all fails when any lint error, pytest failure, missing promtool or SQL test failure occurs"
must_not:
  - id: N1
    text: "a PR shows test-all green while a test failed or was skipped"
    red_on_prefix: "today no workflow exists, so tests/test_ci_workflow.py fails (file absent) and a broken branch shows no check at all"
  - id: N2
    text: "the workflow gains write permissions, an unpinned or extra action, an unpinned package, or an unverified download"
    red_on_prefix: "test_ci_workflow.py fails on pre-fix (file absent); invariant pinned by mutants below"
evidence:
  - id: E1
    proves: [M1, M2, N1, N2]
    kind: offline
    command: "Claude on m4: pytest tests/test_ci_workflow.py and actionlint .github/workflows/ci.yml green; test file red on pre-fix; mutants each red (count asserted): permissions contents: write; checkout@main; drop persist-credentials; pip package without ==; checksum line removed; last step make test; continue-on-error: true on the job; push.branches without v*"
    intent: "The workflow file is locked to read-only access, pinned tools and the full test run; any weakening fails a test before it can merge."
  - id: E2
    proves: [M1, M3]
    kind: live
    command: "Claude: the v0.0.10 PR's first test-all run is green, and its log shows pyflakes ran, pytest -rs reports no skips with the promtool test passed, and test_sql.py ran in the Postgres container"
    intent: "On the real PR, GitHub runs exactly the tests Claude runs before landing, nothing skipped."
  - id: E3
    proves: [M3, N1]
    kind: live
    command: "Claude: push scratch branch v0.0.10-ci-red-probe (one assertion flipped in tests/test_parse.py), confirm test-all red on it, then delete the branch"
    intent: "A broken test really turns the check red."
  - id: E4
    proves: [M1]
    kind: live
    command: "operator adds test-all to main's required checks; Claude reads the protection back (contexts include test-all and review/argon)"
    intent: "A red check now blocks the merge button."
interface:
  - "check name test-all (required by branch protection)"
  - "make test-all unchanged"
```

## Known gaps

- Local land gate (operator venv) and CI pins can drift; a version bump goes in both, reviewed with the pin cadence rule.
- GitHub-hosted runner image `ubuntu-24.04` is a label, not a digest; accepted (GitHub-managed, no third-party code).
- `review/argon` stays manual (OQ1).

## Worker definition of done

Changes 1-3 on `v0.0.10`; `python3 -m pytest -q tests/test_ci_workflow.py` green; `actionlint` if available. The worker
cannot run Docker or reach GitHub: Claude runs `make test-all` and the live evidence. Last message: diff, exact
commands and counts.
