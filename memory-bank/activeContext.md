## Handoff — 2026-12-09 ~16:20 PST — v1.49.0 promoted, demo host Postgres blocked — START HERE

- **Operator:** home tonight. Only they can: hub promote, sudo on kgi-vm, Grafana login/screenshots, approvals.
  Said "wait for ci" (no pushes until CI on `0975e6ca` is green and promoted).

1. **v1.49.0 PROMOTED** `0975e6ca` (CI 7/7 green; tag hub-promote/20261210T000425Z; operator: hub-deploy "done").
   Next for Claude, no operator needed: hub smoke (read-only), readonly-kubeconfig E3, docker-socket live check,
   codex egress E3 (m5 probe). Operator: codex egress E2 (`/ask codex` cluster question). Then release PR (normal,
   Copilot, CI, scope check). Never pull m5 past the promoted REF. Detail: memory-bank/progress.md, docs/plans/v1.49.0-*.
2. **tw-stock-demo v0.0.21 demo host (kgi-vm, friend's VMware, Ubuntu 26.04.1, sudo-rs).** Tailscale grant
   `group:operator → tag:kgi tcp:30300` saved with tests and confirmed on the VM (netmap count 8). Operator ran
   `bootstrap.sh install` + `check` (all PASS = child A E2b) from checkout `~/src/gitrepo/bunsiness/tw-stock-demo`
   (HTTPS origin, `4794e81`, clean). Claude's first `deploy.sh deploy` (as deployer) timed out at 303 s: Grafana
   Running, **`stock-demo-pg-0` never ready** — new P1 docs/bugs/2026-12-09-tw-stock-demo-demo-host-postgres-apparmor-signal-denied.md
   (pg_ctl "could not send stop signal: Permission denied", then stuck "in recovery mode"; 177 kernel AppArmor
   DENIED signal events; AppArmor 5.0.2, k3s runc 1.5.3). Next: /diagnose (red command, kernel DENIED lines via
   operator sudo or a deployer test pod), fix spec as a v0.0.21 child, proof on kgi-vm. Then redo deploy, child A
   E2a (Claude) + E3 (operator Grafana screenshot), child B E2–E4. Every kubectl on the VM warns
   `/etc/rancher/k3s/config.yaml: permission denied` (harmless, k3s multicall kubectl) — capture as P3.
3. **Child C (one-command install)** docs/plans/tw-stock-demo-v0.0.21-child-c-demo-host-one-command-install.md rev 2
   READY, intents approved ("approved", incl. Claude's live E3). Fable round 1 READY WITH FIXES, Neon NEEDS REWORK —
   all folded; proofs P1–P5 (ssh -t tty, sudo-rs, macOS nc: unresolvable = rc 1 like closed). **DISPATCHED** to Luna
   12-09 ~16:15 PST, slug `tsd-v0021c-demo-host-one-command-install` (tw-stock-demo v0.0.21): watch its exit, then
   /verify-dispatch (test 12 under /bin/bash 3.2 on m4, shellcheck 0.9.0 image, mutants). Its E2 needs the Postgres fix first.
4. **Friend access:** waits on operator's talk with friend; ready recipe = share kgi-vm + `autogroup:shared` →
   tag:kgi tcp:30300 (+ deny 22 test), or group:friend if tagged-node sharing is refused. Viewer account only;
   no admin before contract. Off-host backup after contract / before KGI intraday collection.

- **Dispatches:** tw-stock-demo 1/6 (child C running); k3d-manager counter 11/3 (stale; check before next dispatch).
  Review run `tsd-v0021c-spec-neon` closed.
- **Owed / carried:** quote-escape P2 intents; dr-drill no-path (N1/N2) at next `DR_DRILL_KEEP=1` run; 4 Dependabot
  alerts on main (cross-spawn fix on release branch); KGI SUBINDEX market-hours test; Cloudflare/Hostinger
  outside-in check plan; honeytoken spec; next groom: shellcheck version parity in verification.
- **Standing facts:** archives `memory-bank/archive/activeContext-2026-12-09.md` (today's earlier blocks),
  `-2026-12-08b.md`, `-2026-12-08.md`. Hub ssh host `m5-air.local`. Landing model `anthropic/claude-opus-5-5`.
  kgi-vm identifiers (IP, user, tailnet name) never in repos or memory files. Doc text is pinned by tests: grep
  `scripts/tests` before editing a doc. Operator's `rm` is `rm -i`: use `rm -f`. Lint shell with CI's shellcheck
  0.9.0 (pinned image) when verifying. Live evidence lines must match `prior_art.py` `_LIVE_EVIDENCE_RE` plus
  `**Fix commit:**`. Webhook.bats under bash 3.2 can hang at test 24 (port 17443).

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older entries (before 2026-12-07) and the superseded 2026-12-05 handoff: `memory-bank/archive/activeContext-thru-2026-12-06.md`.

- 2026-12-07 ~04:15 PST — Operator: complete Plan 2 in v1.49.0 (C dashboard + D k3dm-flag back from v1.50.0), write specs for the 4 P2 bugs, start lane L235 (codex-dispatch close) + L232 (Introducing change reviewed helper), one combined live batch. 8 specs drafting (4 parallel drafters), then Claude review, Neon blind reviews, intents to operator. TPEx: Mon data published between 09:03Z and 12:00Z (capture 12:03Z shows 1151207); m4 LaunchAgent com.k3d-manager.tpex-evening-capture Tue 12-08 09:35Z-12:05Z every 30 min (self-removes).
- 2026-12-07 ~05:00 PST — 8 specs rev 1 pushed (12b589ed, 552e53c1): plan 2 C (dashboard + basket ServiceMonitor) / D (k3dm-flag trailers), fixes lint-untracked / intent-old-filed / make-job-lock / ask-stale (Part 0 trace tests + ask-context.txt recording first; slash path proven not to inject job output), lane L235 close / L232 bug-review-fill. 8 Neon blind reviews running (*-spec-neon; ask = neon-high). Next: take findings, one intents page to operator, dispatch (L235 after intent-gate fix: both in codex-dispatch area). Basket PR for feat/feature-flags-cart-summary not opened (needed before plan 2 A live).
- 2026-12-07 ~06:00 PST — All 8 specs rev 2 (Neon round 1 applied; ~70 findings, few rejected). /ask split into a-agent + b-wrapper (parent kept); Part D redesigned (anchoring had real bypasses: uncordon/autoscale/\delete/continuation) to a literal --show-labels exemption; Part R = metadata-only ask-context.json. Captured docs/bugs/2026-12-07-ask-bash-kubectl-write-deny-bypassed-by-quoting-no-readonly-credential.md (P1 proposed: d''elete etc. pass, kubectl uses full ~/.kube; fix = read-only kubeconfig) — Neon classification next. Next: intents page to operator.
- 2026-12-07 — Operator approved all 9 intents ("Approve all 9"); L232 one dispatch; Copilot shown not counted; /ask 12-05 was top level. Dispatch order (file overlaps): batch 1 intent-gate, make-job-lock, lint-untracked; batch 2 ask-b, plan2-C, L235; batch 3 ask-a (after lock), plan2-D (after lint+C), L232 (after L235).
- 2026-12-07 — ask-bash kubectl bypass Classified P1 by Neon (blocks release PR). Hub kubeconfig contexts: k3d-k3d-cluster, ubuntu-hostinger, ubuntu-k3s (blast radius incl. Hostinger). Batch 1 dispatched (intent-gate, make-job-lock, lint-untracked). D1 no_credential hint seen live from ssh-started tmux (half of D1 E2).
- 2026-12-07 — HoverFocus U3b capture tooling pushed hoverfocus@617529e (probe --extended, uc-capture.sh two-Mac LaunchAgent driver, uc-analyze.py); self-test ok on m2, m4 was locked. Next: operator guided capture from local Terminal on m4.
- 2026-12-07 — Operator: P1 fix mode = only via make fix-* (recorded on spec, rev 2 after Neon high review v149-fix-ask-readonly-spec-neon). Ideas row: k8s break-fix private first, freeze shopping-cart as workload, travel planning dropped; groom decides (Claude proposes v1.50.0 theme after v1.49.0).
- 2026-12-07 — Operator 'go for it': shopping-cart frozen after v1.49.0 (security only), k8s break-fix = v1.50.0 theme, private first; stub docs/plans/k8s-break-fix-first-slice.md; roadmap v1.49.0/v1.50.0 notes; groom picks the displaced v1.50.0 plan (candidate merge: node-tunnel fault drill).
- 2026-12-07 — Ideas row: trust inventory + blast-radius review (revoke dormant creds at shopping-cart freeze, SHA-pin Actions, untrusted code only in m2 VM) with phase 2 Security Posture dashboard (MTTD/MTTR/contain/exposure window/escalation paths/logging coverage/third-party). KGI VM halted (kept).
- 2026-12-07 — Operator: security is a standing, highest-priority practice outside releases. Rule added to shared Security block (CLAUDE/AGENTS/GEMINI) + rules.md#security-first; living track docs/security/zero-trust.md (6 steps; step 2 in progress = P1 /ask read-only); trust-inventory row promoted to it.
- 2026-12-07 — LANDED + VERIFIED v149-fix-intent-old-filed 2aedc170 (offline_tested mark; 33/33, 7 red pre-fix, 3/3 mutants). Batch 1 left: make-job-lock, lint-untracked.
- 2026-12-07 — Plan stub docs/plans/tw-stock-business-repo-bootstrap.md (OOB): private business repo after KGI login passes; proprietary license; in-app report button → AI triage (Opus 5.5, no tools, closed labels, WIF no stored key, $100 prepaid cap) → owner ai-fix label → PR → human merge; status via workflow-view idea.
- 2026-12-07 — Operator decided: friend's stock app gets a separate Slack workspace (no mixing with our project); recorded in tw-stock-business-repo-bootstrap stub.
- 2026-12-07 — LANDED + VERIFIED v149-fix-lint-untracked af9b34e4 (13/13 both shells, 8 red pre-fix, 9/9 mutants). Business stub: phases (prototypes until deal), own stack on his node, dev-phase management with handover, 7 commercial-product checks.
- 2026-12-07 — LANDED v149-p2-c 8694353e (offline_tested; 13 pytest + 13 bats both shells, all mutants killed; live = ACG sitting 2). Business stub: commercial model research (FSC advisory-license flag; TW rates; models A/B/C, Claude recommends B).
- 2026-12-07 — LANDED v149-fix-make-job-lock ed9de7bc (offline_tested; live E = two fix-list makes on hub after promote). Batch 1 done (3/3). P1 ask-readonly spec: Neon high NEEDS FIXES (6+ HIGH) — rev 2 next. FSC inquiry draft committed.
- 2026-12-07 — P1 ask-readonly spec rev 2 (Neon high: 7 HIGH + 3 MEDIUM, each checked): every /ask agent+mode read-only hub-only (codex too), argocd config + shared kube cache removed, fix mode proposes /k3dm make fix-* (operator: Propose, you run). Intents re-sent.
- 2026-12-07 — P1 rev 2 intents approved (operator: Approve all 3). Second Neon high review running (v149-fix-ask-readonly-spec-neon2); dispatch after it is clean.
- 2026-12-07 — Dispatched v149-p2-d-k3dm-flag (Plan 2 D) and v149-lane-l235-close-review (L235) to Luna. Queue (operator): ask-a and ask-b after the P1 read-only fix lands. P1 dispatch waits for Neon round 2 AND for P2-D to land (both touch Makefile; one dispatch per file).
- 2026-12-07 — P1 spec rev 3 (DRAFT): Neon round 2 (3 HIGH, 4 MED, 1 LOW) applied except codex sandbox. Operator chose 'Sandbox codex too'; nested sandbox-exec proven to fail (rc 71, m4 macOS 26.5.2); candidate outer profile + codex --dangerously-bypass-approvals-and-sandbox waits on operator-run probe (scratch codex-outer-sandbox-probe.sh; classifier blocked Claude running it). Intents back to pending.
- 2026-12-07 — L235 LANDED 51aef099 (verified both shells, red on pre-fix, 6 mutants killed; offline_tested mark). E3: 76 review runs closed with operator approval, open 91->15. E4 dashboard pending. Plan 2 D resumed (missing named tests k06-k15). Pre-existing: codex_dispatch_project.bats P2/P4 fail under bash 3.2 on base too (to capture).
- 2026-12-07 — captured docs/bugs/2026-12-07-codex-dispatch-project-p2-p4-fail-under-bash32.md (P3, waits for triage).
- 2026-12-07 — Plan 2 D LANDED 969c1cbf (resumed once for named tests k06-k15; verified: 31 bats both shells incl. fix_targets outside sandbox, 34 pytest, all red pre-fix, 8 Acceptance mutants killed, real flag file unchanged; offline_tested mark). Live check owed in ACG sitting 2 (flag flip via make flag-set). Makefile now free: P1 can dispatch once codex probe passes + intents re-approved.
- 2026-12-07 — Codex outer-sandbox probe PASSED (run by Claude at operator request): codex 0.172 under outer sandbox-exec + --dangerously-bypass-approvals-and-sandbox, HOME canary read denied, 0 leaks. P1 spec rev 3 now has Change 5g (codex outer profile), N9, 4 codex tests; intents re-sent. DRDrillStale alert: last drill 2026-11-28 passed, 9.2 d > 8 d threshold; manual drill owed on m2 (restart m2 first).
- 2026-12-07 — P1 dispatched: v149-fix-ask-readonly (Luna), rev 3 READY with intents re-approved. Next: verify + Neon diff review; then ask-a and ask-b (their specs need the ask-kubeconfig fixtures first).
- 2026-12-07 — P1 worker stopped (correctly) on spec conflict: fix-sync rejects FIX_CONTEXT. Spec corrected (c8d32bd4), worker resumed with the correction (reason clarification).
- 2026-12-07 — P1 worker stopped again (correctly): codex profile followed a symlinked cache dir into ~/.kube. Spec fixed (62e9f04f, islink refusal + test), resume 3.
- 2026-12-07 — P1 stop 3 (leaf-only islink insufficient). Spec: _ask_safe_grant (no symlink anywhere + protected-folder overlap) and wrapper exact cache path + protected check; tested against 6 cases; hub paths canonical. Resume 4.
- 2026-12-07 — P1 stop 4 (create-before-check on cache). Spec: $_LOCAL_DATA equality before mkdir; python parent safe-grant before makedirs. Resume 5.
- 2026-12-07 — P1 implemented (resume 5). Claude verify (BSD PATH) found 2 defects hidden by worker's GNU tools: chmod -- rejected by macOS chmod; _LOCAL_DATA equality fails when dir absent (no realpath -m) -> 5 bats red. Spec fixed, resume 6.
- 2026-12-07 — P1 verify: clean BSD env all green after resume 6; mutants 19/23 killed + 1 equivalent (mktemp 0600); 3 test gaps (W6 non-protected symlink, real!=raw case, outer-sandbox-off argv) to add after broad suites finish. Neon diff review started (v149-fix-ask-readonly-diff-neon).
- 2026-12-07 — P1 Neon diff review: NEEDS FIXES (2 CRITICAL codex job-dir symlink + allow-default writes; 3 HIGH). Operator: "Fix codex in P1". Rev 4 (8362002c): codex deny-all-writes, throwaway CODEX_HOME per ask in <job>/codex, O_NOFOLLOW|O_NONBLOCK output read, path hardening; codex probe 2 passed on m4 (needs ancestor file-read-metadata + closed stdin). Rev 4 intents approved (ad81d28e). Luna resume 7 running. Broad suites before rev 4: bats 2387 0 fail; pytest 352 failed/166 errors under clean env (to compare with base after rev 4).
- 2026-12-07 — P1 rev 4 verified (bats 42/70 both shells, pytest 67, rev4 tests red on rev3, mutants 18/19 + 1 equivalent). Neon diff review 2 (v149-fix-ask-readonly-diff-neon2): NEEDS FIXES; Claude probes on m4: link/clone and launchctl bootstrap already denied (2a/2b not reproduced), chflags allowed (3 confirmed); JOB_DIR readable by Claude /ask (1 confirmed), APFS case (4). Rev 5 spec pushed (codex-runs under ~/.config/k3d-manager, lockout-proof cleanup + 1h sweep, case-folded checks, extra denies; codex probe 3 passed). Luna resume 10 running. Intents unchanged (rev 5 is within E1-E3 wording).
- 2026-12-07 — P1 rev 5 verified (48 ask bats both shells; webhook.bats bash 3.2 hang at test 24 is pre-existing P3 2026-12-05-webhook-bats-slack-cap-test-cubic-under-bash32, 69/69 without it; mutants 18/19 + 1 equivalent after resume 11 tests). Neon review 3: NEEDS FIXES; Claude refuted Linux chmod NotImplementedError (Docker py3.12 works); accepted shared ask-kube-cache leak, semaphore release, future mtime sweep, refresh newline/locale. Rev 6 pushed (19265fa3); Luna resume 12 running.
- 2026-12-07 — P1 LANDED 73614c69 (rev 6; land gate both shells green), offline_tested mark recorded; operator chose "Land rev 6, file bugs" after Neon review 4. Bugs filed: 2026-12-07-webhook-spawn-timeout-sigterm-then-unbounded-wait (P2, pre-existing, all agents) and 2026-12-07-codex-ask-login-copy-can-outlive-ask (P3). Next: CI on head, operator promote + make ask-readonly-apply/refresh on m5, live E2/E3; dispatch ask-a and ask-b.
- 2026-12-07 — CI test-python red on 216bfcb1: 10 P1 codex tests assume /usr/bin/sandbox-exec (Linux CI lacks it); reproduced in Docker py3.12. Child fix spec docs/bugs/2026-12-07-p1-codex-tests-assume-sandbox-exec-present.md, intents approved; dispatching Luna (v149-p1-ci-sandbox-exec). Promote waits on green CI.
- 2026-12-07 — Dispatched ask-a (v149-ask-stale-a) and ask-b (v149-ask-stale-b) after P1 landed (old-code anchors checked against landed P1). WIP 3: ci-sandbox-exec, ask-a, ask-b.
- 2026-12-07 — Ideas row added: count-based escalation (3 Luna stops -> full spec re-review; 3 NEEDS FIXES rounds -> operator decides), from dev.to article discussion.
- 2026-12-07 — Ideas rows added: security rules as machine policy (conftest/OPA + existing Kyverno), glossary of platform nouns; from the ontology-guardrails talk discussion.
- 2026-12-07 — CI fix v149-p1-ci-sandbox-exec LANDED 26442d17 (gate: macOS + Linux py3.12 docker + lint). Waiting on CI for promote.
- 2026-12-07 — Filed docs/bugs/2026-12-07-ask-allowed-commands-not-audited.md (P2 security, A09; standing track; spec after ask-b lands, same file). From Uber "Securing AI agents" discussion.
- 2026-12-07 — Ideas row: OWASP LLM/agentic threat checklist walk (security track). Operator promoting 350d571e on m5 now (CI 7/7 green); local commits held unpushed until promote finishes.
- 2026-12-07 — E2 LIVE PASS on m5 (350d571e promoted; ask-readonly-apply/refresh done): RBAC probes all as expected, contexts hub only, seal-status via proxy, mode 600. E3 waits on operator Slack /ask runs. Ideas row: agent red team (per-release gate + offline injection exercise), supersedes dropped attack-tree row.
- 2026-12-09 ~17:00 PST — Hub smoke PASS on promoted 0975e6ca (read-only: 4/4 nodes Ready, no pod outside Running/Completed, 31/31 ArgoCD apps in cicd Synced/Healthy). Child C exited 0 but verify FAILED: tests 2-11 are source greps, test 12 unconditional skip; spec mutant (drop install-phase porcelain re-check, count 1) survived 14 passed/1 skipped. Resumed Luna (resume 2, correction): stub-ssh harness per spec, all named mutants, quote phase-1 args, literal git -c options.
- 2026-12-10 ~00:15Z — Codex egress E3 LIVE PASS on m5 (deployed 0975e6ca): docker.sock EPERM, proxy 403 DENY example.com, direct IP refused (control 301 outside), kill EPERM, proxy control ok. Bug stays LANDED; E2 (operator /ask codex question) owed.
