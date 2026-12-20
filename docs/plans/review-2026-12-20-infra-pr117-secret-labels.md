# Review brief — shopping-cart-infra PR #117, Argo CD secret labels (blind, read-only)

**Status:** READY — 2026-12-20 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/reviews/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15; standing practice for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the pull request changes two labels and nothing about the secret itself.

## What to review

Repository `/Users/cliang/src/gitrepo/personal/shopping-carts/shopping-cart-infra`, commit `92f8d14`, base `421be49`
(`git -C <repo> show 92f8d14`). Spec: `docs/bugs/2026-12-19-infra-argocd-secret-labels-differ-from-the-chart.md`. Answer:

1. Does anything besides the two template labels change in the manifest?
2. Does anything in either repository select or read the old label values? List each with file:line.
3. Can the new test stay green if a label, the merge policy, the store path or the data entry changes? Name the change.
4. Can the new label values make Argo CD or Helm treat the Secret differently (prune, adopt, delete)?

## Files

- `docs/bugs/2026-12-19-infra-argocd-secret-labels-differ-from-the-chart.md`

## Output

Verdict first (READY / READY WITH FIXES / NOT READY), then findings as Blocking / Should / Nit, each with file:line and a
concrete fix. Read-only: do not edit any file, run no cluster or network command.
