# Neon blind review: t-rex page child B1, rev 2 (2026-12-18)

**Adjudication (Claude, checked against the code):** all 10 accepted and folded into rev 3. Finding 5 adjusted: bug docs without a Status line are ignored when dated before 2026-11-01 (9 old files; they would block k3d-manager for ever). Finding 9 (running work) goes to the operator.

Verdict: **NOT READY**

1. **Blocker** — `t-rex-waiting-page-child-b1-repo-facts.md`: `ahead == 0` yields `promote.state: "nothing"` even when `commit != head`.
   - `git rev-list --count <commit>..<head>` returns `0` whenever `head` is an ancestor of `commit` (for example, if `k3d-manager-v1.51.0` is deleted and `head` falls back to `main` while `deploy/hub` is ahead of `main`, or after a force-push rollback). That silently reports `nothing` on a mismatched deployment.
   - **Fix:** Return `promote.state: "nothing"` only when `commit == head` (and `ahead == 0`). When `ahead == 0` and `commit != head`, return `promote.state: "unknown"` (with `ahead: null` or an explicit mismatch detail) and cover this in test 5 or 6.

2. **Blocker** — `t-rex-waiting-page-child-b1-repo-facts.md`: Stale `ahead` / `promote.state` when the 300 s repo cache expires while the 600 s place cache is still valid.
   - At `t = 301 s`, `head` can advance while the cached `place` entry is still valid for 5 more minutes. If `ahead` is cached inside the place entry, `ahead: 0` and `promote.state: "nothing"` are shown as current for the new `head`. Also, TTL checks that only test `now - checked_ts <= ttl` accept future timestamps from a damaged/skewed cache indefinitely.
   - **Fix:** Cache only the remote place reading (`commit`, `checked_ts`, status) — never `ahead` — and always recompute `ahead` locally from `(cached_place.commit, current_head)` (returning `null` / `unknown` if `--offline` and a commit is missing locally). Require `0 <= now - checked_ts <= ttl` on all cache lookups.

3. **Blocker** — `t-rex-waiting-page-child-b1-repo-facts.md` and `L160-L165`: Concurrent runs and the 15 s deadline can exceed the 600 s `kgi-vm` SSH rate limit and hang past `k3dm-trex-source`'s 20 s limit.
   - Holding `flock` only around cache replacement allows overlapping invocations to both see an expired cache, both run `ssh kgi-vm` / `gh api`, and let the slower run clobber the faster run's fresher `projects.json`.
   - Sequential per-repo calls (`ls-remote` + `gh api` + `ssh kgi-vm`, each up to 12 s) can exceed the 15 s overall budget; if the 15 s deadline abandons an in-flight `ssh kgi-vm` without recording a failed `checked_ts`, t-rex's 30 s refresh will retry `ssh kgi-vm` every 30 s.
   - Python's `ThreadPoolExecutor` registers an `atexit` handler that joins non-daemon worker threads on interpreter exit even after `shutdown(wait=False)`, so a hung child process can block `bin/k3dm-trex-projects` past `bin/k3dm-trex-source`'s 20 s timeout (`source-error/projects`).
   - **Fix:** Cap every child process timeout to `min(12, remaining_overall_budget)` and terminate/kill children on deadline expiry; merge per-repo/per-place cache entries by re-reading under `flock` before writing; record a `place` attempt timestamp (or in-flight stamp) before/on timeout so `kgi-vm` is never contacted more than once per 600 s even under overlap or timeout.

4. **Blocker** — `t-rex-waiting-page-child-b1-repo-facts.md` and `L69`: `pr_checks.overall()` contradicts the `cancelled` -> `failed` rule.
   - Change 1 directs the module to use `pr_checks`, but `pr_checks.py` omits `"cancelled"` from `FAILED`, so `pr_checks.overall([{"state": "cancelled"}])` returns `"success"`. The spec also omits precedence when one check is `failed` and another is `running`, and omits `ci.passed` / `ci.total` values when `ci.state == "unknown"`.
   - **Fix:** Specify that `trex_projects.py` must not call `pr_checks.overall()` (reuse only `pr_checks.RUNNING`), classify with an explicit pass allowlist `("success", "skipped", "neutral")`, treat all other completed conclusions (including `cancelled` and `None`) as `failed`, state precedence `failed` > `running` > `passed` (`none` for 0 checks), and specify `passed: null, total: null` for `unknown`.

5. **Blocker** — `t-rex-waiting-page-child-b1-repo-facts.md` and `L80-L81`: Missing/damaged local inputs can silently produce `ready` or `not_used`, and the Priority rule breaks on closed docs.
   - `project-places.list` missing, unreadable, malformed, or having an unknown `kind` is unspecified (silently skipping yields `places: []` -> `not_used`), as is >1 place per repo.
   - The `dispatches` source is unspecified: `k3dm-codex-dispatch` returns `[]` with exit 0 when `ledger.jsonl` is missing (making `dispatches` pass), and both `k3dm-codex-dispatch` and `waiting_queue.py` silently ignore corrupt JSON lines. (`waiting_queue.dispatches()` also ignores `event == "close"` and `project`.)
   - Missing `docs/bugs` (`Path.glob` returns `[]`), unreadable bug files, and docs with `Status: REOPENED` (real file: `docs/bugs/2026-10-23-api-cluster-status-posts-to-command-channel.md`) or missing `**Status:**` (11 real files in `docs/bugs/`) are unspecified. Meanwhile, line 55 ("A doc without a readable Priority counts as a fail there") omits "open", which would fail `k3d-manager` on hundreds of historical `CLOSED`/`FIXED` docs lacking `Priority` (e.g. `docs/bugs/2026-10-02-grafana-overview-readable-title-collides-with-stock-dashboard.md`).
   - **Fix:** Fail closed (`unknown`) on missing/malformed `project-places.list`, unknown `kind`, missing/unreadable/corrupt `ledger.jsonl`, or missing/unreadable `docs/bugs`; define multi-place aggregation; read `ledger.jsonl` directly with `land`/`abandon`/`close` and `project` semantics; treat `OPEN` and `REOPENED` as open and scope the missing-Priority failure rule to open/reopened docs only; add tests for these cases under `B1-N1`.

