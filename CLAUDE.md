# CLAUDE.md

Modular Bash utility for managing local Kubernetes dev clusters (Istio, Vault, OpenLDAP, ESO).
(Jenkins is a deprecated demo: disabled by default, unsupported.)

**Entry point:** `./scripts/k3d-manager <function> [args]`
**Current state:** `memory-bank/{activeContext,progress}.md`
**Task specs:** `docs/plans/`
**Full rule text, precedents and history:** [`docs/process/rules.md`](docs/process/rules.md). Blocks between `shared:` markers are
identical in `AGENTS.md` and `GEMINI.md`; `bin/k3dm-check-agent-docs` (run by `make test-pytest`) fails on drift, so edit all three.

## Claude Session Rules

- **Memory-bank update is mandatory and immediate** — after every completed action (spec, PR, dispatch, merge, status change), update both memory-bank files (above) before anything else, unasked.
- **PR merge gate** — release PR as a normal PR (never draft); Copilot only on k3d-manager/lib-foundation release PRs and shopping-cart-payment, once; others a blind Neon review; merge after CI green, Copilot addressed, Claude's read-only hub smoke and scope check, and both agent pages approved by hash (`make agent-page-preview`). [more](docs/process/rules.md#pr-creation-gate)
- **Prove external behaviour before dispatch** — a fix that depends on how an outside tool behaves carries proof from the deployed version (read-only capture, upstream source at the tag, or live probe; host, date, version) before dispatch. [more](docs/process/rules.md#prove-external-behaviour)
- **Ideas backlog and release grooming** — a new idea is one `docs/ideas.md` row; `/release-groom` (Sunday afternoons) orders bugs, dispatches, releases (5 plans each), roadmap; new work only displaces a not-started plan, plus up to 2 small evidence-tied ideas per groom. [more](docs/process/rules.md#ideas-backlog-and-release-grooming)
- **Dispatch WIP limit and P3 batching** — at most 3 open dispatches (running, or exited and not landed) and one per file; P0/P1 may exceed; a `--role review` child does not count; triaged P3s are batched by file. [more](docs/process/rules.md#dispatch-wip-limit)
- **Enabling work rides with its parent** — work spawned by an in-flight plan is classified in the same turn: a child spec of that plan (no slot, no cap, never parked) or an ideas row. [more](docs/process/rules.md#enabling-work)
- **Verify before trust** — never trust an agent's commit SHA, BATS result or "done" report without checking via `gh api`, `gh run view` or `git log`.
<!-- shared:begin plan-cap -->
- **Versioning and release scope; bugs before features; capture first, triage later** — `X.0.0` breaking; `X.Y.0` at most 5 plans (a 6th goes to the next minor, never a patch); `X.Y.N` bug-fix only, from `docs/bugs/`. P0 fixed at once, P1 blocks the open release PR; any other bug is captured as a short `docs/bugs/` doc (`**Waiting on:** operator decision`), classified by Neon (`gemini-4-neon-medium`) from the doc alone, and triaged at 20 captured, 7 days old, or each Sunday-afternoon `/release-groom` (Claude says "triage due" at session start). [more](docs/process/rules.md#versioning-and-release-scope)
<!-- shared:end plan-cap -->
- **No network path out of a cloud session** — only the GitHub connection: never hunt for a token or tunnel, never ask for a credential. Read cluster state via the `cloud-requests` branch. [more](docs/process/rules.md#no-network-path-out-of-a-cloud-session)
- **The hub reads `deploy/hub`** — release-branch config is inert there until `make hub-deploy REF=<commit-ish>` (operator); check `make hub-promote-status` before asking for a live check. [more](docs/process/rules.md#hub-reads-deploy-hub)

## Environment Constraints
- **Context Management:** 1M window, auto-compaction at about 368K (`autoCompactWindow` 400000 trial). Run `/compact` at a natural break before that, never mid-step. [more](docs/process/rules.md#environment-constraints)

## Layout
```
scripts/k3d-manager          # dispatcher
scripts/lib/                 # core libraries
scripts/plugins/             # lazy-loaded modules
scripts/etc/                 # templates and vars (*.yaml.tmpl, vars.sh)
scripts/tests/               # BATS suites (pure logic, no cluster mocks)
```

Provider selected by `CLUSTER_PROVIDER` env var (`orbstack` / `k3d` / `k3s` / `k3s-aws` / `k3s-gcp` / `k3s-az` / `k3s-hostinger`; `k3s-oci` descoped).
Directory service selected by `DIRECTORY_SERVICE_PROVIDER` (`openldap` / `activedirectory`).

## Plugin Development
New plugins go in `scripts/plugins/`: public `mytool_do_something`, private `_mytool_helper`. Route privileged or external commands through `_run_command` (`--prefer-sudo`, `--require-sudo`, `--probe '<kubectl args>'`, `--quiet`); never `sudo` or `command sudo` directly.

## Code Style
- Minimal patches — no unsolicited refactors
- Maintain existing indentation, quoting, and naming
- LF line endings only — no CRLF
- No inline comments in shell blocks unless explicitly requested
- Use `${PLACEHOLDER}` for secrets — never hardcode
- `set -euo pipefail` on all new bash scripts

## Docs Conventions

<!-- shared:begin bug-priority -->
Bug priority is urgency, separate from Severity: P0 outage/data loss/security now; P1 broken without a workaround; P2 degraded with a workaround; P3 cosmetic, hygiene or test-only. Every new `docs/bugs/` file carries, directly under Status, `**Priority:**`, `**Introduced by:** <commit or release | pre-existing | unknown>` and `**Should have been caught by:**` (`spec`, `offline test`, `review`, `deploy step`, `live check` or `none`; `unknown` rather than a guess), plus `**Introducing change reviewed:**` (`yes (Neon|Fable|both)`, `no`, `unknown`). [more](docs/process/rules.md#bug-priority-and-escape-origin)
<!-- shared:end bug-priority -->

- **Waiting on line** — an open bug's header carries `**Waiting on:** <word>` (optionally `— since YYYY-MM-DD`) from a fixed word list; update it as the bug moves, omit rather than guess. [more](docs/process/rules.md#waiting-on-line)
- **Status first word** — `OPEN`, `LANDED`, `VERIFIED` or `LIVE-VERIFIED`; enforced by `scripts/check-bug-status.py` (pre-commit). [more](docs/process/rules.md#status-first-word)
- **Acceptance block** — a dispatched spec carries `## Acceptance` YAML (`must`, `must_not`, `evidence` with `proves` and offline/live, `interface`); every `must_not` red on pre-fix code; an independent verifier tests from Acceptance only; live evidence by operator or Claude, never Gemini. [more](docs/process/rules.md#acceptance-block)
<!-- shared:begin intent-approval -->
Every evidence item carries an operator-facing `intent`, and the spec carries `**Intent approved:**` before dispatch.
Every dispatch card shows the checks code. An approval without that code is asked again.
A policy choice in a spec (who may run what, from where, what loss is acceptable, what needs approval) is asked of the operator before the spec is finished: one short question each, code facts with file:line first, then a recommendation; the answer is recorded verbatim. A spec writer that meets one stops and lists it as an open question; it does not guess. [more](docs/process/rules.md#policy-questions)
Small changes have the operator's standing approval (2026-12-22): Claude writes `**Intent approved:** standing approval, YYYY-MM-DD` only when all four points of the rule hold; in doubt, ask. [more](docs/process/rules.md#standing-approval)
<!-- shared:end intent-approval -->
  Enforced by `scripts/lib/spec_intent.py` at `codex-dispatch start`.
- **Contract readers and writers** — a spec changing a shared contract (ref, Keychain item, webhook, port, env var, path) lists every reader and every `writer` under `## Contract readers`, by grep with file:line, saying what changes; also when it adds or changes anything executable that runs outside the context that wrote it (git hook, Git-ignored tool, build/CI file, scheduled job): **when it runs and as whom**, and, if that is with higher rights, a `must_not` or the mechanism that strips or digest-pins it; one found after dispatch is a spec defect. [more](docs/process/rules.md#contract-readers)
- **Test controls** — pair every "X has no effect" test with a positive control; stub external tools from a real read-only capture (host, date in a comment); fixtures assert their target (fake root, stub endpoint, scratch HOME) first. [more](docs/process/rules.md#test-controls)
- **`docs/bugs/`** — unplanned bug fix specs; **`docs/issues/`** — Copilot PR findings and post-incident notes.
- **Dedup before filing — two passes** — exact slug, `ls docs/bugs/*-<slug>.md` / `docs/issues/` (authoritative; reuse a match), then `make find-similar-docs Q="<symptom>"` (advisory): read a high-scoring file first. [more](docs/process/rules.md#dedup-before-filing)
- **Record the result** — every new bug doc carries `**Prior art:** <path> (<score>) — <outcome>`. [more](docs/process/rules.md#dedup-before-filing)

<!-- shared:begin security -->
## Security Rules (violations are bugs — catch before commit)
- **Security first, a standing track (operator, 2026-12-07):** security is the highest priority and an ongoing practice, not a release item. Security fixes and hardening steps (the zero-trust track) are scheduled like P0/P1: no release plan slot, no groom needed to start, may exceed the dispatch WIP limit, and a security finding is never parked below P2. They still get a spec, Acceptance, intents, review, and operator approval for live changes. [more](docs/process/rules.md#security-first)
- **Injection (A03):** double-quote every expansion (`"$var"`); never `eval` external input; `--` before arguments that may start with a hyphen; validate `envsubst` values in `*.yaml.tmpl` for shell metacharacters.
- **Least privilege (A01):** Vault policies grant minimum paths (`read` unless `write` is needed); no `cluster-admin` ServiceAccounts (namespace Role + RoleBinding); justify any ClusterRole; workflows use `permissions: contents: read` unless more is needed.
- **Crypto (A02):** `AD_TLS_CONFIG=TRUST_ALL_CERTIFICATES`, `insecureSkipVerify: true` and `--insecure`/`-k` are dev-only, never on production paths; Vault PKI leaf TTL stays ≤720h (`VAULT_PKI_ROLE_TTL`).
- **Secrets (A02):** no Vault tokens in arguments, shell history, CI logs or `kubectl exec` strings (use env or stdin); register new sensitive flags in `_args_have_sensitive_flag` upstream in lib-foundation, then subtree-pull; test credentials (`alice/password`) are dev-only.
- **Misconfiguration (A05):** every new service gets its own namespace, never `default`; Helm chart versions pinned.
- **Supply chain (A08):** Actions pinned to a full commit with the version in a comment, images in `*.yaml.tmpl` pinned, never `@main`, `@latest` or `latest`. Pins get reviewed: critical/high CVE → patch release; upstream bug with a cheap workaround → workaround plus `**Fixed upstream in:**`; no workaround or several piling up → upgrade release; otherwise review quarterly, upgrade when about two minors behind. [more](docs/process/rules.md#security-rules)
- **Never weaken:** `_run_command` sudo handling; `_args_have_sensitive_flag` trace suppression (`--password`, `--token`, `--username`); ESO syncing credentials from Vault.
<!-- shared:end security -->
