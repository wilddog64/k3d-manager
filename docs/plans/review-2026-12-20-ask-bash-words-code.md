# Neon review brief: the /ask path-word check, code review (v1.52.0 batch B1)

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review commit `db696ff8b53a1982b81b23dce1ebf9f9720c5024` blind, as a defensive code reviewer of our own tool. It is in this repository's object store: `git show db696ff8b53a1982b81b23dce1ebf9f9720c5024`. The checked-out copy is `/Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/fix-b1-askbash-words-luna`. The spec is `docs/plans/fix-ask-bash-path-word-spellings.md` (rev 6; its section "Correction round 2" wins where the texts differ). Do not change any file. You may run the script on harmless commands with stub programs in a temporary folder.

Check, with file:line evidence and the exact command text:

1. Is any command that the parent commit refused now allowed?
2. Can a command that reads a path outside the allowed roots still pass, by a spelling the spec says must be refused? Think of quotes, comments, here-documents, here-strings, braces, globs, newlines, tabs, carriage returns and non-ASCII characters.
3. Does the reader get out of step with bash 3.2 or bash 5 anywhere?
4. Which everyday read-only commands that worked before are refused now, besides the ones the spec accepts?
5. Any error, endless loop or very slow case with an empty, very long (100 KB) or multi-line command, under `set -euo pipefail` and bash 3.2?
6. Do the tests S1/S2 and S3 prove what their rows say? Name any row that would pass for another reason.

## Files

- `docs/plans/fix-ask-bash-path-word-spellings.md`

## Answer

Answer with **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
