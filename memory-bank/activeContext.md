## Handoff — 2026-12-05 13:10 PST — skill dashboard deployed, awaiting operator Grafana look — START HERE

- **Operator:** only they run `make hub-deploy` (tmux `work:1.0` = m5; never m4), Slack live checks, merges, intent and scope approvals. Promotes wait until they are home (~3:30-4 pm workdays): Tailscale+iPad works but is impractical from the office.

1. **Skill-usage dashboard — LIVE-VERIFIED 2026-12-05 ~12:55** (all three marks). Layout defects captured as P3 `docs/bugs/2026-12-05-agent-skills-dashboard-half-width-and-raw-label-columns.md` (waits for triage). New ideas row: all k3d dashboards readable on a phone (operator request; groom candidate, folds in that P3).
2. **Webhook analysis model fix — LIVE-VERIFIED 11:28 PT** (all three marks; bug and plan closed).
3. **Groom 2026-12-06 (Sunday):** lead candidate Slack agent dispatch A2 -> A3 -> B -> C (READY, intents approved 12-04; place by displacing a not-started v1.49.0 plan or as the v1.50.0 core). New ideas rows 12-05: `codex-dispatch close` for finished reviews, acceptance-driven verification runner, Slack visual evidence. Lane candidates: cfn-lint, escape-origin, introducing-change-reviewed. Triage the P3s (one Neon classification run first).
4. **Waiting:** cosign SIGGATE needs a promoting CVE run (`docs/bugs/2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob.md`); Dependabot #18-#20 close after v1.49.0 merges to main; claude-settings PR #5 (papercut log, 365-day transcripts) for the operator to merge or close.

- **Dispatches:** no primary open. ~56 finished review runs stay listed by `open`: do not `abandon` them (abandon scores a run `failed` in metrics); wait for the `close` idea.
- **Owed:** plan 3 async retrieval child spec and the D1 prompt-context question; refresh plans 4, 5, 2; zh-tw cosign text after its E2.

### Standing facts
- **Handoff guard:** `.claude/hooks/handoff-on-clear.sh` reports STALE if commits land after this header.
- **Archive:** `memory-bank/archive/activeContext-log-thru-2026-12-05.md` (log), `activeContext-2026-12-05.md` (12-04 handoff), `-2026-12-04/03/01.md`; progress in `archive/progress-2026-12-05.md`, `-2026-12-02.md`, `-2026-12-01.md`.
- **Source of truth:** `docs/bugs/` Waiting-on lines, `bin/k3dm-codex-dispatch open`, plan Status lines.
- **Dispatch rules:** spec pushed and `**Intent approved:** operator, YYYY-MM-DD` before start; start and review need HEAD pushed; no pushes while a promote is pending; review runs `--role review --parent <slug>`; wait on the worker's pid; land worktrees have no node_modules (install in `--test`).
- **Hub deploy:** runs only on m5 (`work:1.0`). It refuses when m5's checkout differs from origin (operator runs `git pull` there first) and while any check-run on the REF is pending. CI runs on every push to the release branch; it takes about 10 minutes, and runs are not listed for the first few seconds, so never read an empty list as "no CI". Every push restarts it.
- **Verify:** clean env, bash 5, and bash 3.2 through a shim (`ln -sf /bin/bash <tmp>/b32/bash`, Homebrew first on PATH; system python 3.9 cannot start the webhook); feed bats `</dev/null`; `webhook.bats` test 24 hangs under 3.2 (P3 above), skip it in a scratch copy only. Mutants with exact counts, proven applied, and check a survivor is not equivalent. Run lint with absolute worktree paths (12-05: a lint run in the main checkout missed the worker's unused import). `promtool` lives in `~/.local/bin`: add it to the clean PATH. Land needs `--landing-model vendor/model` and a local branch equal to origin. Marks after all evidence incl. CI.
- **Pre-commit:** the agent audit flags removed asserts (add `# agent-audit: allow assert-removed <reason>` only when the spec requires it); LIVE-VERIFIED with no fix commit uses `**Verification type:** investigation` plus `**Live investigation evidence:**`.
- **Known agent failure modes:** tests that cannot fail; workers drop spec-required asserts; OOB workers cannot read the parent spec.
- **Hosts:** m5 hub (ssh `m5-air.local`; bare `m5` does not resolve), m4 dev host, m2 console. Push with the session's own SSH_AUTH_SOCK; use `git -C` (smartcd breaks `cd`). The skills repo `~/.claude` has `pull.rebase` set: use `git merge --ff-only` on a dirty tree.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log
- Archived 2026-12-05: `memory-bank/archive/activeContext-log-thru-2026-12-05.md` (then `activeContext-2026-12-02.md`, `activeContext-log-thru-2026-11-30.md`). New entries go above this line.
