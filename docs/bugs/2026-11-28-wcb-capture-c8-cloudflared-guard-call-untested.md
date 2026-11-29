# wcb-capture c8: the call to isolation.check_cloudflared is untested (TUNNEL_TOKEN refusal)

**Status:** OPEN — captured 2026-11-28
**Priority:** P3 (test-only gap; proposed, Argon classifies)
**Classified:** P3 by gemini-4-argon-medium, 2026-11-29 — Test coverage gap for an existing `isolation.check_cloudflared` call in `c8`; production code already calls the guard.
**Introduced by:** `7ddd5b52` (capture kit child a2)
**Should have been caught by:** offline test
**Introducing change reviewed:** no
**Waiting on:** dispatch — since 2026-11-29
**Branch:** `k3d-manager-v1.47.0`
**Triage:** enabling work → v1.47.0 plan 5 child (web console part B; no slot) — operator, grooming 2026-11-29
**Prior art:** not run

## What

`scripts/lib/wcb_capture/c8c9.py` builds the client env as `dict(os.environ)` with `HOME` set to the scratch
`(1)/cfhome`, then calls `isolation.check_cloudflared(argv_client, child_env)` before running
`cloudflared access ssh --hostname <host>`. Claude's mutant during a2 verification (2026-11-28) removed that call:
`test_wcb_capture_browser.py` and `test_wcb_capture_e2e.py` still passed (35 passed).

The argv is a literal, so the guard's argv checks cannot change the outcome. The one live difference is the guard's
refusal when `TUNNEL_TOKEN` is in the environment: without the call, c8 would pass an exported `TUNNEL_TOKEN` to the
client. a1's suite tests `check_cloudflared` itself; nothing tests that c8 calls it.

## Fix (small)

One test in `test_wcb_capture_browser.py`: run c8 with `TUNNEL_TOKEN` in the env and a recording runner; assert c8
refuses and the runner was never called. Red control: the mutant above (call removed) turns it red.
