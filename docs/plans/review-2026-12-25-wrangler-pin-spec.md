# Review: one fixed version of wrangler (blind)

**Status:** review brief, 2026-12-25
**Intent approved:** standing approval, 2026-12-25
**Type:** review only. Change no file.

Read `docs/bugs/2026-12-25-wrangler-runs-without-a-pinned-version.md` against `bin/rotate-webhook-token`, `bin/k3dm-worker-setup`, `Makefile`, `.gitignore`, `.github/workflows/deploy-worker.yml`, `.github/dependabot.yml`, and the test files that it names.

Answer with at most eight findings, most severe first, each with the place in the spec, a concrete case with file and line in the code, and the smallest change of the spec. Look for:

1. A step that cannot work as written with the code of today (names, paths, line numbers, the current folder, bash 3.2, what npm or make really does).
2. A way by which another version still starts, or a secret gets to npm, an argument, a log or a file.
3. A state after a failure in which something was changed and the report says that nothing was.
4. A must_not without a test that would notice its loss, or an existing test that will break and is not named.
5. A caller of `wrangler` that is missing.
6. A choice that the spec leaves open and the worker would have to guess.

No style remarks, no new features. The last line of the answer is exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

| File | Change |
|---|---|
| `docs/plans/review-2026-12-25-wrangler-pin-spec.md` | none, review only |
