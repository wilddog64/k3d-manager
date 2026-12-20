# Neon review (blind, 2026-12-20)

**Verdict: NOT READY**

Reviewed [adversary-checks-agent-config-files.md] against `~/src/gitrepo/personal/adversary-checks` (`main`) and [adversary-checks-model-files.md].

---

### Blocking

1. **Pagination is impossible under the Change 1 allowlist** — [adversary-checks-agent-config-files.md:41-45], [L21], [L97]
   - Change 1 matches the five paths "as a whole" without `&page=<n>`, and the fixed argv (`gh api -X GET <path>`) omits `--paginate`. With 135 repos (>100), page 2 cannot be fetched, and Test 8 cannot be built as specified.
   - **Fix:** Allow `&page=<positive int>` (`[1-9][0-9]*`) on `user/repos?affiliation=owner&per_page=100` and `repos/<o>/<r>/branches?per_page=100` (explicit pagination loop, stopping only on an empty page or `< 100` items; never `--paginate`, which concatenates JSON arrays unless `--slurp` is added). Also require `owner.login == "wilddog64"` on every returned repo (else `error`).

2. **Parent-directory symlinks and git submodules bypass the path check** — [adversary-checks-agent-config-files.md:47-52], [L58-60]
   - **Parent symlinks:** A symlink at `.claude`, `.claude/hooks`, `.vscode`, `.gemini`, `.codex`, `.cursor`, `.devcontainer`, `.github`, or `.github/workflows` pointing to another folder (e.g., `docs/x/settings.json`) does not match any leaf pattern in Change 3, and on the Mac `followlinks=False` skips it completely. Also, in GitHub's Git Trees API, symlinks have `type == "blob"` and `mode == "120000"`; checking only `type` misses them.
   - **Submodules (`mode == "160000"`, `type == "commit"`):** `git/trees?recursive=1` never recurses into submodules. A submodule planted at `.claude`, `.vscode`, or any subdirectory can carry arbitrary agent files and stays invisible on GitHub.
   - **Fix:** (a) Explicitly flag any symlink (`mode == "120000"` on GitHub; `is_symlink()` on Mac) at any listed path *or any directory prefix of a listed path* (`.claude`, `.claude/hooks`, `.claude/commands`, `.claude/agents`, `.claude/skills`, `.vscode`, `.gemini`, `.codex`, `.cursor`, `.devcontainer`, `.github`, `.github/workflows`). (b) Flag any gitlink (`mode == "160000"` / `type == "commit"`) either as a finding or as `error` (unreadable), and add tests for both.

