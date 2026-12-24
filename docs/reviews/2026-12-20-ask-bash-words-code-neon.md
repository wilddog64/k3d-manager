# Neon code review: /ask path-word check (B1), commit `db696ff8`

**Status:** saved 2026-12-20; gemini-4-neon-high, blind, read only

**Verdict: NOT READY**

Reviewed commit `db696ff8b53a1982b81b23dce1ebf9f9720c5024` against `fix-ask-bash-path-word-spellings.md` (rev 6) on `m4-air.local` under `/bin/bash` (3.2.57) and `/opt/homebrew/bin/bash` (5.3.20) in clean `env -i` runs with local stubs in a temporary directory.

---

### Blocking Findings

#### B1. Leading `=` leaves `word_started=0`, causing comment/quote desynchronization with bash (pure printable ASCII)
- **Location:** `bin/k3dm-ask-bash#L332-L356`
- **Cause:** On `=`, lines 354–356 flush `word` only when `word_started -eq 1` and leave `word_started` unchanged. When `=` is the first character of a word (e.g. `=#"`), `word_started` remains `0`, so the immediately following `#` triggers line 332 (`#` comment skip to `\n`). In bash 3.2 and bash 5.3, `=` is an ordinary word character, so `#` is **not** a comment and `"` opens a double-quoted string. On the next line, the closing `"` for bash opens a double-quoted string for `_ask_words`, hiding subsequent unquoted backslashes, braces, and joined quotes inside `_ask_words`'s quote state.
- **Exact commands reproduced (exit 0 in both bash 3.2 and 5.3; stub ran with outside-root path):**
  - `$'echo =#"\n"; ls \\/etc/hosts #"'` → `rc=0`, ran `ls [/etc/hosts]`
  - `$'echo =#"\n"; cat "/tmp/."\x27./etc/hosts\x27 #"'` → `rc=0`, ran `cat [/tmp/../etc/hosts]`
  - `$'echo =#"\n"; ls -d {/etc/hosts,} #"'` → `rc=0`, ran `ls [-d] [/etc/hosts]`
- **Fix:** Set `word_started=1` in the `=` branch at line 354–356 (e.g. `if [[ "$word_started" -eq 1 ]]; then _words+=("$word"); fi; word=''; segment=''; word_started=1`).

#### B2. `[[:space:]]` treats `\r`, `\v`, and `\f` as word separators, desynchronizing comment and brace parsing from bash
- **Location:** `bin/k3dm-ask-bash#L357-L359`
- **Cause:** Under `LC_ALL=C`, `[[:space:]]` matches space, `\t`, `\n`, `\r` (`0x0d`), `\v` (`0x0b`), and `\f` (`0x0c`). In bash 3.2 and 5.3, only space, `\t`, and `\n` are metacharacters; `\r`, `\v`, and `\f` are ordinary word characters. Matching them resets `word_started=0` (misreading a mid-word `#` as a comment) and resets `brace_open=0` (splitting a brace group before `,` or `..`).
- **Exact commands reproduced (exit 0 in both bash 3.2 and 5.3; stub ran with `/etc/hosts`):**
  - Comment/quote desync: `$'echo a\r#"\n"; ls \\/etc/hosts #"'` (same with `\v` and `\f`) → `rc=0`, ran `ls [/etc/hosts]`
  - Single-line brace desync: `$'ls -d {a\r,/etc/hosts}'` (same with `\v` and `\f`) → `rc=0`, ran `ls [-d] [a\r] [/etc/hosts]` (passes `_tokens` too because `,` remains attached to `/etc/hosts`)
- **Fix:** Replace `[[ "$ch" == [[:space:]] ... ]]` at line 357 with an explicit check for bash's actual whitespace metacharacters: `[[ "$ch" == ' ' || "$ch" == $'\t' || "$ch" == $'\n' || ... ]]`.

