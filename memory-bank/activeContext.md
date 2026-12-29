## Handoff — 2026-12-28 18:26 PST — t-rex part A done, raptor v0.0.6 half, v1.52.0 open — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-28-handoff-private.md`: raptor, t-rex, ai-stock, the security work with Opus 4.8, dates. This repo is public: copy nothing from it.
- **Operator:** only they press Promote, merge, deploy to the hub, approve intents and live changes, enter passwords. Simple English: facts first, one question last. Evening at home; "we don't need to be hurry about the pace but stay focus".
- **After `/clear`:** start the board waiter (`~/.local/share/agent-board/board-wait --for k3dm`, background, one only); make the two reminders again (2027-01-02 09:47 trial of Astra as second reviewer; 2027-01-03 09:12 Fable review through Duet): they lived in the old session.

**Finish first: can finish next session**

1. **t-rex v0.0.4, saved layout (private repo):** part A landed and pushed (`ac5516d`, offline_tested on macOS; Linux not looked at). Next: part B (save and load) with Luna, intents approved. Plan and lessons in the private note. owner: Claude, by 2026-12-31.
2. **raptor v0.0.6 (private repo):** three parts pushed, its build runs (`~/.local/bin/raptor show raptor`). Not to promote before own login, own account and passkey are in; these wait for answers of Opus 4.8. owner: Claude, by 2027-01-04.
3. **Security with Opus 4.8:** repair of the weak-encryption check (it specs, Luna builds, Claude lands); zero-trust E: Fable review through the operator's Duet credit, then Claude writes the build spec. owner: Claude and Opus 4.8, by 2027-01-07.
4. **v1.52.0, what is left without the operator:** bug-count part B (Chinese counts, "Sources: none"; `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md` is part A, landed `10e16828`); 14 open P2 and 11 P3 bug docs, to group by file; programs in `bin/` that ignore `--help`; CVE line in the notes of v1.51.0; web console C3. No release PR yet. owner: Claude, by 2027-01-03.
5. **CI:** one red run on `2d7b86bd` (timing, P3 bug `docs/bugs/2026-12-28-interrupted-pinned-target-can-leave-its-temp-folder.md`); of `12cafea0` still running at 18:20: look at it. owner: Claude, by 2026-12-29.

**Set aside until 2027-01-03 (groom)**

6. **Live checks of v1.51.2 and v1.52.0, need the operator:** GK-E2 second half (changes the webhook's settings on the hub) and HT-E2, by 01-03; FR-E2, one real order to the review service, before 2027-01-05 (credit ends); GU-E2, BQ-E2 and CVE rescan C and D after the next hub deploy; SL-E2 after the update of the M2; SD-E2 and SD-E3 after the release. RA-E2 (rotator) on 2027-01-01. owner: operator with Claude.
7. **Groom list:** `docs/ideas.md`; `docs/plans/clear-at-any-moment.md`; about 130 finished review runs to close after a look (also raptor's old ones); MEMORY.md over its budget (9.4 of 9 KB); `/code-review low` as a fixed step, yes or no; dependabot PRs #176, #175, #170. owner: Claude, by 2027-01-03.
8. **Tax engine:** two answers of the operator, then review. owner: operator, by 2027-01-04.
9. **Operator, own items (state not checked):** `zshdotfiles` #26, #27; OrbStack update on the m5 (`DRY_RUN=1 make orbstack-upgrade` first, not close to Sun 17:00); kgi-vm key; update of the M2; App key file on the M2. by 2027-01-03.

- **Dispatches (2026-12-28 evening):** `trex-saved-layout-file` (Luna, step 3 of the saved layout; steps 4 to 7 follow, one order each); `webhook-start-luna` (`docs/plans/v1.52.0-batch-webhook-start-and-waits.md`) after the push. Bug-count part B rev 2 is approved, goes to Luna after the webhook batch has landed (`bug-count-b-luna`; both change CHANGELOG.md). t-rex help window: `Ctrl+A h`, plan `v0.0.5-help-window.md` in t-rex, approved, built after v0.0.4. Luna: a fresh session for each step, no long lists.
- **Landed in v1.52.0 today:** decision digest part A `6776941f`, Gemini usage part A `2b7e12bc`, bug-count part A `10e16828`.
- **Tools:** push with a script that compares HEAD with origin, in the background (over 8 min), `make lint-python` first; `~/.cache/k3dm-session-tools` (`bt.sh`, `land.sh`, `w.sh`, `c3.msg`).
- **Standing facts:** push before `land` and `start`; no commits on the target branch while a land runs; never two pushes at once. Review rule: `docs/process/rules.md` "Review balance". No scratch worktrees under /private/tmp. Extra files in a landing need the operator's yes. The hook `block-manual-release-pr` blocks `gh pr create` in any command of this session, also for other repos: do not work around it. Read the clock before writing a time. Test alerts on the hub need a yes each time. Older handoffs: `memory-bank/archive/activeContext-2026-12-28.md`. `progress.md` is oldest first.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
