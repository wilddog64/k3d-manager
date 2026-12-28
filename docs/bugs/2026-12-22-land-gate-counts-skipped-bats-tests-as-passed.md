# The landing gate counts skipped tests as passed

**Status:** OPEN — captured 2026-12-22
**Priority:** P3 (proposed; test-only: the pre-push gate in the main checkout caught it)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Test-only landing gate gap; skipped tests pass silently in worktrees, though the main checkout pre-push gate catches failures."
**Introduced by:** pre-existing
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-22
**Prior art:** `docs/bugs/2026-11-21-hermes-e2e-pass-line-hides-skipped.md` (exact-slug search) — same kind of gap, other tool. Similarity search: not run (no embeddings key on m4).

## What happened

Batch 2a landed (`018950ad`) with "tests: passed", 144 `ok` lines. One of them was
`_keycloak_reconcile_realm_client updates argocd redirect URIs # skip shopping-cart-infra realm fixture not reachable`.
`scripts/tests/plugins/keycloak.bats` looks for `../../../../shopping-carts/…`, which exists next to the main checkout but
not next to a dispatch worktree. The batch had made that test out of date (its fake `curl` read the body from the arguments,
the new code sends it on standard input). The push from the main checkout ran the test and was refused: 40 of 40 runs red.

`bin/k3dm-codex-dispatch land` (test step near line 1742) looks at the exit code only, and bats exits 0 for a skip.

## Possible fix

`land` prints the skipped tests with their reasons, and stops when a skipped test names a file that the task changed.
Tests that need the neighbour repository take its path from a variable, so a worktree can run them.
