# Neon review: B1 /ask path-word spellings spec rev 2 (2026-12-20)

**Verdict: NOT READY**

Rev 1's false positives (`jq`, `--selector`, `awk`, M2), glob/tilde-brace/`\<newline>` gaps, bash 3.2 substring guard, and file citation are addressed by the quote-aware reader design, but rev 2 introduces a regression, misses ANSI-C/locale quoting, and has spec/mutant defects a worker would hit.

### Blocking findings

1. **ANSI-C (`$'...'`) and locale (`$"..."`) quoting bypass all rules — and `$'/etc/hosts'` is a regression** (`docs/plans/fix-ask-bash-path-word-spellings.md:27-32`, `bin/k3dm-ask-bash:293`).
   - Line 293 only blocks `` ` ``, `$(`, `${`, and `\$[a-zA-Z_]`. Under rev 2, `_ask_words` strips quotes and joins `$'/etc/hosts'` and `$"/etc/hosts"` into `$/etc/hosts` (no leading `/`, no `..`, no unquoted `\`, `{`, or dot-glob). Pre-fix `bin/k3dm-ask-bash` refuses `ls -d $'/etc/hosts'` (exit 1) because `'` becomes a space; rev 2 would allow it. `ls -d $'\x2fetc/hosts'` exits 0 on both pre-fix and rev 2 (verified on `/bin/bash` 3.2.57).
   - **Fix:** Refuse unquoted `$'` and `$"` in `_ask_words` (before quote stripping) and add both spellings to S2.

2. **Double-quote escapes (`\\`, `\"`) and unquoted `\` handling are unspecified** (`docs/plans/fix-ask-bash-path-word-spellings.md:27-29`).
   - Naive quote toggling desynchronizes on `cat "foo\\" /etc/hosts ""` or `cat "a\"b" /etc/hosts ""`, swallowing `/etc/hosts` into a quoted word. Also, if `_ask_words` strips unquoted `\` like bash does, `\/etc/hosts` becomes `/etc/hosts` and stays green on Mutant 1.
   - **Fix:** Specify that inside `"..."`, `\\`, `\"`, and `\<newline>` are consumed (other `\` literal); inside `'...'`, `\<newline>` is literal; outside quotes, record unquoted `\` and keep it in the word (or refuse immediately).

3. **S2 row 1 is already refused pre-fix** (`docs/plans/fix-ask-bash-path-word-spellings.md:41,49,95`).
   - Verified: pre-fix `bin/k3dm-ask-bash` exits 1 (`Out of scope: '/etc/hosts'`) on `cat "/tmp/."'.'"/etc/hosts"` because `"` turns into a space before `/etc/hosts`. It is not red pre-fix and stays green on Mutant 4.
   - **Fix:** Replace with `cat "/tmp/."'./etc/hosts'` (verified exit 0 pre-fix).

4. **`$CMD` vs `$_scope_src` breaks the seal-status exemption** (`docs/plans/fix-ask-bash-path-word-spellings.md:27`, `bin/k3dm-ask-bash:317-321`).
   - Line 27 says `_ask_words` reads `$CMD`, bypassing `_scope_src="-c"` and breaking R1, R2, R7.
   - **Fix:** Change `$CMD` to `$_scope_src`.

5. **Per-word glob flag contradicts per-segment rule and breaks `.dir/*.ext`** (`docs/plans/fix-ask-bash-path-word-spellings.md:27,31`).
   - Tracking unquoted glob per word (line 27) falsely refuses everyday commands like `ls "$TEST_REPO/.github/workflows/"*.yml`.
   - **Fix:** Track unquoted glob per `/`-delimited segment in `_ask_words`, and add `ls <dir>/.hidden/*.txt` to S3.

### Non-blocking findings

6. **Mutant 1 and Mutant 5 test mappings are inaccurate** (`docs/plans/fix-ask-bash-path-word-spellings.md:47,51`).
   - Joining `\<newline>` first turns `.\<newline>.` into `..`, so S2's backslash-newline row stays green on Mutant 1. Under Mutant 5, `jsonpath='{.items[*].metadata.name}'` (no `,`/`..`, starts with `{`) and `awk -F'/' '{print $1}'` stay green; only `jq` and `printf 'a\n'` go red.
   - **Fix:** Align Mutant 1/5 named rows with tests that actually flip red (e.g., add a quoted `{a,b}` jsonpath/grep case to S3).

7. **Bash 3.2 `set -u` empty-array guard** (`docs/plans/fix-ask-bash-path-word-spellings.md:72`, `bin/k3dm-ask-bash:5`).
   - Iterating `"${_words[@]}"` when empty fails under bash 3.2 with `set -u`.
   - **Fix:** Note `${_words[@]+"${_words[@]}"}` or a length check in Rules.

8. **Adjacent bypass (pre-existing):** `CDPATH=.:~ cd outside` expands `~` after `:` in assignment position without matching `=`-split `~*` or `_unsafe_cd` (`bin/k3dm-ask-bash:296`). Consider checking `~` after `:` in `=`-values if in scope.

### Files changed

None (read-only review).

Claude's check of finding 8 (2026-12-20, m4): `CDPATH=.:~ cd outside` is refused by `_bare_cd` (`bin/k3dm-ask-bash:295`); not a bypass.
