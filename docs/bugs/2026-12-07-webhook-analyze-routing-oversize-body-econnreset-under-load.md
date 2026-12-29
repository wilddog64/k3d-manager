# test_webhook_analyze_routing oversize-body test fails with ECONNRESET under load

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (scripts/tests/bin/test_webhook_analyze_routing.py:315-320), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3 (proposed; test-only flake)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Test-only flake under heavy load when the server closes early after replying 413."
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Triage:** close — operator, 2026-12-27 (was: carry → v1.51.0)
**Branch:** k3d-manager-v1.51.0
**Prior art:** not run (embeddings credential unavailable from this session); exact-slug pass on `analyze` finds only the
three 2026-11-06 analyze bugs (body limit, Slack post, unbounded LLM call), all different root causes.

## What happened

The first `bin/k3dm-codex-dispatch land --slug v149-ask-stale-a` (2026-12-07, m4) failed its fast gate on one test
outside the change's scope:

```
FAILED scripts/tests/bin/test_webhook_analyze_routing.py::test_analyze_body_over_new_limit_is_rejected
E   urllib.error.URLError: <urlopen error [Errno 54] Connection reset by peer>
```

The same test passed 15/15 run alone on the base and on the patched tree, and the retried land passed. The fast gate
runs many suites at once (about 130 s, machine_setup_acceptance.bats alone 126 s).

## Likely cause (unproven)

The test sends a body over the limit; the server answers 413 and closes before reading the whole body, so a client still
writing gets ECONNRESET instead of the 413 response. Load widens the window. Same class as any oversize-upload test that
does not drain the request.

## Fix options (for triage)

1. Test: treat ECONNRESET/BrokenPipe on the oversize request as a rejection, or send with `Expect: 100-continue`, or read
   the status before finishing the write.
2. Server: drain (bounded) or read `Content-Length` and reply before closing, so clients reliably see 413.
