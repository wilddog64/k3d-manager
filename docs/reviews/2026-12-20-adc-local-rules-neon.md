# Neon's blind review: agent files on our own Macs, two rules (rev 1)

**Date:** 2026-12-20, `gemini-4-neon-medium`, dispatch `review-adc-local-rules-neon`
**Outcome:** all seven findings folded into rev 2

**Verdict:** READY WITH FIXES

### Findings

#### Blocking

1. **Change 1 path check misses root `.claude/settings.local.json`**
   - **Location:** `adversary-checks-agent-files-local-rules.md#L41-L42` vs `agent_files.py#L293-L295`
   - **Issue:** In `_scan_checkout`, `classification_path` is `(outer_path / child_relative).as_posix()`, which never has a leading `/` (at the checkout root it is `".claude/settings.local.json"`). The spec says `is or ends in /.claude/settings.local.json`, which literally never matches the checkout root and breaks M1 and `test_29_ordinary_local_settings`.
   - **Smallest fix:** Change to: `is ".claude/settings.local.json" or ends in "/.claude/settings.local.json"`.

2. **Change 1 `allow` filter lets wildcard / allow-everything entries pass**
   - **Location:** `adversary-checks-agent-files-local-rules.md#L50-L54`, `adversary-checks-agent-files-local-rules.md#L94`
   - **Issue:** Four entry forms bypass the rule despite allowing everything (violating LQ1 and N1):
     - **Bare `mcp__` and server-wide `mcp__<server>`:** "begin with `mcp__`" accepts `mcp__` itself and `mcp__github` (which approves *all* tools on that MCP server), not just a single tool `mcp__<server>__<tool>`.
     - **Empty or whitespace-only arguments:** `Bash()`, `Bash( )`, `Write()`, `WebFetch()` contain no `*`, so they pass the star rule.
     - **Non-star glob wildcards:** `?` is not in `{*, :, /, ., ~, whitespace}`, so `Bash(?*)`, `Write(/?*)`, and `Edit(~/?*)` match every non-empty command or path and pass.
     - **`WebFetch(domain:*)` (and `WebFetch(http:*)` / `WebFetch(https:*)`):** `domain:*` is Claude Code's documented wildcard for all hosts; because it contains letters, it passes even though it allows connecting anywhere.
   - **Smallest fix:**
     - Require bare `mcp__` entries to match `mcp__[A-Za-z0-9_-]+__[A-Za-z0-9_-]+` (server and tool both present).
     - Reject empty/whitespace-only `<argument>` and any control character (`\x00-\x1f`, `\x7f`) in `<argument>`.
     - Add `?` to the wildcard-only character set, and for `WebFetch` (or after stripping a `domain:` / `http:` / `https:` / `url:` prefix) reject arguments whose remainder consists only of wildcard characters while holding `*` or `?`.
     - Add `mcp__`, `mcp__srv`, `Bash()`, `Bash( )`, `Bash(?*)`, `Write(/?*)`, and `WebFetch(domain:*)` to `test_30_settings_that_can_do_more`.

3. **Change 1 checks `not repository.startswith("local:")` instead of `repository in known.repositories`**
   - **Location:** `adversary-checks-agent-files-local-rules.md#L42`, `agent_files.py#L155-L158`
   - **Issue:** A checkout whose `.git/config` names an unlisted `wilddog64/<unknown>` remote has a `checkout_name` that does not start with `local:`. Under `--local-only` (where `unknown-repository` is not checked) or without a `[[repository]]` row, Change 1 silently accepts its `.claude/settings.local.json`, unlike `_known()`, which requires `repository in known.repositories`.
   - **Smallest fix:** Require `repository in known.repositories` in Change 1 (which also excludes `local:*`, since `load_known` forbids `:` in repository names). Pass `self.known(...)` in `test_29`–`test_31` and add an unknown-repository checkout case to `test_31`.

