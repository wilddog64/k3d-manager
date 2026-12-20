# Neon's blind review of t-rex page child B3b, rev 1 (2026-12-19)

Model `gemini-4-neon-medium`, dispatch `review-trex-page-b3b-neon`. Folded into rev 2 by Claude.

**Verdict: READY WITH FIXES**

Files changed: none (read-only review).

---

### Blocking findings

1. **Intermediate symlink traversal, missing file checks, and unscrubbed title on the `spec` target** — t-rex-waiting-page-child-b3b-exchange.md (compare trex_error_lines.py)
   - The worktree `<worktree_root>/<version>/<slug>/` is writable by the agent. Saying only "opened without following links" is insufficient on POSIX/macOS because `O_NOFOLLOW` checks only the final path component: if `<slug>`, `docs`, or `docs/plans` is a symlink, `open(..., O_NOFOLLOW)` follows it outside the worktree.
   - The spec also omits `O_NONBLOCK`, `S_ISREG`, and the 1 MB cap (checked on the open fd and bounded during `os.read`) for the target spec file itself, so a FIFO or huge file in the writable worktree can hang or OOM the source.
   - Finally, Change 1 does not state that the `# ` spec title (from the agent-writable worktree) goes through `clean_log` + `clean` + 240-char cap (or `opening`), leaving a path for secrets, ANSI/hidden chars, or unbounded text to reach the output.
   - **Smallest fix:** Require opening `slug` -> `docs` -> `plans`|`bugs` step-by-step with `O_DIRECTORY | O_NOFOLLOW` and `dir_fd` (and `os.listdir(run_fd)` for the run folder), opening the final filename (validated with `_plain_part`) with `O_NOFOLLOW | O_NONBLOCK`, enforcing `S_ISREG` and `<= 1 MB` on the open fd (plus bounded read), and running the spec title through `opening` (or `clean_log` -> `clean` -> 240-char cap). Add a symlinked `docs/plans` directory case to Test 6.

2. **Unspecified `worktree_root`, timeout injection, and test-harness isolation for `bin/k3dm-trex-source`** — t-rex-waiting-page-child-b3b-exchange.md, t-rex-waiting-page-child-b3b-exchange.md, test_trex_source.py
   - Changes 4–5 never name `K3DM_WORKTREE_ROOT` (default `~/.local/share/k3d-manager/worktrees`) or how the 2 s limit is passed to the real `bin/k3dm-trex-source` subprocess in Test 7.
   - `harness()` in test_trex_source.py copies only `bin/k3dm-trex-source` into `tmp_path/repo/bin` without `scripts/lib/trex_exchange.py` (and `test_trex_usage.py` may do the same). A top-level `import trex_exchange` will crash every existing test in `test_trex_source.py`.
   - `invoke()` in test_trex_source.py inherits `os.environ` without overriding `K3DM_WORKTREE_ROOT`, which violates the spec rule ("Tests never read the real worktree folder") if `trex_exchange` is loaded.
   - **Smallest fix:** Specify that `bin/k3dm-trex-source` reads `K3DM_WORKTREE_ROOT` (default `~/.local/share/k3d-manager/worktrees`) and imports `trex_exchange` inside `try/except` (falling back to `exchange: None` if the library is absent, matching `pr_checks`), specify how Test 7 passes the time limit (e.g. a small helper function or `K3DM_TREX_EXCHANGE_TIMEOUT`), and note that `test_trex_source.py`'s `invoke()` sets `K3DM_WORKTREE_ROOT` to a scratch path under `tmp_path`.

