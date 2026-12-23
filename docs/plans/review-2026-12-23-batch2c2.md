# Review brief: v1.51.1 batch 2c-2, the check for secrets in arguments (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `k3d-manager` `k3d-manager-v1.51.1`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a common way to write a secret into a command that the check does not see, and for normal work that it blocks by mistake, before it is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/v1.51.1-batch-2c2-secret-argument-check.md` against the code on this branch. Every probe you start must end by itself. Do not run a repository script against a cluster, Vault or the Keychain. Change no file.
The "Known limits" are proposed to the owner: report one only if it is described wrongly. Answer:

1. Which form that this repository really uses, or used before `7b255b6a`, do the nine rules miss?
2. Which normal line would be refused by mistake?
3. Does the text contradict itself or the code (list, fingerprint, hook, `test-pytest`)?
4. Is each mutant caught by the test that is named, and can the worker build it in one round?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `.githooks/pre-commit`
- `Makefile`
- `scripts/check-hidden-text.py`
- `scripts/lib/hidden_text.py`
