# Security track — /ask wrapper: refuse backslash, brace and split-quote spellings inside a path word (v1.52.0 batch B1)

**Status:** PLANNED — rev 2, 2026-12-20 (Claude); Neon blind review of rev 1 (NOT READY, 4 blocking) folded in: new design; next: Neon review of rev 2, then intents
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
- Commands /ask agents use every day and that must keep working (test G7, `scripts/tests/bin/ask_bash_scope.bats:1002-1020`; test M2, `:183`, runs `"$TEST_REPO/hel''per"`), among them `kubectl logs deploy/x | grep -E '(open|close|STUB)'` and `jq '.[] | . | length'`.
- `$`, backtick, `${` and `$(` are already refused for the whole command (`:290-293`).
- Rev 1 tried to spot the tricks in the raw text. Neon showed that this refuses everyday commands (`jq '.metadata.annotations["kubernetes.io/foo"]'`, `--selector='app.kubernetes.io/name=vault'`, `awk -F'/'`, test M2) and still misses others (`ls -d /tmp/.[.]/etc/hosts`, `ls -d {~,~}`, a backslash followed by a newline).

## Change

Rev 2 checks the words the way bash will see them, instead of guessing from the raw text.

1. **A small quote-aware reader** `_ask_words` in `bin/k3dm-ask-bash` (bash 3.2, a character loop, no `eval`): it reads `$CMD` once, tracks single and double quotes, removes the quotes and joins the pieces of a word (`/tmp/.''./x` becomes `/tmp/../x`), splits words on unquoted whitespace and on unquoted `;|&()<>`, and keeps for each word whether it held an **unquoted** backslash, an **unquoted** `{`, or an **unquoted** glob character (`*`, `?`, `[`). A backslash followed by a newline is joined first, as bash does. An unclosed quote refuses the command.
2. **Refuse** (with the existing `_deny_scope "$word"`) when a word:
   - holds an unquoted backslash; or
   - holds an unquoted `{` with a later unquoted `}` and a `,` or `..` between them (brace expansion); or
   - has a path segment (between `/`, or the whole word) that starts with `.` and holds an unquoted glob character (`.*`, `.?`, `.[.]`).
3. **Then the existing checks run on the reader's words** (quotes removed), in place of `_scope_text`: `~` at the start, a `..` segment, and an absolute path outside the allowed roots. So joined quotes are judged on the joined path. The `=` split of today stays: a word `--selector=app.kubernetes.io/name=vault` is also checked as its parts after `=`.
4. Nothing else changes: `_ALLOWED`, `_ASK_RAW_API_PATHS`, the exact seal-status match, the `$`/backtick check, the deny lists, message texts and the log format.

Accepted limits (the OS sandbox and RBAC stay the boundary, as the comment at `:181-183` says): a word that needs an unquoted backslash is refused (quote it instead); quoted text is not inspected beyond the path rules.

## New tests (`scripts/tests/bin/ask_bash_scope.bats`)

Each refusal asserts: exit not 0, output contains `Out of scope`, the program did **not** run (a local stub in `$TEST_ROOT/stubbin` for `ls`, `cat` and `kubectl` that writes a marker file under `$TEST_ROOT`; assert the marker is absent), and `ask-commands.log` records `out-of-scope`.

- **S1** the four commands of Facts (red on the old code).
- **S2** more refusals: `cat "/tmp/."'.'"/etc/hosts"` (red on the old code), `ls -d /tmp/.[.]/etc/hosts`, `ls -d /tmp/.?/etc/hosts`, `ls -d {~,~}`, `ls -d {/etc,/tmp}`, a backslash-newline spelling of `../`, an unclosed quote.
- **S3** positive controls, each exit 0 and the local stub (or the real program) ran, files only under `$TEST_ROOT`: `kubectl get pods -o jsonpath='{.items[*].metadata.name}'`; `kubectl get pods -o jsonpath='{.metadata.namespace}/{.metadata.name}'`; `kubectl get pods --selector='app.kubernetes.io/name=vault'`; `kubectl get pod x -o json | jq '.metadata.annotations["kubernetes.io/foo"]'`; `kubectl logs deploy/x | grep -E '(open|close|STUB)'`; `awk -F'/' '{print $1}' <file>`; `cat '<file>'`; `ls /var/log/*.log` style glob without a dot segment (`ls <dir>/*.txt`); `printf 'a\n' | grep a`.
- G7, M2 and R1-R5 stay unchanged and green.

