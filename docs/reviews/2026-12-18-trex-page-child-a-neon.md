# Neon blind review — t-rex waiting page, child A, rev 1 (2026-12-18)

Reviewer: `gemini-4-neon-medium`, dispatch `review-trex-page-a-neon`. Local file links removed. Adjudication (Claude): all 9 accepted and folded into rev 2; finding 6 by documenting the fallback, finding 8 by filtering before and after whitespace is collapsed.

**Verdict:** READY WITH FIXES

1. **[blocker]** [t-rex-waiting-page-child-a-questions-and-ids.md:112-114], [:209]; [redact.py:20]
   - **Problem:** Mutant M-a (`cut before scrub`) is not caught by test 3. Test 3 places a `ghp_` token 10 characters before the 300-character cap, but `_GITHUB_RE` (`\bgh[pousr]_[A-Za-z0-9_]+`) has no minimum suffix length. Cutting at 300 characters first still leaves `ghp_` plus 6 characters, which still matches `_GITHUB_RE` and is still redacted, so test 3 stays green on M-a.
   - **Fix:** In test 3, use a token pattern in [redact.py] that requires more than 10 characters to match—such as a Vault `s.<24+ chars>` token (`redact.py:19`), an AWS key `AKIA<16 chars>` (`redact.py:23`), or a 3-part JWT `eyJ...` (`redact.py:17`)—starting 10 characters before the cap after a space (so `\b` matches). Cutting first then leaves a partial prefix that escapes `scrub_credentials`, making M-a red on test 3.

2. **[blocker]** [t-rex-waiting-page-child-a-questions-and-ids.md:122-130], [:216-218]; [test_waiting_queue.py:132-148], [:150-178], [:404-411]
   - **Problem:** Three existing tests not listed in the spec call `queue.collect()` without isolating `XDG_STATE_HOME` or `HOME`: `test_sources_report_unknown_error_class_only` (`:132-148`), `test_pr_source_filters_drafts_and_non_release_heads_and_fails_closed` (`:150-178`), and `test_branch_validation_and_offline_dispatch` (`:404-411`). Once `collect()` calls `questions()` (including under `--offline`), all three will read the operator's real `questions.json` (violating N4), and the first two will fail their exact `unknown`-list assertions if that file is damaged.
   - **Fix:** Add an `autouse` fixture in [test_waiting_queue.py] (or update all three tests in spec item 8) to set `XDG_STATE_HOME` and `HOME` to `tmp_path` for every test, and assert the resolved store path is inside `tmp_path`.

3. **[blocker]** [t-rex-waiting-page-child-a-questions-and-ids.md:129-130]; [test_waiting_queue.py:329-335]
   - **Problem:** Spec item 9 says to "remove `XDG_STATE_HOME` from the environment it builds" in `_make_cli_sandbox`. Because `_make_cli_sandbox` starts with `env = os.environ.copy()` (`:329`) and currently overrides `"XDG_STATE_HOME": str(home / ".local/state")` (`:331`), removing that key from `env.update(...)` causes the sandbox to inherit any ambient `XDG_STATE_HOME` from the caller and read the operator's real state.
   - **Fix:** Keep `"XDG_STATE_HOME": str(home / ".local/state")` in `_make_cli_sandbox` (or explicitly `env.pop("XDG_STATE_HOME", None)` if the goal is to test the `$HOME/.local/state` fallback).

4. **[should]** [t-rex-waiting-page-child-a-questions-and-ids.md:78-79], [:86]; [waiting_queue.py:125-126], [:252-254]
   - **Problem:** Table rows 78-79 omit `waiting` for `dispatches` (unlike `ci`, `prs`, and `questions`). If `dispatches()` raises (e.g., missing `ledger.jsonl`), `collect()` emits `{"source": "dispatches", "status": "unknown", ...}`. An implementer branching on `source == "dispatches"` before `status == "unknown"` would assign `waiting/dispatch/<12 hex>` instead of `waiting/unknown/dispatches`.
   - **Fix:** Qualify rows 78-79 as `dispatches`, `waiting`, ... so `dispatches`, `unknown` unambiguously maps to row 86 (`waiting/unknown/dispatches`). Also require non-empty `version` and `slug` before using `waiting/dispatch/<version>/<slug>`.

5. **[should]** [t-rex-waiting-page-child-a-questions-and-ids.md:119-120], [:209]
   - **Problem:** Mutant M-c (`no lock`) is likely flaky against test 6 as specified: eight one-shot `bin/k3dm-question add` subprocesses have ~30–50 ms interpreter startup jitter against a <1 ms read-modify-write window, so they can easily serialize by accident and leave M-c green.
   - **Fix:** In test 6, synchronize 8 parallel workers with a `multiprocessing.Barrier` calling `chat_questions.add` directly (or multiple adds per worker), and/or add a deterministic lock test that holds an exclusive `flock` on `questions.lock` while a child process invokes `add` and verifies it blocks until released.

