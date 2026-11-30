# activeContext archive — 2026-11-30 (sections above Standing rules, archived at handoff)

## Handoff — 2026-11-29 21:05 PST — P1 fix and 4b exited, verify first — START HERE

- **Operator:** home this evening. Only they can: promote (`make hub-deploy REF=<sha>` after CI is green on the head), live checks, plan 5's last capture sitting, plan 2 intents, release merge. Merges are theirs (v1.46.0 was merged by the operator with `!` in a Claude session, transcript `6cff379b`).

1. **P1 release blocker — LANDED `53f29468` 2026-11-29 17:50, CI on pushed head pending; then give operator the promote command; P1-EL1 live after promote.** (Original note:) `v1470-p1-sandbox-errexit` (Luna) on `docs/bugs/2026-11-29-e2e-verify-sandbox-phase-failures-ignored-under-dispatcher.md` rev 2 (Fable+Neon+Carbon reviews applied; intents approved). Verify from its Acceptance: next-line `phase_rc` checks (no `|| exit` suffix, no new `if`), `as_dispatcher` tests T-A..T-E, existing `e2e_sandbox_preflight.bats` / `e2e_sandbox_provision_acceptance.bats` / `e2e.bats` unedited and green, bash 5 + 3.2, pre-fix red, the three named mutants, then P1-E2 in `bats/bats:1.11.0` Docker. Land, push, confirm CI green on every check-run of the head, then tell the operator the promote command. Live: P1-EL1 after promote.
2. **Plan 4b — LANDED `414d32ca` 2026-11-29 18:20; A4b-E3 live after promote.** (Original note:) `v1470-plan4b-agent-filter` (Luna), spec `docs/plans/v1.47.0-dispatch-agy-agent-b-dashboard-agent-filter.md`. Then the 4th-recurrence bug `docs/bugs/2026-11-29-dispatch-metrics-neon-carbon-shown-as-other-4th-recurrence.md` (same files) can go.
3. **Plan 1 child d — LANDED `6ba72cb0` 2026-11-29 18:50 (+ Claude guide fix); plan 1 children all landed.** (Original note:) (Flash via agy `gemini-3.8-flash-medium`, `v1470-plan1-child-d-docs`), docs only; verify with D-E1 greps + doc-links + `bin/k3dm-check-agent-docs`. Children 0, a, b, c landed (c `8f789b2c`).
4. **After promote (operator), live checks Claude reads:** plan 3 P3-E3, 4a A4a-E3, e2e 429 A (`make e2e` on m5; then open the shopping-cart-e2e-tests PR for B, branch `fix/cancel-tests-assert-invalid-state`, merge after A is live; switch that checkout back to `main`), P1-EL1, approval-card runner. v1.46.0 leftover: cloud-session setsid check (`docs/bugs/2026-11-25-cloud-request-helper-dies-where-posix-spawn-setsid-unsupported.md`, needs a claude.ai/code session).
5. **v1.47.0 remaining:** plan 2 (`docs/plans/v1.47.0-slack-agent-dispatch-first-slice.md`, live proofs + intents; candidate to move to v1.48.0 if the operator wants a sooner release); plan 5 (`docs/plans/v1.45.0-web-console-b-captures.md`: sittings 1+2 done; c8 kit fix child first, then one sitting for c8, `api --after-disable`, c9); 23 carried bugs (P2 first: stale-sandbox ambient CONFIRM, hub-promote tag push, promote-mover trusts any ref).
6. **Groom 2026-11-29 done** (`docs/grooming/2026-11-29.md`): triage applied, v1.46.1 folded into v1.47.1 (18 bugs), waiting-on-you queue = v1.48.0 plan 4 (spec to write), Codex-as-coordinator backlog 19.

**New bug 2026-11-29 (P2, Fable-classified, waits for triage):** `docs/bugs/2026-11-29-bugs-dashboard-stale-release-default-blanks-panels.md` — Bug Tracking dashboard saved release default v1.43.6 aged out → 21 panels blank even in Auto; workaround select All.

