# Blind review by Neon: v1.51.2 spec for the Macs and the search, rev 1

Reviewer: `gemini-4-neon-medium`, read only, 2026-12-26, at `a48f6a3f`. Links are written as paths; the text is unchanged.

Files changed: none (read-only review).

1. **blocking** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:34-49` and `scripts/tests/bin/repo_sync.bats:135-142,256`
   **Problem:** `scripts/tests/bin/repo_sync.bats` is missing from the `Files` table, and "What NOT to do" forbids editing unlisted files. `prepare_hub_checkout` (`repo_sync.bats:136`) copies only `bin/k3dm-repo-sync` into `$HUB_ROOT/bin/`, not `bin/k3dm-host-name`; if `k3dm-repo-sync` calls `ROOT / "bin/k3dm-host-name"`, existing repo-sync tests will always hit the fallback, and if it resolves `k3dm-host-name` on `PATH`, line 142 and line 256 (`hostname | cut -d. -f1`) will disagree with `LocalHostName` when `hostname` has drifted. There is also no listed test file for the Acceptance `must` item covering `repo-sync` with `hostname="Mac"` and `LocalHostName="m5-air"`.
   **Fix:** Add `scripts/tests/bin/repo_sync.bats` to the `Files` table, copy `bin/k3dm-host-name` in `prepare_hub_checkout`, and place the `repo-sync` host-drift `must` test there.

2. **blocking** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:28-30` and `scripts/tests/bin/test_find_similar_docs.py:113-122,194-205`
   **Problem:** Existing tests `test_unavailable_and_empty_index_remain_advisory` (`:113`) and `test_cli_unavailable_is_distinguishable_from_zero_results` (`:194`) trigger `RetrievalUnavailable` without stubbing `prior_art_client.lookup`. In `:194`, the test stubs `security` on `PATH`, but `scripts/lib/prior_art_client.py:25` invokes `/usr/bin/security` by absolute path and defaults to `http://127.0.0.1:19443`. On m4, both tests will touch the real Keychain and live hub webhook forward, and `:194` will succeed via the live hub and fail its `assert "retrieval unavailable" in unavailable.stderr`.
   **Fix:** Specify in Change 3 / Acceptance that `test_find_similar_docs.py` isolates `prior_art_client.lookup` in offline tests (e.g., stubbing `lookup` in the autouse fixture for unit tests, and setting an invalid `K3DM_PRIOR_ART_URL` or test hook in the subprocess test `:194`) so neither test ever invokes `/usr/bin/security` or `127.0.0.1:19443`.

3. **blocking** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:28-30`, `scripts/find-similar-docs.py:92-124`, and `scripts/lib/prior_art_client.py:76-112,170`
   **Problem:** Change 3 says "Results from there are printed in the same form, table or JSON, without the fields that this way does not give." This is inaccurate and ambiguous: `prior_art_client.py:170` runs `find-similar-docs` with `FORMAT=json` on the hub, so `_parse_results` (`:88-107`) can return `score`, `path`, and any subset of optional `title`, `url`, `priority`, `state`, `corpus_indexed_at`. The spec does not define: (a) how table mode formats a result when `title` or `url` is absent (omit the line, or compute `result_url(path)` locally?); (b) whether JSON mode preserves the hub's `url`/`priority`/`state`/`corpus_indexed_at` as returned or recomputes `url` locally; (c) what both modes print when `lookup()` returns `("ok", [])` (empty list).
   **Fix:** Explicitly specify both table and JSON rendering for dicts returned by `prior_art_client.lookup`: preserve present optional fields (`title`, `url`, `priority`, `state`, `corpus_indexed_at`); state whether missing `url` falls back to `result_url(path)` or is omitted, omit missing `title` / incomplete `priority`+`state` lines in table mode, and specify empty-result output (`[]` in JSON, `no indexed documents` or equivalent in table mode).

4. **blocking** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:31`, `bin/k3dm-web-console-sshd:384-386`, and `scripts/tests/bin/web_console_sshd.bats:1825-1844`
   **Problem:** Change 4 adds a second case with a plist inside `$_WC_PREFIX` and requires `revoke` to move it. However, the stub `sudo()` in `web_console_sshd.bats:1825-1844` never executes `/bin/mv` — it only logs arguments and returns `0`. Because `bin/k3dm-web-console-sshd:384-386` runs `_wc_priv /bin/mv -f "$plist" "$_WC_PREFIX$_WC_CONF_DIR/launchd.plist.revoked"` and then enforces `[[ ! -e "$plist" ]] || rc=1`, the new case will fail with `rc=1` unless the stub `sudo()` actually executes `/bin/mv` for paths inside `$SCRATCH` and `$_WC_PREFIX$_WC_CONF_DIR` is created.
   **Fix:** Specify in Change 4 that the test creates `$_WC_PREFIX$_WC_LAUNCHD_DIR` and `$_WC_PREFIX$_WC_CONF_DIR`, plants the scratch plist there, and updates the test's stub `sudo()` to execute `/bin/mv` only when both paths are under `$SCRATCH` (refusing any path outside `$SCRATCH`), then asserts the scratch plist was moved to `$_WC_PREFIX$_WC_CONF_DIR/launchd.plist.revoked`.

