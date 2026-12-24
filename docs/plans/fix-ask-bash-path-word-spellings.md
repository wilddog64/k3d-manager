# Security track — /ask wrapper: refuse backslash, brace and split-quote spellings inside a path word (v1.52.0 batch B1)

**Status:** LANDED — 49bece1c (auto: land 2026-12-20; verify pending); rev 7 (Neon's code review was NOT READY; correction round 4 solves all its findings), 2026-12-20 (Claude); Neon reviews of rev 1 and rev 2 (NOT READY) and rev 3 (READY WITH FIXES) folded in
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "Approve both (Recommended)" (operator, 2026-12-20, to "B1 adds a check to the /ask command checker. Test B1-E1: … Test B1-E2: … Do you approve these two tests, so that Luna starts B1?")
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

1. **A small quote-aware reader** `_ask_words` in `bin/k3dm-ask-bash` (bash 3.2, a character loop, no `eval`). It reads `$_scope_src` (not `$CMD`, so the exact seal-status exemption of `:317-321` keeps working) once:
   - **Outside quotes:** `'` opens single quotes; `"` opens double quotes; `$'` or `$"` (ANSI-C and locale quoting) **refuses the command at once**; a backslash is recorded as an **unquoted backslash** and kept in the word (never removed, so the word still shows it); a backslash followed by a newline is also an unquoted backslash.
   - **Inside single quotes:** every character is literal until the next `'`.
   - **Inside double quotes:** `\\`, `\"`, `\$`, `` \` `` and a backslash-newline are consumed as bash does (the second character is kept; a backslash-newline is dropped); any other backslash is literal; `"` closes.
   - Quotes are removed and the pieces of a word joined (`/tmp/.''./x` becomes `/tmp/../x`). Words split on unquoted whitespace and unquoted `;|&()<>`. An unclosed quote refuses the command.
   - For each word it records, **per segment**, whether the segment held an unquoted glob character (`*`, `?`, `[`). A new segment starts at **every** `/` added to the word, quoted or not (`/tmp'/'.[.]` has the segment `.[.]`). For the word it records whether an unquoted `{` is followed by an unquoted `,` or `..` and then an unquoted `}`.
2. **Refuse** (with the existing `_deny_scope "$word"`) when a word:
   - holds an unquoted backslash; or
   - holds an unquoted `{` with a later unquoted `}` and a `,` or `..` between them (brace expansion); or
   - has a segment that starts with `.` and holds an unquoted glob character in that same segment (`.*`, `.?`, `.[.]`); a glob in another segment (`.github/workflows/*.yml`) is fine.
3. **Then the existing checks run on the reader's words** (quotes removed; under `set -u`, iterate with `${_words[@]+"${_words[@]}"}`), in place of `_scope_text`: `~` at the start, a `..` segment, and an absolute path outside the allowed roots. So joined quotes are judged on the joined path. The `=` split of today stays: a word `--selector=app.kubernetes.io/name=vault` is also checked as its parts after `=`.
4. Nothing else changes: `_ALLOWED`, `_ASK_RAW_API_PATHS`, the exact seal-status match, the `$`/backtick check, the deny lists, message texts and the log format.

Accepted limits (the OS sandbox and RBAC stay the boundary, as the comment at `:181-183` says): a word that needs an unquoted backslash is refused (quote it instead); quoted text is not inspected beyond the path rules.

### Correction round 2 (rev 6; replaces the text above where they differ)

- **Old check stays too.** The existing checks run on the old tokens and on the reader's words, so nothing refused before is allowed now (rev 5; step 3's "in place of `_scope_text`" no longer applies).
- **`awk -F'/'` is not an allow control.** The old code refuses it as well (the quotes become spaces and leave a bare `/`; m4, 2026-12-20). It moves to the refusal test; S3 uses `awk -F:`.
- **Here-documents.** Rev 5's correction refused every `<<`; that breaks the existing test G8 (`cat <<EOF`). Now an unquoted `<<` that is not `<<<` is refused only when the command text holds a `'`, `"`, `\` or `#`: without these the reader cannot get out of step with bash. The here-document's text is still read as words. Accepted loss: `cat <<'EOF'` ran before and is refused now.

### Correction round 4 (rev 7; from Neon's code review, `docs/reviews/2026-12-20-ask-bash-words-code-neon.md`)

All seven blocking findings are accepted, B5 with a changed fix. In `_ask_words` and `_check_scope_words` of `bin/k3dm-ask-bash`:

