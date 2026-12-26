# Review: current release rule, spec rev 1 (Neon, blind)

**Date:** 2026-12-25
**Reviewer:** `gemini-4-neon-medium` through `bin/k3dm-codex-dispatch start --role review`
**Result for the spec:** all six findings taken in (rev 2)

### Findings (most severe first)

1. **Rule 3 contradicts `must_not: a branch below the highest release tag is chosen` when the just-released branch is deleted**
   - **Spec:** `## Change` ("The rule", item 3) and `## Acceptance` (`must_not`).
   - **Concrete case:** Suppose `v1.51.1` is tagged, `k3d-manager-v1.51.1` is deleted after release before `v1.51.2` is cut, and an older branch `k3d-manager-v1.50.1` remains on `origin`. No branch is open (`v1.50.1 < v1.51.1`), so Rule 3 ("No open branch ... as today, the highest branch") returns `k3d-manager-v1.50.1` — below the highest release tag `v1.51.1`. `scripts/lib/waiting_queue.py:36-62` (`release_head()`) has no `current` floor and returns `k3d-manager-v1.50.1`; `bin/k3dm-hermes:845-872` also switches to `k3d-manager-v1.50.1` whenever `current` is older than `v1.50.1`. Even with a tagged older branch (`k3d-manager-v1.51.0`), deleting `k3d-manager-v1.51.1` before cutting the next branch causes Rule 3 to jump backwards to `v1.51.0`.
   - **Smallest change to spec:** Under Rule 3, state that when release tags exist, fallback only considers branches `>= highest_tag` (returning `None` if none qualify, so Hermes keeps `current` and `waiting_queue.release_head()` raises `LookupError`); or narrow `must_not` to "an old branch below the highest release tag is not treated as open" and specify the Rule 3 behavior explicitly when only `< highest_tag` branches exist.

2. **Wrong documentation file in Change item 4 and `## Files`**
   - **Spec:** `## Change` item 4 (`docs/guides/grafana-dashboards.md` at "Auto") and `## Files`.
   - **Concrete case:** `docs/guides/grafana-dashboards.md` is the dashboard index and does not mention "Auto" or `k3dm_bug_current_release_info`. The "Auto (current)" documentation is in `docs/guides/grafana-dashboards/k3dm-bugs.md`. Because `k3dm-bugs.md` is omitted from `## Files`, editing the right file would be blocked by the dispatch scope guard.
   - **Smallest change to spec:** Replace `docs/guides/grafana-dashboards.md` with `docs/guides/grafana-dashboards/k3dm-bugs.md` in `## Change` item 4 (at "Auto (current)") and in `## Files`.

3. **Existing CLI sandbox tests in `test_waiting_queue.py` will break and are not named (plus off-by-one line citation)**
   - **Spec:** `## Tests` ("Existing tests that change").
   - **Concrete case:** `_make_cli_sandbox` in `scripts/tests/bin/test_waiting_queue.py` copies individual library files into a scratch repo and does not copy `scripts/lib/release_branches.py`. Once `scripts/lib/waiting_queue.py` imports `release_branches`, `test_cli_modes_write_only_ci_red_state_and_red_success_is_positive_control` (`test_waiting_queue.py:386`) and `test_cli_n6_escapes_error_titles_checks_and_slack_message` (`test_waiting_queue.py:413`) will fail with `ModuleNotFoundError`. Also, the argument assertion cited as `test_waiting_queue.py:66` is on `test_waiting_queue.py:65`.
   - **Smallest change to spec:** Add `test_waiting_queue.py:338-346` (`_make_cli_sandbox`: copy `scripts/lib/release_branches.py`) to "Existing tests that change", and fix `:66` to `:65`.

4. **`must_not: the remote promote accepts another branch than today` has no tag-aware test if the worker treats existing tests as sufficient**
   - **Spec:** `## Tests` (`test_the_promote_mover_still_wants_the_highest_branch` ... "if no test there says so already; the worker names the one that does") and `## Acceptance` (`must_not`).
   - **Concrete case:** All existing branch-selection tests in `scripts/tests/bin/test_promote_mover.py` have no `refs/tags/v*` release tags. Under Rule 3 ("no release tag at all -> highest branch"), every existing test would still pass even if `promote_mover.py` were mistakenly switched to `current_release_branch()`. Leaving the new test conditional invites the worker to skip it.
   - **Smallest change to spec:** Make `test_the_promote_mover_still_wants_the_highest_branch` mandatory in `scripts/tests/bin/test_promote_mover.py` with a release tag (e.g., `v1.51.1`) and two open branches (`k3d-manager-v1.51.2`, `k3d-manager-v1.52.0`), asserting `k3d-manager-v1.51.2` is refused (`not_newest_branch`) and `k3d-manager-v1.52.0` is selected.

5. **Missing and inaccurate entries in `## Contract readers`**
   - **Spec:** `## Contract readers` (`state["index_ref"]`).
   - **Concrete case:** Three Hermes readers of the chosen ref are omitted: `scripts/index-docs.py` (`bin/k3dm-hermes:1011-1013`), `hermes.retrieval_eval.probe` (`bin/k3dm-hermes:1047`), and `_read_urgent_bugs` via `state["index_fetched"]["ref"]` (`bin/k3dm-hermes:968`, `:1267-1273`). Conversely, `scripts/lib/webhook/bug_count.py:119` is listed as receiving `K3DM_INDEX_REF` from Hermes, but it runs in the webhook server process (falling back to `@{upstream}` at `bug_count.py:121-125`), not under Hermes.
   - **Smallest change to spec:** Add `scripts/index-docs.py` (`bin/k3dm-hermes:1012`), `hermes.retrieval_eval.probe` (`bin/k3dm-hermes:1047`), and `_read_urgent_bugs` (`bin/k3dm-hermes:968`, `:1267`) to `## Contract readers`, and clarify that `scripts/lib/webhook/bug_count.py:119` reads `K3DM_INDEX_REF` only from the webhook environment (not from Hermes).

6. **Three edge-case choices left open in `release_branches.py` and `_current_release_branch`**
   - **Spec:** `## Change` items 1 and 2.
   - **Concrete case:** (a) `scripts/lib/waiting_queue.py:15`, `:57` requires a 40-char lowercase hex SHA (`SHA_RE`), whereas `bin/k3dm-hermes:858-866` did not validate the SHA; the spec does not say whether `current_release_branch` validates the SHA. (b) Rule 3 ("no release tag at all") does not explicitly state that `is_open` is `False` (required so `test_hermes_checkout_lag.py:178` does not downgrade `current`). (c) Item 2 does not state what `_current_release_branch` does when `git ls-remote` exits 0 with no matching release branches (`current_release_branch` returns `None`): return `current` without appending to `lookup_failed` (matching `bin/k3dm-hermes:867-868`).
   - **Smallest change to spec:** State in `## Change` items 1–2 that `current_release_branch` ignores lines whose first field is not a 40-char lowercase hex SHA, returns `is_open=False` for Rule 3 (including no release tags), and that `_current_release_branch` returns `current` without appending to `lookup_failed` when `current_release_branch` returns `None`.

### Priority (from the bug text alone)

**Priority:** P2 — dashboards, daily P0/P1 reminders, and waiting-queue CI checks are degraded while two release branches are open, with a workaround (merging `v1.51.2` into `v1.52.0` or pinning `K3DM_INDEX_REF`; `make hub-deploy` is unaffected).

### Files changed

None (review only; `git status --short` is empty).

VERDICT: READY WITH FIXES
