# activeContext archive — 2026-12-05

## Handoff — 2026-12-04 14:30 PST — tw-stock-demo v0.0.17 live-verified, v0.0.18 next — START HERE

- **Operator:** exiting to upgrade Claude Code. Only the operator can: approve intents, merge, set `review/argon`, run `make hub-deploy`, give live go-aheads, re-enrol a laptop for P1, approve scope exceptions.
1. **tw-stock-demo v0.0.18: LIVE-VERIFIED** (2026-12-05). PR #20 merge `16d20fe1`, pinned on deploy/hub `59255824`; operator "pass" on desktop (after a hard reload) and phone; marks offline_tested, deployed, live_verified. Evidence `~/.local/share/k3d-manager/worktrees/v0.0.18/tsd-v0018-trend-tile.run/v0018-e2-live.txt`. Main public share `7e83d1a6` revoked by operator.
   - **P3 trailing zero (TAIEX panel 4): CLOSED won't fix** (operator 2026-12-05, option 3); upstream grafana/grafana#77180; v0.0.19 spec PARKED (rev 2 ready if reopened).
2. **tw-stock-demo v0.0.16 and v0.0.17: both LIVE-VERIFIED.** v0.0.17 is PR #19, merge `bd631a04`, pinned on deploy/hub `45c2326a`. deployed and live_verified marks are recorded for `tsd-v0017-phone-tables` and `tsd-v0017-child-a`. Evidence: `~/.local/share/k3d-manager/worktrees/v0.0.17/tsd-v0017-phone-tables.run/v0017-e2-live.txt`. The record notes that the operator's "pass" came without a direct phone check of the main dashboard. Dispositions: `docs/issues/2026-12-04-tw-stock-demo-pr19-neon-review.md`.
3. **v1.48.0 bugs.** P0 e2e publish-back: LIVE-VERIFIED. P1 age post-quantum (`docs/bugs/2026-12-04-password-bundle-rejects-age-1-4-post-quantum-keys.md`): VERIFIED on E1 alone (operator 2026-12-04 "yes": the spec has no live item; m4 age 1.4.0 and m2 1.3.2 both already enrolled). DR how-to bug `docs/bugs/2026-12-04-hub-dr-key-howto-makes-post-quantum-key-on-age-1-4.md`: waits for triage (Neon P2, Claude P3). Another session had an unfinished lookup of the prior Luna dispatch settings for the two 12-04 bugs. Their intent-approval lines are already committed.
4. **v1.48.0 release.** Operator 2026-12-04 "yes": ship plans 1–4 + plan 6 A1 + commit-email guard; plan 5 and plan 6 A2/A3/B/C carried (groom 12-06 places them; v1.49.0 full). CHANGELOG `[1.48.0]` written. Release PR **#169** open (normal) at `5951c37b`; Copilot API request has no timeline event, operator to click Copilot under Reviewers. **SHIPPED 2026-12-05:** PR #169 squash-merged `f59895ae` (operator admin merge; enforce_admins off ~1 min, re-enabled by watcher), tag + GitHub release v1.48.0 (Latest). Branch `k3d-manager-v1.49.0` cut from main; README/releases.md row added. Next: operator approves intents of `docs/plans/tw-stock-demo-v0.0.19-backfill-hook-cleanup.md` and `docs/plans/k3d-manager-tw-stock-demo-appset-ignore-sts-defaults.md`, then Luna dispatches; post-merge /release-groom (Sunday 2026-12-06) places carried plans 5/6. **ArgoCD-noise fixes:** both landed (k3d-manager `7335abeb` on v1.49.0; tw-stock-demo PR #21 `f1d6be0`); Neon PR review of #21 running; then operator merges #21, Claude pin bump, operator `make hub-deploy REF=<v1.49.0 head>`, Claude E2 (app Synced, Job gone, Hermes argocd healthy).
5. **Hub.** ArgoCD `hub-tw-stock-demo` Healthy and OutOfSync: known P3 `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-argocd-outofsync-while-healthy.md`. TAIEX share: `12847518b7724206a8dd1c1996258606`.
- **Dispatches:** none running. `open` lists ~45 exited review runs (no WIP count). Stale: `tsd-v0016-spec-neon` (started without `--role`).
- **Owed / carried:**
  - Bugs to capture: `argocd_tw_stock_demo.bats` fails 16/16 on bash 3.2; hub VCT drift; fast gate under `/tmp`; reviews started without `--role`.
  - Ideas rows from 12-04: Hermes ack lapse; fleet checkouts follow the release branch; Orca-style UI, ledger feed, dispatcher modularize and rename.
  - Small fixes: `docs/guides/hermes.md:698` add `-U`; malformed 2-cell ideas row ("Global daily AI spend ceiling").
  - Dates: Sunday groom 12-06 (triage due); hermes audit token ~12-05; Claude API credit before 12-08.

