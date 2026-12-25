# Review: v1.51.2, a new webhook token reaches every reader (blind)

**Status:** review brief, 2026-12-25
**Intent approved:** standing approval, 2026-12-25
**Type:** review only. Change no file.

Read `docs/plans/v1.51.2-rotate-webhook-token-all-readers.md` against `bin/rotate-webhook-token`, `bin/k3dm-webhook-setup`, `bin/k3dm-worker-setup`, `bin/k3dm-require-role`, `bin/k3dm-machine-setup`, `Makefile`, `scripts/lib/keychain_write.sh`, `scripts/plugins/argocd.sh`, `scripts/tests/bin/status_webhook_secret_argv.bats`, `scripts/tests/bin/webhook_make_targets.py`, `.github/workflows/deploy-worker.yml`. The bug: `docs/bugs/2026-12-24-rotate-webhook-token-leaves-alertmanager-with-the-old-token.md`.

Answer with READY or NOT READY, then at most eight findings for each plan, most severe first, each with the place in the plan, a concrete case with file and line in the code, and the smallest change of the plan. Look for:

1. A step that cannot work as written with the code of today (names, options, paths, line numbers, what a program really returns).
2. An order of events after which a place keeps an old value, alerts or Slack stay cut off, or the report says something that is not true.
3. A way for a secret to get into an argument, a log, an answer, a file or another program.
4. A must_not without a test that would notice its loss, or an existing test that will break and is not named.
5. A reader or writer that is missing under Contract readers.
6. A choice that the plan leaves open and the worker would have to guess.

No style remarks, no new features.

## Files

| File | Change |
|---|---|
| `docs/plans/review-2026-12-25-webhook-token-plan.md` | none, review only |
