# Codex CLI 0.178.0: Luna dispatches stop after a few commands with work unfinished, reported as success

**Status:** OPEN — captured; workaround applied (Codex pinned to 0.177.3 on m4 by the operator, 2026-12-17 ~04:00 PST)
**Priority:** P2 (proposed; Neon classifies at triage) — every dispatch stalls under 0.178.0; workaround: pin 0.177.3
**Introduced by:** Codex CLI 0.178.0 (outside tool), installed on m4 overnight 2026-12-16/17 by an unknown updater
**Should have been caught by:** none (outside tool update); the "exited successfully" report with no diff should have been caught by the dispatcher
**Introducing change reviewed:** no
**Waiting on:** investigation — since 2026-12-17
**Prior art:** `ls docs/bugs | grep codex`, `grep 0.178`, `grep "lc ''"` — none matching

## What happened

m4, 2026-12-16 evening to 2026-12-17 ~04:00 PST. Codex CLI was 0.177.3 for child M rounds 1-4 and 0.178.0 from
child M round 5 on (run log headers, `~/.local/share/k3d-manager/worktrees/*/*.run/codex*.log` line 1).

| Run | Codex | Shell commands | Outcome |
|---|---|---|---|
| child-m rounds 1-4 | 0.177.3 | 8, 34, 25, 5 | finished, gates reported |
| child-o round 1 | 0.178.0 | 3 | no change; "I read the spec. I haven't implemented it" |
| child-o round 2 | 0.178.0 | 1 (empty `/bin/zsh -lc ''`) | no change; "the command returned no output" |
| child-o round 3 | 0.178.0 | 3 (1 empty), 1 patch | partial edit, "did not finish" |
| codex-token-refresh round 1 | 0.178.0 | 6 (2 empty) | no change; "Shell tooling did not provide a usable file-editing path" |
| codex-token-refresh round 3 | 0.178.0 | 3, 1 patch | 6 lines, "left incomplete" |
| official-close round 1 | 0.178.0 | 5, 2 patches | code changed, none of the 7 named tests written, gates not run |
| official-close round 2 | 0.178.0 | 3, 1 patch | tests added, 4 of 7 fail on m4, gates not run |

Every 0.178.0 run ended after 3-6 commands. Twice the model's command reached the shell empty (`/bin/zsh -lc ''`,
"succeeded in 0ms"). `bin/k3dm-codex-dispatch status` showed `exited successfully` / `exited (0)` for each, including
those with an empty diff.

The operator ran `npm install -g @openai/codex@0.177.3` (~04:00 PST); `codex --version` → `codex-cli 0.177.3`.
No cron entry, LaunchAgent or repo script on m4 installs Codex; the updater is unknown (possibly Codex's own update).

## Fix options (for triage)

1. Keep 0.177.3 pinned until a later release is proven on one throwaway dispatch; find and stop the updater.
2. Dispatcher: when a worker exits 0 with an empty diff, or its last message says the work is incomplete, report
   `exited (no changes)` / `exited (incomplete)` instead of success.
3. Record the Codex version per run in `status` so a version change is visible.
