# Neon review of rev 2 (blind, 2026-12-20)

**Verdict: READY WITH FIXES**

Rev 2 is well-structured—the read-only `gh` boundary (`-X GET --`, strict `re.fullmatch`, `cwd="/"`, minimal env), per-repository scoping in `known-agent-files.toml`, NFC + `casefold` comparison, and the 24-test plan address the main risks. Three blocking issues remain before dispatch: linked worktrees have no `.git/config`, `remote "origin"` URL parsing / repo naming is unspecified (allowing third-party clones to inherit approved files), and skipping known archived repos creates a 1-call bypass.

---

### Blocking

1. **Linked worktrees (and submodules) have no `.git/config`** — [adversary-checks-agent-config-files.md], [L134]
   - Change 2 includes linked worktrees ("a `.git` folder or file") and says the repo name comes from `remote "origin"` in "the checkout's own config file", falling back to `local:<folder>`. In a linked worktree (and an initialized submodule), `.git` is a regular file containing `gitdir: <path>`, not a directory; `config` lives in `<commondir>/config`. Opening `.git/config` either raises `ENOTDIR` (tripping Change 6's exit-2 unreadable rule) or falls back to `local:<folder>` and causes false findings on every known file in a linked worktree.
   - **Fix:** Specify `.git`-file resolution in Change 2: open `.git` with `O_NOFOLLOW | O_NONBLOCK` (`S_ISREG`, size-capped), parse `gitdir:`, resolve relative to the checkout, require the target (and `<gitdir>/commondir` if present) to stay inside `~/src/gitrepo` (otherwise fall back to `local:<relpath>` without error), and read `<commondir>/config` (or `<gitdir>/config`) safely.

2. **Unspecified `remote "origin"` parsing and repository name format allows third-party clones to match approved files** — [adversary-checks-agent-config-files.md], [L88-L90]
   - Neither Change 2 nor Change 4 defines whether `[[repository]] name` is `<r>` or `wilddog64/<r>`, how `origin` URLs (HTTPS, `git@github.com:`, SSH host aliases like `git@github-tw-stock:wilddog64/tw-stock-demo.git`, or URLs with embedded credentials) are parsed, or whether `<folder>` in `local:<folder>` is a relative path or basename. If a worker takes only the repo basename, a clone of `attacker/k3d-manager` inherits `wilddog64/k3d-manager`'s approved agent files; if `<folder>` is a basename, two local repos with the same name collide.
   - **Fix:** Define the canonical repository name format in Changes 2 and 4: map `origin` to `<r>` (or `wilddog64/<r>`) *only* when the URL owner is `wilddog64` (stripping any `userinfo@` before parsing so URL tokens can never enter the name), and map all other origins or missing origins to `local:<relpath>` relative to `~/src/gitrepo`.

3. **Skipping known archived repositories is a 1-call stealth bypass** — [adversary-checks-agent-config-files.md], [L81], [L127]
   - Change 2 (`:60`) and Test 9 (`:127`) skip known archived repositories completely. An attacker with a stolen token can push a planted file or worm trace to a known repository and archive it (`PATCH /repos/wilddog64/<r> {"archived": true}`), hiding it from the check. Facts (`:23`) notes only 1 of 135 repos is archived (2 extra API calls).
   - **Fix:** Scan known archived repositories just like active ones (simplest, removes the bypass), or add an explicit `archived = true` flag on `[[repository]]` and report any repo archived on GitHub without `archived = true` in `known-agent-files.toml`.

---

### Should

4. **Symlinks at `.github/setup.js` and `.github/workflows/*` are not explicitly covered by the link rule** — [adversary-checks-agent-config-files.md]
   - Change 2 (`:71-72`) applies `link` to "a listed path or at any folder that leads to one", while `.github/setup.js` and `.github/workflows/*` are only in the worm-trace bullet (`:76-80`), not Change 3 (`:83-87`). A symlink at `.github/workflows/ci.yml` or `.github/setup.js` (mode `120000` on GitHub or symlink on Mac) could be skipped.
   - **Fix:** State in Change 2 (`:71-72`) that the link rule covers Change 3 paths, `.github/setup.js`, `.github/workflows/*`, and every parent folder leading to them at any depth.

5. **Submodule schema in `known-agent-files.toml` is unspecified** — [adversary-checks-agent-config-files.md], [L88-L93], [L125]
   - Change 2 (`:73-75`) and Test 7 (`:125`) allow approving a submodule by `(repository, path, commit id)`, but Change 4 only defines `[[repository]]` and `[[file]]`, while Test 21 rejects unknown tables/fields with exit 2.
   - **Fix:** Explicitly state in Change 4 whether known submodules are listed in `[[file]]` (with `id` = 40-char lowercase commit SHA) or in a `[[submodule]]` table.

6. **"Duplicate" in Test 21 is ambiguous and could break multi-branch repos** — [adversary-checks-agent-config-files.md], [L139]
   - A repository with multiple branches legitimately has different blob `id`s for the same path across branches. Rejecting duplicate `(repository, path)` would fail on real repos.
   - **Fix:** Specify in Change 4 that duplicates are: duplicate `[[repository]]` `name`, duplicate repo in a `[[file]]`'s `repositories` list, or duplicate `(repository, normalized_path, id)` (while allowing multiple `id`s for the same `(repository, normalized_path)`). Also specify lowercase `[0-9a-f]{40}` for `id`, non-empty `repositories`, and relative `path` without leading `/` or `..`.

7. **Token redaction must run before 300-char truncation, and `incomplete` entries need cleaning too** — [adversary-checks-agent-config-files.md]
   - Truncating to 300 chars before applying `host_posture._PATTERNS` leaks a partial token that straddles char 300 (also note `host_posture._PATTERNS` are `bytes` regexes). Change 6 does not explicitly require cleaning unreadable paths/repo names or restricting `incomplete` reasons to fixed codes (never raw exception text or `gh` stdout/stderr).
   - **Fix:** Specify in Change 5: apply token redaction and control-char replacement *before* truncating to 300 chars; specify in Change 6: `incomplete` items emit only fixed reason codes and cleaned repo/path strings.

8. **Workflow blob size/encoding rules lack a test case and Mac-side cap** — [adversary-checks-agent-config-files.md], [L129]
   - Change 2 (`:80`) makes workflow blobs > 1 MiB or not base64 an error, but no test in Tests 1–24 covers this (so an N2 mutant removing it stays green). Also, GitHub's base64 blob content contains `\n` line breaks every 60 chars, and Mac `.github/workflows/*` files need the same 1 MiB cap, raw-bytes match (`b"deploy-pipeline-action"`), and `O_NOFOLLOW | O_NONBLOCK` + `S_ISREG` open.
   - **Fix:** Add > 1 MiB and non-base64 workflow blob cases to Test 11; specify stripping `\n` before `base64.b64decode(..., validate=True)`, checking both `size` and decoded length <= 1 MiB on GitHub, and capping/matching bytes on the Mac.

9. **`HOME` in `github_read.py` should default to `pwd.getpwuid`, not `os.environ`** — [adversary-checks-agent-config-files.md]
   - Reading `HOME` from `os.environ` lets an ambient env override redirect `gh` to an attacker's `~/.config/gh/hosts.yml`.
   - **Fix:** Default `home` to `pwd.getpwuid(os.getuid()).pw_dir` (matching `host_posture.py:217`), with an explicit `home=` parameter for tests.

10. **Test 23 omits `--show-template` from child 1; Change 4/8 omit load order and `HostItem` schema** — [adversary-checks-agent-config-files.md], [L105-L107], [L141]
    - Child 1 ([adversary-checks-model-files.md]) adds `--show-template` to `cli.py`, which Test 23 does not list. Also, unlike child 1, Changes 4 and 8 do not explicitly state that `known-agent-files.toml` is loaded only for `agent-files` after the host gate (via `scope.py`'s `realpath`/`O_NOFOLLOW`/`S_ISREG` open), nor the `HostItem` `id`/`severity`/`status`/`detail` fields and `check` name (`agent-files`).
    - **Fix:** Add `--show-template` to Test 23, state `known-agent-files.toml` load order and safe-open semantics in Change 4, and specify the `HostItem` / result JSON schema in Change 8.

---

### Nit

11. **Concurrent size change during Mac git-blob hashing** — [adversary-checks-agent-config-files.md]
    - Verify `bytes_read == st.st_size` after chunked hashing; treat a mismatch as unreadable.
12. **GitHub API edge shapes and `stderr`** — [adversary-checks-agent-config-files.md], [L79], [L100]
    - Note that `"description": null` is valid in GitHub's `user/repos` response, `truncated` in tree responses must be checked as `truncated is False`, and `gh` should be called with `stderr=subprocess.DEVNULL`.

---

### Direct answers to the 6 review questions

1. **Can a planted/changed file stay unreported?** Yes, via Findings 1 (linked worktrees), 2 (third-party clone origin basename), 3 (archiving a known repo), and 4 (symlinks at `.github/setup.js` or `.github/workflows/*`). Tags/older commits are explicitly documented in Limits (and a checked-out tag on Mac is still scanned). Nested checkouts, Unicode NFC+`casefold`, and the Change 3 path list are otherwise solid.
2. **Can any allowed call write or be altered by hostile names?** No—`[gh_bin, "api", "-X", "GET", "--", path]` with `re.fullmatch(..., re.ASCII)`, `cwd="/"`, minimal env, and branch names never entering URLs prevents writes and path/flag injection (harden `HOME` via Finding 9).
3. **Can anything unread end as `pass`?** Pagination (page 1000 rejected by regex), truncated trees, vanished repos/branches, timeouts, and unreadable folders/pipes all fail closed to exit 2 (or exit 1 + `incomplete`), except Finding 3 (known archived repos) and the untested workflow blob >1 MiB/non-base64 rule (Finding 8).
4. **Can a token, content, message, or escape leak?** Only if truncation runs before token redaction or `incomplete` entries include raw error strings (Finding 7).
5. **Known file in repo A planted in repo B?** Already fixed in rev 2 by scoping `[[file]]` to `repositories` (Tests 1 and 4); close the Mac `origin`-parsing loophole in Finding 2 so third-party clones cannot spoof a known repo name.
6. **24 tests buildable and mutants red?** Yes—`tests/fakes/gh` can follow `tests/fakes/git`'s placeholder-copy pattern (or read from scratch `$HOME`) so it works under the stripped env. Add the missing Test 11 workflow-blob cases (Finding 8) and Test 23 `--show-template` case (Finding 10), and clarify submodule/duplicate rules (Findings 5, 6) so the worker does not misread them.

---

**Changed files:** none (read-only review).
