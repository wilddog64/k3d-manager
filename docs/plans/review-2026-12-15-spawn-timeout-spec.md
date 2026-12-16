# Blind spec review — webhook spawn timeout fix (read-only, change no files)

Review the fix spec in `docs/bugs/2026-12-07-webhook-spawn-timeout-sigterm-then-unbounded-wait.md` (sections from
"Proof of external behaviour" to the end) against the code in `scripts/lib/webhook/proc.py` and its callers. You have
only the doc and the repo; judge them yourself.

Report, each with file:line and a severity (blocker / should-fix / nit):
1. Is the change correct and bounded on macOS (posix_spawn with setsid, killpg, waitpid WNOHANG polling)? Any path that
   can still block, leak a zombie, or kill an unrelated process (pid reuse, group already gone)?
2. Does each must_not really go red on the pre-fix code with the named test? Can any of the five tests pass while the
   bug is present, or flake on a loaded machine (timing bounds)?
3. Is the Contract readers list complete (grep `_spawn_capture_text` yourself)? Does any reader rely on rc 0 on timeout?
4. Is Q1 framed fairly, and is the recommendation sound?
5. Anything in Files, What NOT to do or the Acceptance intents that is wrong or missing.

End with a one-line verdict: ready / ready after fixes / not ready.
