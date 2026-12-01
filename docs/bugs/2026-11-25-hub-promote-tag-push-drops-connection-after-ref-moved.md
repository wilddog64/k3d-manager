# Bug: hub-promote's tag push runs the fast gate and loses the SSH connection after deploy/hub already moved

**Status:** OPEN — capture
**Priority:** P2 — the promote stops half-done: `appsets-check`/`platform-ops` skipped and no audit tag, so `hub-rollback` loses this promotion; workaround is a re-run plus a hand-made tag
**Introduced by:** unknown (the pre-push fast gate and the tag push both predate this; the 2026-11-25 `v1460-prepush` fix exempted only `cloud-requests`)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-29 (scheduled for cleanup wave 2, operator 2026-12-01: "go ahead to put that into wave 2")
**Branch:** `k3d-manager-v1.47.0`
**Triage:** carry → v1.47.0 — operator, grooming 2026-11-29
**Classified:** P2 — Argon (`gemini-4-argon-medium`, blind), 2026-11-25: deploy stops after moving `deploy/hub`; re-run completes it, tag can be pushed by hand.
**Prior art:** `docs/bugs/2026-11-08-hub-promote-no-op-promote-tags-and-breaks-rollback.md` (exact-slug glob; read, different root cause: no-op promotes tagging, push output hidden); `make find-similar-docs` unavailable (vector store context missing)
**Filed:** 2026-11-25
**Detected by:** operator, 2026-11-25 ~21:05 PST, `make hub-deploy REF=5d6807880d98916de5810a681c8f2642e3790efb` on m5

## Observed

```
   cf653419e..5d6807880  5d6807880d98916de5810a681c8f2642e3790efb -> deploy/hub
fast-gate: 73 more tests name touched files — run make test
Connection to github.com closed by remote host.
```

Read-only `make hub-promote-status` afterwards (Claude, m4): `deploy/hub` = `5d680788`, newest tag still
`hub-promote/20261126T002621Z` (the previous promote). No tag for this promote.

## Cause (from the code)

- `bin/k3dm-hub-promote:183-193`: push `deploy/hub` (lease), then create and push the annotated tag; a failed tag push
  dies with "deploy/hub moved, but tag push failed".
- `.githooks/pre-push:9-36`: only `refs/heads/cloud-requests` skips the fast gate. Both pushes run it; the tag push has
  an all-zero remote SHA, so no base is collected and `scripts/ci/fast_gate.sh` runs with no base (line 36). The SSH
  connection to GitHub sits idle while the gate runs and is closed by the remote.
- `bin/k3dm-hub-deploy:146`: a non-zero promote stops the run, so `appsets-check` and `platform-ops` (line 204) never run.

## Workaround

Re-run `make hub-deploy REF=<same sha>`: promote prints "deploy/hub is already at …; nothing to promote" and exits 0
(`bin/k3dm-hub-promote:409-411`), then the remaining steps run. The missing tag stays missing (rollback history gap)
unless created by hand with the same message format.

Applied 2026-11-25 ~21:40 PST (operator, m5): the re-run printed `hub-deploy: deploy/hub 5d68078..5d68078; reapply
skipped; appsets-check ok; platform-ops ok; exporter rolled out; launchd skipped 0` and `[platform-ops] applied
deploy/hub 5d6807880d98916de5810a681c8f2642e3790efb`. The promote tag is still missing.

## Fix direction (for triage)

Skip the fast gate in pre-push for `refs/heads/deploy/hub` and `refs/tags/hub-promote/*` (the commit was already gated
when it reached the release branch, and hub-promote requires green CI on it), or push the branch and tag in one
`git push` so the hook runs once; make a failed tag push retryable without re-moving the ref.

## Recurrence — 2026-12-01

Operator, m5, ~03:53-04:04 PST: `make hub-deploy REF=eddb9488bfccdda6f44163b9d7e3ed858798465c` (tw-stock-demo v0.0.4 pin).
`deploy/hub` moved `6e49dd315..eddb9488b`; the pre-push hook then ran the gate on the tag push for 622 s
(`SLOWEST scripts/tests/bin/makefile_test_all.bats 250s`, `TOTAL 622s`), ended `error: failed to push some refs`, and
`[hub-promote] ERROR: deploy/hub moved, but tag push failed (hub-promote/20261201T115326Z)`; `hub-deploy: stopped at
promote` (wall time 10m58s). Read-only check right after (Claude via the operator's hub pane, 04:04 PST): origin
`deploy/hub` = `eddb9488`, tag `hub-promote/20261201T115326Z` absent on origin; `hub-tw-stock-demo` OutOfSync/Healthy on
the old revisions (`880c079…`, `eddb9488…`) with the old `tw-stock-demo-dashboard` ConfigMap still present, i.e. the
steps after promote (ApplicationSet apply) did not run. Workaround again: second `make hub-deploy` run.