#### B3. Quoted `=` is never split during scope checking, allowing split-quote sibling paths behind `--flag=PATH`
- **Location:** `bin/k3dm-ask-bash#L354-L356` and `bin/k3dm-ask-bash#L388-L413`
- **Cause:** `_ask_words` splits on `=` only when unquoted. When `=` is inside quotes and the path after `=` splits an allowed root prefix from a sibling suffix, `_tokens` sees the allowed root and relative suffix separately, while `_words` keeps `--file=<allowed>-other/...` as one word that does not start with `/`.
- **Exact commands reproduced (exit 0 in both bash 3.2 and 5.3; stub ran with outside-root path):**
  - `rg "--file=/var/log"'-other/canary' /bin/sh` → `rc=0`, ran `rg [--file=/var/log-other/canary] [/bin/sh]` (compare unquoted `rg --file="/var/log"'-other/canary' /bin/sh` → refused)
  - `rg "--file=/tmp"'-other/canary' /bin/sh` → `rc=0`, ran `rg [--file=/tmp-other/canary] [/bin/sh]`
  - Same applies to `grep "--file=$TEST_REPO"'-evil/canary' ...`, `kubectl get --filename=...`, `git --git-dir=...`.
- **Fix:** In `_check_scope_words`, also split any token containing `=` on `=` (or iterate over every suffix after each `=`) and run the `~`, `..`, and `/*` checks on each piece.

#### B4. `<<` / `<<<` skips the 3rd character on `<<` and merges adjacent words instead of splitting
- **Location:** `bin/k3dm-ask-bash#L335-L342`
- **Cause:**
  1. Line 342 sets `i=$((i + 2))` before the loop footer's `i=$((i + 1))` (line 382), advancing 3 characters even when `third != '<'` (2-character `<<`), silently skipping the character right after `<<`.
  2. Line 341 appends `<` to `word` and sets `word_started=1` instead of flushing `word` and resetting `word`, `segment`, `word_started=0`, `brace_open=0` as a bash redirection metacharacter does.
- **Exact commands reproduced (worked on parent commit, refused now in both bash 3.2 and 5.3):**
  - `ls /tmp<<<a` → parent `rc=0`; new `rc=1` (`Out of scope: '/tmp<a'`)
  - `$'ls /tmp<<EOF\nEOF'` → parent `rc=0`; new `rc=1` (`Out of scope: '/tmp<OF'`)
- **Fix:** Flush `word` if `word_started -eq 1`, reset `word=''; segment=''; word_started=0; brace_open=0`, and advance `i=$((i + 2))` only when `third == '<'` (`<<<`), else `i=$((i + 1))` (`<<`) so the loop footer lands on the first character after the operator.

#### B5. `{` is omitted from `segment`, breaking unquoted `jsonpath={.items[0]...}`, and `brace_open` never closes on `}`, breaking everyday git reflog/upstream ranges
- **Location:** `bin/k3dm-ask-bash#L346-L353`
- **Cause:**
  1. Lines 346 and 352–353 append `{` and `}` to `word` but **not** to `segment`. In `jsonpath={.items[0].metadata.name}`, `=` clears `segment`, `{` leaves `segment=''`, `.` sets `segment='.'`, and `[` triggers `segment == .*` refusal even though the segment starts with `{`, not `.`.
  2. `brace_open` is a 0/1 flag never decremented on `}`, so any closed `{...}` followed by `..` or `,` later in the same word is refused.
- **Exact commands reproduced (worked on parent commit, refused now in both bash 3.2 and 5.3):**
  - `kubectl get pods -o jsonpath={.items[0].metadata.name}` → parent `rc=0`; new `rc=1` (`Out of scope: '{.items['`)
  - `kubectl get pods -o jsonpath={.items[*].metadata.name}` → parent `rc=0`; new `rc=1` (`Out of scope: '{.items['`)
  - `git log @{u}..HEAD` / `echo @{u}..HEAD` → parent `rc=0`; new `rc=1` (`Out of scope: '@{u}..'`)
  - `git log HEAD@{1}..HEAD` / `echo HEAD@{1}..HEAD` → parent `rc=0`; new `rc=1` (`Out of scope: 'HEAD@{1}..'`)
- **Fix:**
  - Append `$ch` to `segment` in both the `{` and `}` branches.
  - Track brace nesting with an integer depth (`brace_depth` incremented on unquoted `{`, decremented on unquoted `}` when `> 0`, reset on word split, **not** reset on `=`), and refuse `,` or `..` whenever `brace_depth -gt 0`. That still catches `{/etc/hosts,{b}}`, `{a,{/etc/hosts,b}}`, and `{x=1,/etc/hosts}` while allowing `@{u}..HEAD` and `HEAD@{1}..HEAD`.

