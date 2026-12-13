# Neon review: docs drift child B, rev 1 (reviewer comparison)

**Reviewer:** Neon (gemini-4-neon-medium, read-only run). **Date:** 2026-12-12. File links flattened to text and the host name shortened; HTML comment marks written as words; otherwise as received. Rev 1 was superseded before landing. Claude checked blocking 3 and should 1 to 4 against the landed code: already handled.

## Verdict: NOT READY

Rev 1 has a clean overall design and fits one worker run, but has **3 BLOCKING** defects (two will break the test suite as specified, one breaks every production poll and `docs-drift` run if implemented literally) plus **7 SHOULD** findings and **3 NITs** that should be fixed before dispatch.

---

### BLOCKING

1. **Missing poll test stubs in `Before You Start`, `Tests`, and `Files` break `scripts/tests/hermes/` and violate the git-isolation rule**
   - **Location:** Spec `Before You Start` (`test_hermes.py:364-380`, `test_approvals.py:120-140`), `Tests` (stub note), `Files` table; `scripts/tests/hermes/test_slack_sensors.py:786-838`, `scripts/tests/hermes/test_inventory_push.py:169-180, 205-228`, `scripts/tests/hermes/conftest.py:100-106`.
   - **Failing scenario:**
     - `test_slack_sensors.py:786` (`test_slack_config_notification_is_called_by_poll_cycle`) calls `module._poll_cycle(...)` while patching `module.subprocess.run` to `raise AssertionError("un-stubbed poll command attempted")` (`:815-818`). Because neither `test_slack_sensors.py` nor `conftest.py` is in `Files`, `pytest scripts/tests/hermes/` fails immediately when `_poll_cycle` invokes `docs_drift.weekly_docs_drift_advisory`.
     - `test_inventory_push.py:169-180` (`_prepare_poll` at `:205-228`) calls `k3dm_hermes._poll_cycle(...)` twice without stubbing `docs_drift`, running real `git` against the checkout and violating the spec's `Rules` ("Every test that touches git uses a temp repo or a stub; none reads the real checkout's history except tests 13 and `test_real_repo_is_current`").
   - **Fix:** Either add `scripts/tests/hermes/conftest.py` to `Files` and set `monkeypatch.setenv("K3DM_HERMES_DOCS_DRIFT_ENABLED", "0")` in `_hermes_scratch_home` (mirroring `K3DM_HERMES_INVENTORY_ENABLED=0` at `:105`, with tests 7-11 and 18 explicitly enabling/delenv-ing it), or add both `test_slack_sensors.py` and `test_inventory_push.py` to `Files` and stub `docs_drift.weekly_docs_drift_advisory` there.

2. **`precommit_docs_check.bats` `setup()` leaves `docs/generated.md` permanently stale, breaking test 19's control and masking pre-fix / mutant M-i failures**
   - **Location:** Spec `Tests` item 19, `Acceptance` (`N4`, `M-i`); `scripts/tests/plugins/precommit_docs_check.bats:16-27, 44-52`.
   - **Failing scenario:**
     - `setup()` commits `docs/generated.md` with literal `stale` inside `(comment)  generated:webhook-monolith-size (end comment)` and never runs `docs-regen.py`.
     - In test 19's positive control ("the same doc with a matching glob commits"), staging a doc with `(comment)  covers: bin/k3dm-webhook (end comment)` triggers `docs-regen.py --check`, which scans all tracked docs, sees `docs/generated.md` is stale, and **exits 1** — so the control fails.
     - In test 19's negative case, even under mutant `M-i` (treat empty `ls-files` as a match), `docs-regen.py --check` still exits 1 because of `docs/generated.md`, masking `M-i` unless stderr is also asserted and `docs/generated.md` is clean.
     - Note the trap if fixing `setup()`: existing test 1 subcase 3 (`precommit_docs_check.bats:44-51`) removes `scripts/lib/webhook/remove.py`, which does not affect `webhook-monolith-size` and only passed because `docs/generated.md` was already stale in `setup()`. Either regenerate `docs/generated.md` inside test 19 (leaving `setup()` untouched for existing tests) or add a `webhook-modules` block to `docs/generated.md` when regenerating in `setup()`.

