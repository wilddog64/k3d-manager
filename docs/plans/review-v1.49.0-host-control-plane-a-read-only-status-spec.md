# Blind spec review brief — v1.49.0 child spec `host-control-plane-a-read-only-status`

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "go ahead" (spec review before dispatch; the spec's own intents were approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-host-control-plane-a-read-only-status.md` (the spec under review); scripts/lib/host_status (new), bin/k3dm-heartbeat, bin/k3dm-webhook-doctor, scripts/tests/bin/test_heartbeat.py, scripts/tests/fixtures/host-status/, scripts/etc/machine/hub-singletons.list, docs/howto/launchd-daemons.md, scripts/lib/cloudflare_tunnel.sh; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

1. Is every `must_not` red on pre-fix code or on the named mutant, and is each "no effect" item paired with a positive control?
2. Do the committed fixtures (captured on m5, 2026-12-05) actually support every parsing rule and table row the spec states? Name any row or rule the fixtures contradict or do not cover.
3. Are Files and Contract readers complete (grep with file:line)? Will any existing test break that the spec says stays green?
4. Can the worker build this from the spec alone (no parent spec access), with no network or live host? What is ambiguous?
5. Any path to a state change, privileged call, or secret reaching output?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise.
