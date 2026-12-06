# Blind review brief — v1.49.0 plan 3 child A0a (quiet, lock-free prior-art lookup)

**Status:** REVIEW BRIEF — 2026-12-06 · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "please get start with 2 and 3" and "go with A" (starting plan 3 includes the standard blind spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-a0a-webhook-quiet-lookup.md` (the spec under review); bin/k3dm-webhook (make route ~3159-3221, `_MAKE_JOB_LOCK`, helpers dict ~2336, Slack /k3dm path ~985), scripts/lib/webhook/lifecycle.py (`_run_make_target`), scripts/lib/webhook/make_targets.py, Makefile (`find-similar-docs`), scripts/find-similar-docs.py, scripts/tests/bin/test_find_similar_docs_make_target.py, scripts/tests/bin/test_make_job_output.py, scripts/tests/bin/webhook_lifecycle.py; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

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

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