5. **blocking** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:27` and `bin/k3dm-machine-setup:29-35,267-281`
   **Problem:** Change 2 has three ambiguities that can produce a broken implementation: (a) "normal executable file" can be read as `! -L`, which rejects valid Homebrew/vendor symlinks at `/opt/homebrew/bin/agy`; (b) "`agy --version` (at most 10 seconds)" does not specify how to enforce the timeout on macOS where `timeout`/`gtimeout` is absent (as noted in `docs/bugs/2026-12-17-nightly-offline-suite-red-33-days-five-bats-tests.md:45`); (c) "prints a version" does not define whether any non-empty stdout with exit 0 counts or whether a version pattern (e.g. `[0-9]+\.[0-9]+`) is required.
   **Fix:** Specify: (a) check `[[ -f "$agy_path" && -x "$agy_path" ]]` (regular file or symlink to one, rejecting directories); (b) enforce the 10s timeout using `python3` `subprocess.run(..., timeout=10)` as `bin/k3dm-machine-setup:29-35` already does (never `timeout`/`gtimeout`); (c) define "prints a version" explicitly (exit 0 and stdout matches `[0-9]+\.[0-9]+` or non-empty trimmed stdout) and confirm this check runs in `--check`, `--dry-run`, and `setup` modes.

6. **blocking** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:25-26`, `scripts/plugins/e2e.sh:517,528`, and `bin/k3dm-repo-sync:412,602`
   **Problem:** Change 1 leaves two contract details ambiguous: (a) "Only letters, digits, `-`, `_` and `.` pass; an empty result is an error (1)" does not say whether disallowed characters are rejected (exit 1) or stripped/replaced, nor why `.` is allowed after cutting at the first dot (`LocalHostName` could contain `.` if not also cut at `.`); (b) it does not specify how each reader locates `bin/k3dm-host-name` (repo-relative vs `PATH`). `scripts/plugins/e2e.sh` is sourced without guaranteeing `SCRIPT_DIR` is set in unit tests (`e2e_sandbox_lock.bats:7`).
   **Fix:** State explicitly: cut the candidate at the first `.`, then validate `^[A-Za-z0-9_-]+$` (rejecting disallowed characters or empty output with exit 1, or explicitly state if `.` is kept for `LocalHostName`); and specify helper lookup order for each reader (e.g. repo-relative path via `Path(__file__).resolve().parent / "k3dm-host-name"` in Python and `BASH_SOURCE`-relative path in `e2e.sh`, falling back to `PATH` or current behavior if missing/non-executable).

