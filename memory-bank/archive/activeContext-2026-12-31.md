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

## Handoff — 2026-12-31 — project renamed, closed builds ready, v1.52.1 rest — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-31-handoff-private.md`: ai-stock, raptor, t-rex, the article, the work with Opus 4.8. This repo is public: copy nothing from it.
- **Operator:** only they press Promote, merge, deploy to the hub, approve intents and live changes, enter passwords. Simple English, short answers, facts first, one question last. The backup approval was given again on 2026-12-31.
- **After `/clear`:** start the board waiter (`~/.local/share/agent-board/board-wait --for k3dm`, background, one only; the old one may still run). Make the two reminders again if CronList does not show them (2027-01-02 09:47 trial of Astra as second reviewer; 2027-01-03 09:12 Fable review through Duet). BW-E2: the `/clear` half is seen live and recorded (2026-12-31); a board message arrived by itself after it. Only the restart is open.
- **Approvals:** `start` accepts an operator approval only when the question showed the code (`make approval-code SPEC=<path> NAME=<project>:<path>`) and the next message was a plain yes. One code in a question; do not write the code again before the start.

- **Rule change (2026-12-31, operator's yes twice):** a spec that adds or changes something executable says when it runs and as whom; with higher rights it needs a `must_not` or a mechanism (`CLAUDE.md`, `docs/process/rules.md`). Opus 4.8 proposed the second half.

**Can finish next session**

1. **CI:** green on `5bb6dbe6` (2026-12-31). Look again at the head right before the release PR. The counter that loses counts under load is still open (`docs/bugs/2026-12-31-embedding-counter-stops-for-five-minutes-after-one-busy-database.md`). owner: Claude.
2. **ai-stock, backup part 2:** landed 2026-12-31 after both reviews (private notes). The live check with made-up data passed (operator, 2026-12-31) and found one fault in our installer. Next: repair it, then the check on the real server, with its own yes. owner: Claude, by 2027-01-03.
3. **v1.52.1, the rest before the release PR:**
   - `clone-tools` landed (`da4a6b84`, offline_tested, checked by the security lead). IW-E2, one real start and resume on a scratch project, is open.
   - Record WD-E2 as shown live: the Slack message of 2026-12-30 "webhook is up, but its health report is late" and the `health report slow` line in the webhook log.
   - DH-E2: the operator stops the hub's sign of life once, about 40 minutes, with steps from `docs/howto/hub-offsite-watch.md`.
   - Tailscale policy: the operator saves the live policy to `~/tailscale-policy.txt`, without keys; then Claude writes the spec.
   - A look at the window list and the OrbStack alert text. The library alert must stay silent until a new bug comes.
   owner: Claude with the operator, by 2027-01-05.
4. **A sign that says when `/clear` is safe** (idea row 2026-12-31, operator "yes" to a plan): mock-up of the four signs in the status line, then the plan, in the Claude settings repository. owner: Claude, by 2027-01-03.
5. **Restore drill:** the hand-started drill on the locked M2 passed on 2026-12-31 (`20261231T131254Z`, 9 of 9, 971 s); write it into `docs/plans/v1.52.0-scheduled-dr-drill.md`. Then check the 09:00 publish by the M4 (rest of SD-E2), not checked yet. SD-E3 after the Sunday run of 2027-01-03. owner: Claude, by 2027-01-03.

**Set aside until 2027-01-03 (groom)**

6. **Shop loses the mesh after a server restart** (`docs/bugs/2026-12-31-shop-services-lose-the-mesh-after-a-server-restart.md`, P2): v1.52.2. The shop answered again on 2026-12-31 after three restarts by the operator. owner: Claude, by 2027-01-10.
7. **Zero-trust step 3a, Prometheus only on the tailnet** (`docs/plans/zero-trust-3a-prometheus.md`): waits for the review by the security lead (by 01-04), then ZP-E1 to ZP-E3. Live by 2027-01-10. owner: Claude.
8. **Live checks that need the operator** (state not checked today): GK-E2 second half and HT-E2 by 01-03; FR-E2, one real order to the review service, before 2027-01-05; GU-E2; SL-E2; CR-CE2, CR-DE2. owner: operator with Claude, by 2027-01-05.
9. **Groom list:** `docs/ideas.md`; undecided bugs and new P3s, among them the red "fresh" on the cost dashboard and the e2e alert that came back; about 130 finished review runs to close after a look; dependabot PRs #176 and #170. owner: Claude, by 2027-01-03.
10. **v1.53.0 on paper:** Claude usage plan (01-16), quota planning (01-17), Slack commands plan (01-20). owner: Claude.
11. **Operator, own items:** merge `zshdotfiles` #26 to #29 and `claude-settings` #19 (all open on 2026-12-31); test of the changed `yank`; OrbStack update on the m5; update of the M2; tax engine, two answers by 01-04. owner: operator, by 2027-01-04.

- **Dispatches:** no worker runs (2026-12-31). Everything else in `open` is a finished review run.
- **On the hub:** `deploy/hub` is `fd843ac3`. Critical alerts and the pgvector protection are proven there.
- **Standing facts:** push before `land` and `start`; no commits on the target branch while a land runs; never two pushes at once, and a push takes about five minutes because its hook runs the test gate; a push cancels the CI run before it, so collect commits. While a push runs, change files only in another worktree. Before a hub-deploy command, all checks on that commit must be green. Add files to a commit by name. Tests must also pass when their temporary folder lies under the home folder. No scratch worktrees under /private/tmp. A real Bash 3.2 test needs a PATH shim, not `BATS_SHELL`. A planted mistake must be red for the right reason. Extra files, and changes to `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/rules.md` in a landing need the operator's yes. The security lead reads security changes before the landing. The hook `block-manual-release-pr` blocks `gh pr create` without the pre-flight. Older handoff: `memory-bank/archive/activeContext-2026-12-31.md`.
