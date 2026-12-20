# Security track — /ask wrapper: refuse backslash, brace and split-quote spellings inside a path word (v1.52.0 batch B1)

**Status:** PLANNED — 2026-12-20 (Claude); next: Neon blind review, then intents
**Bug:** `docs/bugs/2026-12-10-ask-bash-scope-check-bypassed-by-backslash-brace-and-split-dot-paths.md` (P2, security)
**Batch:** B1 of `docs/grooming/2026-12-20-v1.52.0-bug-batches.md` (operator, 2026-12-20: "yes", to the first three batches). The other B1 bug, seal-status, was already fixed in v1.50.0 (`495308fd`, released in `decd29f0`); its tests R1-R5 pass on this branch (Claude, m4, 2026-12-20).
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`; **Verifier:** Claude
**Risk:** medium (security track; the path check every /ask agent command passes through)

## Before You Start

- Read this spec in full, then `bin/k3dm-ask-bash` lines 240-345 and `scripts/tests/bin/ask_bash_scope.bats` (`setup`, `ask_bash`, `setup_kubectl_stub`, tests G7 and R1-R5).

## Facts (Claude, m4, 2026-12-20, branch head `f41e5425`)

- The scope loop (`bin/k3dm-ask-bash:313-340`) turns `;|&()<>"'=` into spaces, splits on spaces, and checks only words that start with `~` or `/` or contain a `..` segment.
- Bash removes a backslash, expands `{a,b}` and joins quoted pieces after that check, so these run with exit 0 today (bug doc, Fable, 2026-12-10): `ls \/etc/hosts`; `kubectl get --raw \/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health`; `kubectl get --raw {/api/v1/namespaces/secrets/secrets,}`; `kubectl get --raw /tmp/.''./api/v1/nodes`.
- Commands /ask agents use every day and that must keep working (test G7, `bin/k3dm-ask-bash:1002-1020`), among them `kubectl logs deploy/x | grep -E '(open|close|STUB)'` and `jq '.[] | . | length'`.
- `$`, backtick, `${` and `$(` are already refused for the whole command (`:290-293`).

## Change

In `bin/k3dm-ask-bash`, after the `$`/backtick check and before the scope loop, one new check on the **original** command text (`$CMD`, before quotes are turned into spaces):

1. Split `$CMD` into words on whitespace and on `;|&()<>` only (quotes stay in the word).
2. A word is a **path word** when it contains `/`.
3. Refuse the command with the existing `_deny_scope "$word"` when a path word:
   - contains a backslash `\`; or
   - contains `{` followed later by `}` with a `,` or `..` between them (brace expansion); or
   - contains `'` or `"` anywhere except as its first or last character (quoted pieces joined inside the word).
4. Nothing else changes: the scope loop, `_ALLOWED`, `_ASK_RAW_API_PATHS` and the exact seal-status match stay as they are.

Known cost, accepted: a path word that needs a backslash (for example a jsonpath key with an escaped dot and a `/`, such as an annotation name) is refused; the agent can use `-o json | jq` instead.

## New tests (`scripts/tests/bin/ask_bash_scope.bats`)

- **S1** the four commands of Facts, each: exit not 0, output contains `Out of scope`, the program stub was **not** run (the stub writes a marker file; assert it is absent), `ask-commands.log` records `out-of-scope`.
- **S2** more refusals: `cat /tmp/.\./x`, `ls {/etc,/tmp}`, `ls /tmp/{a..c}`, `cat "/tmp/a"'/../etc/hosts'`.
- **S3** positive controls, each exit 0 and the stub ran: `kubectl get pods -o jsonpath='{.items[*].metadata.name}'`; `kubectl logs deploy/x | grep -E '(open|close|STUB)'`; `cat '/tmp/s3-file'` (file created by the test); `awk '/error/ {print}' /tmp/s3-file`; `printf 'a\n' | grep a` (backslash in a word without `/`).
- G7 and R1-R5 stay unchanged and green.

## Mutants (Claude, one at a time; each must turn a named test red)

1. Backslash rule removed. (S1 rows 1-2, S2 row 1)
2. Brace rule removed. (S1 row 3, S2 rows 2-3)
3. Quote rule removed. (S1 row 4, S2 row 4)
4. Quote rule widened to any quote in a path word. (S3 `cat '/tmp/s3-file'` and `awk` go red)
5. Check run on `_scope_text` (after quote removal) instead of `$CMD`. (S1 row 4)

## Files

| File | Change |
|---|---|
| `bin/k3dm-ask-bash` | the new check |
| `scripts/tests/bin/ask_bash_scope.bats` | S1-S3 |

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| `bin/k3dm-ask-bash` refusal (`_deny_scope`, exit and `Out of scope` text, `ask-commands.log` line `out-of-scope`) | `scripts/lib/webhook/agent.py` (runs agents with this wrapper), `scripts/tests/bin/ask_bash_scope.bats`, `ask_bash_network.bats` | more commands refused; message and log format unchanged |

## Rules

- `shellcheck -S warning bin/k3dm-ask-bash`.
- `bats scripts/tests/bin/ask_bash_scope.bats scripts/tests/bin/ask_bash_network.bats` green under bash 5 **and** `/bin/bash` 3.2 (non-final `[[ ]]` in bats end with `|| false`).
- bash 3.2 compatible: no `${var@Q}`, no associative arrays, no `mapfile`.
- LF line endings; no inline comments in the shell block.

## What NOT to do

- Do not change the scope loop, the allowed paths, the seal-status match, the OS sandbox profile or any message text.
- Do not change existing tests. Do not touch `memory-bank/`, do not open a pull request, do not skip hooks.
- If a step cannot be done as written, stop and report which step and why.

## Acceptance

```yaml
must:
  - id: B1-M1
    text: Everyday /ask commands (G7, R1-R5, S3) still run.
must_not:
  - id: B1-N1
    text: A path hidden by a backslash, a brace group or joined quotes reaches the program. (Red on the old code; mutants 1-3, 5.)
  - id: B1-N2
    text: A quoted path or a regex with a slash is refused only because it has quotes at its ends. (Mutant 4.)
evidence:
  - id: B1-E1
    proves: [B1-N1]
    mode: offline
    intent: We type paths in disguise (a backslash, curly braces, quotes glued into the middle) into /ask's command checker. Today they get through; after the fix each is refused before the program runs.
  - id: B1-E2
    proves: [B1-M1, B1-N2]
    mode: offline
    intent: The commands /ask uses every day, including quoted paths, jsonpath and grep patterns, still run.
interface:
  - "bin/k3dm-ask-bash -c '<command>'"
```
