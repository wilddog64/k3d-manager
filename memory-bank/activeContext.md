## Handoff — 2026-12-27 06:20 PST — v1.51.2 released, work goes on on v1.52.0 — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-27-handoff-private.md`. It holds the private projects, the security work with Opus 4.8 and the contract work. This repo is public: copy nothing from it.
- **Operator:** only they press Promote, merge, deploy to the hub, approve live changes, enter passwords. Simple English: facts first, one question last. At home, awake since about 03:40.

**Finish first: can finish next session**

0. **Newest state (2026-12-28 07:45):** standing review rule (operator): `docs/process/rules.md` "Review balance". Spec for the Mac's Vault writes: Neon says NOT READY (4 blockers, confirmed by Claude); Opus 4.8 writes rev 4, then Luna builds. Before that (06:05): the rotators and `notify.sh` keep secrets out of arguments: landed `e3cf80c6`, live check RA-E2 open (monthly job, 2027-01-01, not deployed on the 31st). Before that (04:00): review service A, B, C landed. Part D landed `ce7da286` (operator approved `--allow-out-of-scope` for `record.py`, `state.py`, `wall.py`; the first land stopped on a test with a fixed date, repaired). Auto-reload is off and no credit is bought (operator, 2026-12-28; do not ask again). Next, after the operator's yes: `make install-fable-review`, then FR-E2 live with one real order before 2027-01-05. Neon's review of the code: READY WITH FIXES, all six points repaired in the worktree (86 tests, 64 planted faults red). Then the operator installs it (check first that auto-reload is off). Rotators wait for the security agent's yes. Zero-trust E: draft with the security agent. Leftover container: landed `d20b25ac`, the operator updates the M2. owner: Claude, by 2026-12-30.

1. **v1.51.2 is released:** PR #178 merged by the operator 2026-12-27 05:35 (`a93f0576`), tag and GitHub release made, protection of `main` on again, retrospective `docs/retro/2026-12-27-v1.51.2-retrospective.md`. The release and `main` are merged into `k3d-manager-v1.52.0`. Dependabot PRs #176, #175, #170 are open.
   - Opus 4.8 adds one docs commit to v1.52.0 (trim of a security note and two new documents) after the operator has seen the text; it writes on the board before and after its push. No landing and no push on the branch in between.
   owner: Claude, by 2026-12-29.
2. **Open live checks of v1.51.2:** GK-E2 second half (agy answers with the order turned round; needs a change of the webhook's settings on the hub = operator's yes) and HT-E2 (one real Hermes text by day). Docs: `docs/plans/v1.51.2-alert-analysis-gemini-key.md`, `docs/plans/v1.51.2-batch-6b-hermes-texts.md`. owner: Claude, by 2027-01-03.
3. **Private projects and security:** private note. owner: Claude, by 2026-12-31.
4. **Groom of 2026-12-27 is done** (`docs/grooming/2026-12-27.md`). Order: review service on the API credit (first plan of v1.52.0, credit ends 2027-01-05), rest of v1.52.0 with nine P2 bugs, zero-trust E, isolated worker copy, catalog role. Six security P2 bugs: Opus 4.8 writes the specs. Open: the operator looks at the list of 63 P3 bugs to close; Neon classifies 19 bugs. owner: Claude, by 2027-01-03.
5. **Zero-trust specs E, C, D:** Claude writes E alone, Opus 4.8 reviews, nothing goes live without a yes. owner: Claude, E by 2026-12-28.

**Set aside until the 2026-12-27 groom**

6. **Groom list:** the rows of 12-26 in `docs/ideas.md`; `docs/plans/clear-at-any-moment.md` (Claude says when `/clear` is a good moment); numbers longer than 3 days; memory of the M4; about 120 finished review runs to close after a look; MEMORY.md is over its budget (9274 of 9000 bytes). The analysis in Slack came in Chinese on 12-27: ask the operator which language they want. owner: Claude.
7. **v1.52.0:** M2 test runner: E3 (stop switch, Wi-Fi) and E4 passed 2026-12-27; CVE rescan C, D: approved, C in four parts: all landed, code review settled (`docs/reviews/2026-12-27-cve-rescan-c-code-neon.md`), D3 (dashboard) landed `f7082d95`, D1 (scanner) landed `4813033e`, D2 and D4 landed too; the repair for the half-asleep M2 landed `4624d677`, its live check waits for the update of the M2; M2 runner child C (bats and planted faults) at rev 2 with captures, in two parts C1 and C2 (Neon: C1 ready, C2 fixes folded in), intents RC-E1 to RC-E4 approved 2026-12-27, C1 and C2 landed; web console B; drill live checks SD-E2, SD-E3, else by hand by 2027-01-03. owner: Claude with the operator, by 2027-01-03.
8. **Tax engine:** waits for two answers of the operator, then review. owner: operator, by 2027-01-04.

- **Operator, own items (state not checked today):** `zshdotfiles` #26, #27; OrbStack update on the m5 (`DRY_RUN=1 make orbstack-upgrade` first, not close to Sun 17:00); kgi-vm key and its block test. by 2026-12-31.
- **Dispatches:** `cve-d2-luna` landed (`b59f6ea9`, 2026-12-27); Neon on part D: READY WITH FIXES, repairs D4 landed (`0d7849df`), part D waits for the operator's deploy; `m2-bats-luna` (C1) landed (`86376cc0`), live check RC-E2 after the operator updates the M2; `m2-faults-luna` (C2) landed (`dc4f8877`), live checks RC-E2 and RC-E4 passed on the M2 2026-12-27; SL-E2 (sleep) waits for the operator.
- **Running outside the repo:** the passkey probe page on the M4 (private note). Board waiter: `~/.local/share/agent-board/board-wait --for k3dm` in the background; start it again after `/clear`.
- **Test alerts on the hub:** need the operator's yes each time, an explicit `--start`, and a life of 10 minutes: this route waits 5 minutes before the first message (`docs/assets/2026-12-27-alert-analysis-live-gk-e2.txt`).
- **Tools:** `~/.cache/k3dm-session-tools`: `bt.sh <5|3> <out> <filter|-> files…`, `land.sh <slug> <msgfile> <test cmd>`, `w.sh <slug>` (wait for a run), `c3.msg` (commit footer), `trap.py`.
- **Standing facts:** push before `land` and `start`; no commits while a land runs; never two pushes at once; a push takes about 5 min, keep its log. For a review `--parent` is a slug, not a path. No scratch worktrees under /private/tmp. Extra files in a landing need the operator's yes. Older handoffs: `memory-bank/archive/activeContext-2026-12-27.md`. `progress.md` is oldest first.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
