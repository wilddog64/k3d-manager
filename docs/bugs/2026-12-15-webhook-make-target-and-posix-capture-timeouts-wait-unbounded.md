# Two more webhook timeout paths wait without a bound after killing the child

**Status:** OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (Neon classified P2 on 2026-12-20, higher than the P3 proposed; the higher stands until the operator decides)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — differs from P3: "Unbounded wait after timeout can hang webhook job threads and leak child processes; workaround is restart."
**Triage:** carry → v1.51.1 — Neon classified P2 and the higher priority stands until the operator decides (groom 2026-12-20, debt release) (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-15
**Prior art:** `docs/bugs/2026-12-07-webhook-spawn-timeout-sigterm-then-unbounded-wait.md` (identifier pass) — same pattern in `proc.py`, fixed there; these two copies are left out of that fix on purpose. `docs/bugs/2026-10-03-sandbox-up-hangs-on-unresponsive-server-node.md` (identifier pass on `waitpid`) — read, different root cause (no deadline at all). Similarity pass not run.

## What happened

Found by Neon's and Fable's blind reviews of the `proc.py` fix spec (2026-12-15), confirmed by Claude in code on
`k3d-manager-v1.51.0`:

- `scripts/lib/webhook/lifecycle.py:186-194` (`_run_make_target._wait`): on its deadline it sends `killpg(pid, SIGTERM)`,
  then blocks in `os.waitpid(pid, 0)` with no bound and no SIGKILL. A make target that ignores SIGTERM keeps the job
  thread blocked.
- `bin/k3dm-webhook:1638-1646` (`_posix_spawn_capture`): on its deadline it sends signal 9 to the pid only (not the
  group), then blocks in `os.waitpid`. Group members survive; Neon also notes the temp file is not removed on timeout.

## Fix options (for triage)

Reuse the bounded TERM → grace → KILL-group sequence from the `proc.py` fix once it lands, ideally by calling one shared
helper instead of keeping three copies.
