# Blind review brief — v1.49.0 plan 3 child A0a (quiet, lock-free prior-art lookup)

Review `docs/plans/v1.49.0-dispatch-prior-art-a0a-webhook-quiet-lookup.md` against the code at this commit. You have not
seen the author's reasoning; read the code.

Check especially:
1. Every path that acquires or releases `_MAKE_JOB_LOCK` (`bin/k3dm-webhook`, `scripts/lib/webhook/lifecycle.py`): can a
   quiet job ever release or leak the make-job lock or a quiet slot (exceptions before the thread starts, 400 paths, spawn failure)?
2. Can a quiet job still post to Slack by any route (`_notify_job`, `_start_bot_thread`, failure notes, the command ledger
   or the job-delivery machinery)?
3. Are the `must_not` items each provable red on pre-change code or by the named mutant? Is any must_not untestable as written?
4. Contract readers: grep for other readers of the helpers dict, `make_job_lock`, `MAKE_TARGETS["find-similar-docs"]`
   and `_ARG_PATTERNS`; anything missing from the list?
5. Is the Makefile change (`FORMAT=json` → `--json`) safe for GNU Make quoting and for the Q_B64 transport in `lifecycle.py:_make_target_argv`?
6. Anything in Files that is missing (tests that pin the helpers dict or the release in `finally`).

Answer: VERDICT (READY / NEEDS FIXES), then numbered findings with file:line and a concrete change for each.
Do not edit any file.
