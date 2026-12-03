# Progress — v1.48.0 in progress (full text before the 2026-12-02 trim: `memory-bank/archive/progress-2026-12-02.md`; older: `archive/progress-2026-12-01.md`, `archive/progress-2026-11-28.md`)

## Current (2026-12-02)
- [ ] v1.48.0 plan 1 cloud-bridge diagnostics — verified; land blocked until `hub-deploy-tmpdir-fix` lands (worker exited, verify next).
- [ ] v1.48.0 plans 2 (READY rev 8, E0 passed), 3, 4 — dispatch after plan 1 lands (WIP 3); plan 6 Slack agent dispatch (cap exception).
- [x] hub-deploy race fix landed `54ffb5c8`, offline_tested (2026-12-02).
- [x] tw-stock-demo v0.0.9 + v0.0.9b LIVE-VERIFIED on hub `b1f95032` (2026-12-02).
- [ ] tw-stock-demo v0.0.10 TAIEX share dashboard — READY, preconditions passed `20fd8097`; dispatch when a slot frees.
- [ ] 2026-12-03 07:30Z daily run: V8-E2 stock names, first daily pod log.
- [ ] Sunday groom 2026-12-06: triage due; ideas rows (memory expiry + memory-lint, agent behaviour test set, frozen expected values).

