# Fable's blind review of the spawn timeout fix spec (rev 1), with Claude's checks

**Reviewer:** Fable (blind, read-only; ran the five tests against pre-fix code and a scratch prototype on m4, Python 3.13.6, macOS 26.5.2)
**Spec:** `docs/bugs/2026-12-07-webhook-spawn-timeout-sigterm-then-unbounded-wait.md` rev 1
**Verdict:** ready after fixes (one blocker)
**Claude's check, 2026-12-15:** facts behind findings 7, 8 and 1's pattern confirmed in code (`bin/cluster-refresh:62-65`,
`lifecycle.py:186-194`, `bin/k3dm-webhook:1638-1646`, `test_proc_spawn_fallback.py:18-32`, `tunnel.sh:124-130`).
Fold-in waits for Neon's review (blind) so both land in rev 2.

| # | Sev | Finding | Plan |
|---|---|---|---|
| 1 | blocker | `killpg(pid,0)` right after return gives EPERM on macOS while the SIGKILLed orphan is a zombie (test 2 failed 6/6 on correct code) | poll helper: only `ProcessLookupError` = gone, EPERM = not yet (pattern `test_proc_spawn_fallback.py:18-32`); never change `proc.py` to satisfy it |
| 2 | should | pid from `$$` in output is unavailable when the call hangs; `finally` leaks | record pid by wrapping `proc.os.posix_spawn` |
| 3 | should | mutant list vs tests: blocking wait after SIGKILL survives; no mutant for normal-exit group kill; "SIGKILL at once" uncaught | add test 6 (killpg stubbed no-op, bound + signal order) and test 7 (TERM handler output proves grace) |
| 4 | should | tests 4/5 use `timeout=1` and "under 1 s": flaky under load | `timeout=10`, drop the tight bound |
| 5 | should | test 2 vacuous if trap not set within 1 s | readiness marker file |
| 6 | should | Change 2-3 wording ambiguous | one sentence: TERM, grace poll, KILL group always, grace poll if not reaped; rc 124 and warning if still unreaped |
| 7 | should | Q1 evidence wrong (autossh is launchd-managed) | corrected in spec: `bin/cluster-refresh:62-65` disowned port-forward |
| 8 | should | same pattern in `lifecycle.py:189-193` and `bin/k3dm-webhook:1640-1645` | What NOT to do + capture follow-up |
| 9 | should | `test_proc_spawn_fallback.py` exercises the timeout path, not named | Files (unchanged, must stay green) + E1 |
| 10 | nit | add indirect reader `status.py:549-565`; `agent.py:136-137` log line changes; line numbers | fold |
| 11 | nit | pid reuse on post-reap killpg is safe in practice | one sentence |
| 12 | nit | E1 intent overclaims ("nothing left running") | "nothing left in its own process group" |
| 13 | nit | test 5 sound; it is a pin | needs the mutant from 3 |
| 14 | nit | grace loops should use `time.monotonic()` | fold |