6. **Blocker** — `t-rex-waiting-page-child-b1-repo-facts.md` and `L145-L146`: Fetch rules do not prevent SSH TTY prompts, `git gc --auto`, or worktree/non-tip fetch failures.
   - `GIT_TERMINAL_PROMPT=0` does not stop `ssh` from opening `/dev/tty` on an SSH remote.
   - `git fetch` can trigger `gc --auto` / `maintenance --auto` in a clone or shared worktree object store.
   - `git cat-file -e <commit>` accepts non-commit objects (`<commit>^{commit}` is needed); in a linked worktree `.git` is a file so `FETCH_HEAD` is at `git rev-parse --git-path FETCH_HEAD`; and in local scratch repos (test 13), fetching a non-tip commit fails unless `uploadpack.allowReachableSHA1InWant=true` is set on the scratch origin.
   - **Fix:** Run git with `stdin=subprocess.DEVNULL`, `start_new_session=True`, `SSH_ASKPASS_REQUIRE=never`, and `-c gc.auto=0 -c maintenance.auto=0` (and `GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=10"` when `core.sshCommand` is unset). Use `<commit>^{commit}`, clarify `B1-N5` to "ref, index, or working-tree file" (since fetching writes `.git/objects`), and have test 13 check `git rev-parse --git-path FETCH_HEAD` across a linked worktree and a non-tip commit.

7. **Should** — `t-rex-waiting-page-child-b1-repo-facts.md`: Substring filename bug ownership fails unsafely for `k3d-manager` and `tw-stock-demo`.
   - Substring matching (`"trex" in filename`) routes any future `k3d-manager` bug mentioning `trex` (e.g. `2026-12-20-k3dm-trex-source-...md`) to `t-rex`, so `k3d-manager` would miss its own P0/P1 and could report `ready` (unsafe).
   - Conversely, real docs without `tw-stock` in the filename (e.g. `2026-12-15-tailscale-policy-file-missing-live-tag-kgi-rules.md`) default to `k3d-manager`, which is unsafe for `tw-stock-demo` if a P0/P1 `kgi-`/`stock-demo-` bug is filed without `tw-stock` in its filename.
   - **Fix:** Prefer an explicit `**Repo:**` / `**Project:**` header when present, and exclude `k3dm-` prefixes from non-`k3d-manager` filename matches so `k3dm-trex-*` bugs stay on `k3d-manager`.

8. **Should** — `t-rex-waiting-page-child-b1-repo-facts.md` and `L72-L75`: Undefined `head` when default branch is missing, unspecified tag/branch regexes, and missing `K3DM_*` env overrides.
   - If `refs/heads/<default_branch>` is absent on origin (empty repo or renamed default branch), `head` is undefined. For scheme `branch`, release tags are `vX.Y.Z` (while branches are `k3d-manager-vX.Y.Z`) and `git ls-remote --tags` emits `^{}` peeled refs. Also, `bin/k3dm-trex-projects` does not specify honoring `K3DM_PROJECTS_LIST` and `K3DM_WORKTREE_ROOT` as other tools do (`waiting_queue.py`, `L155`).
   - **Fix:** Specify `head: null` (and `ci`/`promote` `unknown`) when the default branch is absent, state exact tag/branch regexes ignoring `^{}`, and require honoring `K3DM_PROJECTS_LIST` and `K3DM_WORKTREE_ROOT`.

9. **Should** — `t-rex-waiting-page-child-b1-repo-facts.md`, `L106`, and `L142`: Running-dispatch policy and `B1-M2` / test 9 TTL gap.
   - Line 51 blocks promote only on *exited* unlanded dispatches, allowing `promote.state: "ready"` while a build dispatch is still running; confirm with the operator if this is intended.
   - `B1-M2` ("a second run within 300 s starts no git, gh or ssh process") only holds after a *good* read (failed repo reads expire in 60 s), and test 9 does not assert the 60 s failed-repo TTL.
   - **Fix:** Confirm the running-dispatch rule with the operator, qualify `B1-M2` as "after a good read", and add 59 s / 61 s failed-repo checks to test 9.

10. **Nit** — `t-rex-waiting-page-child-b1-repo-facts.md`: `k3dm-trex-source` sets `max_workers` to `3 if papercut_path.exists() else 2`.
    - **Fix:** Note that adding `bin/k3dm-trex-projects` must increase `max_workers` to `2 + int(papercut_path.exists()) + int(projects_path.exists())` so all four sources run concurrently, and allow `hub-ref` to reuse `refs/heads/deploy/hub` from the repo's `git ls-remote --heads --tags origin` output.

**Changed files:** none (read-only blind review).