### Standing facts
- **Handoff guard:** `.claude/hooks/handoff-on-clear.sh` reports STALE if commits land after this header.
- **Archive:** `memory-bank/archive/activeContext-2026-12-04.md` (all 12-04 handoffs), `-2026-12-03.md`, `-2026-12-01.md`; progress full text in `archive/progress-2026-12-01.md`.
- **Source of truth:** `docs/bugs/` Waiting-on lines, `bin/k3dm-codex-dispatch open`, plan Status lines.
- **Dispatch rules:**
  - Before start: spec pushed, `**Intent approved:** operator, YYYY-MM-DD`, top-level `## Files`.
  - start and review need HEAD pushed; no pushes while a promote is pending.
  - OOB repos: the target checkout must be on branch vX before `land` (`git checkout -B vX origin/vX`).
  - Review runs: `--role review --parent <slug>`, and only when the parent exists.
  - Wait on the worker's pid, not on status (it reads "unknown" mid-run).
  - live_verified evidence header: artifact:, environment:, command:, rc: 0, `---`, and the operator's own verdict word.
- **tw-stock-demo:**
  - Land gate: `PATH=<pyflakes 3.2.0 venv>:$PATH make test-all` (Docker test-sql). Workers have no Postgres, so prove SQL fixes in Docker first.
  - PR gate: status `review/argon`, which the operator sets once findings are dispositioned (enforce_admins on).
  - grafana_ro reads: password over stdin into `kubectl exec -i stock-demo-pg-0`.
  - Grafana 12.4.15 tables: auto columns get `max(minWidth ?? 150, share)`. Row height is estimated from the leftmost longest cell. A stat tile scales its text with panel size.
  - In PG, ORDER BY a bare name resolves to the output alias.
- **Hub:** m5 checkout on `k3d-manager-v1.48.0` (advance with `git merge --ff-only origin/<branch>`). `make hub-deploy` refuses while CI is pending on the REF. Operator tmux `work:1.0` = ssh to m5; capture through a secret filter.
- **Verify:** clean env, bash 5 and 3.2; mutants with exact counts and proven applied. Marks only after all evidence incl. CI; CI green = every check-run on the SHA.
- **Known agent failure modes:** tests that cannot fail; workers drop spec-required asserts and fallbacks; SQL aliases reused in the same SELECT; OOB workers cannot read the parent spec.
- **Hosts:** M5 hub, M4 dev host (query M5 over ssh), M2 console. Push with the session's own SSH_AUTH_SOCK; `cd` broken by smartcd (use `git -C`).



<!-- archived 2026-12-05 13:20 PST by /handoff -->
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



<!-- archived 2026-12-05 18:35 PST by /handoff -->
## Handoff — 2026-12-05 13:20 PST — v1.49.0 lane items live; groom tomorrow — START HERE

- **Operator:** home today. Only they: `make hub-deploy` (tmux `work:1.0` = m5; never m4), Slack/Grafana live checks, merges, intent and scope approvals. Promotes wait until they are home (~3:30-4 pm workdays): Tailscale+iPad works but is impractical from the office.

