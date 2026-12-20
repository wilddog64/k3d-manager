# Neon review: B1 /ask path-word spellings spec rev 1 (2026-12-20)

**Verdict: NOT READY**

### Blocking findings

1. **Contradicts existing test `M2`** ([fix-ask-bash-path-word-spellings.md:31,72](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/docs/plans/fix-ask-bash-path-word-spellings.md#L31-L72), [ask_bash_scope.bats:183](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/scripts/tests/bin/ask_bash_scope.bats#L183)): `M2` asserts `ask_bash_sandboxed -c "$TEST_REPO/hel''per"` exits 0. Rule 3 (interior quotes in a path word) refuses it with `Out of scope`, while `What NOT to do` forbids editing existing tests.
   - *Fix:* Explicitly update `M2` (e.g., test quoted non-path command names or narrow the quote rule) and allow that edit in `Files`/`What NOT to do`.

2. **S2 row 4 stays green pre-fix and on Mutant 3** ([fix-ask-bash-path-word-spellings.md:41,49](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/docs/plans/fix-ask-bash-path-word-spellings.md#L41-L49), [k3dm-ask-bash:320-328](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/bin/k3dm-ask-bash#L320-L328)): `cat "/tmp/a"'/../etc/hosts'` is already refused by the existing scope loop (`Out of scope: '/../etc/hosts'`), so removing the quote rule leaves S2 row 4 green. Also, S2 omits assertions; `cat /tmp/.\./x` and `ls /tmp/{a..c}` exit 1 on missing files even if allowed.
   - *Fix:* Replace S2 row 4 with a split-dot spelling that passes pre-fix (e.g., `cat "/tmp/."'.'"/etc/hosts"`), and require S2 to assert `Out of scope` and stub non-execution.

3. **Refuses everyday `/ask` commands, including the spec's own `jq` workaround** ([fix-ask-bash-path-word-spellings.md:26-36](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/docs/plans/fix-ask-bash-path-word-spellings.md#L26-L36)): Because Rule 1 does not split on `=` and Rule 3 forbids interior quotes in any `/` word, it refuses `jq '.metadata.annotations["kubernetes.io/foo"]'` (the recommended workaround), `kubectl get pods --selector='app.kubernetes.io/name=vault'`, `kubectl get pods -o jsonpath='{.metadata.namespace}/{.metadata.name}'`, and `awk -F'/' '{print $1}'`.
   - *Fix:* Split on `=` in Rule 1 (matching `:320`), refine the quote rule so outer-quoted `jq` filters or `flag='...'` values work, and add them to S3.

4. **Path-hiding spellings still bypass the check** ([fix-ask-bash-path-word-spellings.md:26-31](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/docs/plans/fix-ask-bash-path-word-spellings.md#L26-L31)):
   - *Rule 2 (requires `/`) misses:* `ls -d {~,~}` (brace+tilde expands to `$HOME`, exits 0) and `ls -d .\$'\n'./<dir>` (Rule 1 splits on `\n` into `.\` without `/` and `./<dir>`; bash strips `\`+newline into `../<dir>`, exits 0).
   - *Rule 3 misses:* glob dot-dot `ls -d /tmp/.[.]/etc/hosts` or `/tmp/.?/etc/hosts` (no `\`, `{...}`, or quotes; exits 0).
   - *Fix:* Collapse `\`+newline before splitting (like `:184`), apply the check to words with `~` or `.` (not only `/`), and either reject glob metacharacters (`[`, `?`) in `.` segments or explicitly document them as an accepted text-layer limit.

### Non-blocking findings

5. **Bash 3.2 substring hazard** ([fix-ask-bash-path-word-spellings.md:31](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/docs/plans/fix-ask-bash-path-word-spellings.md#L31), [k3dm-ask-bash:5](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/bin/k3dm-ask-bash#L5)): `${word:1:${#word}-2}` (or `${word:1:-1}`) aborts under `/bin/bash` 3.2 `set -e` (`substring expression < 0`) on a 1-char path word `/`.
   - *Fix:* Specify `(( ${#word} > 2 ))` or `${word#?}` / `${_mid%?}` stripping.

6. **Spec typos and worker ambiguities** ([fix-ask-bash-path-word-spellings.md:18,40-42](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-b1-askbash-neon/docs/plans/fix-ask-bash-path-word-spellings.md#L18-L42)): Line 18 cites `bin/k3dm-ask-bash:1002-1020` instead of `scripts/tests/bin/ask_bash_scope.bats:1002-1020`. S1 requires marker stubs for `ls` and `kubectl` without noting `setup_kubectl_stub` lacks one. S3 says "the stub ran" for real `cat`/`awk`/`printf` and uses `/tmp/s3-file` outside `$TEST_ROOT`.
   - *Fix:* Fix the citation, specify local marker stubs in S1, and clarify S3 file cleanup and assertions.

**Files changed:** none (read-only review).
