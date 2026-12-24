# Luna dispatches stop after a few commands with work unfinished, reported as success (first blamed on Codex 0.178.0: disproved)

**Status:** OPEN — captured; cause unknown. The Codex 0.177.3 pin (operator, ~04:00 PST) did NOT fix it (see Update)
**Priority:** P3 (operator, 2026-12-20, tapped "Lower to P3 (Recommended)"; was P1) — Luna works again since 2026-12-18; left: fix option 2, the dispatcher must not report success for a run without changes. Back to P1 if Luna stops early again
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "External Luna stalls resolved; remaining item is dispatcher status hygiene for zero-diff exits."
**Introduced by:** unknown (outside: Codex service or model; not the CLI version — see Update)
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

## Update 2026-12-17 ~04:30 PST (Claude): the version theory is wrong

After the pin, all three reruns under **0.177.3** failed the same way: child-o round 4 (3 commands, 1 empty, no
patch), codex-token-refresh round 4 (2 commands, +41 lines, stopped), official-close round 3 (5 commands, 1 empty;
1 of 7 named tests still failing, gates not run). So the cause is not the CLI version.

Observed instead: the empty command comes right after Luna reads a long file, at the point it should write a large
edit; failed runs end at ~21-25k tokens, while child-m round 5 (worked) used 432,888. `~/.codex/config.toml` is
unchanged since 2026-12-15 16:30. No rate-limit, quota or stream error in any run log. Hypotheses, untested: a
model/service-side change for `gpt-6-luna` (output cut short), or the account's Codex usage limit (the operator's
weekly limit read 19% left on 2026-12-16).

## Update 2026-12-17 ~05:30 PST (Claude): what is ruled out

- **Not the CLI version:** fails the same on 0.177.3.
- **Not the usage limit:** operator's `/status` on m4: 5h 100% left, weekly 19% (resets 2026-12-18 20:31); no limit error.
- **Not the prompt or memory bank:** the dispatch prompt is 1.6 KB and points at the spec; the memory-bank text seen
  in a log was a file Luna chose to read.
- **Not large reads/edits:** a child-o rerun told to read one file and patch one hunk at a time stopped after 2
  commands and 1 patch ("only partially advanced", 66,801 tokens, no empty command).
- **Luna works on a one-step task:** standalone `codex exec --model gpt-6-luna` (0.177.3, stdin closed) wrote a 300-line
  file in one patch, ran it, and finished (1 command, 8,308 tokens).

Remaining explanation: `gpt-6-luna` now ends its turn after one or two actions on multi-step work (model/service-side,
since about 2026-12-16 20:00 PST; child-m round 5 at ~19:55 worked). Next test: the same child-o rerun on another
model (`gpt-6.1-terra`).

## Update 2026-12-17 ~06:00 PST: another model finishes the same job

Child-o resume 6 on `gpt-6.1-terra` (Codex 0.177.3, same worktree, same kind of prompt): 14 commands, 28 patches, 0
empty, 153,362 tokens, all 6 Files-table files changed, the 5 named tests reported PASS (Claude verification pending).
So the stall is specific to `gpt-6-luna`. Workaround: dispatch with `--model gpt-6.1-terra` until Luna recovers;
recheck Luna with one small dispatch before switching back. Codex weekly limit before this run: 81% used.

## Update 2026-12-19 (Claude): Luna finishes its work again

Ledger on m4, Codex still 0.177.3: from 2026-12-18 17:38 to 2026-12-19 08:30 PST all 19 Luna runs of 8 builds worked through their specs (119,000 to 400,000 tokens each, against 21,000 to 25,000 in the failed runs); corrections
were for content, not for stopping. All 8 have landed. The cause was never found; it went away between 2026-12-17 and 2026-12-18 and was outside this repo.
**Proposed for triage (2026-12-20):** lower to P3 and keep only fix option 2 (the dispatcher must not report success for a run without changes).