#### B6. Quadratic $O(n^2)$ runtime on large commands (100 KB times out >15 s in bash 3.2 and bash 5.3)
- **Location:** `bin/k3dm-ask-bash#L326-L333`
- **Cause:** Indexing `${src:i:1}` and `${src:i+1:1}` inside a per-byte loop rescans the string length/offset on every byte, producing quadratic scaling:
  - Parent commit on 100 KB (`echo ` + `abcd ` × 20000): **1.972 s** (`/bin/bash` 3.2), **1.997 s** (bash 5.3).
  - New commit (`/bin/bash` 3.2): 10 KB = **0.934 s**, 50 KB = **9.624 s**, 100 KB words / 100 KB single-quoted / 100 KB multiline = **TIMEOUT (>15.0 s)**; 100 KB comment = **14.270 s**.
  - New commit (bash 5.3): 10 KB = **1.097 s**, 50 KB = **12.030 s**, all four 100 KB cases = **TIMEOUT (>15.0 s)**.
- **Fix:** Process `src` in fixed-size chunks (e.g. 512–1024 bytes sliced off the front so `${chunk:j:1}` only ever indexes a small string, carrying 1-byte lookahead across chunk boundaries) or implement the same quote-aware scanner in `LC_ALL=C awk` (already used at lines 200 and 213). Either makes 100 KB run in well under 1 s.

#### B7. Multiple S1/S2 test rows have quoting typos or pass for the wrong reason, leaving 6 code paths unverified
- **Location:** `scripts/tests/bin/ask_bash_scope.bats#L329-L365`
- **Evidence (reproduced on the exact rows and verified with targeted mutants):**
  1. **Line 341 (`row 13`):** `"$(printf 'ls -d /tmp/.\\\\\n./etc/hosts')"` expands `\\\\` inside `'...'` to four backslashes, so `printf` emits **two** backslashes before `\n` (`ls -d /tmp/.\\<LF>./etc/hosts`) — not a backslash-newline continuation (`ls -d /tmp/.\<LF>./etc/hosts`). On the parent commit it exits 127 (`./etc/hosts: No such file or directory`), not 0 as the spec states ("red on the old code"). Use `$'ls -d /tmp/.\\\n./etc/hosts'` (one backslash + LF).
  2. **Lines 345–346 (`rows 17–18`):**
     - Line 345 `'cat "foo\\\\" /etc/hosts '\''"'\'' '\''"'\'''` has four backslashes (`foo\\\\`), two `'"'` tokens instead of `'"' "'"`, and bare `/etc/hosts` — so `_tokens` refuses it before `_words` is reached.
     - Line 346 `'cat "a\\"b" /etc/hosts '\''"'\'' '\''"'\'''` has `\\"` (two backslashes + `"`) instead of `\"`, creating an **unclosed quote**; it passes via line 384 (unclosed quote) and `_tokens` (`/etc/hosts`), never testing `\"`.
     - Line 347 (`$'cat "a\\"b" \\/etc/hosts \x27"\x27 #\x27'`) does cover `\"`, but there is **no** `\/etc/hosts` twin for `\\`: removing `\\` from line 374 (`M_drop_dq_backslash`) **survives all 37 S1/S2 rows**.
  3. **Line 353 (`row 25`):** `$"cat <<X\n'\nX"` uses `$"..."` instead of `$'...'`, producing literal `\n` with no newlines (`cat <<X\n'\nX`), which contains `\` and passes even without `'` handling in line 338.
  4. **Line 352 (`row 24`):** `$'cat <<X\n"\nX\ncat /etc/hosts #"'` contains `"`, `#`, and bare `/etc/hosts`. Removing `*'"'*` from line 338 (`M_drop_heredoc_dquote`) **survives all 37 S1/S2 rows**.
  5. **Line 336 (`row 08`):** `'ls -d $"/etc/hosts"'` contains bare `/etc/hosts`, which `_tokens` already refuses. Removing `$next == '"'` from line 331 (`M_drop_dollar_dquote`) **survives all 37 S1/S2 rows**. (Needs a row with an allowed inner path, e.g. `'ls -d $"/tmp/x"'`.)
  6. **Lines 360 & 365 (`rows 32 & 37`):** Both `'ls -d {/etc/hosts,{b}}'` and `'ls -d {a,{/etc/hosts,b}}'` hit the outer `,` *before* reaching the nested `{` or `}`. Resetting `brace_open=0` on `}` (`M_reset_brace_on_rbrace`) or toggling `brace_open` on nested `{` (`M_toggle_brace_on_lbrace`) **both survive all 37 S1/S2 rows**. (Needs a row where the nested brace precedes the comma, e.g. `'ls -d {{b},/etc/hosts}'`.)
  7. **Line 351 (brace `..` rule):** There is **no** `{a..b}` sequence brace-expansion row anywhere in S1/S2, so deleting line 351 survives all 37 rows.