7. **blocking** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:62-65`
   **Problem:** Three of the four `must_not` items cannot be shown red on pre-fix code as required by `AGENTS.md`: (a) `machine-setup` currently never accepts any unmanaged cask, so the `must_not` ("calls agy ok when missing, a folder, hangs, or prints no version; or accepts any other cask") passes today; (b) `find-similar-docs.py` currently never calls `prior_art_client`, so "the client is asked when the store answered" passes today; (c) `find-similar-docs.py:85-87` already prints `retrieval unavailable` on stderr and nothing on stdout, so "a failure of both ways looks like 'no similar document'" passes today (and the actual empty-index string in `scripts/find-similar-docs.py:114` is `"no indexed documents"`).
   **Fix:** Distinguish pre-fix-red bug proofs (the `must` items and the `e2e.sh` stale-lock `must_not`) from post-fix regression guards (proven red via mutants of the new code), and fix `"no similar document"` to `"no indexed documents"`.

8. **should fix** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:34-49` and `scripts/tests/bin/test_dispatch_metrics.py:3007-3020`
   **Problem:** `bin/k3dm-dispatch-metrics` is modified in Change 1, but `scripts/tests/bin/test_dispatch_metrics.py` is omitted from the `Files` table, leaving no unit test for `_agy_metrics` calling `bin/k3dm-host-name` or its fallback.
   **Fix:** Add `scripts/tests/bin/test_dispatch_metrics.py` to the `Files` table and add tests covering `k3dm-host-name` usage and fallback in `_agy_metrics`.

9. **should fix** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:15-17`
   **Problem:** Other host-identity readers using `hostname` / `socket.gethostname()` are not accounted for in Facts or scope:
   - `bin/hub-new:53-54` (`host="$(hostname -s)"` compared against `$NEW_HOST`, fails if `hostname` drifts to `Mac`)
   - `scripts/plugins/e2e_remote.sh:394` (`_e2e_lock_token` writes `owner=$(hostname -s ...)` into `${E2E_M2_LOCK}/meta`)
   - `bin/hub-cutover:94,106` (uses `$(hostname -s)` in plan output and `hub-cutover-report.json`, while line 8 uses `scutil --get LocalHostName`)
   - `bin/k3dm-dispatch-stall-diagnose:157-160` (`get_hostname()` uses `hostname -s` for Slack stall alerts)
   - `scripts/libexec/k3dm-console-totpctl.py:329-332` (`socket.gethostname().split(".")[0]` for the TOTP URI label)
   **Fix:** Either include `bin/hub-new` and `scripts/plugins/e2e_remote.sh` (at minimum) in Change 1 and the `Files` table, or explicitly list these callers as out of scope with reasons in Facts.

10. **should fix** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:26,51-55` and `bin/k3dm-repo-sync:412,602`
    **Problem:** `bin/k3dm-repo-sync:412` (`--hub-summary`) currently prints `hub {socket.gethostname()}:` (FQDN like `m5-air.local`), whereas `:602` uses the short name (`m5-air`) and honors `K3DM_REPO_SYNC_HOSTNAME`. Change 1 does not state whether `K3DM_REPO_SYNC_HOSTNAME` also applies at `:412`, and `Contract readers` does not note that `--hub-summary` output changes from FQDN to short name.
    **Fix:** Clarify whether `:412` uses `K3DM_REPO_SYNC_HOSTNAME` before `bin/k3dm-host-name` and record `--hub-summary` (`bin/k3dm-repo-sync --remote`) in `Contract readers`.

11. **minor** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:18`
    **Problem:** Fact 2 cites `bin/k3dm-machine-setup:266-281`; `install_tools()` is lines `267-280`.
    **Fix:** Update line range to `267-280`.

12. **minor** — `docs/plans/v1.51.2-batch-8b-10-machine-and-search.md:34-49` and `docs/howto/find-prior-art.md:21-35`
    **Problem:** `docs/howto/find-prior-art.md` documents running `scripts/lib/prior_art_client.py` directly from m4 as a separate path; once `make find-similar-docs` falls back automatically, the howto omits this behavior.
    **Fix:** Optionally add `docs/howto/find-prior-art.md` to `Files` for a one-sentence note, or leave it explicitly out of scope.

VERDICT: READY WITH FIXES