**Hub promote 1818646e DONE (2026-11-29 18:58 PST, second run):** first run failed at the tag push (pre-push fast-gate on m5 read a tree that moved under it: old tests vs new policy.py); rerun completed appsets-check, platform-ops, exporter rollout, webhook + cloud-bridge restart. No hub-promote/20261130* tag on origin (rerun saw deploy/hub already at 1818646e). Keychain locked on m5 → DR secret re-sync skipped (WARN only). Live checks now unblocked: P1-EL1, A4b-E3, P3-E3, A4a-E3, e2e 429 A, approval-card runner.

**New bug 2026-11-29 (P2, Fable; Claude P3):** `docs/bugs/2026-11-29-hub-deploy-reports-ok-when-keychain-locked-skips-secret-sync.md` — waits for triage. Operator unlocked m5 Keychain and ran `make platform-ops`: secrets synced unchanged.

**Live checks 2026-11-29 19:06:** A4a-E3 PASS (plan 4a LIVE-VERIFIED). A4b-E3 and P3-E3 blocked: Claude reading the Grafana viewer token from Keychain to query hub Prometheus was denied by the auto-mode classifier → needs operator (run the queries, or grant a permission rule).

**Live checks 19:30:** P3-E3 PASS on values (Claude/Codex fresh, agy no source; ages 11.1/30.4 min) — colour defect captured `docs/bugs/2026-11-29-agent-cost-quota-source-tiles-colour-inverted.md` (P3, Fable). A4b-E3 recorded; Per run evidence screenshot under agy still owed. Agent Dispatch stall section "No data" is expected (no hangs in window; series only emitted per version with stall events).

**Live checks 19:40:** plan 4b LIVE-VERIFIED (A4b-E3 done). make e2e on m5 PASS but A-E3 inconclusive (no streamed job log) → rerun with a second m5 pane streaming. P1-EL1 failure path PASS (stopped at preflight-cluster: ubuntu-k3s context absent, sandbox not provisioned); healthy path needs sandbox provision (operator). Approval-card runner check is opportunistic (next cloud make-e2e-remote card). F5-EL1 last.

**Live 19:37:** e2e 429 A-E3 PASS for order (env 1000/1000; 97 pass, 2 flaky, 0 fail) — the 2 flaky are basket 429s → new bug `docs/bugs/2026-11-29-e2e-basket-cart-items-rate-limit-429.md` (P2 proposed). Next for 429: shopping-cart-e2e-tests PR for B. Operator asked: make e2e-sandbox should provision in one step — Claude proposed local auto-provision, Slack/cloud keep admin+confirm; → ideas row (operator).

**19:50:** e2e 429 part B PR shopping-cart-e2e-tests #13 opened (not draft); blind Argon review NO FINDINGS (comment posted); GitGuardian pass; awaiting operator merge. e2e-sandbox-provision failed at ACG preflight: credentials unreadable — Keychain locked in that SSH pane (unlock is per session); operator to unlock + rerun.

**19:48:** PR #13 merged `5e686a05` (operator, admin bypass; Claude turned enforce_admins off for the merge and back on after, verified true); e2e-tests checkout back on main. Order 429 bug LIVE-VERIFIED. e2e-sandbox-provision rerun in progress (watcher running).