## Open checklist (carried)
- [ ] T-E2: `seconds=` lines + Grafana `k3dm_test_stage_duration_seconds`; hub test failures vs CI then bug capture; PyYAML recurrence (`docs/bugs/2026-11-06-machine-setup-leaves-nightly-suite-without-pyyaml.md`).
- [x] 2026-12-03: promoted `9f330b85`; pushed; landed + marked plan 3 child A `2bfe3906` and plan 2 `7a87bf5a`/`592646b1`.
- [x] 2026-12-03: site CVE tab reconciled with COSIGN_VERIFY=0 and published (gh-pages 98054cb8).
- [ ] v1.46.0 live owed: W2 (after squash-merge), W3 part 2 (next promote), W4 ACG `make up` (k3d-manager half `9557ede6`, lib-foundation v0.5.12), Tailscale L-E2 (7a `77d4e814`, 7b `8e7afe56`; P1+P2 PASS 11-26; operator).
- [ ] P3 `docs/bugs/2026-11-27-release-dashboard-counts-child-specs-as-plans.md` (triage 11-29, target v1.47.0; operator wants plan dependencies).
- [ ] HoverFocus P-E2 Universal Control probe output (`47e2685`), operator run.
- [ ] hoverfocus v0.0.3 PR (L3 `3951b67`, U1 `4e66919`, F2 `7b42f63`, L4 `11e0e7c`; U2 live PASS 11-26; P2 LIVE-VERIFIED; Keychain-prompt P3 filed) and v0.0.1/v0.0.2 releases done (PR #1 `d426f18`, PR #2 `d2cdb00`). Unsure: whether the v0.0.3 PR has been opened.
- [ ] dirused M10b3 (b3a `f4c117e`, b3b `d539912`, b3c, b3d `009fb14`) and M10b4 (a `24dffb5`, b `eaa51be`) LANDED; live E-B3L1/E-B3L2 owed (jump-box probe `tools/m10b3-probes.ps1`; waits on log growth). M10b0 LIVE-VERIFIED (v0.0.27, PR #40 `966b32b`).
- [ ] v1.46.1 patch bugs: triage `45def012` (6 patch, 14 carry v1.47.0, 6 closed won't-fix); `docs/bugs/` Waiting-on lines are canonical.
- [ ] Carried: shopping-cart items, tax-returns OOB (`plan/local-llm-tax-app` `1fb9fc2`), revoke zshenv GitHub token, add 2027-02-23 git-writer PAT expiry to reminders, old git-writer token deletion.

## Release history (one line each; details in docs/retro, CHANGELOG, archive)
- v1.47.0 `7e9a176b` PR #168 (2026-12-02): 16 carried bugs in 5 waves, agy Argon→Neon retirement `26644b7a`, ladder marks backfilled; plans 2 and 5 carried to v1.48.0.
- v1.46.0 `f2a5f7a3` (2026-11-27): plan 1 approval gate live-verified `a49e3a99`; pre-push data-branch fix `509664d5` (LIVE `52d0719b`); spawn setsid fallback; GNU df `v1460-gnudf`; Tailscale break-glass 7a/7b; ACG ssh fragment W4; pytest venv; istio appset sweep W3; promote-waiting containment W2.
- v1.45.1 `19d396ed` PR #165 (2026-11-25): TOTP A1 fix `b1c99eb7`, totp-a2 `93ecfb83`, totp-b `d6e1e7a6`, totp-c `c507cfd7`, mode-label `9f953c0b`, continuation-prompts `8c121c32`, preflight rename `0d7d1e18`, argocd regex `400041df`, sync-branch `22b61f8d`, R1 cve-pins `5f7ef7be`, R2 A `ff3e6cf9` / B `901329af` / C `5d9e6410` / D `afb79533`, R4 `4b831c81`, istioctl a `12e58b6` / a2 `4264199` / b `7d8a40e4` / c `3e74f38b` (lib-foundation v0.5.8-v0.5.10), V4 LDAP resync `cf743007` + defect 2 `da956fbd`, age-identity `77d5a836`, gate-recovery-paste `16199b9c`, chmod P1 `ee2416eb`, bootstrap/TOTP QR `6eccd121`. All LIVE-VERIFIED except items listed above.
- v1.45.0 `0c27b830` PR #164 (2026-11-23): remote-promote 2b `e3eb53ca` (LIVE-VERIFIED hub `948e5e7d`), 2c `c17eae59`, 2e CVE-pin branch writer, web-console A/C, travel bundle `ddd9329e`/`39a24a59`, multi-project records, dispatch-stall A-D. Red-team gate: no P0/P1.
- v1.45.0 LIVE-VERIFIED: remote-promote Part 1 (E9), 2e (E9), web-console part A (E11-E14), priv_open fix, plan-quotas-beside-fable, codex-row float-up, dispatch-stall A/D, m5 PATH bug, land instruction-check P2, password-bundle hang (E6). Live owed from then: travel bundle E3/E5, password-bundle Keychain P3 `3971fa3f` / timeout P2 `e3f2bcaf` (E6), test-all metrics `64a8de5c` (E3), dispatch-stall B/C, remote-promote 2d (E11), hub-deploy self-update `3b541f3b`, agy repo/mode P3 `1e237612`, web-console C `1026dbe2`/`c79c8ec0`.
- Tokens: classic PAT `k3dm-app-cve-scan` expires 2027-02-20; fine-grained git-writer PAT (k3d-manager only) expires 2027-02-23.

## Log
- New entries go at the top of this section.
- [x] tw-stock-demo v0.0.8a review fixes landed `e1770a1` (2026-12-02), offline_tested. Next: operator merges PR #9 → pin bump → hub-deploy → V8-E2 live.
- [ ] agy-argon-retirement: verified, awaiting operator `--allow-instruction-files` to land on v1.47.0; then E2 live + bugfix skill Argon→Neon.
- [x] agy-argon-retirement landed `26644b7a` (2026-12-02); [ ] E2 live (agy dispatch without --model → ledger gemini-4-neon-medium).
- [ ] v1.47.0 release PR: CI, Copilot, Claude hub smoke, scope check, then operator merge; plans 2 and 5 → 2026-12-06 groom.
- [ ] v1.47.0 PR #168: CI → Copilot → hub smoke → scope → Argon E2 → operator merge. Operator runs plan 2 probes p1/p2/p4 meanwhile.
- [x] Argon retirement LIVE-VERIFIED 2026-12-02. [x] PR #168 scope + hub smoke. [ ] PR #168 CI green on final head → operator merge.
- [ ] Operator: approve + merge PR #168. Then cut v1.48.0 (first commit: releases-table row + held bug doc 6ed4933b + Neon plan 2 review issues doc).
- [x] v1.47.0 released 2026-12-02. [ ] v1.48.0: hub-deploy for tw-stock-demo v0.0.8 pin; V8-E2; v0.0.9 dispatch; plan 2 Neon findings verify → child specs.
- [x] Plan 2 placed v1.48.0 plan 6 (cap exception). [ ] P2/P4 probes; verify Neon rev 3 findings; child specs A/B/C.
- [ ] V8-E2 finish after 12-03 07:30Z daily run → mark live_verified. [ ] Dispatch tw-stock-demo v0.0.9.
- [x] v0.0.9 MA20 landed + offline_tested. [ ] Parser spec rev 2: operator approves E1/E2 → dispatch Luna. [ ] V8-E2 finish after 12-03 07:30Z.
- 2026-12-03 — tw-stock-demo v0.0.11 trading-day axis spec rev 1 `fa8c9bbe` (docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md): proof on m4 with the hub's exact Grafana 12.4.15 image — Business Charts (ECharts) 7.3.0 draws a gap-free category-axis K-line inside a public share; async GF_PLUGINS_PREINSTALL chosen (_SYNC crashes Grafana without network). Supersedes the v0.0.10 placeholder; bug doc moved to v0.0.11. Blind reviews running: Neon dispatch tsd-v011-trading-day-axis-neon-review, Fable agent. Next: verify findings, revise, send intents to operator.
- 2026-12-03 — v0.0.11 trading-day axis: Neon + Fable blind reviews both NEEDS FIXES (11 + 12 findings, all confirmed); spec rev 2 adds threat model, full broken-test table, D7 formats, D8 labels, N5 banned names, REQUIRE_NODE, E6 main-dashboard live check. Intents sent to operator; D4 (Low marker on TAIEX) is theirs.
- 2026-12-03 — v0.0.11 D4 decided by the friend: Low marker on both K-lines (one period low); swing-low markers (波段低點) parked as a next-release stub item. Spec rev 2a; intents still awaiting operator approval.
- 2026-12-03 — v0.0.11 rev 2b: operator chose "Add period high" (friend asked for highs): each K-line marks one Low and one High; swing highs/lows next release. Intents awaiting approval.
- 2026-12-03 — v0.0.11 rev 2c: friend's sample chart fixes the High/Low label style (最高/最低 value(M/D), red/green, arrow); last-price tag not in scope. Intents awaiting approval.
- 2026-12-03 — v0.0.11 trading-day axis intents APPROVED (operator "approved"); split into child A (k3d-manager plugin env) and child B (tw-stock-demo six panels); dispatching both.
- 2026-12-03 — dispatched tsd-v011-child-a-echarts-plugin (k3d-manager, Luna) and tsd-v011-child-b-trading-day-panels (tw-stock-demo v0.0.11 cut from main 7a86cda, Luna). Watching both exits.
- 2026-12-03 — v0.0.11 children LANDED + offline_tested: child B tw-stock-demo v0.0.11 d434046 (make test-all green outside sandbox; pre-fix 5 asset + 1 SQL red; mutants N2/N3/N5/M3 caught; tie mutant survived -> Claude added a tied-low fixture 6c5e392; bar Y-axis splitNumber 2 d434046 after a local render showed overlap; real share rendered on local Grafana 12.4.15 + ECharts 7.3.0, 0 errors). Child A k3d-manager eb7321a6b3566a6050e21f793247d303e7ab8e64 (bats 4 new + 7 existing, bash 5 and 3.2; pre-fix red; _SYNC mutant caught). Next: operator promote child A (hub-deploy), Claude E4; then tw-stock-demo PR v0.0.11->main (Copilot not for OOB? Neon blind), merge after E4, then E5/E6.
- 2026-12-03 — promote 28e7474 done (operator, hub-deploy over Tailscale); ECharts plugin served on hub Grafana: public plugin.json version 7.3.0 at 15:02:19Z (~340s after deploy). E4 pod/log confirmation asked of operator. Termius precmd error fixed in zshdotfiles PR #15 (aa844c3). Starting Neon review of tw-stock-demo PR #13.
- 2026-12-03 — PR #13 Neon blind review NEEDS FIXES (7): 6 confirmed; label finding confirmed with a different cause (ECharts 5.6.0 SSR probe: index IS category index, but thinning skips first trading day of year + out-of-order calls -> stateless YY/MM/DD rule). Child B2 fix spec dispatched.
- 2026-12-03 — child B2 LANDED tw-stock-demo v0.0.11 970197b (602195b worker + verifier fix 970197b: Y headroom, edge-aligned labels after render showed clipped high label), offline_tested: make test-all green, new script tests red on d434046, panel-9 mutant red, local render spanning 2026-2027 ok. PR #13 dispositions comment posted; CI running. Next: operator E4 output + merge PR #13, then E5/E6.
- 2026-12-03 — operator requested Copilot review on tw-stock-demo PR #13; repo has no copilot-instructions.md -> next-release stub item (operator: next release is fine).
- 2026-12-03 — Copilot review PR #13 (operator-requested): 2 findings, both valid; fixed ab401f0 (whole-word global-object ban: split-name mutants self[...] / constructor caught, old scan missed them; module-level re). Threads replied + resolved. Operator: review/argon on ab401f0 + merge.
- 2026-12-03 — operator OK'd renaming required status review/argon -> review/blind: ideas row (all three repos together, per v0.0.10 CI OQ1) + pointer in tw-stock-demo next-release stub.
- 2026-12-03 — PR #13 MERGED 44da033a; pinned hub ApplicationSet to it (spec omitted the pin bump — same step as v0.0.8-v0.0.10). Needs CI green + operator hub-deploy, then E4-E6.
- 2026-12-03 — hub-deploy 19e6948a by operator; E5 PASS live (friend's share: ECharts panels, 0 console/HTTP errors, no plugin-not-found, 最高 49,968.92(10/6) / 最低 35,442.41(11/23) match friend's sample). Children B + B2 marked live_verified. P3 captured: low label overlaps x-axis labels. Pending: E4 (operator kubectl output), E6 (main dashboard needs login -> operator look).
- 2026-12-03 — E4 PASS (Claude via idle hub pane, read-only): grafana pod 3/3 Running 0 restarts 3h; log: echarts 7.3.0 downloaded, registered, installed (2.7s), no signature errors. Child A marked live_verified. Remaining: E6 (operator, main dashboard login); P3 low-label overlap captured.
- 2026-12-03 — E6 PASS (operator phone screenshots, main dashboard code 2330): panels 1/7/8/9 ECharts on trading-day axis, markers 最高 2,590.00(10/6) / 最低 1,970.00(11/20). Low-label bug: phone recurrence (TAIEX label unreadable) -> proposed P2. v0.0.11 E1-E6 all pass. Not v0.0.11: flows panel still time axis with ~4 days of data; valuation table columns cut at phone width (known 2026-12-01 bugs).
- 2026-12-03 — plan 4 DISPATCHED `v148-p4-waiting-queue` (Luna, gpt-6-luna; operator: "Go ahead to dispatch plan 4"). WIP 1/3.
- 2026-12-03 — specs written: tsd v0.0.11a low label beside arrow (proof: real TAIEX at 402/1400 px, both halves) and plan 6 child 0b p4b probe; Neon + Fable blind reviews next, then intents to operator.
- 2026-12-03 — Fable + Neon blind reviews: both specs NEEDS FIXES, all findings taken -> v0.0.11a rev 2 (boundary, full-dict asserts, centre-low limit proven at 360/402 px, worker gate) and p4b rev 2 (cleanup trap, env via plist, -C, /usr/bin/ssh ConnectTimeout, tracking_refspec, dry-run proof). Intents to operator.
- 2026-12-03 — plan 4 worker exited; verify found 2 bugs (gh --paginate concatenated pages -> JSONDecodeError, proven live; ls-remote in caller cwd) + missing Acceptance tests (N1, N4 parity, N5/N6 e2e, prs, render) and synthetic fixtures. Claude captured real check-runs (882f516b, 410160bd; derived cases labelled) + real ledger lines into the worktree; resumed worker with correction.
- 2026-12-03 — article (public/private split) reviewed vs repo: 3 ideas rows (Gitleaks, private word-list pre-commit, optional private memory-bank). Operator: filter the former work email, keep personal email; clarifying (b) + mailmap limits.
- 2026-12-03 — operator chose email option (b) + guard (no mailmap): spec v1.48.0-commit-email-allowlist-guard (allowlist gmail/noreply, pre-commit + pre-push; git var behaviour proven); P3 captured: cloud-requests commits with t@t identity. Guard spec to Fable + Neon.
- 2026-12-03 — guard spec rev 2 (Fable + Neon folded: shared checker, skip-if-absent allowlist, CI step, tagger check, push-range fixes, fail-closed parsing); hub identity gmail.com + hooksPath .githooks confirmed read-only.
- 2026-12-03 — published-history content scan (read-only, private word list + patterns, results in session scratch only): no real secrets (all hits fixtures); 2 former-work internal hostnames in 11 lines of 2025-10/11 commits, gone from the tree since 2025-11; employer word absent from messages/tag notes. Operator decides whether to accept.
- 2026-12-03 — operator decision: ACCEPT the old-history exposure ("just accept it"); repo stays public; no rewrite, no visibility change. Current files on main and the release branch are clean; the email guard (spec C) covers new commits.
- 2026-12-03 — operator approved intents for A (p4b probe), B (tw-stock-demo v0.0.11a label) and C (email guard, any gmail.com). A and B dispatching to Luna; C queued until plan 4 lands (WIP 3).
- 2026-12-03 — tw-stock-demo label patch renamed v0.0.11a → v0.0.12 (dispatcher needs vX.Y.Z); branch v0.0.12 from main 44da033a; empty v0.0.11a branch deleted.
