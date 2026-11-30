# Progress — v1.47.0 in progress (older entries: `memory-bank/archive/progress-2026-11-28.md` (full text of this file before compression), then `-2026-11-22.md`, `-2026-11-21.md`, `-2026-11-20.md`; open work lives in `docs/bugs/` Waiting-on lines and the dispatch ledger)
- 2026-11-30 09:10 PST: c8 probe child intents approved; Luna dispatch `v1470-wcb-c8probe` started. Codex quota source 'stale' investigated: not a fault (no Codex session 06:38-09:09; exporter pushed 09:06); note added to the quota-source colour P3.
- 2026-11-30 09:05 PST: wcb c8 probe child spec rev 2 `43b67d20` (Fable 2 blockers + Neon 6 blockers, all accepted: allowlist, positive control b2, scrub AUD/hosts, reload gates, finally-down); P3 filters JWT signature captured; dirused CI green febd749. Intents to operator.
- 2026-11-30 09:00 PST: dirused stale-size fix LANDED `febd749` on m10b-scheduled-purge (Flash; Claude verified on VM: red 5/6, green, mutants a-f killed); Windows CI pending; live check after v0.0.28.
- 2026-11-30 09:00 PST: HubVmMemoryLow email (resolved) diagnosed read-only on m5: false alarm — rule min() includes ACG `cluster=ubuntu-k3s` node-exporter series (3.75 GiB nodes); hub VM had ~11.7 GiB free. P3 captured `45f90d56`.
- 2026-11-30 09:00 PST: Fable review of wcb c8 probe spec in (2 blockers: isolation allowlist refuses `access token`; e2e `__defaults__` break) — adjudication waits for Neon.
- 2026-11-30 08:52 PST: plan 5 kit-fix child spec `docs/plans/web-console-b-capture-kit-d-c8-probe.md` written (cloudflared 2026.11.2 source proofs; no-login probe on uncovered H2); Fable (subagent) + Neon (`v1470-wcb-c8probe-review-neon`) blind reviews running; then intents to operator.
- 2026-11-30 08:45 PST: operator approved stale-size intents; Flash dispatch `dirused-scan-direct-size` started on `m10b-scheduled-purge` (WIP 1/3).
- 2026-11-30 08:27 PST: Neon review of stale-size spec: 2 blockers (no folder-total test, no failed-query test) + 8 should-fix, all verified and accepted → rev 2 `aa286c73`; intents to operator. Review row closed.
- 2026-11-30 08:17 PST: dirused M10b VM rehearsal (Layer 2) PASS `0b45d6b9`; jump-box scans exposed stale size for a held growing log (50 GB shown 2.0 GB) — P2 `0f5fbcb2`, cause proven on VM; fix spec `docs/plans/dirused-scan-direct-size-for-largest-and-exact.md`; Neon blind review `dirused-sz-review-neon` running; then intents to operator, then Flash dispatch (operator ask).
- 2026-11-30 06:55 PST: Argon re-review of PR #98 delta: earlier findings fixed; remaining test gaps captured as P3; operator "Merge now, P3 the rest" — PR #98 ready to merge (CI green).
- 2026-11-30 06:43 PST: ACG review fixes landed in lib-foundation `d5bf2b4` (verified outside sandbox); Argon delta re-review running.
- 2026-11-30 06:35 PST: ACG review-fixes child dispatched (`v1470-acglogin-review-fixes`, Luna) after operator "Approved".
- 2026-11-30 06:30 PST: Argon review of lib-foundation PR #98 NEEDS FIXES (verified); child fix spec `docs/bugs/2026-11-30-acg-login-two-step-review-fixes.md` written, waiting on intents.
- 2026-11-30 06:25 PST: lib-foundation v0.5.14 release PR #98 opened; blind Argon diff review dispatched (Copilot capped until 2026-12-01).
- 2026-11-30 06:20 PST: ACG login P1 fix LANDED in lib-foundation `release/v0.5.14` `43ee50c` (Luna; Claude verified outside sandbox, results in the spec's Verification section). Next: lib-foundation v0.5.14 release, subtree pull into k3d-manager-v1.47.0, promote, E3 live on m5.
- 2026-11-30 06:50 PST: ACG login P1 fix dispatched (`v1470-acglogin-two-step`, Luna, lib-foundation release/v0.5.14) after Fable + Neon reviews and operator intent approval; sibling P2 bug captured (`sandbox.js:140`).
- 2026-11-30 04:50 PST: ACG login P1 fix spec written (`docs/bugs/2026-11-30-acg-login-two-step-identifier-first-form.md`): two-step email/password flow + form-scoped submit (banner trap). Next reviews + intents.
- 2026-11-30 04:25 PST: ACG login P1 — screen 1 of the new Pluralsight sign-in captured read-only on m4; cause proven (identifier-first form, `input#email-address` misses `EMAIL_SELECTOR`, password on a later screen). Waiting on operator for screen 2.
- 2026-11-30 00:15 PST: session handoff written (ACG login P1 blocks v1.47.0 release PR; HoverFocus F5-EL1 owed); prior sections archived to `memory-bank/archive/activeContext-2026-11-30.md`.
- 2026-11-29 20:20 PST: v1.47.0 PROMOTED by operator — deploy/hub = 1818646e (P1, 4b, child d, plans 3/4a, child b/c, e2e 429 A); hub-sync showed webhook-restart + platform-ops pending (asked operator). HoverFocus v0.0.4 branch cut at f6f4092; hf004-f5 dispatched (Luna).
- 2026-11-29 20:05 PST: HoverFocus F5 intents APPROVED (operator: "Approve, dispatch to Luna"); push + dispatch held until the v1.47.0 promote (REF=1818646e) is done; then cut hoverfocus v0.0.4 from main and start hf004-f5 (Luna).
- 2026-11-29 19:55 PST: HoverFocus F5 rev 2 — Fable + Neon (hf004-f5-review-neon, exited 0, review-only) both NEEDS FIXES, applied; split on SSH not-loaded taken Fable's way (warn, do not quit). Intents sent to operator. Review row hf004-f5-review-neon to close.
- 2026-11-29 19:30 PST: HoverFocus (OOB) — stale Status fixed (install part 4 + F2 LIVE-VERIFIED, U2 border LANDED, border live check owed); make-install stray-copy bug triaged P2 → v0.0.4 (Claude, delegated; mechanism: single-instance exit 0 + KeepAlive SuccessfulExit=false); F5 spec rev 1 `docs/plans/hoverfocus-v0.0.4-f5-install-quits-stray-copy.md` + brief; Fable review running; Neon after push (needs CI on 1818646e done). Then intents to operator.
- 2026-11-29 19:05 PST: HoverFocus is OOB (operator): 7 HoverFocus bugs moved docs/bugs/ → docs/hoverfocus/bugs/, 2 ideas → docs/hoverfocus/ideas.md, plan refs rewritten; committed locally, push held until CI on 1818646e finishes and the promote is done.
- 2026-11-29 18:50 PST: plan 1 child d LANDED `6ba72cb0` (Flash; Claude verified); D-M2 gap in vcluster-e2e-harness.md fixed by Claude (operator OK). P1 CI on 0d00c074 cancelled by the 4b push; one push of the final head for CI. agy probe OK (no re-sign).
- 2026-11-29 18:20 PST: plan 4b LANDED `414d32ca` (Luna; Claude verified, mutants proven applied); A4b-E3 live after promote; 4th-recurrence neon/carbon bug now unblocked (same files).
- 2026-11-29 17:50 PST: P1 sandbox errexit LANDED `53f29468` (Luna; Claude verified: both shells, pre-fix red per case, 3 mutants, bats 1.11 Docker); pushed for CI; P1-EL1 live after promote.
- 2026-11-29 17:05 PST: session handoff written; prior sections appended to `memory-bank/archive/activeContext-2026-11-29.md`.
- 2026-11-29 17:30 PST: groom 2nd pass recorded (`docs/grooming/2026-11-29.md`); child c LANDED `8f789b2c`; P1 fix dispatched; v1.46.1 folded into v1.47.1.
- 2026-11-29 16:10 PST: plan 3 LANDED `dc1b9172`; F4 LANDED hoverfocus `03608a7` (PR #4); child c land refused out-of-scope (operator); P1 spec reviews: Fable, Neon NEEDS FIXES.
- 2026-11-29 20:55 PST: session handoff written; prior handoff appended to `memory-bank/archive/activeContext-2026-11-29.md`.

- 2026-11-29 05:00 PST: plan 1 blind reviews started (Fable running; Neon blocked on agy sign-in).
- 2026-11-29 04:45 PST: CI lint fix intent approved; Luna dispatched (`v1470-fix-wcb-root-unused-import`).
- 2026-11-29 04:30 PST: M4 rebooted; wired 1.6 GB baseline recorded in `docs/issues/2026-11-28-m4-kernel-wired-memory-pressure.md`; capture scratch restored.
- 2026-11-29 07:30 PST: pre-reboot session handoff written; prior activeContext sections archived to `memory-bank/archive/activeContext-2026-11-29.md`. Child 0 one-per-file LANDED `c1f630f3`; CI lint fix awaiting intent approval.

## Current (2026-11-28)
- v1.46.0 SHIPPED 2026-11-27: PR #166 squash `f2a5f7a3`, tag + latest release v1.46.0, enforce_admins restored, retro `docs/retro/2026-11-27-v1.46.0-retrospective.md`. Next branch `k3d-manager-v1.47.0`.
- 2026-11-28 wcb capture kit (carried v1.45.0 plan 4 part B, enabling work): a1 `7d51ca09` (Terra), a2 `7ddd5b52`, a3 `45814dde`, b (Flash, how-to), c `6b479708` (simplify) all LANDED + verified; fixes B `caadee91`, C `a2873bcc`, D `69a88458` LANDED (177 wcb tests). Sitting 1 (`api` PASS, stage) done; sitting 2 browser rounds done 16:23 (c5 P-E3/R-E3 PASS, F-E2 PASS). [ ] c8, `api --after-disable`, c9, then root-checks/c14-plain/collect/down. [ ] file follow-ups (c5-exit done-* P2, skip-line, control-key window, supervisor accepts result early). Detail: activeContext.
- 2026-11-28 DR drill: `make dr-drill` m2 success (RTO 1498 s, RPO 5001 s), published f0bccdb; freshness alert cleared.
- 2026-11-28 rule "enabling work rides with its parent" `0c07aeab`; T-E2 limits hold (`0513ff7c`); e2e 429 reviews P2 `01579f1b`.
- 2026-11-27: Y-E2 PASS (hub `d5c16fb0`, 3007 passed, job `8f8334d1`); pytest bug LIVE-VERIFIED (`60e15c51`+`27d32d14`, `make install-pytest-venv`); step 7b standing-docs audit done; article "5 matches, 3 gaps, 1 detour" published; capture kit intents approved (K2 = d).

## Open checklist
- [ ] T-E2: `seconds=` lines + Grafana `k3dm_test_stage_duration_seconds`; hub test failures vs CI then bug capture; PyYAML recurrence (`docs/bugs/2026-11-06-machine-setup-leaves-nightly-suite-without-pyyaml.md`).
- [ ] v1.46.0 live owed: W2 (after squash-merge), W3 part 2 (next promote), W4 ACG `make up` (k3d-manager half `9557ede6`, lib-foundation v0.5.12), Tailscale L-E2 (7a `77d4e814`, 7b `8e7afe56`; P1+P2 PASS 11-26; operator).
- [ ] P3 `docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md` (triage 11-29, target v1.47.0; operator wants plan dependencies).
- [ ] Sunday groom 2026-11-29: v1.47.0 candidates (m2 local-model runtime + no-egress proof, `make up APP=none`, shopping-cart retirement vs travel demo, plan 6), 11-27 P3 triage, ideas rows; web console B slot at cap; use $100 API credit before 2026-12-08.
- [ ] HoverFocus P-E2 Universal Control probe output (`47e2685`), operator run.
- [ ] hoverfocus v0.0.3 PR (L3 `3951b67`, U1 `4e66919`, F2 `7b42f63`, L4 `11e0e7c`; U2 live PASS 11-26; P2 LIVE-VERIFIED; Keychain-prompt P3 filed) and v0.0.1/v0.0.2 releases done (PR #1 `d426f18`, PR #2 `d2cdb00`). Unsure: whether the v0.0.3 PR has been opened.
- [ ] dirused M10b3 (b3a `f4c117e`, b3b `d539912`, b3c, b3d `009fb14`) and M10b4 (a `24dffb5`, b `eaa51be`) LANDED; live E-B3L1/E-B3L2 owed (jump-box probe `tools/m10b3-probes.ps1`; waits on log growth). M10b0 LIVE-VERIFIED (v0.0.27, PR #40 `966b32b`).
- [ ] v1.46.1 patch bugs: triage `45def012` (6 patch, 14 carry v1.47.0, 6 closed won't-fix); `docs/bugs/` Waiting-on lines are canonical.
- [ ] Carried: shopping-cart items, tax-returns OOB (`plan/local-llm-tax-app` `1fb9fc2`), revoke zshenv GitHub token, add 2027-02-23 git-writer PAT expiry to reminders, old git-writer token deletion.

## Release history (one line each; details in docs/retro, CHANGELOG, archive)
- v1.46.0 `f2a5f7a3` (2026-11-27): plan 1 approval gate live-verified `a49e3a99`; pre-push data-branch fix `509664d5` (LIVE `52d0719b`); spawn setsid fallback; GNU df `v1460-gnudf`; Tailscale break-glass 7a/7b; ACG ssh fragment W4; pytest venv; istio appset sweep W3; promote-waiting containment W2.
- v1.45.1 `19d396ed` PR #165 (2026-11-25): TOTP A1 fix `b1c99eb7`, totp-a2 `93ecfb83`, totp-b `d6e1e7a6`, totp-c `c507cfd7`, mode-label `9f953c0b`, continuation-prompts `8c121c32`, preflight rename `0d7d1e18`, argocd regex `400041df`, sync-branch `22b61f8d`, R1 cve-pins `5f7ef7be`, R2 A `ff3e6cf9` / B `901329af` / C `5d9e6410` / D `afb79533`, R4 `4b831c81`, istioctl a `12e58b6` / a2 `4264199` / b `7d8a40e4` / c `3e74f38b` (lib-foundation v0.5.8-v0.5.10), V4 LDAP resync `cf743007` + defect 2 `da956fbd`, age-identity `77d5a836`, gate-recovery-paste `16199b9c`, chmod P1 `ee2416eb`, bootstrap/TOTP QR `6eccd121`. All LIVE-VERIFIED except items listed above.
- v1.45.0 `0c27b830` PR #164 (2026-11-23): remote-promote 2b `e3eb53ca` (LIVE-VERIFIED hub `948e5e7d`), 2c `c17eae59`, 2e CVE-pin branch writer, web-console A/C, travel bundle `ddd9329e`/`39a24a59`, multi-project records, dispatch-stall A-D. Red-team gate: no P0/P1.
- v1.45.0 LIVE-VERIFIED: remote-promote Part 1 (E9), 2e (E9), web-console part A (E11-E14), priv_open fix, plan-quotas-beside-fable, codex-row float-up, dispatch-stall A/D, m5 PATH bug, land instruction-check P2, password-bundle hang (E6). Live owed from then: travel bundle E3/E5, password-bundle Keychain P3 `3971fa3f` / timeout P2 `e3f2bcaf` (E6), test-all metrics `64a8de5c` (E3), dispatch-stall B/C, remote-promote 2d (E11), hub-deploy self-update `3b541f3b`, agy repo/mode P3 `1e237612`, web-console C `1026dbe2`/`c79c8ec0`.
- Tokens: classic PAT `k3dm-app-cve-scan` expires 2027-02-20; fine-grained git-writer PAT (k3d-manager only) expires 2027-02-23.

## Log
- 2026-11-29 14:30: handoff — P1 CI red (e2e_sandbox_lock test 3) blocks promote; child c, 4a to verify; plan 3 running; HoverFocus PR #3 open.
- 2026-11-29 13:55: e2e 429 A LANDED `c0c046af`, B LANDED `d80582d` (e2e-tests branch pushed); live checks wait on promote.
- 2026-11-29 13:40: handoff — child c, plan 4a, e2e 429 A, B exited successfully (verify next); plan 3 running; operator re-signing agy.
- 2026-11-29 12:59: e2e 429 A + B dispatched to Flash (agy); WIP 5 (operator-approved).
- 2026-11-29 12:22: child b LANDED `ab26dfd7`; 5 intents approved; Luna dispatches started: plan1 child c, plan 4a, plan 3.
- 2026-11-29 11:55: groom done (web console B in, coordinator rotation to v1.48.0); plans 3/4a/4b rewritten + Fable-reviewed; plan 1 child b verified, land awaits operator out-of-scope approval; handoff refreshed.
- 2026-11-29 10:35: session handoff written; prior sections archived to `memory-bank/archive/activeContext-2026-11-29.md`. e2e 429 specs rev 3 `d8f57cb1`.
- 2026-11-29: e2e 429 Neon/Carbon reviews started; stale plan1 review rows abandoned.
- 2026-11-28: memory-bank compressed (operator ask); full prior file archived to `memory-bank/archive/progress-2026-11-28.md`.
- 2026-11-30: tw-stock-demo OOB project registered; M1 spec drafted, intents pending.
- 2026-11-30: c8 probe dispatch verification failed (tests missing, 6 mutants survive, 2 defects); Luna correction round 1 running.
- 2026-11-30: c8 round 1 verified except blocker (empty probe slices -> always 'not shown'); Luna correction round 2 running.
- 2026-11-30: c8 probe LANDED bca42756 after 2 correction rounds; C8 redo sitting (after stage) owed by operator.
- 2026-11-30: tw-stock-demo M1 dispatched (Luna tsd-m1-app); dirused PR #41 opened, Argon blind review running.
- 2026-11-30: dirused PR #41 merged; v0.0.28 tagged; Argon findings filed P3.
- 2026-11-30: dirused v0.0.28 on jump box; E-SZ-live PASS (stderr 51G first run). Next E-B3L1, E-B3L2.
- 2026-11-30: dirused E-B3L1 PASS on jump box (trust refusal then trust, run done 3 deleted, cancel ok). E-B3L2 tonight. k3d-manager CI green on 92998499 (includes c8 bca42756).
- 2026-11-30: dirused E-B3L2 CANCELLED at security team's request (ec8a cancelled, `\dirused-probe` task folder deleted). E-B3L2 owed; needs detection record + allowlist first.
- 2026-11-30: work hostnames redacted to neutral names (fileserver01/02, appserver001): k3d-manager 3b465a6c (23 files), dirused PR #42 (6 files, portable 399/399). History still holds old names; making dirused private is the operator's call.
- 2026-11-30: dirused made PRIVATE (operator). Protection kept (windows, portable, review/argon). Anonymous releases API now 404, so jump-box `/update` cannot reach releases until an auth or alternate source exists. PR #42 Argon review `dirused-pr42-review-argon` running (operator: "Don't skip review"). History rewrite not pushed (layer 1: no agent force-push); sanitized mirrors in scratch.
- 2026-11-30: operator decision: k3d-manager stays PUBLIC, history NOT rewritten (current files clean; 45 old commits keep the hostname). Sanitized mirrors in scratch can be discarded.
- 2026-11-30: dirused PR #42 Argon APPROVE (no findings), CI green, review/argon set; ready for operator merge.
- 2026-11-30: tw-stock-demo M1 `tsd-m1-app` verified (not landed): make test 14 passed, lint clean, kubectl kustomize renders, mutants a–d KILLED for the right reason. Gaps: T15 (SQL idempotency, skip-with-reason) missing; deploy/app/ duplicates stockdemo/ and sql/ (kustomize root restriction; outside spec Files, no drift test); T13 imports PyYAML; Postgres has no fsGroup (M2 live risk). Awaiting operator choice on deploy/app layout.
- 2026-11-30: tw-stock-demo M1 layout A approved (operator "Go with A"); spec 20020721; correction round 1 resumed on `tsd-m1-app` (root kustomization, fsGroup 70, T13 ConfigMap==source + importorskip, T15 SQL test). Land will need the operator's approval words for the root kustomization.yaml (frozen spec listed deploy/kustomization.yaml).
- 2026-11-30: tsd-m1-app correction verified: 14 passed + T15 skip (no local psql), lint clean, mutants a–d KILLED, deploy/app check bites, export→load twice in pinned postgres:17-alpine idempotent (5,3,4,5). Worktree commit 1ab8f65. Land refused scope: kustomization.yaml (layout A) + stockdemo/*.py (spec brace glob not matched). Awaiting operator words to land out-of-scope. P3 filed: ticker name is the code (e7d13190).
- 2026-11-30: tsd-m1-app LANDED on tw-stock-demo v0.0.1 (1ab8f65; out-of-scope approved by operator "Go ahead for out of scope"); pushed; PR #1 v0.0.1→main opened; Argon review `tsd-pr1-review-argon` running.
- 2026-11-30: tw-stock-demo PR #1 Argon NEEDS FIXES: blocker backfill omits valuation/flows CSVs (load.sql fails); foreign_net misses r[7]; TPEx trades 0; hardening. Confirmed; fix spec docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-pr1-argon-review-fixes.md (P1, ticker-name P3 folded in). Waiting on operator intent approval.
- 2026-11-30: tsd-pr1-fixes dispatched to Luna (intents approved operator "Approved").
- 2026-11-30: tsd-pr1-fixes LANDED tw-stock-demo 0410fa5, pushed: 19 passed + T15 (passes for real in the pinned postgres image with python), lint clean, E2 daily→backfill×2 names kept & 105 bars, mutants a/b/TPEx KILLED offline, c KILLED by T15 in container. Argon re-review `tsd-pr1-review2-argon` running.
- 2026-11-30: tw-stock-demo PR #1 Argon round 2 APPROVE (1 nit → ideas); review/argon set on 0410fa5; merge state CLEAN, awaiting operator merge. Next: M2 (hub ArgoCD app, ESO password, Grafana datasource) needs operator approval.
- 2026-11-30: tw-stock-demo PR #1 MERGED (operator). Docs written by Claude on v0.0.2 (README, architecture, data-sources, data-model, operations, development, CHANGELOG); PR #2 opened; Argon review `tsd-pr2-review-argon` running.
- 2026-11-30: tw-stock-demo PR #2 (docs) Argon APPROVE, 3 nits fixed by Claude, review/argon set; awaiting operator merge.
- 2026-11-30: tw-stock-demo made PUBLIC (operator: ArgoCD has no repo creds). M2 split: M2a (tw-stock-demo hub-ready: grafana_ro role via \getenv, dashboard ConfigMap, sync waves) and M2b (k3d-manager: multi-source ApplicationSet pinned to tag v0.0.2, ExternalSecrets pg + Grafana datasource in monitoring, platform project destination, Vault seed + deploy_tw_stock_demo_prereqs) — ba3fa6a8. Spec reviews Argon + Neon running. Found: 669 old k3d-manager commits authored with work email (last 2025-11-04); told operator, no action.
- 2026-11-30: M2a/M2b intents approved (operator "approved"), Status READY d71503b7. Argon AND Neon spec reviews failed: agy individual quota reached, resets in ~60h (≈ 2026-12-03 05:00 PST). Substituted a blind Fable spec review (Claude subagent, same brief). review/argon PR gate will need a substitute reviewer until the reset — ask operator.