4. **Change 3 can break landed `test_13_unreadable_places` and `test_26_levels`, and double-check `~/src/gitrepo` as `local:.`**
   - **Location:** `adversary-checks-agent-files-local-rules.md#L69-L74`, `agent_files.py#L251-L279`, `test_agent_files.py#L553-L563`, `test_agent_files.py#L604-L625`
   - **Issue:**
     - `test_13` (`chmod 0` on a checkout) and `test_26` (`chmod 0` at depth 5) both assert the exact list of `Incomplete` entries (`[("unreadable", "unreadable-folder")]` and `[("a/b/c/d/e", "unreadable-folder")]`). If Change 3 probes `.envrc` in a visited folder before `os.listdir(folder)` succeeds, it adds a second `Incomplete` entry and fails both landed tests.
     - `_discover_checkouts` visits `base` (`~/src/gitrepo`) at `depth == 0`, where `folder.relative_to(base).as_posix()` is `"."`. Checking `~/src/gitrepo` explicitly *and* checking every non-checkout folder in `_discover_checkouts` risks either double-checking `~/src/gitrepo/.envrc` or naming it `local:.`.
   - **Smallest fix:** Specify in Change 3 that: (a) `.envrc` in a folder visited by `_discover_checkouts` is checked only after `os.listdir(folder)` succeeds; (b) `depth == 0` (`base`) uses name `local:~/src/gitrepo` (never `local:.`) and is checked once; and (c) `~` and `~/src` are checked even if `~/src/gitrepo` is missing or empty.

#### Should

5. **Change 2 link helper should enforce path/repo eligibility and define TOCTOU/hash-race outcomes**
   - **Location:** `adversary-checks-agent-files-local-rules.md#L61-L67`, `agent_files.py#L155-L158`
   - **Issue:** If `KnownFiles` is constructed directly (as in `test_35`), `_scan_checkout` would still open the target of a `.claude` link (and even accept it if it pointed to a regular file) or accept a link for an unlisted repository unless the link helper checks `is_agent_path(classification_path) and not _is_setup(classification_path) and not _is_workflow(classification_path)` and (for non-`local:` repos) `repository in known.repositories` before matching `known.links`. Also, the spec should explicitly state that if the second `readlink` differs/fails or the file size changes mid-hash, the result is finding `link` (never pass).
   - **Smallest fix:** Add those two guards before matching `known.links` and state that a changed/failed second `readlink` or mid-read size change emits finding `link`.

6. **`test_30_settings_that_can_do_more` omits JSON value-type mutants and `Infinity`**
   - **Location:** `adversary-checks-agent-files-local-rules.md#L94`
   - **Issue:** `test_30` does not cover `Infinity`/`-Infinity`, non-string `outputStyle`, non-list or non-string-item `disabledMcpjsonServers`, non-object `permissions`, or non-list/non-string-item `deny`/`ask`. Mutants dropping those type checks would stay green.
   - **Smallest fix:** Add one case each to `test_30`.

7. **Avoid `sys.addaudithook` in `test_34_unapproved_target_is_not_opened`**
   - **Location:** `adversary-checks-agent-files-local-rules.md#L98`
   - **Issue:** `sys.addaudithook` cannot be removed once registered and remains active for subsequent tests in the same process.
   - **Smallest fix:** Specify `unittest.mock.patch("os.open", wraps=os.open)` instead of an audit hook.

---

### Answers to Review Questions

1. **Bypassing Change 1:** Top-level and `permissions` key allowlists plus `object_pairs_hook` duplicate rejection and `parse_constant` cover unknown/dangerous keys, repeated keys, and Unicode-escaped duplicate keys. The gaps are in `allow` entry parsing (Finding 2: `mcp__`, `mcp__<server>`, `Bash()`, `Bash(?*)`, `WebFetch(domain:*)`), the `not local:` scope check (Finding 3), and the leading-slash path typo (Finding 1).
2. **Change 2 link safety:** With `O_RDONLY | O_NONBLOCK`, `S_ISREG` check, chunked hashing, and second `readlink`, a changed target/content or non-regular target cannot pass. Add the pre-match path/repository guards and explicit second-`readlink` failure handling (Finding 5).
3. **Change 3 `direnv` coverage:** Covers `~`, `~/src`, `~/src/gitrepo`, and non-checkout folders up to depth 5 without entering symlinked folders (root-owned `/Users/.envrc` and `/.envrc` and per-user `~/.config/direnv/direnvrc` are outside scope, consistent with the parent spec's Limits). Fix the `depth == 0` naming and `chmod 0` interaction with `_discover_checkouts` (Finding 4).
4. **Tests & landed tests:** New tests 29–37 are buildable with existing helpers in `tests/test_agent_files.py` (with `test_35` constructing `KnownFiles` directly for `.claude`). Landed `test_13` and `test_26` will break unless Change 3 checks `.envrc` only after `os.listdir` succeeds (Finding 4); `test_30` needs the extra cases in Findings 2 and 6 to catch all mutants.
5. **Remaining operator policy choices:** None. LQ1 and LQ2 already decide the two policy questions; the gaps above are spec defects in enforcing those decisions.