3. **Step 2b vs 2c is self-contradictory on empty lines** — t-rex-waiting-page-child-b3b-exchange.md
   - Step 2b says "leave out fenced code blocks, **empty lines**, lines of only `-`, `=`, `*` or `_`, and lines that are a heading", and step 2c says "take the first paragraph that is left (**to the next empty line**)". If 2b removes empty lines, 2c has no empty lines left and merges the entire document into one paragraph.
   - Also, an unclosed fence or `~~~` / indented fence is unspecified, and a paragraph followed immediately by a code block or heading (without a blank line) would glue later text onto the first paragraph.
   - **Smallest fix:** Rewrite 2b–2c as: strip fenced code blocks (```` ``` ```` and `~~~`, including unclosed fences), then skip leading empty lines, separator lines (`-`, `=`, `*`, `_`), and headings; collect the first paragraph up to the next empty line, fence, separator, or heading (if none, fall back to the first heading outside fences without its marks). Add a two-paragraph input to Test 4 so merging is caught.

4. **Mutant `B3b-b` is masked by `clean()` in step 2e, and `B3b-a` depends on token shape** — t-rex-waiting-page-child-b3b-exchange.md, t-rex-waiting-page-child-b3b-exchange.md, t-rex-waiting-page-child-b3b-exchange.md, chat_questions.py, redact.py
   - `B3b-b` ("colour codes removed after the filter, red on 5"): step 2e calls `chat_questions.clean()`, which calls `scrub_credentials()` a second time. If colour codes are stripped after `scrub_credentials` in step 2a (before step 2e), `clean()` in step 2e still scrubs the token and Test 5 stays green—unless either the mutant strips colour codes after step 2e or Test 5 puts a colour code inside an unclosed `-----BEGIN ... PRIVATE KEY-----` header (which `clean()` does not redact).
   - `B3b-a` ("cut before the filter, red on 5"): if Test 5 uses a prefix-matched token like `ghp_...` at char 235, cutting at 240 leaves `ghp_1`, which `_GITHUB_RE` still matches, so `B3b-a` stays green. Test 5 must use a fixed-length or multi-part token (such as an AWS key `AKIA` + 16 chars or a 3-part JWT `eyJ...`) starting at char 235 so the 5-char prefix is not matched if cut first.
   - **Smallest fix:** In Test 5, require a fixed-length/multi-part token (e.g. `AKIA…` or `eyJ…`) at char 235, and define `B3b-b` as stripping ANSI codes after step 2e (or test an ANSI code inside an unclosed PEM header).

5. **Refused `spec` path / filename leak and undefined `state`/`ts` for round 1 and empty-after-opening text** — t-rex-waiting-page-child-b3b-exchange.md, t-rex-waiting-page-child-b3b-exchange.md, t-rex-waiting-page-child-b3b-exchange.md
   - Test 6 says a refused `spec` (`../x`, absolute path, `memory-bank/`, link) gives "the file name or `null` instead". Returning the file name of a refused path (e.g. `memory-bank/activeContext.md`) leaks the foreign filename and marks a refused file as `ok`. Refused `spec` (or refused target spec file) should be `state: "unknown", text: null, ts: null`; only a valid, readable spec file under `docs/plans/` or `docs/bugs/` that lacks a `# ` heading should fall back to its stem.
   - Change 3 does not specify `state` when `opening(text)` returns `""` (e.g. whitespace-only, code-block-only, or `agy.log` with `{"response": ""}`), nor Claude's `state` when `prompt-N.md` is empty or refused. If only raw byte length is checked, whitespace-only or code-block-only answers emit `state: "ok", text: ""`.
   - Change 3 says "`ts` is the modification time of the file", which is ambiguous for round 1 Claude (`prompt.md` vs `spec` vs `<worktree>/<spec>`).
   - **Smallest fix:** State explicitly: (a) refused `spec` / spec target / `prompt-N.md` -> `state: "unknown", text: null, ts: null` (never the filename of a refused path); (b) an answer whose `opening()` is empty counts as empty (`working` / `none`, never `ok` with `""`), and an empty `prompt-N.md` is `none`; (c) round 1 Claude `ts` is `prompt.md`'s mtime. Add an empty-after-opening case (whitespace / `{"response": ""}`) to Tests 2–3.

---

### Should fix

6. **Cross-repo dispatches store the spec in `$run/spec.md`, not in the worktree** — t-rex-waiting-page-child-b3b-exchange.md, k3dm-codex-dispatch
   - For `--repo` / `--project` dispatches (e.g. `tw-stock-demo`, `t-rex`), `bin/k3dm-codex-dispatch` copies the spec into `<slug>.run/spec.md`; the path in `<slug>.run/spec` does not exist in `<worktree_root>/<version>/<slug>/`. Looking only in the worktree means cross-repo dispatches will never show their spec title.
   - **Smallest fix:** If `spec.md` exists in `run_fd` (opened with `O_NOFOLLOW | O_NONBLOCK`, `S_ISREG`, `<= 1 MB`), read round 1's title from it; otherwise look up `spec` in the worktree as above.

7. **Formatting removal in step 2d can reconstitute a home path or unclosed PEM header that `clean()` does not scrub** — t-rex-waiting-page-child-b3b-exchange.md, chat_questions.py
   - `chat_questions.clean()` re-runs `scrub_credentials`, but does **not** re-run `tildify_home` or `_KEY_BEGIN` (unclosed private key). Text like `/Users/**name**/foo` or ``-----BEGIN `RSA` PRIVATE KEY-----`` bypasses step 2a, gets rejoined in step 2d, and is not caught by `clean()` in step 2e.
   - Also, `clean(text, cap)` requires a `cap` argument: a worker passing `len(text)` instead of `None` will truncate output whenever `scrub_credentials` expands a short secret to `***REDACTED***`.
   - **Smallest fix:** Run `clean_log` again (or `tildify_home` + `_KEY_BEGIN`) before `clean(text, None)` in step 2e, and note `cap=None` explicitly.

8. **Link targets containing parentheses and `agy.log` stderr lines** — t-rex-waiting-page-child-b3b-exchange.md, t-rex-waiting-page-child-b3b-exchange.md, k3dm-codex-dispatch, k3dm-codex-dispatch
   - `bin/k3dm-codex-dispatch` redirects `agy` with `2>&1` into `agy.log` and `_dispatch_agy_exit` parses `tail -n 1`. If `agy` emits a stderr warning line before its JSON line, `json.loads` on the whole file will treat a finished run as unreadable (`none`). Either document that strict whole-file JSON is intentional (measured 43/43) or fall back to the last non-empty line.
   - In step 2d, a naive `\[([^\]]+)\]\([^)]+\)` regex leaves the tail of a URL containing balanced parentheses (e.g. `foo(bar)/tail`) in the output. Note balanced parens or non-whitespace URL handling if needed.

9. **Unknown `agent` value and `land_refused` with `exited=False`** — t-rex-waiting-page-child-b3b-exchange.md, k3dm-trex-source, test_trex_source.py
   - Change 1 only defines `agent` for `"codex"` and `"agy"`. Specify that any other value leaves the agent entry as `none` (or `working` if newest and not exited) instead of falling into an `else:` branch.
   - In `bin/k3dm-trex-source`, pass `exited = exited or last == "land_refused"` so a `land_refused` dispatch never shows `exchange` `state: "working"`.

---

### Nits

10. **240-char space-cut detail & `cap_id` test coverage** — t-rex-waiting-page-child-b3b-exchange.md, t-rex-waiting-page-child-b3b-exchange.md
    - Clarify that cutting at a space strips the trailing space before appending `…` (so total length `<= 240`, no `" …"`).
    - Add a >200-char slug case to Test 7 if you want to test the "raw `version` and `slug` (before `cap_id`)" requirement.
    - Note for Question 1: `bin/k3dm-codex-dispatch:1233-1234` refuses `start` if `$run` already exists, and `land`/`abandon`/`close` keep `$run`, so stale files from an earlier run of the same `(version, slug)` cannot appear during normal dispatch operation.
