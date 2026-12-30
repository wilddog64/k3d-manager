## Handoff — 2026-12-30 11:00 PST — approval gate landed, dead-hub build next — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-30-handoff-private.md`: ai-stock backup, t-rex, raptor, the security work with Opus 4.8. This repo is public: copy nothing from it.
- **Operator:** only they press Promote, merge, deploy to the hub, approve intents and live changes, enter passwords. Simple English: facts first, one question last. No question to them is open.
- **After `/clear`:** start the board waiter (`~/.local/share/agent-board/board-wait --for k3dm`, background, one only); make the two reminders again if CronList does not show them (2027-01-02 09:47 trial of Astra as second reviewer; 2027-01-03 09:12 Fable review through Duet).
- **New rule from 2026-12-31:** `start` accepts an operator approval only when the question showed the code (`make approval-code SPEC=<path>`, with `NAME=<project:path>` for another project) and the operator's next message was a plain yes. Show one code in a question, and do not write the code again before the start. A standing approval passes only for files on `scripts/etc/agents/standing-approval.list`. Keep backticks out of the "Change" column of a Files table: each path in backticks there counts as a file. Approvals given before without a code are asked once more.

**Finish first: can finish next session**

1. **Dead hub, part 1** (`docs/bugs/2026-12-10-hub-no-off-host-liveness-or-power-alert.md`, DH-E1 to DH-E3 approved): build by Luna, slug `hub-heartbeat`; look with `bin/k3dm-codex-dispatch status hub-heartbeat`. Then verify, land; the operator installs on the hub and does DH-E2 and DH-E3. Luna stopped early three times on the last long spec: send the rest in small portions. A file that the spec does not list needs the operator's yes. owner: Claude, by 2027-01-02.
2. **CI** of the last push of `k3d-manager-v1.52.1`: look at it (all checks on the head). Not checked at the time of writing. owner: Claude, by 2026-12-31.
   - Update 2026-12-30: raptor "merge without a version": built (Claude repaired the worker's result), 1210 tests pass, 19 of 19 planted mistakes caught; commit `12a1b1be` on the task branch, slug `raptor-merge-without-version`. Waits for the reading by Opus 4.8; then land, mark, push. MV-E3 live after the install of raptor v0.0.7. owner: Claude, by 2027-01-03.
3. **v1.52.1, the rest before the release PR:** Tailscale policy file (steps for the operator to copy the live policy, then a spec); expired Argo CD certificate, spec; remove azure-cli from the two brew lists in `scripts/etc/machine/`; live checks WD-E2, BW-E2, OrbStack text, window list. owner: Claude, by 2027-01-05.
4. **ai-stock backup part B, t-rex v0.0.7, raptor v0.0.7 and raptor-b:** see the private notes. owner: Claude, first dates 2027-01-02.

**Set aside until 2027-01-03 (groom)**

5. **Zero-trust step 3a, Prometheus only on the tailnet** (`docs/plans/zero-trust-3a-prometheus.md`): waits for the review by Opus 4.8 (by 01-04), then ZP-E1 to ZP-E3. Live by 2027-01-10. owner: Claude.
6. **Live checks that need the operator:** GK-E2 second half and HT-E2 by 01-03; FR-E2, one real order to the review service, before 2027-01-05 (credit ends 01-08); GU-E2; SL-E2 after the update of the M2; SD-E2 and SD-E3; CR-CE2, CR-DE2. owner: operator with Claude, by 2027-01-05.
7. **Groom list:** `docs/ideas.md`; undecided bugs and new P3s, with `docs/bugs/2026-11-10-e2e-stale-alert-fires-between-scheduled-runs.md` (came back); the "15 or more P3" rule; about 130 finished review runs to close after a look; dependabot PRs #176 and #170. owner: Claude, by 2027-01-03.
8. **v1.53.0 on paper:** Claude usage plan (01-16), quota planning (01-17), Slack commands plan (01-20). owner: Claude.
9. **Operator, own items (state not checked):** `zshdotfiles` #26, #27; OrbStack update on the m5; update of the M2; tax engine, two answers by 01-04. owner: operator, by 2027-01-04.

- **Landed on 2026-12-30:** `platform-ops-rotators` (`170f26c6`) and `approval-gate` (`cd45d709`, read by the security lead), both offline_tested. Not on the hub.
- **Dispatches:** `hub-heartbeat` is the only build (1 of 3) when its start went well; everything else in `open` is a finished review run.
- **Standing facts:** push before `land` and `start`; no commits on the target branch while a land runs; never two pushes at once; a push cancels the CI run before it, so collect commits. Add files to a commit by name. Put a time limit on each search over all worktrees. Tests must also pass when their temporary folder lies under the home folder (the landing does that). No scratch worktrees under /private/tmp. Extra files and changes to `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/rules.md` in a landing need the operator's yes. Review rule: `docs/process/rules.md` "Review balance". The hook `block-manual-release-pr` blocks `gh pr create` without the pre-flight. Older handoff: `memory-bank/archive/activeContext-2026-12-30.md`.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
