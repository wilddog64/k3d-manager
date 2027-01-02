## Handoff — 2027-01-01, changed 2027-01-02 — v1.52.2 is released, v1.53.0 is open — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2027-01-01-handoff-private.md`: the private projects. This repo is public: copy nothing from it.
- **Operator:** only they press Promote, merge, deploy to the hub, approve intents and live changes, enter passwords. Simple English, short answers, facts first, one question last.
- **After `/clear`:** start the board waiter (`~/.local/share/agent-board/board-wait --for k3dm`, background, one only; the old one may still run). Letters need the name `messages/<date>-k3dm-to-seccheck-<topic>.md`; the tool refuses others since 2027-01-01. Look at CronList and make missing reminders again: 01-02 09:47 trial of Astra as second reviewer; 01-03 09:12 Fable review through Duet; 01-03 17:13 and 18:43 live checks of the private notes.
- **Approvals:** `start` accepts an operator approval only when the question showed the code (`make approval-code SPEC=<path>`; `NAME=<project>:<path>` only for a spec of another project, else the code is wrong) and the next message was a plain yes. A Neon review through dispatch also meets this gate since `cd45d709`; a Fable review as a sub-agent does not (reviews have the operator's standing yes).

**Can finish next session**

0. **v1.52.2 is released** (2027-01-02, PR #185, merge `c5d93548`, tag `v1.52.2`); protection of `main` is back on. Branch now: `k3d-manager-v1.53.0` (five plans, full). The lines on v1.52.1 and v1.52.2 below are history.
   - raptor-b page (`raptor-b-a3-page`, raptor v0.0.8): built and tested, waits for the security lead's read; the worktree must not change until then (digests in `evidence/raptor-b-a3-round-5`).
   - Drafts: `docs/plans/v1.54.0-remote-test-for-more-projects.md` (v1.54.0), `docs/plans/worker-on-the-m2.md`; raptor `docs/plans/v0.0.8-review-by-itself-part-1.md` (not committed there).
1. **v1.52.1 is released** (2027-01-01, PR #180, merge `df235520`, tag `v1.52.1`); protection of `main` is back on; agent pages published from the tag. Branch now: `k3d-manager-v1.52.2`.
   - v1.52.2, four bugs: the shop first (DONE, LIVE-VERIFIED 2027-01-01: `218b0ed3`, hub at `b3370802`, one refresh of Hostinger kept the mesh label; a refresh is safe again); next the Argo CD CVE scan (found: its mail and PagerDuty keys are empty on the hub, so `curl` alone does not help; operator chose way A, through Prometheus, and an alert only when the newest version removes a serious CVE; plan AC-E1/AC-E2 written in the bug doc; Neon: ready with fixes, all in; LIVE-VERIFIED `f086b0b8`), the late end of a critical alert (LIVE-VERIFIED `a5bd6499`), the embedding counter (VERIFIED `0310c2ef`). Hub at `3da84f53`. All four are proven. Release PR #185 is open; it waits for CI, Copilot, the agent pages (by hash) and the merge.
   - Security track: the approval code does not cover `proves`, `command`, `interface` (`docs/bugs/2027-01-01-the-approval-code-does-not-cover-what-the-evidence-proves.md`). Claude writes the plan, the security lead reads it before the landing.
   - lib-foundation through raptor: both Claudes recommend it; Claude writes the plan, the operator decides. After that the root-owned Python.
   - Auto-merge for patch releases (operator "sure", 2027-01-01): draft `docs/plans/auto-merge-for-small-patch-releases.md`, two open questions; step 1 is done: `main` requires nine checks since 2027-01-01 (a renamed CI job must be renamed there too, else every PR waits). Automatic live checks: draft `docs/plans/live-checks-that-run-by-themselves.md`, two open questions, four limits in the idea row, first example is the shop check after a refresh.
   - Text messages: the gateway is unreliable. A better way to the phone is a choice of the operator.
   owner: Claude.
   - raptor v0.0.8, version names `PROJECT-vX.Y.Z`: LANDED 2027-01-02 (`5a560c3`), verified by the security lead; VN-E2 open, with `raptor-v0.0.9`. security-checks v0.3.1: promoted by the operator 2027-01-01 (main and tag at `2e53f55`, same content as the tested `f9963c5`); live checks PB-E2 and PB-E3 still open.
   - t-rex manual (English and Chinese) is pushed in `ai-tutorial`, branch `t-rex-manual`; it builds on `lib-foundation-manual`. The operator merges both.
2. **Unsteady promote test**: LANDED `bcbb265d`, 2027-01-01, PT-E1 passed. Nothing open.
3. **Restore drill:** SD-E2 passed and is written in `docs/plans/v1.52.0-scheduled-dr-drill.md` (drill on the locked M2, publish by the timer of the M4). Left: SD-E3 after the Sunday run of 2027-01-03. owner: Claude, by 2027-01-03.
4. **A sign that says when `/clear` is safe** (operator "yes" to a plan): mock-up of the four signs in the status line, then the plan, in the Claude settings repository. owner: Claude, by 2027-01-03.
5. **Counter that loses counts under load**: VERIFIED 2027-01-02 (v1.52.2). Nothing open.

**System upgrades (operator, 2027-01-01)**

6. Security lead owns the policy, as part of security-checks: patch versions of Kubernetes automatic in a fixed window, minor versions only after the operator's yes. Claude's part: a plan for the hub's K3s (v1.32, its line ended 2026-02-28; k3d has no upgrade in place, so a rehearsal by hand first), new rows in the component inventory (K3s, Hostinger, kernels, days since restart, newest version, end of support), and a mock-up of the dashboard (`docs/plans/v1.49.0-component-inventory-a3-dashboard.md`), built after Grafana is on the tailnet. owner: Claude, plan on paper by 2027-01-10.

**Handed over**

- **Tailscale policy:** the security lead owns it (`docs/bugs/2026-12-15-tailscale-policy-file-missing-live-tag-kgi-rules.md`). The operator saves the live policy to `~/tailscale-policy.txt`, without keys, for them. Until then nobody pastes the file of this repository into Tailscale.

**Set aside until 2027-01-03 (groom)**

7. **Shop loses the mesh after a server restart** (`docs/bugs/2026-12-31-shop-services-lose-the-mesh-after-a-server-restart.md`, P2): DONE, LIVE-VERIFIED 2027-01-01 (v1.52.2).
8. **Zero-trust step 3a, Prometheus only on the tailnet** (`docs/plans/zero-trust-3a-prometheus.md`): waits for the review by the security lead (by 01-04), then ZP-E1 to ZP-E3. owner: Claude, live by 2027-01-10.
9. **Live checks that need the operator** (state not checked today): GK-E2 second half and HT-E2 by 01-03; FR-E2, one real order to the review service, before 01-05; GU-E2; SL-E2; CR-CE2, CR-DE2. owner: operator with Claude, by 2027-01-05.
10. **Groom list:** `docs/ideas.md`; `CLAUDE.md` and `MEMORY.md` a little over their size limit; undecided bugs and new P3s; about 130 finished review runs to close after a look; dependabot PRs #176 and #170. owner: Claude, by 2027-01-03.
11. **v1.53.0 on paper:** Claude usage plan (01-16), quota planning (01-17), Slack commands plan (01-20). owner: Claude.
12. **Operator, own items** (state not checked today): merge `zshdotfiles` #26 to #29 and `claude-settings` #19; test of the changed `yank`; OrbStack update on the m5 (after v1.52.1, backup first); update of the M2; tax engine, two answers. owner: operator, by 2027-01-04.

- **Dispatches:** none of this session runs. `v031-weak-crypto-tls-teeth` belongs to the security lead. Everything else in `open` is a finished review run.
- **Standing facts:** push before `land` and `start`; no commits on the target branch while a land runs; never two pushes at once, and a push takes about five minutes because its hook runs the test gate; a push cancels the CI run before it, so collect commits. While a push runs, change files only in another worktree. Before a hub-deploy command, all checks on that commit must be green. Add files to a commit by name. Tests must also pass when their temporary folder lies under the home folder. No scratch worktrees under /private/tmp. A real Bash 3.2 test needs a PATH shim, not `BATS_SHELL`. A planted mistake must be red for the right reason. Remote checks: send a script to `bash -s`, because the login shell there is zsh; port 19093 on the hub is always the hub's own Alertmanager. Extra files, and changes to `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/rules.md` in a landing need the operator's yes. The security lead reads security changes before the landing. The hook `block-manual-release-pr` blocks `gh pr create` without the pre-flight. Older handoff: `memory-bank/archive/activeContext-2027-01-01.md`.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
