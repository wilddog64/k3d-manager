# Neon review: B1 /ask path-word spellings spec rev 3 (2026-12-20)

**Verdict: READY WITH FIXES**

Rev 1 and rev 2 findings are closed (`$'...'`/`$"..."` refusal, `$_scope_src` input, per-segment glob tracking, `set -u` array guard, red-on-old-code S2 row 1). Two blocking issues remain.

### Blocking

1. **Mutant 9 (`Double-quote escapes not consumed`) leaves S2 green** — [fix-ask-bash-path-word-spellings.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L44) and [L58](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L58)
   - In `cat "foo\\" /etc/hosts ""`, removing double-quote escape handling still closes `"` after `\\`, leaving `/etc/hosts` as a separate refused word; a naive `prev == \` check skips the second `"`, leaving 3 unescaped quotes, which is still refused as an unclosed quote.
   - In `cat "a\"b" /etc/hosts ""`, there are 5 `"` characters; without `\"` escape handling, the final `"` is unclosed and still refused.
   - **Fix:** Replace both S2 commands with quote-balanced payloads that swallow `/etc/hosts` when escapes are mishandled: `cat "foo\\" /etc/hosts '"' "'"` (catches naive `prev == \`) and `cat "a\"b" /etc/hosts '"' "'"` (catches unconsumed `\"`), and map Mutant 9 to both.

2. **Quoted `/` before a dot-segment glob can bypass Rule 2c** — [fix-ask-bash-path-word-spellings.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L28) and [L33](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L33)
   - `ls -d /tmp'/'.[.]/etc/hosts` expands to `/tmp/../etc/hosts` in bash. If `_ask_words` starts a new segment only on an unquoted `/`, `tmp/.[.]` is treated as one segment starting with `t`, not `.`, and Rule 2c misses it.
   - **Fix:** State in Change item 1 that a new segment starts on **any** `/` appended to the word (quoted or unquoted), and add `ls -d /tmp'/'.[.]/etc/hosts` to S2.

### Non-blocking

3. **S3 `jq` row will not exit 0 with `setup_kubectl_stub` alone** — [fix-ask-bash-path-word-spellings.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L41) and [L45](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L45)
   - `setup_kubectl_stub` outputs non-JSON (`KUBECTL_STUB ...`), so real `jq` exits non-zero (or 127 if absent).
   - **Fix:** Specify a local `jq` stub in `$TEST_ROOT/stubbin` for S3 (and note `<file>` contains `{a,b}` for `grep -E '{a,b}'`).

4. **Brace-tracking detail mismatch between Change items 1 and 2** — [fix-ask-bash-path-word-spellings.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L28) and [L32](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L32)
   - Line 28 records only whether a word held an unquoted `{`, while line 32 requires a later unquoted `}` with `,` or `..` between them.
   - **Fix:** State in line 28 that the reader tracks unquoted `{` → unquoted `,` or `..` → unquoted `}` per word.

5. **Stronger backslash-newline test in S2** — [fix-ask-bash-path-word-spellings.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon-r3/docs/plans/fix-ask-bash-path-word-spellings.md#L44)
   - `ls -d /tmp/x\` + newline + `/../etc` is already refused on the old code. `ls -d /tmp/.\` + newline + `./etc/hosts` is red on the old code and tests the same rule.

---

**Files changed:** none (read-only review).
