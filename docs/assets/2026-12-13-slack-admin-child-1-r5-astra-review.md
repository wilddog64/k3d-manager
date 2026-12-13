# Astra review: Slack admin fix, child 1 rev 5

**Reviewer:** Astra (gpt-6.3-astra), read-only, short. **Date:** 2026-12-13. **Verdict:** NOT READY (no Hostinger or hub teardown route found). As received; two escape sequences are written in words.

## Verdict — NOT READY

Reviewed child 1 rev 5 at `60fce6bc`. Reconstructed all five new files and 100 edits in scratch. **No worktree files changed.**

I found no direct Hostinger or hub teardown bypass through the reviewed provider checks. The preview, kill-retry and audit guarantees still have reproducible failures.

## BLOCKING

1. **API preview requests can perform real operations.** Reproduced. `bin/k3dm-webhook:2965–2983,3047–3086,3212–3239`. `dry_run:true` on resume and ACG upgrade returns 202. On a detached kill it returns 202 and sends a simulated signal. Move the `dry_run` check into the shared lifecycle validation before dispatch.

2. **Events resume ignores preview arguments.** Reproduced. `bin/k3dm-webhook:1176–1199`. `cluster-resume aws dry-run` queues a job and records `allowed`. Require exactly one valid provider using the shared token parser.

3. **The inherited preview alias remains active.** Reasoning only. `scripts/lib/webhook/lifecycle.py:301–308,397–406`, `bin/cluster-up:43–44`, `scripts/lib/system_overrides.sh:7–11`, `Makefile:215–217`. `K3DM_DEPLOY_DRY_RUN=1` bypasses the webhook guard while the shell honors it. Extend the inherited-preview guard to recognize the alias.

4. **A failed kill survives restart as a successful request marker.** Reproduced. `bin/k3dm-webhook:1062–1071,2052–2065,2090–2093,3055–3064`. Fail a running-job signal, restart with the same process still alive, then retry. The retry returns 202 `already_requested` without sending a signal. The watcher can subsequently escalate the stale marker at lines 2002–2008. Use the same signal-first marker logic for running and detached jobs.

5. **API string validation permits an unaudited partial job.** Reproduced. `bin/k3dm-webhook:2937–2940,3103–3123`. An otherwise valid AWS teardown with JSON `response_url:a lone surrogate (U+D800)` raises `UnicodeEncodeError`, leaves a job directory and writes no audit line. Validate UTF-8 encodability before creating jobs.

## SHOULD

- **Marker persistence failure loses the audit and permits repeated signals.** Reproduced. `bin/k3dm-webhook:2066–2075`. Simulated `PermissionError` writing the marker after successful signaling produced two signals across two requests and zero audit lines. Handle persistence failure explicitly and retain the successful signal state for retries.
- **Events strips prohibited whitespace before validation.** Reproduced. `bin/k3dm-webhook:2788,2825`, `scripts/lib/webhook/console_only.py:32–36`. `cluster-down aws followed by U+0085` queues AWS. Preserve the original text for validation.
- **The refusal route accepts an extra field.** Reproduced. `bin/k3dm-webhook:2903,2954–2962`. A valid report plus `_source_command:"extra"` returns 200 and writes a line. Validate the original keys before inserting server metadata.
- **Some lifecycle attempts have no audit line.** Reproduced. `bin/k3dm-webhook:801–806,2837–2854,2881–2883`. Top-level `/down hub` is silently ignored. An authenticated rate-limited cluster request returns 429 without an audit. Cover recognized slash aliases in standalone dispatch and account for rate-limit denials in the audit contract.

## Checked and found sound

- Exact API provider matching and Hostinger refusal, including trust-flag handling.
- Explicit teardown provider arguments, `KEEP_LOCAL=1`, and the listed environment scrub against the Makefile teardown branches.
- Worker up/down preview refusal and webhook-first deployment ordering for the reviewed slash-command paths.
- Separate refusal-report rate bucket and validated report vocabulary.
- Detached signal failure and retry when marker persistence succeeds.
- No production reader of the changed audit file found in `bin/` or `scripts/`.

## Gate output

Scratch reconstruction:

```text
scratch: 5 new files, 100 edits through D51
```

Focused guarded probes, run sequentially with `nice -n 15`, scratch HOME, stub tools, fake threads and simulated signals:

```text
control [400] jobs 0 signals 0 audit [('denied', 'console-only')]
.2026-12-13T15:14:26Z INFO webhook slack top-level command='cluster-resume' event_ts='1700000000.000002'
resume ['event'] jobs 1 signals 0 audit [('allowed', '')]
.resume-api [202] jobs 1 signals 0 audit [('allowed', '')]
.upgrade-api [202] jobs 0 signals 0 audit [('allowed', '')]
.kill-api [202] jobs 0 signals 1 audit [('allowed', '')]
.report [200] jobs 0 signals 0 audit [('denied', 'usage')]
.unicode ['UnicodeEncodeError'] jobs 1 signals 0 audit []
.alias ['event'] jobs 0 signals 0 audit []
.limit [429] jobs 0 signals 0 audit []
.2026-12-13T15:14:26Z INFO webhook slack top-level command='cluster-down' event_ts='1700000000.000002'
space ['event'] jobs 1 signals 0 audit [('allowed', '')]
.marker ['PermissionError', 'PermissionError'] jobs 0 signals 2 audit []
.
11 passed in 0.39s
```

Restart sequence:

```text
2026-12-13T15:14:59Z WARNING webhook cleared stale job abcdef12
first 500 marker True retry (202, {'status': 'detached', 'kill_requested': True, 'already_requested': True, 'job_id': 'abcdef12'}) signals ['failed'] audit [('denied', 'signal-failed'), ('denied', 'already-requested')]
.
1 passed in 0.46s
```

The 12 passing probes confirm successful observation of the reported behavior. They do not establish acceptance compliance. No skips. The job counter counts directories containing an `action` file, which excludes upgrade jobs.

Initial harness setup encountered sandbox niceness denial, missing pytest under scratch HOME, and a `/tmp` versus `/private/tmp` assertion mismatch. All were resolved before the successful probes.

`git status --short` and `git diff --stat` both returned empty output.

The review brief explicitly excludes repeating the full suites. No lifecycle commands, network calls, live checks or repository-wide gates were run.

**Changed files — none.** No edits to the working tree or `memory-bank/`, and no staging, commits or pushes.