1. **Leading `=` (B1).** After `=`, `word_started` is 1 when `word` starts empty again, so `#` right after `=` is not a comment.
2. **Control characters (B2).** Refuse the whole command, before reading words, if it holds any byte below 0x20 other than tab and newline, or 0x7f. Word separators are exactly space, tab and newline, not `[[:space:]]`.
3. **Quoted `=` (B3).** `_check_scope_words` checks each word whole and also every part after each `=` in it, so `"--file=/var/log"'-other/x'` is checked as `/var/log-other/x`.
4. **`<<` and `<<<` (B4).** Both end the current word like `<` does. Move past exactly 2 or 3 characters.
5. **Braces (B5).** `{` and `}` also go into `segment`. Keep two values for each word: `brace_open` (set by an unquoted `{`, cleared only at the end of the word; `=` does not clear it) and `brace_depth` (plus 1 on `{`, minus 1 on `}` when above 0). Refuse `,` when `brace_open` is 1. Refuse `..` when `brace_depth` is above 0. Do NOT use the depth for the comma: bash 3.2 and 5.3 both expand `{a}b,/etc/c}` to `a}b` and `/etc/c` (tested on m4, 2026-12-20). `{a}..b}` does not expand.
6. **Speed (B6).** 100 KB must finish in less than 3 s under both bash versions. Read the command in slices of at most 512 bytes and index only the slice, with two bytes of look-ahead across slices.
7. **Dead branch** in the double-quote escape: `next` can never be `/`; remove the test.

Tests, rows of S1/S2 (B7). First empty the log at each row, and assert that exactly one line was added. Fix the rows for backslash-newline, `"foo\\"`, `"a\"b"` and the heredoc with `'`, as B7 items 1 to 3 say. Add, as refused rows: `$'echo =#"\n"; ls \\/etc/hosts #"'`; `$'echo a\r#"\n"; ls \\/etc/hosts #"'`; `$'ls -d {a\v,/etc/hosts}'`; `rg "--file=/var/log"'-other/canary' /bin/sh` and the same with `/tmp`; `$'cat "foo\\\\" \\/etc/hosts \x27"\x27 #\x27'`; `$'cat <<X\n"\nX'`; `ls -d $"/tmp/x"`; `ls -d {{b},/tmp/x}`; `ls -d {a}b,/tmp/x}`; `ls -d {a..b}`; `ls -d x={a,/tmp/x}`. Add, as allowed rows of S3, each with the marker check: `git log @{u}..HEAD`, `git log HEAD@{1}..HEAD`, `kubectl get pods -o jsonpath={.items[0].metadata.name}`, the same with `[*]`, `ls /tmp<<<a`; the marker check also covers the `{ cat ...; }` row. New test **S4** `B1 S4: a 100 KB command is checked in less than 3 seconds`: `echo ` plus `abcd ` 20,000 times.

Accepted: a command that holds both an unquoted here-document and any quote, backslash or `#` stays refused.

## New tests (`scripts/tests/bin/ask_bash_scope.bats`)

Each refusal asserts: exit not 0, output contains `Out of scope`, the program did **not** run (a local stub in `$TEST_ROOT/stubbin` for `ls`, `cat` and `kubectl` that writes a marker file under `$TEST_ROOT`; assert the marker is absent), and `ask-commands.log` records `out-of-scope`.

