# Review brief: release v1.51.1 (production code)

**Status:** READY for review, 2026-12-24
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (a Neon review in place of the Copilot review for pull request 177)
**Role:** blind, read-only review of a code change. Change no file. Do not run a full test suite: CI runs them.

The change is `git diff origin/main...HEAD` without `docs/`, `memory-bank/` and `scripts/tests/`: about 55 files. List them with
`git diff --stat origin/main...HEAD -- . ':!docs' ':!memory-bank' ':!scripts/tests'`. Several authors wrote it, and the same people wrote
the tests. Trust neither. The aim of the release: workers start without login data, and no secret is in a program argument.

Look in this order. Each finding has file and line, what goes wrong, a concrete example, and blocking or not:

1. **Secrets.** Does a secret still reach a program argument, a log, a trace (`set -x`), a temporary file that others can read, or an error text? Look at `scripts/plugins/{keycloak,vault,shopping_cart,observability,argocd,e2e}.sh`, `scripts/lib/keychain_write.sh`, `bin/cluster-up`, `bin/rotate-webhook-token`.
2. **Changed meaning.** Does a value that now goes through stdin or a file arrive changed (last line break, quotes, `%`, backslash, empty value)? Is a failure now hidden that stopped the run before?
3. **Worker environment.** `bin/k3dm-clean-env`, `bin/k3dm-codex-dispatch`, `scripts/etc/worker-shell/`, `scripts/ci/fast_gate.sh`: can a login value of the operator still reach a worker?
4. **Cleaners and checks.** `scripts/lib/webhook/redact.py`, `scripts/lib/test_lock.py`, `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`: a value that stays visible, a secret argument that the check does not see, or an input that makes them very slow.
5. **Hub and lifecycle.** `bin/k3dm-hub-deploy`, `scripts/lib/providers/k3s-hostinger.sh`, `scripts/plugins/vcluster.sh`, `Makefile`: can a command act on the wrong cluster, delete what it did not create, or stop half way without a word? bash 3.2 of macOS counts.
6. **Anything else** that breaks a user of `main` after the merge.

Do not repeat a secret value in your answer. End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `CHANGELOG.md` (read only)
