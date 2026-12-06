# Blind review brief — v1.49.0 plan 3 child A0c (prior-art lookup client)

**Status:** REVIEW BRIEF round 1 — 2026-12-06 (spec rev 1) · reviewer: Neon (blind; low-medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "Plan3, please spec out A0b and A0c" (writing the specs includes the standard blind spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-a0c-lookup-client.md` (the spec under review); bin/k3dm-webhook (make route ~3159-3221, status GET ~3370-3410); scripts/lib/webhook/make_targets.py (arg patterns ~10-20, find-similar-docs ~39, validation ~95); scripts/lib/webhook/config.py (`_JOB_ID_RE`); scripts/find-similar-docs.py (`--json` output); bin/k3dm-heartbeat (`_reader_token` ~158, `_NoRedirect` ~175); bin/k3dm-codex-dispatch ~1075-1080 (how flat scripts/lib modules are imported); scripts/lib/dispatch_overlap.py and scripts/tests/lib/test_dispatch_overlap.py (layout precedent); docs/plans/v1.49.0-dispatch-prior-art-usage.md (D1, the future caller); `docs/process/rules.md` | read only |

## Questions

1. Does the client's contract match the webhook exactly (status values, codes, job id format, Q/K rules, output shape)? Any case the mapping gets wrong (e.g. 400 on the POST, `delivery_failed`, a 404 on status after a webhook restart)?
2. Token safety: loopback-only base URL, no proxy, no redirects, no token in reasons/logs/CLI output — any remaining path (env proxies other than HTTP_PROXY, `localhost` resolving to ::1, urllib quirks)?
3. Is the budget bound (budget + 5.5 s) actually guaranteed by the described timeouts and sleeps? Any blocking call outside the budget (the `security` read's 5 s timeout counts against what)?
4. Is every `must_not` red without the module or on its named mutant? Any equivalent mutant, any must_not untestable as written?
5. Does the interface give plan 3 D1 what it needs (exclude the current spec, record candidates and scores)? Should anything be in this child that D1 would otherwise have to change?
6. Can the worker implement this from the spec alone?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