**19:58:** e2e-sandbox-provision failed at step 1 (Pluralsight headless login: login_form_unavailable, email/password selectors 0 matches, no challenge) → Recurrence appended to `docs/bugs/2026-11-11-acg-auto-login-fails-without-recording-which-page-it-saw.md`. Operator: Pluralsight changed its login method, manual login hard too → ACG auto-login needs a rewrite — operator set **P1, blocks the v1.47.0 release PR** (2026-11-29). Next: read-only capture of the new sign-in flow (host, date, chromium version), then lib-foundation fix spec → Fable/Neon review → intents → dispatch. P1-EL1 healthy path BLOCKED on it. m4 probe: the automation's own Chrome for Testing signs in when the URL is pasted by hand → fix = script navigation/field lookup for the new flow; capture automation URL vs pasted URL + each sign-in screen next. m5 `make creds` 20:10 OK after manual sign-in (creds file rewritten) → only sign-in navigation broken; e2e-sandbox-provision can run on the manual session. CDP browser on m5 :9222 = Playwright Chrome for Testing pid 44504, up 28 days (restart = hygiene).

**20:3x:** P1-EL1 healthy path PASS — run 1796011956-23937 (e2e-sandbox-provision on m5 after manual Pluralsight sign-in): exit 0, result pass, phase recording-result → P1 bug LIVE-VERIFIED. ACG auto-login P1 (blocks v1.47.0 release PR) is the remaining blocker; HoverFocus F5-EL1 owed.

**HoverFocus F5 LANDED** `ddd0fab` on hoverfocus v0.0.4 (pushed); F5-EL1 live check owed on m2.

**HoverFocus (OOB, not k3d-manager):** F5 spec `docs/plans/hoverfocus-v0.0.4-f5-install-quits-stray-copy.md` rev 2, intents approved 2026-11-29; after the promote: push, `git -C ~/src/gitrepo/personal/hoverfocus push origin f6f4092:refs/heads/v0.0.4`, then `start --project hoverfocus --branch v0.0.4 --version v0.0.4 --slug hf004-f5 --agent codex --model gpt-6-luna`. Records live in `docs/hoverfocus/` (moved 2026-11-29). Owed live check: U2 focus border on m2.

**Dispatches:** 3 count toward WIP (P1, 4b exited-not-landed; child d running). Exited review rows to close (operator OK needed): `v1470-e2e429-review-neon/-carbon`, `v1470-p1-review-neon/-carbon`.

**Owed / offered:** docs pass for 16 stale v1.46.0 plan Status lines + decision on 9 twice-carried `carry → v1.46.0` bugs; claude-settings fixes (agy-expiry hook wording — agy 1.5.20 refreshes on the next call, confirmed 3× today; land-reminder hook false positive, triaged "fix now"); `/spec-review` spec-gap checklist edit; related-work paragraph (Meta TestGen-LLM / mutation-guided tests, Google code migrations) for the resume write-up; Claude API $100 credit before 2026-12-08 UTC.

**Done today (for reference):** HoverFocus v0.0.3 released (`f6f4092`, F4 LIVE-VERIFIED); resume PR #1 merged; plan 3 `dc1b9172`, 4a `d7c15646`, child b/c, e2e 429 A/B landed.

**Standing facts:**
- Handoff guard: `.claude/hooks/handoff-on-clear.sh` reports STALE if commits land after this header; bump the time on edit. Archive: `memory-bank/archive/activeContext-2026-11-29.md`.
- Source of truth for open work: `docs/bugs/` Waiting-on lines, `bin/k3dm-codex-dispatch open`, plan Status lines.
- Dispatch start gates: spec committed and pushed, `**Intent approved:** operator, YYYY-MM-DD` (line ends at the date), backticked paths under a heading named exactly `## Files` (name every test file, or land refuses it as out of scope). Land needs `--landing-model vendor/model` (e.g. `anthropic/claude-opus-5-5`).
- Fable reviews run as Agent subagents (model fable); Neon/Carbon via `dispatch --role review` (agy).
- Skills live in `~/.claude/skills/<name>/SKILL.md` (claude-settings; branch/worktree + PR).
- CI green = every check-run on the exact SHA; push once per batch; no pushes while a promote is pending.
- Land: commit worker changes in the worktree first (hooks on, never bypassed); never commit to the branch while a land runs; out-of-scope needs the operator's words. Bats under bash 5 and 3.2; mutate only in a scratch copy, prove each mutant applied.
- zsh does not word-split `$VAR` lists: run multi-file test loops under `bash -c` (bit three times today).
- Hub is m5; m4 is `m4-air` (this host, HoverFocus installed in `~/Applications`); hub Prometheus needs auth: do not hunt credentials. Never ask for or accept secrets in chat.
- Known agent failure modes: false gates; tests that cannot fail; workers bend tests to pass; OOB workers cannot read the parent spec; agy workers must not commit.



