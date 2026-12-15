## Review verdict

| Child | Verdict |
|---|---|
| A — Bug-draft helper | **NOT READY** |
| B — Webhook trigger | **NOT READY** |

I built both children together in an isolated scratch copy, exercised their tests and all 55 specified mutants, and removed the scratch copy afterward. The worktree remains unchanged.

## Blocking findings

### A1 — State containment permits writing into the checkout

Child A, lines 79 and 138 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md#L79`)

The required containment check rejects descendants of the repository but misses equality. When `intake_dir/drafts` is the repository root itself, `create_draft` writes there and changes its permissions to 0700.

Reproduced in scratch.

**Fix** — Reject `drafts_real == root` as well as descendants. Extend test 7 to verify that the checkout's contents and permissions remain unchanged.

### A2 — Generated titles can fail promotion

Child A, lines 70–74 and 85 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md#L70`)

The specified title transformation is not idempotent.

```text
Input                 Bearer/foo
First safe_title      Bearer foo
Second safe_title     Bearer REDACTED
Promotion             ValueError
```

Replacing punctuation with spaces creates a credential shape recognizable on the next pass.

**Fix** — Canonicalize until stable before storage and add a create-to-promote regression test covering this input.

### A3 — The mutant acceptance contract is not reproducible

Child A, test 9 and M-e (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md#L207`)

M-e expects tests 4, 5 and 9 to fail. The specified assertions produced failures in tests 4 and 5 only. Test 9 can reuse the promoted ID and still satisfy its duplicate-promotion assertions.

**Fix** — Explicitly assert that the second draft ID equals the original ID plus `-2`. I verified that this assertion passes normally and fails under M-e.

### B1 — Scrubbing the assembled body removes section headings

Child A, line 189 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md#L189`) · Child B, lines 79–80 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-b-webhook-trigger.md#L79`)

An alert description ending in `password=` causes the helper's subsequent joined-body scrub to consume the `[episode]` heading. The individual field scrub and section budgets do not prevent this.

**Fix** — Preserve section boundaries during the helper's final scrub and promotion re-scrub. Test the stored and promoted documents with all six fence-eating endings.

### B2 — The excluded ArgoCD credential fragment can return through the diagnosis

Child B, lines 134 and 165 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-b-webhook-trigger.md#L134`) · Webhook, lines 2523–2546 (`bin/k3dm-webhook#L2523`)

The filtered diagnostics omit the ArgoCD description, but the existing model prompt still contains its truncated text. A stubbed model repeating the split credential suffix caused that suffix to be stored in the draft.

**Fix** — Omit the model diagnosis from drafts when the ArgoCD description was truncated, or narrow the guarantee explicitly. Preserve today's Slack analysis. Add a test that echoes the truncated suffix through the model reply.

### B3 — E3 cannot establish its required job attribution

Child B, lines 117–131 and 409–410 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-b-webhook-trigger.md#L117`) · Webhook logger, line 29 (`scripts/lib/webhook/log.py#L29`)

Neither proposed intake warning includes a job ID. Successful intake emits no warning. The existing logger adds no job identifier, and concurrent analyze jobs share the log.

**Fix** — Include the job ID in intake diagnostics or cut the per-job log attribution requirement from E3. A missing warning cannot independently establish successful intake.

## SHOULD

**A4 — Correct the `/ask` reader assessment.** Child A, line 235 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md#L235`) describes model exposure as occurring after commit. ask_docs.py, lines 127–175 (`scripts/lib/webhook/ask_docs.py#L127`) also scans untracked files directly for recent-document questions. I reproduced an untracked promoted document reaching a stubbed model, with its excerpt containing only the opening fence. Document that promotion already permits this exposure on a checkout serving `/ask`. Cut the claim that committing is the inclusion boundary.

## Checks that passed

- All 26 new tests passed with the separate Slack-redaction prerequisite emulated.
- All 30 child B mutants produced their specified failure sets.
- All 25 child A mutants were detected, with one failure-set discrepancy.
- Reverting the emulated Slack fix produced exactly the five expected failures.
- The tested disabled, excluded, fresh, timeout and exception paths preserved the existing Slack message.
- The captured fixture contains 26 distinct fingerprints, all with upstream tier and remediation `none`.
- The existing priority hook, routing callers and hub-deploy watch list match the relevant spec descriptions.

## Gate output

The review brief's Rules prohibit network calls and worktree edits. Seven loopback HTTP tests were excluded for that reason. The full repository make suites were not run because they include activities outside those review constraints. No shell files were changed.

The current checkout lacks the Slack-redaction prerequisite. Its synthetic check returned false. The following scratch results use the proposed prerequisite emulation unless otherwise indicated.

```text
Slack prerequisite: False

Pre-change collection
ERROR scripts/tests/bin/test_bugdraft.py
ERROR scripts/tests/bin/test_k3dm_bugdraft.py
ERROR scripts/tests/bin/test_webhook_alert_intake.py
ERROR scripts/tests/bin/test_webhook_analyze_intake.py
!!!!!!!!!!!!!!!!!!! Interrupted: 4 errors during collection !!!!!!!!!!!!!!!!!!!!
4 errors in 0.16s

Child A
14 passed in 1.01s

Child B
12 passed in 1.02s

Existing redaction tests
41 passed in 0.08s

Existing analyze routing tests
23 passed, 7 deselected in 0.36s

Existing untrusted-input tests
48 passed in 0.33s

Combined mutation baseline
90 passed, 7 deselected in 2.08s

A 25 mutants, 24 exact matches, 1 differences
AM-e DIFF A4 A5 2 failed, 88 passed, 7 deselected in 2.18s
B 30 mutants, 30 exact matches, 0 differences
preSlack OK A1 A10 A6 B12 B5 5 failed, 85 passed, 7 deselected in 2.07s

_agent_audit exit 0
```

Additional reproduction output:

```text
canonical: Bearer foo -> Bearer REDACTED promote ValueError
drafts == repo: True 0o700
Control created ['[episode]', '[diagnostics]', '[model diagnosis, unverified]', 'pods', 'analysis']
Ending created ['[diagnostics]', '[model diagnosis, unverified]', 'pods', 'analysis']
model repeated split canary, suffix stored: True
untracked body in stub prompt: True fence lines: 1
```

The scratch CLI used an explicit fake repository argument to preserve the supplied `K3DM_REPO_ROOT`. Live verification remains outstanding as the brief requires.

## Changed files

**None.** `git status --short`, `git diff --stat` and `git diff --cached --stat` returned empty output. No staging, commits, pushes or `memory-bank/` changes were made.