3. **Global per-blob allowlist enables cross-repository replay of auto-run configs** — [adversary-checks-agent-config-files.md:61-62]
   - "A known file is known in every repository." A legitimate `.claude/settings.json` (running a repo-local hook script like `scripts/hook.sh`), `.vscode/tasks.json` (`runOn: folderOpen` running `./scripts/build.sh`), or `.envrc` (`PATH_add bin`) from repo A can be copied verbatim into repo B alongside a malicious `scripts/hook.sh` or `bin/git` (neither is in Change 3's path list). The check passes with exit 0.
   - **Fix (smallest):** Add a required `repos = [...]` list (validated against `[[repository]]` names, no wildcard) to every `[[file]]` entry in `known-agent-files.toml` (only 32 entries). A blob is known only when `(repo, path, blob)` matches. Define how local Mac checkouts map to a repo name (e.g., `origin` remote `wilddog64/<repo>`, falling back to finding `unknown-repository` if unmapped). Add a test where a known file is planted in an unlisted repo -> finding.

4. **Contradiction on `findings` vs `error` exit-code precedence** — [adversary-checks-agent-config-files.md:65-67], [L98]
   - Change 6 sentence 1 says "any finding: `findings`, exit 1", while sentence 2 and Test 9 say an unreadable repo / truncated tree returns `error`, exit 2, with other findings still listed. Compare `model-files` (where `findings` beats `error`). A worker will easily invert this and fail Test 9 (or hide findings on error).
   - **Fix:** State the precedence explicitly in Change 6: `error` (exit 2) if any read failed or tree was truncated, else `findings` (exit 1) if any finding, else `pass` (exit 0); always list all findings and print the advice text (Change 7) whenever findings are non-empty, even on exit 2.

5. **Unspecified `<r>` regex and `$` newline pitfall in `github_read.py`** — [adversary-checks-agent-config-files.md:41-45]
   - `<r>` has no character class in the spec. If implemented as `[^/]+`, a crafted repo name with `?`, `#`, `%`, `@`, or `:` (`gh api` expands `:owner`/`:repo` placeholders) can alter the API request. Also Python's `re` `$` matches before a trailing `\n`.
   - **Fix:** Pin `<r>` to `[A-Za-z0-9._-]+` (rejecting `.` and `..`), `<40 hex>` to `[0-9a-f]{40}` (lowercase ASCII), match with `re.fullmatch(..., re.ASCII)` using `\Z` (no `$`), pass `--` before `<path>` in `gh api -X GET -- <path>`, and run `gh` with `cwd="/"` (never inside a scanned repo) and a fixed minimal `PATH` (e.g., `/usr/bin:/bin`).

6. **Hostile file paths and branch names have no sanitization rule** — [adversary-checks-agent-config-files.md:63-64], [L104]
   - Change 5 prints and stores `branch` and `path`, and Test 15 asserts that a hostile branch name with escape sequences and a token shape does not appear in output or the result file — yet Change 5 gives no sanitization rule at all, and Test 15 omits hostile **file paths** (e.g., `.claude/hooks/\x1b[31mghp_...\x07.sh`).
   - **Fix:** Specify exact sanitization in Change 5 for `repo`, `branch`, and `path` before printing or writing JSON: replace ASCII/C1 control characters (`< 0x20`, `0x7f`–`0x9f`) and strip ANSI escape sequences, and redact token-shaped substrings (or replace any non-`[A-Za-z0-9._/-]` branch name with a sanitized/redacted placeholder). Extend Test 15 to cover a hostile file path too.

7. **Unreadable local directories/files can silently end as `pass`** — [adversary-checks-agent-config-files.md:50-52], [L98], [L102]
   - Python's `os.walk` silently ignores `OSError`/`PermissionError` unless `onerror` is set, and no test covers `chmod 000` on a local checkout, directory, or file (nor a missing `~/src/gitrepo`).
   - **Fix:** Require an `onerror` callback that records an unreadable error (`outcome = "error"`, exit 2), open local files with `O_RDONLY | O_NOFOLLOW` + `S_ISREG` check (preventing hangs on FIFOs/devices) + chunked hashing (preventing OOM on huge files), and add a test in Test 9 or Test 13 for an unreadable local directory/file.

---

### Should

1. **Missing auto-executed agent/editor config paths** — [adversary-checks-agent-config-files.md:58-60]
   - Missing from Change 3: `.vscode/mcp.json` (VS Code MCP server commands), `*.code-workspace` (can carry `tasks` with `runOn: folderOpen` and `settings`), `.windsurf/` (only `.windsurfrules` is listed), and `.claude/plugins/` + `.claude-plugin/` (Claude Code project plugins/hooks).
   - **Fix:** Add these four patterns to Change 3 (and Test 4).

2. **Linked worktrees outside `~/src/gitrepo` and depth-limit ambiguity** — [adversary-checks-agent-config-files.md:50-52], [L93], [L102]
   - "at most five levels deep" is ambiguous: is it 5 levels below `~/src/gitrepo` to find `.git` (dir or file), or 5 levels total to files? If total, a checkout at `~/src/gitrepo/personal/repo` (depth 2) cannot reach a file 4 folders deep inside it (Test 4). Also, `k3d-manager` linked worktrees live under `~/.local/share/k3d-manager/worktrees/`, not `~/src/gitrepo`, and nested checkouts inside a repo aren't addressed (stop at `.git` vs descend).
   - **Fix:** Clarify that "five levels" is the search depth under `~/src/gitrepo` to discover checkouts (`.git` dir or `.git` file), while inside each checkout all depths are walked (and nested `.git` checkouts are also scanned without double-reporting). Document worktrees outside `~/src/gitrepo` in `Limits` (or add `~/.local/share/k3d-manager/worktrees` as a second root).

3. **Deduplication and bounds on `commits/<sha>` and `git/blobs/<sha>` calls** — [adversary-checks-agent-config-files.md:47-55], [L105]
   - Change 2 deduplicates trees per commit, but does not say to deduplicate `commits/<sha>` per commit or workflow `git/blobs/<sha>` per blob SHA. Without blob deduplication, a repo with 50 branches and 5 workflows makes 250 blob calls instead of 5. Also, `git/blobs` returns base64-encoded JSON; a huge workflow blob has no size cap.
   - **Fix:** Deduplicate `commits/<sha>` by commit SHA and workflow `git/blobs/<sha>` by blob SHA (asserted in Test 16), specify base64 decoding (`encoding == "base64"`, else error), and cap workflow blob size (e.g., >1 MiB -> error).

4. **Scope of the five worm traces on Mac vs GitHub, and Unicode normalization** — [adversary-checks-agent-config-files.md:53-60]
   - It is unclear whether `.github/setup.js` and workflow `deploy-pipeline-action` are also checked in local Mac checkouts (they should be), whether `~/.cheopis` is checked with `lexists` (catching a symlink or file, not just a folder), and whether `.github/workflows/` checks all files (`.yml`/`.yaml`).
   - On macOS, paths with non-ASCII directory names come back as NFD from `os.walk` while GitHub returns NFC.
   - **Fix:** Explicitly state which worm traces run on GitHub vs Mac (`.github/setup.js` and `.github/workflows/*` on both; `~/.cheopis` via `os.path.lexists` on Mac; description and newest commit message on GitHub). Normalize paths with `unicodedata.normalize("NFC", path).casefold()` before matching.

5. **Edge cases in Tests 7, 11, 12, 19 and missing CLI flag-combination test** — [adversary-checks-agent-config-files.md:89-109], [L146-157]
   - **Test 7:** Clarify whether an archived repo that is *not* in `known-agent-files.toml` is skipped or flagged `unknown-repository` (and what an empty repo with 0 branches does).
   - **Test 11 & N3 mutant:** If `github_read.py` hardcodes `-X GET` with no `method` parameter, Test 11 cannot pass a bad method, and a mutant changing `-X GET` to `-X POST` wouldn't be caught unless fake `gh` asserts the exact argv `["api", "-X", "GET", "--", <path>]`. Add that assertion to fake `gh` and clarify how `github_read.py` accepts a test `gh_bin` and `timeout` override (so Test 9 doesn't sleep 60 s, and `tests/fakes/gh` reads fixtures from `$HOME` since Test 12 strips extra env vars).
   - **Test 19 (`--local-only`):** Specify its exit code when local checkouts are clean (0) vs when `~/src/gitrepo` is empty/missing (2), and clarify why Test 19 is in N2 (`github_checked: false` recorded in result JSON).
   - **CLI flags:** Add a test (like `model-files` Test 17) rejecting invalid flag combinations (`--local-only` on other checks; `--target`/`--all`/`--server`/`--vantage`/`--file`/`--show-template` on `agent-files`).