- **Fix:** Fix lines 341, 345, 346, and 353; add a `\\` double-quote escape row with `\/etc/hosts` (`$'cat "foo\\\\" \\/etc/hosts \x27"\x27 #\x27'`), a heredoc row containing only `"` (`$'cat <<X\n"\nX'`), a `$"..."` row with an allowed inner path (`'ls -d $"/tmp/x"'`), a nested-brace-before-comma row (`'ls -d {{b},/etc/hosts}'`), and a `{..}` sequence row (`'ls -d {a..b}'`).

---

### Non-Blocking Findings

1. **Row 14 (`ask_bash_scope.bats:342`, `"ls -d /tmp'/'.[.]/etc/hosts"`) passes via `_tokens` on bare `/`.** `_tokens` splits quotes to spaces and refuses standalone `/` even on the parent commit (`old=1('/')`). Rows 15–16 (`lines 343–344`) do catch mutant 10 properly (`old=0`), so the coverage exists, but Row 14 itself is redundant with `_tokens`.
2. **S1/S2 log check does not reset or count lines per iteration (`ask_bash_scope.bats:371`).** `[ "$(awk -F '\t' 'END {print $2}' "$f")" = out-of-scope ]` reads the last line of a cumulative log file without truncating `$f` or checking that the line count increased; a row that failed without logging would reuse the previous row's log line. Truncate `: > "$f"` at the start of each iteration.
3. **S3 omits the R1 seal-status row named in the spec (`ask_bash_scope.bats:379-394`) and skips the marker assertion for `{ cat ...; }`.** Line 398–400 checks `[ -e "$TEST_ROOT/ran" ]` only for `kubectl*|cat*|ls*`, missing `{ cat '$TEST_REPO/file'; }` (line 392) even though `cat` is stubbed and writes `$TEST_ROOT/ran`. Also note that `ls $TEST_REPO/*.txt` and `ls $TEST_REPO/.hidden/*.txt` work via the `ls` stub without creating `.hidden/a.txt` (acceptable, though creating `.hidden/a.txt` would exercise real globbing too). Add `{*` to the `case` pattern and include the R1 seal-status command in S3 (or note R1 covers it).
4. **Dead branch at `bin/k3dm-ask-bash#L375`.** Inside the double-quote escape branch (`next` is one of `\`, `"`, `$`, `` ` ``, `\n`), `if [[ "$next" == '/' ]]` can never be true; simplify to `segment+="$next"`.

---

### Checklist Summary (Questions 1–6)

1. **Any command parent refused now allowed?** For `-c '<cmd>'` invocations, **no**: `_tokens` is built identically and passed through `_check_scope_words` with identical rules (verified no glob/splitting loss from `${_tokens[@]+"${_tokens[@]}"}` on `ls /*`, `ls /etc/*`). One minor edge case outside `-c`: invoking `bin/k3dm-ask-bash` with **0 arguments** crashed with `_tokens[@]: unbound variable` (`rc=1`) under `/bin/bash` 3.2 on the parent commit and now exits `0` (matching bash 5 on the parent commit).
2. **Disguised outside-root paths still passing?** **Yes** — B1 (`echo =#"\n"; ls \/etc/hosts #"` and joined-quote/brace variants), B2 (`\r`, `\v`, `\f` before `#` or inside `{a\r,/etc/hosts}`), and B3 (`rg "--file=/var/log"'-other/canary' /bin/sh`).
3. **Reader out of step with bash 3.2 or bash 5?** **Yes** (same in both 3.2 and 5.3) — leading `=` leaving `word_started=0` (B1), `\r`/`\v`/`\f` treated as metacharacters (B2), `<<` advancing 3 chars and `<<`/`<<<` not flushing words (B4), `{`/`}` omitted from `segment` and `brace_open` not tracking depth (B5). No bash 3.2 vs 5.3 behavioral divergence was observed in `_ask_words` itself; UTF-8 non-ASCII input (`echo '測試中文路徑'`, `echo 測試中文`, NBSP) behaved cleanly under `LC_ALL=C` in both shells.
4. **Everyday read-only commands refused now (beyond spec's accepted `cat <<'EOF'` / `awk -F'/'`)?** **Yes** — `git log @{u}..HEAD`, `git log HEAD@{1}..HEAD`, `kubectl get pods -o jsonpath={.items[0].metadata.name}`, `kubectl get pods -o jsonpath={.items[*].metadata.name}` (B5), `ls /tmp<<<a` and `ls /tmp<<EOF\nEOF` (B4), and multi-command scripts combining an unquoted heredoc with any quoted command elsewhere like `$'cat <<EOF\nhello\nEOF\necho "done"'` (consequence of whole-`$src` scan on line 338, per rev 6 spec wording).
5. **Errors, endless loops, or slow cases (empty, 100 KB, multi-line, `set -euo pipefail`, bash 3.2)?** No `set -euo pipefail` errors or endless loops on empty (`-c ""`, `-c "   "`, no args), trailing specials (`"abc\`, `cat <<`, `echo $`, `echo {.`), or multi-line inputs, **but 100 KB commands hit quadratic $O(n^2)$ runtime and time out (>15 s) in both bash 3.2 and bash 5.3** (B6).
6. **Do S1/S2 and S3 prove what their rows say?** **No** — see B7 (rows 13, 17, 18, 24, 25, 08, 32, 37, and missing `{..}` sequence row) and Non-blocking #1–#3.

---

### Completion Report

- **Files modified:** None (read-only code review; `git status --short` is clean; temporary test directories in `/tmp` removed).
- **Shellcheck output on reviewed `bin/k3dm-ask-bash` (`db696ff8b53a1982b81b23dce1ebf9f9720c5024`):**
  ```text
  shellcheck -S warning "$tdir/new-ask-bash"
  (exit 0, no warnings)
  ```
- **Clean `env -i` probe output summary (selected key reproductions, both `/bin/bash` 3.2.57 and `/opt/homebrew/bin/bash` 5.3.20):**
  ```text
  bash new leading =# comment desync   rc=0 out==#  RAN:.../stubbin/ls [/etc/hosts]
  bash new CR # comment desync         rc=0 out=a #  RAN:.../stubbin/ls [/etc/hosts]
  bash new VT # comment desync         rc=0 out=a #  RAN:.../stubbin/ls [/etc/hosts]
  bash new FF # comment desync         rc=0 out=a #  RAN:.../stubbin/ls [/etc/hosts]
  bash new CR brace desync             rc=0 out=RAN:.../stubbin/ls [-d] [a ] [/etc/hosts]
  bash new leading =# + joined quote   rc=0 out==#  RAN:.../stubbin/cat [/tmp/../etc/hosts]
  bash new leading =# + brace          rc=0 out==#  RAN:.../stubbin/ls [-d] [/etc/hosts]
  bash quoted = /var/log-other         rc=0 out=RAN:.../stubbin/rg [--file=/var/log-other/canary] [/bin/sh]
  bash old git log @{u}..HEAD          rc=0 / new rc=1 (Out of scope: '@{u}..')
  bash old unquoted jsonpath [0]       rc=0 / new rc=1 (Out of scope: '{.items[')
  bash old ls /tmp<<<a (no space)      rc=0 / new rc=1 (Out of scope: '/tmp<a')
  /bin/bash 10KB=0.934s, 50KB=9.624s, 100KB words/single-quoted/multiline=TIMEOUT(>15.0s), 100KB comment=14.270s
  /opt/homebrew/bin/bash 10KB=1.097s, 50KB=12.030s, all 100KB cases=TIMEOUT(>15.0s)
  old-ask-bash 100KB: /bin/bash=1.972s, /opt/homebrew/bin/bash=1.997s
  Mutants surviving all 37 S1/S2 rows: M_drop_dollar_dquote, M_drop_dq_backslash, M_drop_heredoc_dquote, M_reset_brace_on_rbrace, M_toggle_brace_on_lbrace
  ```
- **Credentials / secrets check:** No file was modified; no credentials, tokens, or secrets appear in any output or file.
- **Test integrity:** No test was deleted, modified, or weakened.

