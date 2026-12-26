## Handoff — 2026-12-25 16:20 PST — raptor v0.0.1 released — START HERE

- **Read first, private:** `~/.local/share/k3d-manager/private-notes/2026-12-25-handoff-private.md`. It holds the security work, the shop, the contract work, the limits on what may be read, and the questions without an answer. This repo is public: never copy from it.
- **Operator:** only they press Promote, merge, approve live changes, enter passwords. Ask in STE: facts first, one question last. Security comes first, then no surprises on live systems, then correct work.

**Finish first: can finish next session**

1. **Security, item 1 of the private note.** Asked, not answered. Ask again first. owner: Claude asks, operator decides, by 2026-12-26.
2. **Zero-trust specs E, C, D** (private note, item 2). Claude writes E alone, Opus 4.8 reviews, nothing goes live without a yes. owner: Claude, E by 2026-12-28.
3. **Shop** (private note, item 3): morning check of payment after 01:00, then the catalog library spec. owner: Claude, by 2026-12-27.
4. **tw-stock contract draft and one-page summary**, Sun 12-27 morning, private repo only (private note, item 4). The 08:07 reminder ended with the old session. owner: Claude, by 2026-12-27.
5. **raptor** (private repo, our own CI, no groom). v0.0.2 RELEASED 2026-12-26 04:56: merged, tagged and installed itself, `88c0552`; page answers. RB-E2 live verified: raptor request 3 and t-rex request 2 (both v0.0.3) appeared by themselves; neither is to be promoted yet. HO-E2: Claude set a hold on t-rex request 2 (copy tests CP-E2/CP-E3 open); the operator lifts it with the password when those tests passed. CN-E2 waits for the red bats test of lib-foundation (`pinned_tools.bats:137`). NI-E2 at the next t-rex promote. Branch now `v0.0.3`; next: the operator's open choices for it, one at a time. A local commit on a version branch already makes its running test outdated. owner: Claude, by 2026-12-30.
6. **Handoff for each agent** (`docs/bugs/2026-12-25-clear-hook-loads-the-same-handoff-for-every-agent.md`, LANDED `39442436`). Live check, k3dm half: passed 2026-12-25 16:12. The operator opens the Opus 4.8 session once again with `claude-opus48`. owner: Claude records, by 2026-12-26.

**Set aside until the 2026-12-27 groom**

7. **k3d-manager v1.51.2** (this branch): fixed `wrangler` (`docs/bugs/2026-12-25-wrangler-runs-without-a-pinned-version.md`): LANDED `f4fdc891`; dashboards follow the lowest open release LANDED `c82f02bb`; both wait for the next hub deploy (WR-E2, DB-E2); `39442436` is on the hub since 2026-12-25 16:23; open: Slack and one alert analysis after the key renewal (RT-E2), GK-E2, AD-E2; bug batches 4b and 5 to 10; alert text spec (`scripts/etc/prometheus/rules/host-orbstack.yaml:21`). Token, gemini and delivery-alert plans landed, offline tested; RT-E2, GK-E2, AD-E2 wait for the deploy on the m5. Until then no `make rotate-webhook-token` and no `deploy-worker.yml`. owner: Claude, 12-27.
8. **v1.52.0, M2 test runner:** checkout `~/.local/share/k3d-manager/checkouts/v1.52.0`; open E3 (a lost connection falls back to the m4) and E4. owner: Claude with the operator, 12-29.
9. **t-rex v0.0.3** (private repo, branch open; v0.0.2 released): agent parts first; copy only the text, paste a picture, `--version`; delete the old branch `v0.0.2`. owner: Claude, after 12-28.
10. **Groom list:** `scripts/etc/agent/codex-model-prices.json` against the official prices; key press to character time; faster zsh start; split `web_console_sshd.bats`; cause of the refused Copilot request; Dependabot #170, #175, #176 (open, mergeable); lib-foundation #79, #81, #102, #103; P3 docs of 12-24; order of v1.52.0; ideas rows (PR dashboard, board listener, one command from test to land, scan on the day of a new CVE); `docs/howto/tailscale/policy.hujson` is out of date, do not paste it; `brew.hub.list` and `brew.worker.list` still name ollama and podman. owner: Claude, 12-27.
11. **lib-foundation v0.5.17:** 14 commits not released, one bats failure (`scripts/tests/lib/pinned_tools.bats:137`); it is also the first repo to move to raptor. owner: Claude, before 2027-01-04.
12. **Tax engine:** waits for two answers of the operator, then the Neon review. owner: operator answers, by 2027-01-04.

- **Operator, own items:** merge `zshdotfiles` #26, #27 (first the Git hook folder commands on the m2) and `tech-articles` #8; OrbStack update on the m5 (`DRY_RUN=1 make orbstack-upgrade` first, not close to Sun 17:00); kgi-vm key (`ssh-add --apple-load-keychain`) and its block test. After #26: remove the untracked live `scripts/claude-opus48`. by 2026-12-31.
- **Dates:** tw-stock live check Sun 12-27 17:00 PST; groom Sun afternoon; contract talk Mon 12-28 evening; demo ends 12-31; GitHub Actions minutes again after 2027-01-31.
- **Dispatches:** 0 of 3 build tasks. The list of `bin/k3dm-codex-dispatch open` shows only finished review runs of 12-21 to 12-25; close them with the scratch and review worktrees (raptor, t-rex, shop) after a look. owner: Claude, 12-27.
- **Running:** nothing that must be watched. The board waiter ends with the session; start one again: `~/.local/share/agent-board/board-wait --for k3dm`, in the background, never two. Filter for new messages: private note, item 5. Opus 4.8 owes an answer to `2026-12-25-k3dm-to-seccheck-settings-scan-second-look.md`.
- **Claims:** hub on v1.51.1 (`21d432c9`), healthy: checked 2026-12-24, not today. raptor v0.0.1 runs: checked 2026-12-25 16:07 and 16:10 (files equal the tag, both names 200). raptor's own tests take about 15 min, side by side about 4.5 min: measured 2026-12-25.
- **Standing facts:** older handoffs: `memory-bank/archive/activeContext-2026-12-25.md`. `progress.md` is oldest first. Commits here take about 55 s and pushes longer: run them in the background, never two pushes at once, then check that origin moved. A mutant of raptor needs a launchctl stand-in (it took the live page down once). In raptor, tag and branch had one name: use `refs/tags/` or `refs/heads/`. Ideas get one line and the work goes on.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
