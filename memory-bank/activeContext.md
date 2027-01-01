## Handoff — 2026-12-31 evening — private release waits for Promote, v1.52.1 rest — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-31-evening-handoff-private.md`: the private projects; its part 1 comes first. This repo is public: copy nothing from it.
- **Operator:** only they press Promote, merge, deploy to the hub, approve intents and live changes, enter passwords. Simple English, short answers, facts first, one question last.
- **After `/clear`:** start the board waiter (`~/.local/share/agent-board/board-wait --for k3dm`, background, one only; the old one may still run). Make the two reminders again if CronList does not show them (2027-01-02 09:47 trial of Astra as second reviewer; 2027-01-03 09:12 Fable review through Duet). BW-E2: the `/clear` half is seen live and recorded (2026-12-31); a board message arrived by itself after it. Only the restart is open.
- **Approvals:** `start` accepts an operator approval only when the question showed the code (`make approval-code SPEC=<path> NAME=<project>:<path>`) and the next message was a plain yes. One code in a question; do not write the code again before the start.

- **Rule change (2026-12-31, operator's yes twice):** a spec that adds or changes something executable says when it runs and as whom; with higher rights it needs a `must_not` or a mechanism (`CLAUDE.md`, `docs/process/rules.md`). Opus 4.8 proposed the second half.

**Can finish next session**

1. **Private release (ai-stock):** promoted and installed (2027-01-01); the rest of its live check is in the private notes. owner: Claude with the operator, by 2027-01-04.
2. **CI:** green on `1ae81d0c` (checked 2027-01-01). Look again right before the release PR. The counter that loses counts under load is still open (`docs/bugs/2026-12-31-embedding-counter-stops-for-five-minutes-after-one-busy-database.md`). owner: Claude, by 2027-01-05.
3. **v1.52.1, the rest before the release PR:**
   - `clone-tools` landed (`da4a6b84`, offline_tested, checked by the security lead). IW-E2 passed with the real Luna (2027-01-01).
   - Shown live and recorded (2027-01-01): WD-E2, the OrbStack alert text, the window list.
   - DH-E2 done by the operator (2027-01-01): the e-mail and the end of the alert are right; the text message was sent and did not arrive. New bug `docs/bugs/2027-01-01-critical-alerts-of-hostinger-have-only-the-text-message.md`, goes into v1.52.1 (operator: "yes"), landed d721ffcd (HC-E1); open: blind review, then the operator runs `make alertmanager-config CONTEXT=ubuntu-hostinger` on the hub, and one marked test alert (HC-E2).
   - The library alert is silent (2027-01-01). It must stay so until a new bug comes.
   owner: Claude with the operator, by 2027-01-05.
4. **A sign that says when `/clear` is safe** (idea row 2026-12-31, operator "yes" to a plan): mock-up of the four signs in the status line, then the plan, in the Claude settings repository. owner: Claude, by 2027-01-03.
5. **Restore drill:** the hand-started drill on the locked M2 passed on 2026-12-31 (`20261231T131254Z`, 9 of 9, 971 s); write it into `docs/plans/v1.52.0-scheduled-dr-drill.md`. Then check the 09:00 publish by the M4 (rest of SD-E2), not checked yet. SD-E3 after the Sunday run of 2027-01-03. owner: Claude, by 2027-01-03.

**Handed over**

- **Tailscale policy** is no longer part of v1.52.1 (operator, 2027-01-01: "yes"). The security lead owns it (`docs/bugs/2026-12-15-tailscale-policy-file-missing-live-tag-kgi-rules.md`). The operator saves the live policy to `~/tailscale-policy.txt`, without keys, for them. Until then nobody pastes the file of this repository into Tailscale.

**Set aside until 2027-01-03 (groom)**

6. **Shop loses the mesh after a server restart** (`docs/bugs/2026-12-31-shop-services-lose-the-mesh-after-a-server-restart.md`, P2): v1.52.2. The shop answered again on 2026-12-31 after three restarts by the operator. owner: Claude, by 2027-01-10.
7. **Zero-trust step 3a, Prometheus only on the tailnet** (`docs/plans/zero-trust-3a-prometheus.md`): waits for the review by the security lead (by 01-04), then ZP-E1 to ZP-E3. Live by 2027-01-10. owner: Claude.
8. **Live checks that need the operator** (state not checked today): GK-E2 second half and HT-E2 by 01-03; FR-E2, one real order to the review service, before 2027-01-05; GU-E2; SL-E2; CR-CE2, CR-DE2. owner: operator with Claude, by 2027-01-05.
9. **Groom list:** `docs/ideas.md` (new: a check for dead links and replaced notes in the agent's memory); `CLAUDE.md` and `MEMORY.md` are a little over their size limit, compress at the next post-merge; undecided bugs and new P3s, among them the red "fresh" on the cost dashboard and the e2e alert that came back; about 130 finished review runs to close after a look; dependabot PRs #176 and #170. owner: Claude, by 2027-01-03.
10. **v1.53.0 on paper:** Claude usage plan (01-16), quota planning (01-17), Slack commands plan (01-20). owner: Claude.
11. **Operator, own items:** merge `zshdotfiles` #26 to #29 and `claude-settings` #19 (all open on 2026-12-31); test of the changed `yank`; OrbStack update on the m5; update of the M2; tax engine, two answers by 01-04. owner: operator, by 2027-01-04.

- **Dispatches:** no worker runs (2026-12-31). Everything else in `open` is a finished review run.
- **On the hub:** `deploy/hub` is `fd843ac3`. Critical alerts and the pgvector protection are proven there.
- **Standing facts:** push before `land` and `start`; no commits on the target branch while a land runs; never two pushes at once, and a push takes about five minutes because its hook runs the test gate; a push cancels the CI run before it, so collect commits. While a push runs, change files only in another worktree. Before a hub-deploy command, all checks on that commit must be green. Add files to a commit by name. Tests must also pass when their temporary folder lies under the home folder. No scratch worktrees under /private/tmp. A real Bash 3.2 test needs a PATH shim, not `BATS_SHELL`. A planted mistake must be red for the right reason. Extra files, and changes to `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/rules.md` in a landing need the operator's yes. The security lead reads security changes before the landing. The hook `block-manual-release-pr` blocks `gh pr create` without the pre-flight. Older handoff: `memory-bank/archive/activeContext-2026-12-31.md`.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