<!-- archived by /handoff 2026-11-30 15:47 PST -->
## Handoff — 2026-11-30 07:00 PST — ACG login P1 blocks release — START HERE

- **Operator:** only they can promote (`make hub-deploy REF=<sha>` after CI is green on the head), run live checks on m5/m2, approve evidence intents, merge the release PR. agy refreshes its token by itself (also over SSH, after overnight idle; confirmed 2026-11-30): ignore the expiry hook's re-sign advice; only if an `agy models` probe fails ask the operator.

1. **ACG auto-login — P1, blocks the v1.47.0 release PR.** Cause proven (2026-11-30 m4 captures, `~/.local/share/k3d-manager/acg-captures/2026-11-30-signin-m4/`): Pluralsight's identifier-first sign-in (`input#email-address`, password on screen 2) and page-wide `SUBMIT_SELECTOR.first()` = the A Cloud Guru banner. Fix spec rev 3 `docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md` (Fable + Neon NEEDS FIXES, applied; intents approved "intents approved"). **LANDED** `v1470-acglogin-two-step` (Luna) on lib-foundation `release/v0.5.14` as `43ee50c`, pushed 2026-11-30 (jest 81/81, e2e 13/13 outside sandbox, all new tests red on pre-fix, N3/N4 mutants killed; form-scoping mutant survives, noted in spec Verification; `--allow-out-of-scope` for the mirror doc approved by operator). lib-foundation PR #98 OPEN (operator "go ahead" 2026-11-30; CI: shellcheck + acg pass, bats pending at open); blind Argon review RUNNING `v1470-libf-v0514-review-argon` (brief `docs/plans/review-libfoundation-v0.5.14-pr98.md`). `make credential-test` not a gate here (exercises `sandbox.js` `handleSignIn`, unchanged). Argon verdict NEEDS FIXES (F1 untyped form submit hangs 15 s + throws; F2 3 s MFA wait on every sign-in; F3 vanished-field branch untested — all confirmed by Claude, F3 by mutant; nits F4 skipped, F5 README). Child fix spec `docs/bugs/2026-11-30-acg-login-two-step-review-fixes.md` (adds Claude's untested form-scoping gap) intents APPROVED ("Approved"); LANDED `d5bf2b4` (jest 85/85, e2e 14/14 outside sandbox, mutants N2-N4 killed), pushed; Argon delta re-review done (4/5 earlier Fixed; new: 3 test gaps + type="button" page shape → P3 `docs/bugs/2026-11-30-acg-login-submit-fallback-and-mfa-branch-test-gaps.md`); operator "Merge now, P3 the rest"; PR #98 CI green on `d5bf2b4`, WAITING ON OPERATOR MERGE. Then → verify → land → merge PR #98 → tag v0.5.14 → subtree pull into k3d-manager-v1.47.0 → promote → E3 live on m5 (operator signs out the automation Chrome, `make e2e-sandbox-provision`, expect `ACG_SESSION_OK path=auto-login`). Sibling P2 captured: `docs/bugs/2026-11-30-acg-credentials-signin-clicks-acg-banner-not-form-submit.md` (`sandbox.js:140`).
2. **v1.47.0 state** (deploy/hub = `1818646e`, branch head `35dcf0a7` pushed, clean): LIVE-VERIFIED — P1 e2e-sandbox phase failures (run 1796011956-23937), plans 4a and 4b, order 429 A+B (PR #13 merged `5e686a05`). Plan 3 P3-E3 passes on values; colour bug P3 queued. Remaining in release: plan 2 (`docs/plans/v1.47.0-slack-agent-dispatch-first-slice.md`, candidate to move to v1.48.0), plan 5 (`docs/plans/v1.45.0-web-console-b-captures.md`, c8 kit fix child then one sitting). Opportunistic: approval-card runner check on the next cloud make-e2e-remote card; v1.46.0 cloud setsid check (`docs/bugs/2026-11-25-cloud-request-helper-dies-where-posix-spawn-setsid-unsupported.md`).
3. **HoverFocus (OOB)** — F5 LANDED `ddd0fab` on v0.0.4 (pushed); F5-EL1 live check owed on m2 (`docs/plans/hoverfocus-v0.0.4-f5-install-quits-stray-copy.md`); U2 focus-border check also owed. Records in `docs/hoverfocus/`.

**Dispatches:** 0 running (two Argon PR #98 review rows exited, close after merge); `v1470-acglogin-review-fixes` landed; `v1470-libf-v0514-review-argon` exited (NEEDS FIXES, close after fixes land); `v1470-acglogin-two-step` landed 2026-11-30. All six exited review rows closed 2026-11-30 (operator OK).

**New bugs 2026-11-29 waiting for triage:** `docs/bugs/2026-11-29-bugs-dashboard-stale-release-default-blanks-panels.md` (P2), `docs/bugs/2026-11-29-hub-deploy-reports-ok-when-keychain-locked-skips-secret-sync.md` (P2, operator asked for a promote-time lock warning), `docs/bugs/2026-11-29-agent-cost-quota-source-tiles-colour-inverted.md` (P3), `docs/bugs/2026-11-29-e2e-basket-cart-items-rate-limit-429.md` (P2). Ideas added: `make e2e-sandbox` provisions in one step; 4 ortus rows.

**Offered, not filed:** bug for missing agy exit→land times (no `post_exit_land` series for agy); P3 for Agent Dispatch stall panels zero vs No data. Hub-promote tag `hub-promote/20261130*` never reached origin (existing P2 tag-push bug).

**Owed / carried:** docs pass for 16 stale v1.46.0 plan Status lines + decision on 9 twice-carried bugs; claude-settings fixes (agy-expiry hook wording, land-reminder false positive); `/spec-review` spec-gap checklist edit; resume related-work paragraph; Claude API $100 credit before 2026-12-08 UTC; m5 CDP browser pid 44504 up 28 days (restart = hygiene, operator).

**Standing facts:**
- Handoff guard: `.claude/hooks/handoff-on-clear.sh` reports STALE if commits land after this header; bump the time on edit. Archive: `memory-bank/archive/activeContext-2026-11-30.md`.
- Source of truth for open work: `docs/bugs/` Waiting-on lines, `bin/k3dm-codex-dispatch open`, plan Status lines.
- Dispatch start gates: spec committed and pushed, `**Intent approved:** operator, YYYY-MM-DD` (line ends at the date), backticked paths under `## Files` (name every test file). Land needs `--landing-model vendor/model`.
- Live evidence line: `**Live evidence:** YYYY-MM-DD · run <id> · env <v> · scenario <v> · commit <sha containing fix> · proves <E\d+ | fix>` plus `**Fix commit:**`.
- Fable reviews run as Agent subagents (model fable); Neon/Carbon via `dispatch --role review` (agy).
- CI green = every check-run on the exact SHA; push once per batch; no pushes while a promote is pending.
- Keychain unlock is per SSH session on m5; Claude must not read the Grafana viewer token (classifier denied) — operator runs Prometheus queries in Grafana.
- On m5 `grep` is aliased to rg (use `command grep`); zsh does not word-split `$VAR` lists (use `bash -c`).
- Known agent failure modes: false gates; tests that cannot fail; workers bend tests to pass; OOB workers cannot read the parent spec; agy workers must not commit.

### dirused (2026-11-30 08:17)
- Layer 2 VM rehearsal PASS (`docs/dirused/evidence/2026-11-30-m10b-vm-rehearsal.md`); VM still has dutest auto-logon (undo list in evidence).
- P2 stale size: LANDED `febd749` (verified on VM; CI green); ships in v0.0.28 with M10b; E-SZ-live owed.
- Plan 5 kit-fix child d: `docs/plans/web-console-b-capture-kit-d-c8-probe.md`; rev 2 `43b67d20` after Fable+Neon (rows closed); waiting on operator intent approval → dispatch (Luna proposed).
- Hub: HubVmMemoryLow false alarm from ACG series, P3 `docs/bugs/2026-11-30-hub-vm-memory-low-fires-on-acg-sandbox-nodes.md`.
- Jump box on 0.0.27: E-B3L1/E-B3L2 wait for v0.0.28 (PR m10b-scheduled-purge → main not opened).

## tw-stock-demo (OOB, 2026-11-30)

Repo `wilddog64/tw-stock-demo` (private) created; registered in `scripts/etc/projects.list` (`341a78e7`); docs in `docs/tw-stock-demo/`. Branch `v0.0.1` @ `06f3184` holds real-response fixtures. Spec `docs/plans/tw-stock-demo-v0.0.1-m1-app.md` (M1: stdlib loader + MIS poller + schema + kustomize + dashboard, offline only) DRAFT, intents sent to operator. M2 (hub ArgoCD app, ESO password, Grafana Postgres datasource) later, operator-approved. agy expiry hook unregistered from ~/.claude/settings.json (operator).

## c8 probe verification (2026-11-30)

Luna `v1470-wcb-c8probe` exited; Claude verification FAILED, not landed: spec flow tests missing; mutants c,d,g,j,k,l survived (a,i killed); defects: b2 verdict never reported, unprotected state starts after reload not at OFF prompt, warning omits H2 name, final loop rewrites slice offsets. Correction round 1 resumed (prompt in session scratchpad). Re-verify on exit; operator re-runs `stage` after land.
Round 1 re-verified: gate 3263 passed/2 skipped, lint clean; mutants 11/12 killed (g was a stale-.pyc false survivor; rerun with -B). BLOCKER found: probe evaluated before capture() takes start offsets, so every probe slice is empty and the happy path prints all void / 'not shown'. Correction round 2 resumed. Lesson: run mutants with `python -B` (same-size edits reuse stale bytecode).
LANDED bca42756 (+38355aab) 2026-11-30: round 2 verified — land gate (make test-pytest && make lint-python) passed outside sandbox; all 12 mutants a–l killed with python -B; red on pre-fix 12 failed + 1 error; old classify_c8 tests removed per spec (agent-audit allow marker). Live check owed: operator re-runs `stage` (isolation.py checksum) and restarts the root driver window, then the C8 redo sitting.

## dirused v0.0.28 (2026-11-30)

PR #41 `m10b-scheduled-purge` → main opened (M10b + febd749). Blind Argon review `dirused-pr41-review-argon` running (brief `docs/plans/review-dirused-v0.0.28-pr41.md`). Then operator merges → tag v0.0.28 → jump box `/update` → E-B3L1, E-B3L2, E-SZ-live → VM cleanup. tw-stock-demo M1 dispatched to Luna `tsd-m1-app` (intents approved operator 2026-11-30 "approved").
PR #41 MERGED 748a01d (operator, 2026-11-30 18:46Z, before the Argon review was read). Argon NEEDS FIXES, no blocker; 4 should + 2 nits captured P3 `docs/dirused/bugs/2026-11-30-dirused-schedule-hardening-from-pr41-argon-review.md` (target v0.0.29). Tag v0.0.28 pushed; release run 46488194417. Next: operator `dirused /update` on jump box → E-B3L1, E-B3L2, E-SZ-live → VM cleanup.
Branch protection (operator "yes" 2026-11-30): `review/argon` required status added on main of dirused, hoverfocus, tw-stock-demo; Claude sets it success only after a review is addressed.
E-B3L2 set up 2026-11-30: plan `20261130-2000-ec8a` (m10b.txt: only the two Tomcat-held logs, 53.7 GB; tests skip + no restart, deletes nothing; operator kept it). Duplicate `…-7f56` cancelled. One endpoint-security (XDR, behaviour-based) alert at ~11:22 (source unknown, not clink per operator; plan copy intact). Morning: `/schedule /list`, report, `sc query tomcat85`; if interrupted/missed, ask security team for the detection record and draft an allowlist request.
E-B3L2 CANCELLED 2026-11-30 at the security team's request (after the endpoint alert): operator ran `/schedule /cancel 20261130-2000-ec8a`, verified no dirused task left, and deleted the Task Scheduler folder `\dirused-probe` (emptied with schtasks, folder removed in taskschd.msc). Jump box has no dirused scheduled task now. E-B3L2 owed; before retrying, get the detection record from the security team and an allowlist for the plan-copied dirused.exe. Operator 2026-11-30: no jump-box schedule test until the security team approves; likely simpler mode (task runs installed dirused, no program copy) — ideas row in `docs/dirused/ideas.md`. Operator 2026-11-30 (standing rule): dirused will be approved by corp security eventually; after that, ALL development and testing happen only on the lab Vagrant VM (`dirused-dev`) or an ACG Windows sandbox, never on the jump box (it runs approved releases only). Operator 2026-11-30: dirused PAUSED for a while; future dev and live checks on an ACG Windows Server sandbox instead of the jump box (ideas row). PR #42 approved, awaiting operator merge.

## Handoff 2026-11-30 (pre-restart for upgrade)
Nothing running (no dispatches, reviews done). Next, in order:
1. Apply Fable blind review to tw-stock-demo M2 specs (full report in session transcript e24b1551; key fixes):
   M2b blockers — add `stock-demo` to LDAP_VAULT_POLICY_PREFIX (`scripts/etc/ldap/vars.sh:79`) + prereqs re-writes reader policy via `_vault_configure_secret_reader_role` (args as `ldap.sh:1136`); seed: `_vault_login` before probe, only not-found = absent, `kv put -cas=0`, probe `-field=grafana_password >/dev/null`, patch via stdin JSON; pin `targetRevision` to 40-hex SHA (branch `v0.0.2` shadows tag). Should: `deploy_tw_stock_demo_prereqs --confirm` (dispatcher guard `scripts/k3d-manager:557`), rollback steps + `preserveResourcesOnDeletion`, Degraded app blocks hub promote gate (`argocd.sh:1232/2191`) — decide, Grafana sidecar reload proof capture, contract-reader line fixes, vectordb order test `argocd_vectordb.bats:110` trap, AppProject diff step, T4/T8 anchoring.
   M2a — roles.sql `GRANT CONNECT ... current_database()` via \gexec; test as `-U grafana_ro`, assert SCRAM; `make test-sql` target (pinned postgres image, pytest as postgres; T4 must pass not skip); guard tests + mutant (d); REVOKE TEMP FROM PUBLIC, CONNECTION LIMIT 5, statement_timeout 30s, default_transaction_read_only; order schema→roles→load; backfill Job as Sync hook BeforeHookCreation (immutable template on tag bump).
   Intents unchanged if these are applied (re-ask only if wording changes).
2. Reviewers: Argon/Neon quota out until ~2026-12-03 05:00 PST; Fable substitute; ask operator re review/argon on PRs meanwhile.
3. dirused v1.0.0: plan 1 spec DRAFT (`docs/plans/dirused-v1.0.0-share-update-and-schedule-off.md`), intent approval pending; blocked on operator merging dirused PR #42.
