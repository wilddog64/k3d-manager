# Review brief: release v1.51.2 (production code)

**Status:** READY for review, 2026-12-27
**Intent approved:** operator, 2026-12-27
**Intent approval words:** "yes" to "May Neon review the release v1.51.2 (pull request 178) in place of Copilot?"
**Role:** blind, read-only review of a code change. Change no file. Do not run a full test suite: CI runs them.

The change is `git diff origin/main...HEAD` without `docs/`, `memory-bank/` and `scripts/tests/`: 46 files. List them with
`git diff --stat origin/main...HEAD -- . ':!docs' ':!memory-bank' ':!scripts/tests'`. Several authors wrote it, and the same people wrote
the tests. Trust neither. `workers/slack-relay/package-lock.json` is generated: look only at where its packages come from.

Look in this order. Each finding has file and line, what goes wrong, a concrete example, and blocking or not:

1. **Secrets.** `bin/rotate-webhook-token`, `bin/k3dm-webhook-setup`, `bin/k3dm-machine-secrets`, `bin/k3dm-wrangler`, `.github/workflows/deploy-worker.yml`, `scripts/plugins/observability.sh`: does a secret reach a program argument, a log, a file that others can read, or an error text? If a step fails half way, is a wrong, empty or cut value written, or is success reported?
2. **Hub and lifecycle.** `bin/k3dm-hub-deploy`, `Makefile`, `bin/cluster-down`, `bin/dr-drill`, `bin/dr-drill-publish`, `bin/k3dm-repo-sync`: can a command act on the wrong cluster or commit, delete what it did not create, change something in a dry run, or stop half way without a word? bash 3.2 of macOS counts.
3. **Hermes texts.** `scripts/lib/hermes/pager.py`, `scripts/lib/hermes/repairs.py`, `bin/k3dm-hermes`: a text between 11 PM and 7 AM, a text lost or sent twice, a wrong answer around midnight, a clock change or a restart, or outside text that reaches a command.
4. **Webhook.** `scripts/lib/webhook/`, `bin/k3dm-webhook`, `scripts/etc/webhook/gemini-no-tools.toml`: can alert text make the AI child use a tool or read a secret, and does a cluster job report something that is not true?
5. **Dispatcher.** `bin/k3dm-codex-dispatch`, `scripts/lib/release_branches.py`: can a landing test reach a cluster, can `prune` delete work that is not merged, does a folder in the file list cover more than it should?
6. **Anything else** that breaks a user of `main` after the merge.

Do not repeat a secret value in your answer. End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `CHANGELOG.md` (read only)
