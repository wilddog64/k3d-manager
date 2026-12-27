## Handoff — 2026-12-27 05:20 PST — v1.51.2 ready to merge after CI — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-27-handoff-private.md`. It holds the private projects, the security work with Opus 4.8 and the contract work. This repo is public: copy nothing from it.
- **Operator:** only they press Promote, merge, deploy to the hub, approve live changes, enter passwords. Simple English: facts first, one question last. At home, awake since about 03:40.

**Finish first: can finish next session**

1. **v1.51.2, PR #178.** Done: all seven packages landed, agent pages approved by hash, Neon review in place of Copilot (operator's yes; second look READY), hub deploy `87b8cbe2` by the operator (30 of 30 apps healthy, checked 2026-12-27 04:31). Live: RT-E2 and PB-E2 passed; GK-E2 first half passed (gemini answered a test alert). In this order:
   - CI on the last commit of the branch (about 20 minutes; every check-run on the head, not only the workflow). No push while it runs.
   - PR text: `gh pr view 178`; the boxes are up to date except CI.
   - Skill create-pr, `references/post-creation.md`: `enforce_admins` step, then tell the operator that they can merge. Mention the dependabot PRs #176, #175, #170.
   - After the merge: skill post-merge; a board note to Opus 4.8 that it is merged.
   owner: Claude, merge by the operator, by 2026-12-29.
2. **Open live checks, do not hold the merge:** GK-E2 second half (agy answers with the order turned round; needs a change of the webhook's settings on the hub = operator's yes) and HT-E2 (one real Hermes text by day). Docs: `docs/plans/v1.51.2-alert-analysis-gemini-key.md`, `docs/plans/v1.51.2-batch-6b-hermes-texts.md`. owner: Claude, by 2027-01-03.
3. **Private projects and security:** private note. owner: Claude, by 2026-12-31.
4. **Sunday 12-27:** contract work in the morning, groom in the afternoon, live check 17:00. owner: Claude with the operator.
5. **Zero-trust specs E, C, D:** Claude writes E alone, Opus 4.8 reviews, nothing goes live without a yes. owner: Claude, E by 2026-12-28.

**Set aside until the 2026-12-27 groom**

6. **Groom list:** the rows of 12-26 in `docs/ideas.md`; `docs/plans/clear-at-any-moment.md` (Claude says when `/clear` is a good moment); numbers longer than 3 days; memory of the M4; about 120 finished review runs to close after a look; MEMORY.md is over its budget (9274 of 9000 bytes). The analysis in Slack came in Chinese on 12-27: ask the operator which language they want. owner: Claude.
7. **v1.52.0:** M2 test runner E3, E4 (checkout `~/.local/share/k3d-manager/checkouts/v1.52.0`); CVE rescan C, D; web console B; drill live checks SD-E2, SD-E3, else by hand by 2027-01-03. owner: Claude with the operator, by 2027-01-03.
8. **Tax engine:** waits for two answers of the operator, then review. owner: operator, by 2027-01-04.

- **Operator, own items (state not checked today):** `zshdotfiles` #26, #27; OrbStack update on the m5 (`DRY_RUN=1 make orbstack-upgrade` first, not close to Sun 17:00); kgi-vm key and its block test. by 2026-12-31.
- **Dispatches:** no build runs. Only finished review runs are open.
- **Running outside the repo:** the passkey probe page on the M4 (private note). Board waiter: `~/.local/share/agent-board/board-wait --for k3dm` in the background; start it again after `/clear`.
- **Test alerts on the hub:** need the operator's yes each time, an explicit `--start`, and a life of 10 minutes: this route waits 5 minutes before the first message (`docs/assets/2026-12-27-alert-analysis-live-gk-e2.txt`).
- **Tools:** `~/.cache/k3dm-session-tools`: `bt.sh <5|3> <out> <filter|-> files…`, `land.sh <slug> <msgfile> <test cmd>`, `w.sh <slug>` (wait for a run), `c3.msg` (commit footer), `trap.py`.
- **Standing facts:** push before `land` and `start`; no commits while a land runs; never two pushes at once; a push takes about 5 min, keep its log. For a review `--parent` is a slug, not a path. No scratch worktrees under /private/tmp. Extra files in a landing need the operator's yes. Older handoffs: `memory-bank/archive/activeContext-2026-12-27.md`. `progress.md` is oldest first.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