---

### Nit

1. **Tags and non-branch refs** — [adversary-checks-agent-config-files.md:74-81]
   - Branches are scanned, not tags (or older commits behind the branch tip). Add "tags and non-branch refs are not checked" to `Limits`.
2. **Empty `known-agent-files.toml` bootstrap** — [adversary-checks-agent-config-files.md:61-62], [L137]
   - Since Luna leaves `known-agent-files.toml` empty for Claude to fill, state explicitly that an empty file (no `[[file]]` or `[[repository]]` rows) is valid under the strict parser (while unknown top-level keys are still rejected with exit 2).

---

### Summary against the 6 review questions

- **Q1 (planted file unreported):** Yes — parent-dir symlinks, submodules (`160000`), missing paths (`.vscode/mcp.json`, `*.code-workspace`, `.windsurf/`, `.claude/plugins/`), page 2+ repos/branches (blocked by allowlist), local worktrees outside `~/src/gitrepo`, and tags.
- **Q2 (write call / hostile name):** `-X GET` prevents writes if `--` is added and fake `gh` asserts exact argv, but `<r>` has no regex yet (must be `[A-Za-z0-9._-]+`, `\Z` not `$`, `cwd="/"`). Hostile branch names cannot affect API calls because only commit SHAs are interpolated.
- **Q3 (unread ends as `pass`):** Yes — `os.walk` silently ignores unreadable local dirs without `onerror`, Change 6 conflicts with Test 9 on `findings` vs `error` precedence, and `--local-only` with missing/empty `~/src/gitrepo` is unspecified.
- **Q4 (token/content/escape leak):** Yes — hostile file paths and branch names have no sanitization rule in Change 5, and Test 15 omits hostile file paths.
- **Q5 (cross-repo known file):** Yes, real bypass via repo-local script execution; smallest fix is a required `repos = [...]` list per `[[file]]` entry.
- **Q6 (tests & mutants):** Test 8 is unbuildable under Change 1; Test 9 contradicts Change 6 and needs a configurable timeout; Test 11 needs argv verification in fake `gh`; Test 12 requires fake `gh` to read fixtures via `$HOME`; Test 13's 6th-level depth and Test 19's exit code are ambiguous; unreadable local dir and wrong CLI flags have no tests.

**Changed files:** none (read-only review; no files edited, no tests or network commands run).