## Mutants (Claude, one at a time; each must turn a named test red)

1. Unquoted-backslash rule removed. (S1 rows 1-2, S2 backslash-newline)
2. Brace rule removed. (S1 row 3, S2 `{~,~}` and `{/etc,/tmp}`)
3. Dot-segment glob rule removed. (S2 `.[.]` and `.?`)
4. Existing checks run on `_scope_text` (old tokens) instead of the reader's words. (S1 row 4, S2 first row)
5. Reader treats quoted characters as unquoted. (S3 jsonpath, jq, awk rows)

## Files

| File | Change |
|---|---|
| `bin/k3dm-ask-bash` | `_ask_words`, the three refusals, the existing checks on its words |
| `scripts/tests/bin/ask_bash_scope.bats` | S1-S3 and their local stubs |

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| `bin/k3dm-ask-bash` refusal (`_deny_scope`, exit and `Out of scope` text, `ask-commands.log` line `out-of-scope`) | `scripts/lib/webhook/agent.py` (runs agents with this wrapper), `scripts/tests/bin/ask_bash_scope.bats`, `ask_bash_network.bats` | more commands refused; message and log format unchanged |

## Rules

- `shellcheck -S warning bin/k3dm-ask-bash`.
- `bats scripts/tests/bin/ask_bash_scope.bats scripts/tests/bin/ask_bash_network.bats` green under bash 5 **and** `/bin/bash` 3.2 (non-final `[[ ]]` in bats end with `|| false`).
- bash 3.2 compatible: no `${var@Q}`, no associative arrays, no `mapfile`, no negative substring lengths (`${w:1:-1}`); guard every substring by length.
- LF line endings; no inline comments in the shell block.

## What NOT to do

- Do not use `eval`, `bash -c`, `compgen` or any real expansion to read the words.
- Do not change existing tests, the allowed roots, the seal-status match, the OS sandbox profile or any message text.
- Do not touch `memory-bank/`, do not open a pull request, do not skip hooks.
- If a step cannot be done as written, stop and report which step and why.

## Acceptance

```yaml
must:
  - id: B1-M1
    text: Everyday /ask commands (G7, M2, R1-R5, S3) still run.
must_not:
  - id: B1-N1
    text: A path hidden by a backslash, a brace group, joined quotes or a dot-segment glob reaches the program. (Red on the old code for S1 and S2 row 1; mutants 1-4.)
  - id: B1-N2
    text: A command is refused only because of characters inside quotes. (Mutant 5.)
evidence:
  - id: B1-E1
    proves: [B1-N1]
    mode: offline
    intent: We type paths in disguise (a backslash, curly braces, quotes glued into the middle, wildcards that reach the parent folder) into /ask's command checker. Today some get through; after the fix each is refused before the program runs.
  - id: B1-E2
    proves: [B1-M1, B1-N2]
    mode: offline
    intent: The commands /ask uses every day, including quoted paths, jsonpath, jq filters, label selectors and grep patterns, still run.
interface:
  - "bin/k3dm-ask-bash -c '<command>'"
```

## Review history

- rev 1 → rev 2 (Neon, 2026-12-20, NOT READY, 4 blocking): the raw-text rules refused everyday commands and test M2, missed glob, tilde-brace and backslash-newline spellings, and S2 row 4 was already refused by the old code. Rev 2 reads the words quote-aware and runs the existing checks on the joined words; bash 3.2 substring guard and the test-file citation fixed.