6. **[should]** [t-rex-waiting-page-child-a-questions-and-ids.md:78-79]; [waiting_queue.py:19-24], [:141], [:148-150]; [k3dm-codex-dispatch:1889], [:1904]
   - **Problem:** `waiting_queue.dispatches()` applies `clean()` to `slug` and `version` (truncating at 100 chars with `…`, HTML-escaping `&<>`, collapsing spaces, stripping controls), whereas `k3dm-codex-dispatch open --json` emits raw values. When `slug` or `version` exceeds 100 chars or contains escaped characters, the exact `(version, slug)` join fails: nothing waiting is lost, but the run stays `done` and a second `attention` item `waiting/dispatch/...` with `project: null` is emitted (breaking M3). (Similarly, `waiting_queue.py:141` excludes `land`/`abandon` while `k3dm-codex-dispatch:1889` also excludes `close`.)
   - **Fix:** Either index open dispatch rows in [k3dm-trex-source] by both raw `(version, slug)` and cleaned `(clean(version), clean(slug))`, or explicitly document that >100-char/escaped slugs fall back to row 79.

7. **[should]** [t-rex-waiting-page-child-a-questions-and-ids.md:38-52]; [waiting_queue.py:188]
   - **Problem:** Several `chat_questions.py` store/locking edge cases are underspecified:
     - `XDG_STATE_HOME=""`: copying `waiting_queue.py:188`'s `os.environ.get("XDG_STATE_HOME", ...)` turns an empty env var into a relative path instead of falling back to `$HOME/.local/state`.
     - `load()` schema checks: in Python `isinstance(True, int)` and `True == 1` are both `True`, so `v: true` or `since_ts: true` passes naive checks; top-level extra keys, `id` format/uniqueness, and wrapping `JSONDecodeError` in a fixed-message `ValueError` are also unspecified.
     - `questions.lock` mode and `close()` on a missing store: `open(..., "a")` creates `questions.lock` with `0644` under default umask; and taking the lock before checking existence on `close()` would create the directory and lockfile when no store exists.
     - `id` generation is unspecified (random vs deterministic hash; a hash would reuse the same id if a question is closed and re-asked, colliding with Child D alert deduplication).
   - **Fix:** Specify `os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local/state")`, `type(x) is int` for `v` and `since_ts`, exact top-level keys `{"v", "questions"}`, fixed-message `ValueError` on parse/schema errors, `os.open(..., 0o600)` + `os.chmod(dir, 0o700)` for the lockfile/directory, `close()` returning `False` without creating files when the store is absent, and random `secrets.token_hex(6)` (retrying on collision with open ids).

8. **[should]** [t-rex-waiting-page-child-a-questions-and-ids.md:41-46]; [redact.py:27]
   - **Problem:** Replacing newlines with spaces and collapsing whitespace before calling `scrub_credentials()` breaks line-anchored patterns such as `_KUBECONFIG_DATA_RE` (`(?im)^(\s*(?:client-key-data|client-certificate-data):\s*)\S+`) on any line after line 1. Also, it is unspecified whether `suggest` or `why` that becomes empty after cleaning is stored as `None` or `""`.
   - **Fix:** Run `scrub_credentials()` before collapsing newlines (then drop control/format/surrogate/private-use characters, collapse whitespace, strip, and cut to `cap`), or note the single-line limitation explicitly. Specify that empty-after-cleaning `suggest`/`why` becomes `None`.

9. **[nit]** [t-rex-waiting-page-child-a-questions-and-ids.md:73], [:81], [:83-85], [:138]; [k3dm-trex-source:89]
   - **Problem:** Minor ambiguities in adapter edge cases and test wording: (a) `ci`, `ok` title when `branch` is absent (`CI on <branch>` vs `CI`); (b) non-string `suggest`/`why` in malformed waiting JSON should be coerced to `None`; (c) empty `repo` in `prs` rows should yield `project: None` rather than `""`; (d) test 12's wording "detail contains `awaiting land`; the same with `land_refused`" can be misread as asserting `awaiting land` on `land_refused`, whereas `bin/k3dm-trex-source:89` emits `detail = "land refused"`.
   - **Fix:** State `CI` as fallback title when `branch` is absent, coerce non-`str` `suggest`/`why` to `None`, normalize empty `project` to `None`, and clarify test 12 as "the same with `land_refused` (detail stays `land refused`)".

---

**Files changed:** none (read-only review).