3. **`_covered_docs()` splitting `git ls-files -z` on NUL without filtering empty/missing paths breaks every poll and `docs-drift` run**
   - **Location:** Spec `Change` item 6 (`_covered_docs()`).
   - **Failing input:** `git ls-files -z -- docs/*.md docs/**/*.md` terminates its last entry with `\0` (verified on this repo: `out.split("\0")[-1] == ""`, 3887 entries). Passing `""` to `_read_doc("")` reads `ROOT / ""` (a directory), raising `IsADirectoryError` (`OSError`), which `weekly_docs_drift_advisory` catches as `"git_error"` on every poll and causes `bin/k3dm-hermes docs-drift` to exit 1. A tracked doc deleted in the working tree would likewise raise `FileNotFoundError`.
   - **Fix:** Specify filtering empty strings and non-files, matching `scripts/docs-regen.py:26`: `[p for p in out.split("\0") if p and (ROOT / p).is_file()]`.

---

### SHOULD

1. **Malformed `covers:` lines without a space after `:` bypass both pre-commit and `docs-regen.py` silently**
   - **Location:** Spec `Change` items 1, 2, 4; `Acceptance` `M3`.
   - **Failing input:** `(comment)  covers:bin/k3dm-webhook (end comment)`, `(comment)  covers:(end comment)`, or `(comment) covers: missing/** (end comment)` immediately after the H1. Item 4's trigger `grep -E '(comment)  (generated:|covers: )'` requires a space after `covers:` and after `(comment) `, so pre-commit skips the check; and a strict `^(comment)  covers: (.*) (end comment)$` parser treats it as "not a covers line" instead of exiting 2.
   - **Fix:** Broaden the pre-commit trigger to `grep -E '(comment)  generated:|(comment) [[:space:]]*covers'` and have `docs-regen.py` reject any non-fenced `covers` comment candidate that is malformed (or misplaced if desired) with exit 2.

2. **`parse_covers` returning `[]` on an empty `covers:` line would count every commit in the repo in `drift_report`**
   - **Location:** Spec `Change` item 5 (`parse_covers`, `drift_report`).
   - **Failing input:** A doc with `(comment)  covers:  (end comment)` (e.g. committed via `K3DM_SKIP_DOCS_CHECK=1`). If `parse_covers` returns `[]` instead of `None`, `drift_report` runs `git log --no-merges --format=%h %s <sha>..HEAD --` with an empty pathspec list, counting every commit in the repository.
   - **Fix:** Specify that `parse_covers` returns `None` when the glob list is empty (or `drift_report` skips empty glob lists).

3. **`docs_drift_warning` is never cleared on a `"quiet"` week**
   - **Location:** Spec `Change` item 5 (`weekly_docs_drift_advisory` state transitions).
   - **Failing scenario:** Poll 1 fails with `"git_error"` (`state["docs_drift_warning"] = "CalledProcessError"`). Poll 2 succeeds with git and finds no docs over threshold (`"quiet"`), stamping `last_docs_drift_week`. Because `docs_drift_warning` is only cleared on `"posted"`, the stale warning stays in `state.json` indefinitely across quiet weeks.
   - **Fix:** Clear `docs_drift_warning` on both `"posted"` and `"quiet"` (any successful git run).

4. **State is not persisted immediately after posting, allowing double-posts if a later poll step raises**
   - **Location:** Spec `Change` item 6, `Acceptance` `N1`; `bin/k3dm-hermes:1050-1091, 1160-1165`.
   - **Failing scenario:** `weekly_docs_drift_advisory` posts to Slack and stamps `state["last_docs_drift_week"]` at ~`:1055`, but `_save_state` does not run until `:1090` (after `_file_app_health_bugs`, `_publish_*`, `_schedule_e2e`). If any of those raises, `main()` reloads the old state at `:1161` without `last_docs_drift_week`, and the next poll 5 minutes later posts a duplicate weekly digest.
   - **Fix:** Persist state (`_save_state(state_path, state)`) right after a `"posted"` result (mirroring `:1025`).

