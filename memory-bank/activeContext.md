## Handoff — 2026-12-26 16:44 PST — v1.51.2 bug packages, 3 of 6 landed — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-26-handoff-private.md` and the note of 12-25 beside it (its part 5: limits on what may be read). They hold raptor, t-rex, security, the contract work and reviews of private repos. This repo is public: never copy from them.
- **Operator:** only they press Promote, merge, deploy to the hub, approve live changes, enter passwords. Simple English: facts first, one question last. At home on 12-26.
- **Quota:** Claude weekly was 24% at 12-26 16:32, reset Thu 12-31 14:00; plan about 15 points a day for all sessions. Few turns, short outputs, several steps in one command. Numbers: `ssh -o BatchMode=yes m5-air.local '/opt/homebrew/bin/python3 -' < ~/.cache/k3dm-session-tools/quota.py`. At a good break offer `/clear`.

**Finish first: can finish next session**

1. **v1.51.2** (operator: "let's get those 26 bugs fixed then release v1.51.2"). Landed and marked offline_tested: hub deploy `9c28e8d1`, drill and monitoring `7d401bbd`, dispatcher `51fa76a0`; 14 bug docs LANDED, 4 wait for the hub. In this order:
   - **a. `v1512-machine-search`: Luna exited 0, Claude reviewed the diff, not landed.** Fits the plan. bash 5: `ms5a` 294/294, `ms5b` had 313 ok and was still running; run again `ms5b`, `web_console_sshd.bats`, the pytest files, then all in bash 3.2. To do by Claude in the worktree: in `scripts/find-similar-docs.py` put back the second line "falling back to the exact-slug glob is still correct" when both ways fail, and remove the unused `results = [...]`; stronger tests: the lock file really holds the new name (`e2e_sandbox_lock.bats`), `_agy_metrics` uses the helper, `machine-setup` in setup mode does not call `brew install` for a working agy, `k3dm-host-name` on Linux and when `scutil` fails. Then mutants, land, push, mark. The hub cannot ask itself in a loop: checked 12-26 (nothing listens on 19443 there, two slots).
   - **b. `v1512-webhook`: Luna exited, nothing checked yet.** Plan `docs/plans/v1.51.2-batch-6-webhook.md`.
   - **c. `v1512-power-watch`: Luna builds.** `docs/bugs/2026-12-26-power-watch-cannot-read-battery-on-macos-27-3.md`; after the landing live check PB-E2 on the M4.
   - **d. `v1512-secrets-stream`:** start after a. landed (same guide), plan `docs/plans/v1.51.2-batch-8c-secrets-stream.md`.
   - **e. Hermes texts:** plan `docs/plans/v1.51.2-batch-6b-hermes-texts.md` rev 1, DRAFT; Neon reviews (`review-b6b-hermes-texts-neon`). Then rev 2, show the operator the intents HT-E1 and HT-E2 and the new points (Slack line when texts do not work, recovery text in the morning), get the yes, build after b. landed. Proven live on the M5 12-26, text arrived.
   - **f. Release:** hub deploy by the operator, test alert (GK-E2, RT-E2), live checks of the landed bugs and of hermes-withdraws-repair, CHANGELOG with a `**Summary:**` line, skill create-pr, Copilot once, operator merges.
   owner: Claude, by 2026-12-29.
2. **Sunday 12-27:** contract work in the morning (private note), groom in the afternoon (item 5), live check 17:00. owner: Claude with the operator.
3. **Private projects and the review service:** private note. owner: Claude, by 2026-12-29.
4. **Zero-trust specs E, C, D:** Claude writes E alone, Opus 4.8 reviews, nothing goes live without a yes. owner: Claude, E by 2026-12-28.

**Set aside until the 2026-12-27 groom**

5. **Groom list:** the rows of 12-26 in `docs/ideas.md` (README as entry page for v1.52.0: yes; numbers longer than 3 days; memory of the M4; memory warning in t-rex and the waiting test lock, together); also for thought: the battery log had the same error each minute for nine days and nobody was told; `scripts/etc/agent/codex-model-prices.json` against official prices; split `web_console_sshd.bats`; Dependabot #170, #176 open, #175 obsolete; lib-foundation #79, #81, #102, #103; `brew.hub.list` and `brew.worker.list` still name ollama and podman; `docs/howto/tailscale/policy.hujson` is out of date, do not paste it. owner: Claude, 12-27.
6. **v1.52.0:** M2 test runner E3, E4 (checkout `~/.local/share/k3d-manager/checkouts/v1.52.0`); CVE rescan C, D; web console B; drill live checks SD-E2, SD-E3, else by hand by 2027-01-03. owner: Claude with the operator, by 2027-01-03.
7. **Tax engine:** waits for two answers of the operator, then review. owner: operator, by 2027-01-04.

- **Operator, own items (state not checked today):** `zshdotfiles` #26, #27; OrbStack update on the m5 (`DRY_RUN=1 make orbstack-upgrade` first, not close to Sun 17:00); kgi-vm key and its block test. by 2026-12-31.
- **Dispatches:** 3 build slots used: a and b (exited), c (runs). About 120 finished review runs are open; close them after a look (`close --slug S --version V --yes`). owner: Claude, 12-27.
- **Running:** Luna on c, Neon on e; both live outside the session. See `~/.local/share/k3d-manager/worktrees/v1.51.2/<slug>.run/exit`. Wait with `~/.cache/k3dm-session-tools/w.sh <slug>` in the background. Board waiter: `~/.local/share/agent-board/board-wait --for k3dm`, one only, check `pgrep -fl board-wait` first. Timers of the old session: look with CronList.
- **Tools:** `~/.cache/k3dm-session-tools`: `bt.sh <5|3> <out> <filter|-> files…`, `land.sh <slug> <msgfile> <test cmd>`, `next4.sh` (example of land, push, mark), `trap.py` (tests outside the Files table that read changed values: look before each landing, it was missed twice). pytest: `~/.cache/k3dm-rv/bin/python`.
- **Standing facts:** push before `land` and `start`; no commits while a land runs; never two pushes at once; a push takes about 5 min, keep its log. For a review `--parent` is a slug, not a path. No scratch worktrees under /private/tmp. Extra files in a landing need the operator's yes. Older handoffs: `memory-bank/archive/activeContext-2026-12-26.md`. `progress.md` is oldest first.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