0. **In flight 12-05 (after handoff):** blind spec reviews of plans 4 (host control-plane) and 5 (component inventory): all four reviews NEEDS FIXES (done); child specs written (`v1.49.0-host-control-plane-a-read-only-status.md`, `v1.49.0-component-inventory-a-hub-version-drift.md`); intents approved, m5 captures committed, /spec-review + Neon round 1 fixes taken (12-05); plan 4 child A LANDED 243e4022 (offline_tested; E3 live after operator hub-deploy, deferred by operator until after the Wi-Fi switch); plan 5 child A `v149-inventory-a` LANDED 68cf7c19 (offline_tested; E4 live pending). Next: Wi-Fi switch test, then operator `make hub-deploy REF=k3d-manager-v1.49.0` on m5 and live E3 (make host-status) + E4 (make component-inventory / -push). Operator wants a Wi-Fi test (MeshHome vs Asus_5G; baseline 28/43 Mbps, 181 RPM) after all dispatch work finishes. Land --test PATH needs $HOME/.local/bin for ruff. P3s captured 12-05: spec-intent-gate-skipped-for-old-filed-date, lint-python-skips-untracked-worker-files. P3 `2026-12-05-spec-intent-gate-skipped-for-old-filed-date` captured.
1. **Sunday groom 2026-12-06 (next objective).** Lead candidate: Slack agent dispatch A2 -> A3 -> B -> C (`docs/plans/v1.47.0-slack-agent-dispatch-a2-hub-webhook.md`, `-a3-hub-parser-claim.md`, `-b-m4-runner.md`, `-c-docs.md`; READY, intents approved 12-04; not in v1.49.0: place by displacing a not-started plan or as the v1.50.0 core). New `docs/ideas.md` rows 12-05: `codex-dispatch close` for finished reviews, acceptance-driven verification runner, Slack visual evidence, phone-readable k3d dashboards (folds in the P3 below). Lane candidates: cfn-lint, escape-origin, introducing-change-reviewed. Triage the P3s, classifying them first in one Neon run: `docs/bugs/2026-12-05-agent-skills-dashboard-half-width-and-raw-label-columns.md`, `docs/bugs/2026-12-05-webhook-bats-slack-cap-test-cubic-under-bash32.md`, the `/ask` stale-context P3. Claude can prepare the groom draft; ordering decisions are the operator's.
2. **Done 12-05 (no action):** webhook analysis model fix LIVE-VERIFIED (4f8c2911); skill-usage metrics and dashboard LIVE-VERIFIED (0d659430, all three marks; hub on 4b644df9). First numbers (30d): bugfix missed 16/23 sessions, verify-dispatch 10/23, spec-review 17/22.
3. **Waiting:** cosign SIGGATE needs a promoting CVE run (`docs/bugs/2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob.md`); Dependabot alerts #18-#20 close after v1.49.0 merges to main; open Dependabot PRs #170 (cross-spawn, lib-foundation acg), #167 (setup-go 7), #158 (wrangler-action 4) unreviewed; claude-settings PR #5 (papercut log, 365-day transcripts) for the operator.

- **Dispatches:** 0 primary open (WIP 0/3). 55 finished review runs stay listed by `open`: do not `abandon` them (abandon scores a run `failed` in metrics); wait for the `close` idea.
- **Owed:** plan 3 async retrieval child spec and the D1 prompt-context question; refresh plans 4, 5, 2; zh-tw cosign text after its E2; optional review of `projectbrief.md`, `systemPatterns.md`, `techContext.md` (10-17 KB each, not trimmed in the 12-05 cleanup).

### Standing facts
- **Handoff guard:** `.claude/hooks/handoff-on-clear.sh` reports STALE if commits land after this header.
- **Archive:** `memory-bank/archive/activeContext-2026-12-05.md` (12-04 handoff + both 12-05 handoffs), `activeContext-log-thru-2026-12-05.md` (log), `-2026-12-04/03/01.md`; progress in `archive/progress-2026-12-05.md`, `-2026-12-02.md`, `-2026-12-01.md`.
- **Source of truth:** `docs/bugs/` Waiting-on lines, `bin/k3dm-codex-dispatch open`, plan Status lines.
- **Dispatch rules:** spec pushed and `**Intent approved:** operator, YYYY-MM-DD` before start; start and review need HEAD pushed; no pushes while a promote is pending; review runs `--role review --parent <slug>`; wait on the worker's pid; land worktrees have no node_modules (install in `--test`).
- **Hub deploy:** runs only on m5 (`work:1.0`). It refuses when m5's checkout differs from origin (operator runs `git pull` there first) and while any check-run on the REF is pending. CI runs on every push to the release branch; it takes about 10 minutes, and runs are not listed for the first few seconds, so never read an empty list as "no CI". Every push restarts it.
- **Verify:** clean env, bash 5, and bash 3.2 through a shim (`ln -sf /bin/bash <tmp>/b32/bash`, Homebrew first on PATH; system python 3.9 cannot start the webhook); feed bats `</dev/null`; `webhook.bats` test 24 hangs under 3.2 (P3 above), skip it in a scratch copy only. Mutants with exact counts, proven applied, and check a survivor is not equivalent. Run lint with absolute worktree paths (12-05: a lint run in the main checkout missed the worker's unused import). `promtool` lives in `~/.local/bin`: add it to the clean PATH. Land needs `--landing-model vendor/model` and a local branch equal to origin. Marks after all evidence incl. CI.
- **Pre-commit:** the agent audit flags removed asserts (add `# agent-audit: allow assert-removed <reason>` only when the spec requires it); LIVE-VERIFIED with no fix commit uses `**Verification type:** investigation` plus `**Live investigation evidence:**`.
- **Known agent failure modes:** tests that cannot fail; workers drop spec-required asserts; OOB workers cannot read the parent spec.
- **Hosts:** m5 hub (ssh `m5-air.local`; bare `m5` does not resolve), m4 dev host, m2 console. Push with the session's own SSH_AUTH_SOCK; use `git -C` (smartcd breaks `cd`). The skills repo `~/.claude` has `pull.rebase` set: use `git merge --ff-only` on a dirty tree.

