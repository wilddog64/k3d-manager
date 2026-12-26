# Bug: after /clear, every agent session in this folder gets the same handoff

**Status:** LANDED — `.claude/hooks/handoff-on-clear.sh`, `scripts/tests/bin/test_handoff_on_clear.py`; live check half done: the k3dm session passed, the other named session is open
**Priority:** P2
**Introduced by:** pre-existing
**Should have been caught by:** none (one session worked here when the hook was written)
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-25
**Approval:** operator, 2026-12-25: "so /handoff skill need to be able to work with different agent. right now it is used by you. I wonder if you can update it so that 4.8 can use it too"
**Prior art:** `docs/bugs/2026-10-26-primary-coordinator-and-handoff-telemetry.md` — same word, other topic (dispatch records); the similarity search gave no answer

## Problem

Two Claude sessions work in this folder. The hook reads the first section of `memory-bank/activeContext.md` for both. The second session would go on with the work of the first one, and its own `/handoff` would overwrite that section.

## Fix

- The start command of a session sets `K3DM_AGENT`. The hook inherits it. The model name is no help: the Claude Code documentation says that it can be missing after `/clear`.
- No name or `k3dm`: as before.
- Another name: only `~/.local/share/agent-handoff/<name>/current.md`. If it is missing, the hook says so and loads nothing else.
- A name with other characters than `a-z`, `0-9` and `-` loads nothing.

## Proof

11 tests green; with the hook before the fix, 8 of them are red (the three for the session without a name stay green, as they must). The skill `/handoff` (claude-settings) and the start command are changed in their own repositories.

## Live check

- 2026-12-25 16:12 PST, m4, k3dm session: after a real `/clear` the hook loaded the first section of `memory-bank/activeContext.md`, the handoff of k3dm. Pass.
- Open: a real `/clear` of the second named session must load only its own file.