5. **`e2e_triage.redact` does not scrub Slack tokens or Slack webhook URLs**
   - **Location:** Spec `Change` item 5 (`render_digest`), `Acceptance` `N3`; `scripts/lib/hermes/e2e_triage.py:68-71`, `scripts/lib/webhook/redact.py:11-28`.
   - **Failing input:** A commit subject containing a bare `xoxb-...`, `xoxp-...`, `xapp-...`, or `https://hooks.slack.com/services/T.../B.../...` (without a `token=` key prefix). `scrub_credentials` at `18c969e8` has no Slack token or webhook URL regex, so `render_digest` posts it unredacted to Slack.
   - **Fix:** Note this gap explicitly or file/link a follow-up fix to `scripts/lib/webhook/redact.py` (out of scope for this spec's `Files` table unless added).

6. **`bin/k3dm-hermes docs-drift` stdout format, `--post` failure exit code, and `ENABLED=0` interaction are underspecified**
   - **Location:** Spec `Change` item 6, `Tests` item 17.
   - **Failing scenario:** Item 6 says `docs-drift` prints both `{"threshold": N, "docs": [...]}` and the multi-line digest text to stdout without specifying order or separator; `json.loads(stdout)` in test 17 will fail on combined output unless the contract specifies e.g. single-line JSON on line 1 (or last line, like `audit` at `bin/k3dm-hermes:1136-1137`) or digest on stderr. It also does not specify whether `docs-drift --post` exits 1 when `post_summary` returns `False`, or whether `docs-drift` ignores `K3DM_HERMES_DOCS_DRIFT_ENABLED=0`.

7. **Test 12 (`test_drift_report_real_git`) commit arithmetic and git TREESAME merge simplification**
   - **Location:** Spec `Tests` item 12, `Acceptance` `N2` (`M-d`).
   - **Failing scenario:**
     - "then 3 commits to `src/`, 1 to `other/`, and 1 merge commit touching `src/` → commits == 3 (the merged branch's own commit counts, the merge does not)": if the worker makes 3 commits on `main` plus 1 commit on a merged branch, `--no-merges` counts **4**, not 3. It should explicitly say 2 commits on `main` + 1 commit on a side branch merged with `--no-ff` (= 3 non-merge commits).
     - Both parents of the merge must modify `src/` (or resolve a conflict in `src/`); if only one parent modified `src/`, `git log -- src/**` drops the merge via TREESAME history simplification even without `--no-merges`, letting mutant `M-d` survive.

8. **`render_digest` subject cap and `Files` table bare filenames**
   - **Location:** Spec `Change` item 5 (`drift_report` vs `render_digest`), `Tests` item 5 (`test_render_digest_caps_subjects_at_five`), `Files` table row 2.
   - **Issues:**
     - Item 5 puts `<first 5 lines>` only under `drift_report`, but test 5 tests `render_digest` directly; specify that `render_digest` also slices `row["subjects"][:SUBJECTS_SHOWN]`.
     - `Files` table row 2 lists bare filenames (`cloud-bridge.md`, `vector-store.md`, `hermes-phase1-monitoring-scope.md`) instead of full repo-relative paths (`docs/architecture/...`), which can trip scope checks at land time.

---

### NIT

1. **Off-by-one line references (against `18c969e8`):**
   - `.githooks/pre-commit`: `Before You Start` cites `:58-76` and `:64`; `Change` item 4 cites `:64`. Actual lines are `:59-77` and `:65` (`:64` is `[[ -n "${_f}" ]] || continue`).
   - `scripts/tests/bin/test_docs_regen.py`: `Before You Start` cites `fixture :17-31`; actual `def fixture` is `:16-30`.
2. **`scripts/docs-regen.py` `git ls-files` error handling and env hygiene:**
   - Wrap the per-glob `subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", glob], ...)` in `try/except (OSError, subprocess.CalledProcessError)` → `raise ValueError(...)` (matching `tracked_docs` at `:24-25`) so git failures exit 2 without a traceback, and pop `GIT_LITERAL_PATHSPECS` / `GIT_GLOB_PATHSPECS` from the subprocess env so ambient git env vars cannot break `**` matching.
3. **Test 6 token fixture & `render_digest` doc escaping:**
   - Construct the `ghp_` token in test 6 at runtime (e.g. `"ghp_" + "a" * 36`) to avoid secret-scanner / GitHub push-protection false positives on a literal token in test source.
   - Escape `&`, `<`, `>` on `row["doc"]` as well as subjects in `render_digest`, and skip fenced code blocks when locating H1 in `parse_covers`.

---

### Verification / Gate Output

- **Machine:** `m4` (`hostname && uname -n`)
- **Read-only compliance (`git status --short`):**
  ```
  (no output — working tree clean)
  ```
- **Files changed:** none (read-only review; no files edited, no networked commands run, no post-`18c969e8` spec revision read).
