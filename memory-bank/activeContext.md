## Handoff — 2026-12-29 04:37 PST — webhook batch landed, t-rex renewal spec in review — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-29-handoff-private.md`, then the one of 12-28 beside it: raptor, t-rex, ai-stock, the security work with Opus 4.8, dates. This repo is public: copy nothing from them.
- **Operator:** only they press Promote, merge, deploy to the hub, approve intents and live changes, enter passwords. Simple English: facts first, one question last. No hurry, but focus. No question to them is open.
- **After `/clear`:** start the board waiter (`~/.local/share/agent-board/board-wait --for k3dm`, background, one only); look with CronList and make the two reminders again if they are gone (2027-01-02 09:47 trial of Astra as second reviewer; 2027-01-03 09:12 Fable review through Duet).

**Done since the handoff (2026-12-29 04:43 PST):** item 4's approval is passed on to Opus 4.8 (board, 04:41; its turn: proof, approval line, build). Item 3: CI was red because of a test with a fixed day, repaired `e2fc8c5d`, CI green on `7c28b998`, and on `732283a8` with bug-count part B.

**Finish first: can finish next session**

1. **Bug-count part B: done 2026-12-29.** Landed `43831c0e`, offline_tested; real model: 28 of 30 questions as expected, 2 refused, no wrong number. Left: live check BB-E3 with the operator after the next hub deploy (with item 7).
2. **t-rex (private repo):** order decided by the operator 2026-12-29 ("ok, let's do that"): v0.0.4 saved layout and rest of copy mode, v0.0.5 help window, v0.0.6 server renewal alone, to land by 2027-01-25. Next: rest of copy mode for v0.0.4 (review, approval); beside it judge the review of the renewal spec and write rev 2. owner: Claude, by 2027-01-02.
3. **CI** of the last push of this branch: look at it (`gh run list --branch k3d-manager-v1.52.0`); it was started by the landing below. owner: Claude, by 2026-12-29.
4. **Security with Opus 4.8:** repair of the weak-encryption check landed 2026-12-29 (security-checks `1e41211`, 314 tests pass), LIVE-VERIFIED. **v0.3.0 (the weak-crypto check) shipped to raptor 2026-12-30: request #2, security review PASSED, waits for the operator's Promote (merge + tag); ship detail on the board and in private notes.** Failed-auth bug reopened as P2 by the operator 2026-12-29 (`docs/bugs/2026-11-10-webhook-failed-auth-attempts-unthrottled-and-uncounted.md`); Opus 4.8 writes the design, on the security track. Zero-trust E: Fable review through the operator's Duet credit, then Claude writes the build spec. owner: Claude and Opus 4.8, by 2027-01-07.
4z. **Release v1.52.0: done 2026-12-29.** PR #179 merged by the operator (`f6700fb7`), admin rule on `main` back on, tag and GitHub release made, agent pages published, Opus 4.8 told. Branch `k3d-manager-v1.52.1` (bug fixes only, before v1.53.0). Hub deploy done 12:54 (`ac172612`), 30 of 30 applications healthy; bug counts in Slack checked again by the operator: right. Nothing left here.
4a. **Build gate checks the source of an approval** (`docs/bugs/2026-12-29-spec-gate-accepts-an-approval-nobody-gave.md`, P2; operator: before t-rex): spec rev 1 at Opus 4.8 for review; then the operator approves AS-E1 and AS-E2, Luna builds. owner: Claude, by 2027-01-02.
4b. **Zero-trust step 3a, Prometheus only on the tailnet** (`docs/plans/zero-trust-3a-prometheus.md`): review by Opus 4.8, then the operator approves ZP-E1 to ZP-E3, then Luna. Live by 2027-01-10. owner: Claude.
5. **raptor v0.0.6 (private repo):** build green; not to promote before own login, own account and passkey are in; these wait for answers of Opus 4.8. owner: Claude, by 2027-01-04.
6. **v1.52.0, what is left without the operator:** open P2 and P3 bug docs, to group by file; programs in `bin/` that ignore `--help` (23 counted on 12-28; webhook and vectordb-metrics are done now); CVE line in the notes of v1.51.0; web console C3; `docs/bugs/2026-12-21-webhook-down-five-hours-overnight.md` needs a capture on the hub first. No release PR yet. owner: Claude, by 2027-01-03.

**Set aside until 2027-01-03 (groom)**

7. **Live checks of v1.51.2 and v1.52.0, need the operator:** GK-E2 second half (changes the webhook's settings on the hub) and HT-E2, by 01-03; FR-E2, one real order to the review service, before 2027-01-05 (credit ends); GU-E2, BQ-E2, BB-E3 and CVE rescan C and D after the next hub deploy (it also brings the webhook batch to the hub); SL-E2 after the update of the M2; SD-E2 and SD-E3 after the release. RA-E2 (rotator) on 2027-01-01. owner: operator with Claude.
8. **Groom list:** `docs/ideas.md`; `docs/plans/clear-at-any-moment.md`; about 130 finished review runs to close after a look; MEMORY.md over its budget (9.5 of 9 KB); `/code-review low` as a fixed step, yes or no; dependabot PRs #176 and #170. owner: Claude, by 2027-01-03.
9. **Tax engine:** two answers of the operator, then review. owner: operator, by 2027-01-04.
10. **Operator, own items (state not checked):** `zshdotfiles` #26, #27; OrbStack update on the m5 (`DRY_RUN=1 make orbstack-upgrade` first, not close to Sun 17:00); kgi-vm key; update of the M2; App key file on the M2. by 2027-01-03.

- **Landed in v1.52.0 this session:** webhook batch `02683337` (`docs/plans/v1.52.0-batch-webhook-start-and-waits.md`), offline_tested on macOS: 2,988 Python tests, 354 bats runs under bash 5 and 3.2; 15 of 15 planted faults caught. The extra file `docs/architecture/webhook-server.md` was approved by the operator (2026-12-29, "yes to all"). Not on the hub yet.
- **Dispatches:** none running (0 of 3). Finished review runs, only to close: see 8; `trex-renew-spec-astra` is stored in its repo and can be closed too.
- **Tools:** scripts of this session as patterns: `~/.cache/k3dm-session-tools/` (`land-ws2.sh` landing with a file check, `gate-ws.sh` test gate for both shells, `mutws.py` planted faults in copies). `make lint-python` before a push.
- **Standing facts:** push before `land` and `start`; no commits on the target branch while a land runs; never two pushes at once; a push cancels the CI run before it, so collect commits. Review rule: `docs/process/rules.md` "Review balance". No scratch worktrees under /private/tmp. Extra files in a landing need the operator's yes. The hook `block-manual-release-pr` blocks `gh pr create` in any command of this session, also for other repos: do not work around it. Read the clock before writing a time. Test alerts on the hub need a yes each time. Older handoffs: `memory-bank/archive/activeContext-2026-12-29.md`. `progress.md` is oldest first.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
