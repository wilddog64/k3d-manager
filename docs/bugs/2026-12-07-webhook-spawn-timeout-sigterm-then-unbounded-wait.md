# Webhook agent spawn timeout sends SIGTERM, then waits without bound

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** none above threshold — `waitpid`/`SIGTERM` identifier pass hits only unrelated docs (ACG keychain stall, ask subprocess SIGSEGV, agy OAuth URL, sandbox node hang); similarity pass not run (m4)

## What happened

Found by Neon's fourth diff review of P1 (`v149-fix-ask-readonly-diff-neon4`, 2026-12-07), confirmed by Claude in code.
`scripts/lib/webhook/proc.py` `_spawn_capture_text` (about `:54-72`): when the deadline passes it sends
`os.killpg(child_pid, signal.SIGTERM)` and then blocks in `os.waitpid(child_pid, 0)` with no bound and no SIGKILL. A
child that ignores SIGTERM keeps the webhook thread blocked forever. For `/ask` that thread holds an `_ask_semaphore`
slot (two slots), so two such hangs make every later `/ask` answer "Two agent asks are already running" until the
webhook restarts. It applies to every agent spawned through this helper (Claude, codex, Gemini), not only codex.

Also on normal exit the process group is not killed, so a background child started by the agent survives the ask
(inside the agent's sandbox, where one exists).

## Fix options (for triage)

- In a `finally:` of `_spawn_capture_text`: `killpg` SIGTERM, poll `waitpid(WNOHANG)` for a bounded grace (about 2 s),
  then `killpg` SIGKILL and a bounded final wait; do this on normal exit too.
- Test with a stub child that traps SIGTERM and starts a background sleeper: the call returns within timeout + grace,
  no process of the group remains.