- **S1** the four commands of Facts (red on the old code).
- **S2** more refusals: `cat "/tmp/."'./etc/hosts'` (red on the old code: exit 0 there, Neon verified); `ls -d $'/etc/hosts'`; `ls -d $'\x2fetc/hosts'` (red on the old code); `ls -d $"/etc/hosts"`; `ls -d /tmp/.[.]/etc/hosts`; `ls -d /tmp/.?/etc/hosts`; `ls -d {~,~}`; `ls -d {/etc,/tmp}`; `ls -d /tmp/.\` followed by a newline and `./etc/hosts` (red on the old code); `ls -d /tmp'/'.[.]/etc/hosts`; `cat "foo\\" /etc/hosts '"' "'"` and `cat "a\"b" /etc/hosts '"' "'"` (quotes balanced: a reader that mishandles the escapes swallows `/etc/hosts` into a quoted word; the right reader sees it unquoted and refuses it as a path outside the allowed roots); an unclosed quote.
- **S3** positive controls, each exit 0 and the local stub (or the real program) ran, files only under `$TEST_ROOT`: `kubectl get pods -o jsonpath='{.items[*].metadata.name}'`; `kubectl get pods -o jsonpath='{.metadata.namespace}/{.metadata.name}'`; `kubectl get pods --selector='app.kubernetes.io/name=vault'`; `kubectl get pod x -o json | jq '.metadata.annotations["kubernetes.io/foo"]'` (with a local `jq` stub in `$TEST_ROOT/stubbin`, since the kubectl stub prints no JSON); `kubectl logs deploy/x | grep -E '(open|close|STUB)'`; `awk -F'/' '{print $1}' <file>`; `cat '<file>'`; `ls <dir>/*.txt`; `ls <dir>/.hidden/*.txt` (dot segment without its own glob); `grep -E '{a,b}' <file>` (a quoted brace; `<file>` under `$TEST_ROOT` holds the text `{a,b}`); `printf 'a\n' | grep a`; the seal-status command of R1.
- G7, M2 and R1-R5 stay unchanged and green.

## Mutants (Claude, one at a time; each must turn a named test red)

1. Unquoted-backslash rule removed. (S1 rows 1-2)
2. Brace rule removed. (S1 row 3, S2 `{~,~}` and `{/etc,/tmp}`)
3. Dot-segment glob rule removed. (S2 `.[.]` and `.?`)
4. Existing checks run on `_scope_text` (old tokens) instead of the reader's words. (S1 row 4, S2 first row)
5. Reader treats quoted characters as unquoted. (S3 `grep -E '{a,b}'`, `printf 'a\n'` and `jq` rows)
6. `$'` / `$"` refusal removed. (S2 `$'/etc/hosts'`, `$'\x2fetc/hosts'`, `$"/etc/hosts"`)
7. Reader reads `$CMD` instead of `$_scope_src`. (R1)
8. Glob flag kept per word instead of per segment. (S3 `.hidden/*.txt`)
9. Double-quote escapes not consumed. (both S2 `cat "foo\\"` and `cat "a\"b"` rows)
10. A new segment only at an unquoted `/`. (S2 `/tmp'/'.[.]/etc/hosts`)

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
    text: A path hidden by a backslash, a brace group, joined quotes, ANSI-C quoting or a dot-segment glob reaches the program. (Red on the old code for S1, S2 row 1 and the x2f row; mutants 1-4, 6, 7, 9, 10.)
  - id: B1-N2
    text: A command is refused only because of characters inside quotes, or of a glob outside a dot segment. (Mutants 5, 8.)
evidence:
  - id: B1-E1
    proves: [B1-N1]
    mode: offline
    intent: We type paths in disguise (a backslash, curly braces, quotes glued into the middle, special $'...' quoting, wildcards that reach the parent folder) into /ask's command checker. Today some get through; after the fix each is refused before the program runs.
  - id: B1-E2
    proves: [B1-M1, B1-N2]
    mode: offline
    intent: The commands /ask uses every day, including quoted paths, jsonpath, jq filters, label selectors and grep patterns, still run.
interface:
  - "bin/k3dm-ask-bash -c '<command>'"
```

## Review history

- rev 1 → rev 2 (Neon, 2026-12-20, NOT READY, 4 blocking): the raw-text rules refused everyday commands and test M2, missed glob, tilde-brace and backslash-newline spellings, and S2 row 4 was already refused by the old code. Rev 2 reads the words quote-aware and runs the existing checks on the joined words; bash 3.2 substring guard and the test-file citation fixed.
- rev 2 → rev 3 (Neon, 2026-12-20, NOT READY, 5 blocking): `$'...'` and `$"..."` bypassed the reader and `$'/etc/hosts'` would have been a regression (now refused at once); double-quote escapes specified so the reader stays in step; S2 row 1 replaced by a spelling that passes the old code; the reader reads `$_scope_src` so the seal-status exemption holds; the glob flag is per segment. Non-blocking taken over: mutant mappings, the `set -u` empty-array guard. Finding 8 (`CDPATH=.:~ cd outside`) does not hold: every `cd`/`pushd` is refused by `_bare_cd` (`bin/k3dm-ask-bash:295`); Claude ran it on m4, 2026-12-20, refused; no bug filed.
- rev 3 → rev 4 (Neon, 2026-12-20, READY WITH FIXES, 2 blocking): the two escape rows did not catch mutant 9 (replaced by quote-balanced rows); a quoted `/` must also start a segment (`/tmp'/'.[.]`, mutant 10). Non-blocking taken over: `jq` stub, brace tracking stated in full, a backslash-newline row that is red on the old code.
- rev 4 → rev 5 (Claude, verification on m4, 2026-12-20, FAIL): replacing the old token check let five spellings run that the old code refused (path after `=` inside quotes, a quote hidden in a comment or here-document, a path inside a quoted sed program), and `{/etc/hosts,{b}}` and `{x=1,/etc/hosts}` still ran. Now: the old check stays and runs beside the reader; the brace rule needs no closing brace and is not reset by a nested brace or `=`; comments are skipped as bash does; an unquoted here-document is refused. This replaces "in place of `_scope_text`" in Change 3. New rows in S2; extra mutants: 11 old check removed; 12 brace state reset by `=` or `{`; 13 `#` not handled; 14 `''#` taken as a comment; 15 here-document allowed.
