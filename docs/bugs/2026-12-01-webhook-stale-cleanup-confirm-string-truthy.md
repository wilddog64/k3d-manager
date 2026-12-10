# webhook stale-sandbox cleanup treats any non-empty `confirm` string (even "false") as confirm

**Status:** OPEN — captured, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P3 (proposed; not reached today — the only caller sends a real JSON boolean))
**Triage:** v1.49.0 webhook batch, after plan 1 lands — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** k3d-manager `k3d-manager-v1.49.0`
**Classified:** P3 by Fable (blind, doc only), 2026-12-01 — latent input-validation gap on a destructive route no current caller reaches; needs an authenticated caller with the route's capability; hardening plus a missing offline test
**Introduced by:** unknown
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-05
**Prior art:** `docs/bugs/2026-11-26-stale-sandbox-cleanup-inherits-ambient-confirm.md` (exact grep) — read, related path (ambient CONFIRM env), different input; `make find-similar-docs` not run
**Found by:** Fable blind review of the ambient-CONFIRM fix spec (rev 1), 2026-12-01; Claude confirmed in code

## What happened

`bin/k3dm-webhook:2891` (branch `k3d-manager-v1.47.0`, read on m4-air 2026-12-01): `confirm = bool(body.get("confirm",
False))`. Python `bool("false")` and `bool("0")` are `True`, so a POST with `{"confirm": "false"}` runs the destructive
local cleanup (boots out LaunchAgents, removes plists, deletes a kube context) instead of the preview. The Slack relay
sends a real boolean (`workers/slack-relay/index.js:520-522`: `const confirm = ['confirm','apply'].includes(...)`), so
the path is not reached by today's callers; any other authenticated caller with the route's capability could hit it.

## Fix options (for triage)

Accept only a JSON boolean (`body.get("confirm") is True`), and refuse non-boolean values with 400. Test: `"false"`,
`"0"`, `1` and `"true"` → no confirm (or 400), `true` → confirm.
