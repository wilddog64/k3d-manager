# Neon review: process-size check rev 2 (gemini-4-neon-high, 2026-12-20)

**Verdict: READY WITH FIXES**

Read-only blind review of `process-size-check.md` (rev 2) against the repository at `HEAD` (`7852a197`, host `m4-air.local`). No files were modified.

---

### Status of rev 1 findings (`B1`–`B10` from `2026-12-20-process-size-check-neon.md`)

| Rev 1 ID | Status | Summary |
|---|---|---|
| **B1** | **partly closed** | Switched to `**Intent approved:**`, line-anchored `docs/plans` + `docs/bugs`, excluded `docs/plans/review-*`, defined multi-date and undated rules, updated Facts. **Remaining:** `standing rule` check on the matched line is dead code for `**Intent approved:**` (`spec_intent.py:229-243` forbids trailing text after the date; 0 hits repo-wide) and 17 older review briefs outside `docs/plans/review-*` are still counted; undated-note scope (target month vs both months) is unspecified. |
| **B2** | **partly closed** | Switched to REST `GET`, documented endpoints, `pulls` early stop, review exclusions, and combined medians + `not read: <names>`. **Remaining:** all-6-repos-failed case reports `0` merged PRs instead of `not read` (violating `PS-N3`); endpoints 3–4 omit pagination stop (`len < 100`) and nullable `user` handling. |
| **B3** | **closed** | `scripts/etc/machine/not-installed.list`, `bin/k3dm-hub-deploy`, and `scripts/tests/bin/hub_deploy.bats` are in `Change` 5, `Files`, `Contract readers`, and `Rules`. |
| **B4** | **closed** | Moved tests to `scripts/tests/bin/test_process_size.py`, collected by `Makefile:1823` and `.github/workflows/ci.yml:234-238`. |
| **B5** | **partly closed** | Full timestamp with UTC offset, local timezone across all sources, missing `rules.md` → `n/a`, year rollover, and `GIT_COMMITTER_DATE` are fixed. **Remaining (blocking):** `git rev-list --before=<ts>` is **inclusive** (`<=`), so passing `<end of month>` (`YYYY-MM-01T00:00:00-08:00`) includes commits at `00:00:00` on the 1st and fails T2. |
| **B6** | **closed** | Keyed by `(version, slug)`, review check covers `role` (`review`/`verify`) + `review-` prefix, deduplicated multiple lands in a month, honours `K3DM_WORKTREE_ROOT` + `--ledger`, handles 0 landed (`n/a`) and missing ledger (`not read`). (Minor cross-month re-land and `bool` `ts` edge cases noted below.) |
| **B7** | **closed** | Mean corrections selected (backed by prototype), exact integer inequalities specified, `before == 0` / `n/a` / `not read` handled, `now <= before` specified. (Minor Signal text edge cases noted below.) |
| **B8** | **closed** | Rider integrated into `Change` 2, `Contract readers`, `T9`, and `PS-N4`. |
| **B9** | **partly closed** | Switched T7 to `sys.addaudithook` via `sitecustomize.py` on `PYTHONPATH` with a readable `.claude/projects/x.jsonl`, added `K3DM_SLACK_NOTIFY_BIN`, `--dry-run --post` → exit 2, and `--dry-run` positive control. **Remaining (blocking):** T7 does not assert that `bin/k3dm-process-size` itself produced a non-empty audit log, so an unloaded `sitecustomize.py` passes vacuously. |
| **B10** | **partly closed** | `EnvironmentVariables` (`HOME`, `PATH`), `mkdir -p`, `uninstall-power-watch`, and T10 added. **Remaining (blocking):** `Change` 4 copies `install-dispatch-metrics` (`Makefile:154`, placeholder `{{REPO_ROOT}}`) while `Change` 5 uses `test-metrics` placeholder `{{K3DM_REPO_ROOT}}` (and writes `make -C` instead of `/usr/bin/make -C`). |

---

### Blocking findings

1. **R2-B1 — `git rev-list -1 --before=<end of month>` is inclusive (`<=`) and breaks T2's exact `00:00:00` boundary (from B5)**
   - **Evidence:** `process-size-check.md:47` defines `<end of month>` as `YYYY-MM-01T00:00:00` of the next month (excluded). Line 51 passes that value directly to `git rev-list -1 --before=<end of month, full time stamp with offset> HEAD`. Tested live in a temporary repo on `m4-air.local` with two commits (`2026-11-30T23:59:59-08:00` and `2026-12-01T00:00:00-08:00`): `git rev-list -1 --before=2026-12-01T00:00:00-08:00 HEAD` returns the **`2026-12-01 00:00:00 -0800`** commit (14 lines), directly failing T2 (`process-size-check.md:107`). Passing `--before=2026-11-30T23:59:59-08:00` returns the `23:59:59` commit (10 lines).
   - **Fix:** Change line 51 to pass `end of month minus 1 second` (e.g. `(end_dt - timedelta(seconds=1)).isoformat()`, or `--before=@<end_epoch - 1>`).

2. **R2-B2 — Placeholder mismatch between `Change` 4 (`install-dispatch-metrics` → `{{REPO_ROOT}}`) and `Change` 5 (`{{K3DM_REPO_ROOT}}`) breaks T10 (from B10)**
   - **Evidence:** `Change` 4 (`process-size-check.md:90`) says ``install-process-size` copies `install-dispatch-metrics``. At `Makefile:154`, `install-dispatch-metrics` substitutes `{{REPO_ROOT}}` (not `{{K3DM_REPO_ROOT}}`) and creates `$(HOME)/.local/share/k3d-manager/logs`. Meanwhile `Change` 5 (`process-size-check.md:94`) copies `com.k3d-manager.test-metrics.plist.tmpl:10-14`, which uses `{{K3DM_REPO_ROOT}}` (substituted by `install-test-metrics` at `Makefile:192`) and `/usr/bin/make`. Copying `install-dispatch-metrics`'s `sed` command leaves `{{K3DM_REPO_ROOT}}` unexpanded and fails T10's `no {{` check. Also, `Change` 5 writes `make -C {{K3DM_REPO_ROOT}}` without `/usr/bin/make`; `launchd` `ProgramArguments[0]` must be `/usr/bin/make`.
   - **Fix:** State explicitly in `Change` 4 that `sed` replaces `{{K3DM_REPO_ROOT}}` and `{{HOME}}` (matching `Change` 5), and write `/usr/bin/make` explicitly in `Change` 5's `ProgramArguments`.

3. **R2-B3 — T7 (`PS-N1`) can pass vacuously if `sitecustomize.py` fails to load in `bin/k3dm-process-size` (from B9)**
   - **Evidence:** `process-size-check.md:112` runs `bin/k3dm-process-size` with `sitecustomize.py` on `PYTHONPATH`, checks that no logged event names `.claude`, and runs a *separate* two-line script as the positive control. Python's `site.py` silently ignores errors in `sitecustomize.py`, and if `bin/k3dm-process-size` ever runs with `-I`/`-S` or alters `PYTHONPATH` before spawning a child, the tool's audit log is empty (`0` events) and T7 passes even on both `PS-N1` mutants while the separate two-line positive control still passes.
   - **Fix:** Require T7 to assert that `bin/k3dm-process-size`'s own run wrote a non-empty audit log containing at least one expected event from the tool (e.g., `subprocess.Popen` for `git` or `open` of the ledger/report), and note that `sitecustomize.py` must avoid recursive `open()` inside its `open` audit hook (open the log fd before `sys.addaudithook` or guard recursion).

4. **R2-B4 — `standing rule` exclusion on the matched approval line is dead code for `**Intent approved:**`, and 17 historical review briefs outside `docs/plans/review-*` are still counted (from B1)**
   - **Evidence:** `scripts/lib/spec_intent.py:229-243` rejects any trailing text after `operator, YYYY-MM-DD` on `**Intent approved:**`, forcing standing-rule notes onto an adjacent line (`**Intent approval words:**` or `**Approval words and scope:**`, e.g. `docs/plans/release-pr164-v1.45.0-review.md:98-99` and `docs/plans/review-2026-12-20-process-size-check-rev2.md:5-6`). Running the rev 2 rule against `HEAD` (`7852a197`) gives **0** lines excluded by `standing rule`, while **17** older review briefs not prefixed `docs/plans/review-` (`docs/plans/release-*-review*.md` — 10 files, `docs/plans/dirused-*-review.md` — 7 files) are counted as `2026-11` approvals.
   - **Fix:** Either (a) exclude review briefs by filename pattern (`docs/plans/review-*` and `docs/plans/*-review*.md`, excluding `*-review-fixes.md` which are build specs) and/or check the immediately adjacent `**Intent approval words:**` / `**Approval words and scope:**` line for `standing rule`, OR (b) explicitly keep the simpler `docs/plans/review-*` + same-line rule and document the 17 pre-December `*-review.md` files as a known historical caveat in `Facts` and `README.md` (so the worker does not guess whether to widen the filter).

5. **R2-B5 — When all 6 GitHub repos fail to read, PR rows report `0` merged PRs instead of `not read`, violating `PS-N3` (from B2)**
   - **Evidence:** `process-size-check.md:60` says: *"The report shows, for all readable repos together, the number of merged PRs and the median of 2, 3 and 4 (`n/a` with no PR). If any call for a repo fails or gives no valid JSON, the whole repo is left out of both months and the report names it: `not read: <names>`."* When 0 of 6 repos are readable, that rule prints `0` merged PRs rather than `not read`, conflicting with `PS-N3` (`process-size-check.md:169`).
   - **Fix:** Specify that when no repo in the list was readable, all PR rows show `not read` (same as `--no-github`), plus the `not read: <names>` note.

6. **R2-B6 — `Makefile` `export MONTH` fails on macOS GNU Make 3.81 if written target-specifically, and T8's `make process-size MONTH='2026-11; touch x'` runs without `--no-github` under `tripwire.sh`**
   - **Evidence:**
     - `m4-air.local` runs `GNU Make 3.81`. Tested live: `process-size: export MONTH` fails with `make: *** No rule to make target 'export', needed by 'process-size'. Stop.`. The working pattern in this repo is `ifneq ($(filter process-size process-size-post,$(MAKECMDGOALS)),)` / `export MONTH` / `endif` (`Makefile:72-74`).
     - In T8 (`process-size-check.md:113`), `make process-size MONTH='2026-11; touch x'` invokes `bin/k3dm-process-size` without `--no-github` under `tripwire.sh:46`. If the tool calls `gh api rate_limit` before validating `--month`, T8 fails the tripwire. Also, bare `touch x` targets the live repo root instead of `tmp_path`.
   - **Fix:** Cite the `Makefile:72-74` `ifneq ($(filter ...))` + `export MONTH` pattern in `Change` 4; state in `Change` 1 that `--month` and `--dry-run --post` are validated before any `gh`, `git`, or filesystem call; and in T8 target `tmp_path / "x"` (e.g. `MONTH=f"2026-11; touch {tmp_path / 'x'}"`).

---

### Non-blocking findings

1. **R2-NB1 — Counting edge cases & caveats to specify or document in `README.md`**
   - **Approvals:**
     - An approval dated `operator, 2026-11-30` but committed on `2026-12-01` is dropped by both months (absent at `<Nov commit>`, wrong month at `<Dec commit>`). Document in `docs/process/size/README.md`.
     - Capitalised `Operator, 2026-11-05` exists in `docs/bugs/2026-11-05-sudoers-passwordless-rules-grant-root-escalation.md:11`; state whether `operator, YYYY-MM-DD` matching is case-insensitive.
     - Clarify whether the `undated approval lines` note prints the cumulative count at `<month commit>` only, or both months.
   - **Dispatch:**
     - If the same `(version, slug)` lands in Month A and lands again in Month B, "`resume` events of those tasks with `ts` up to their last `land` in the month" counts Month A's pre-land resumes a second time in Month B. Either bound resumes from after the prior month's last `land` (if any) or document the single-month-land assumption.
     - Guard Python `isinstance(True, (int, float))` and non-finite floats (`NaN`/`inf`) when validating ledger `ts` (and `rate_limit` `remaining`/`reset`), ignore events without a non-empty string `slug` (matching `bin/k3dm-dispatch-metrics:947`), and treat `OSError` reading the ledger file as `not read`.
   - **PRs:**
     - State explicit pagination stop (`len(page) < 100`) and non-list JSON validation for endpoints 3 (`commits`) and 4 (`reviews`), and guard nullable `pr["user"]` / `review["user"]` (`None` for deleted accounts).
     - Add to `docs/process/size/README.md`: (a) merging `main` into a PR branch ("Update branch") causes `commits?sha=<head.sha>&since=<created_at>` to count `main` commits committed since `created_at`; (b) `since` is inclusive (`>=`); (c) multiple thread replies by a non-author reviewer each create a `COMMENTED` review object.

2. **R2-NB2 — Small ambiguities a worker would otherwise have to guess**
   - **Signal formatting (`process-size-check.md:64-70`):** Clarify that Case 1 (`Signal: not computed (ledger not read)`) does **not** append ` — not compared: ...`, and unify the `<names>` tokens across lines 66 and 69 (`approvals`, `rules lines`, `mean corrections` vs `approvals`, `rules`, `corrections`).
   - **Report table & `--post` path (`process-size-check.md:62,83`):** Clarify negative/zero `%` formatting (e.g. `-12%`, `0%`), and specify a fallback when `--out` is outside `--repo` (`Path.relative_to` raises `ValueError` in T6 if `--out` is `tmp_path / "out"` and `--repo` is `tmp_path / "repo"`).
   - **GitHub budget `reset` field (`process-size-check.md:76`):** Specify fallback (`unknown` or `GitHub budget unknown`) if `resources.core.reset` is missing/non-numeric when `remaining < 1000`.
   - **T4 & T9 stub expectations (`process-size-check.md:109,114`):** Note explicitly that T4's `gh` stub must also answer `gh api rate_limit` (remaining ≥ 1000) since T4 omits `--no-github`, and T9's `remaining = 1000` positive control needs the stub to answer the 6 repos' `pulls` calls (e.g. `[]`) so the report can be written.
   - **`What NOT to do` vs T10 (`process-size-check.md:149,115`):** Line 149 says *"Do not run `make install-process-size`..."* while T10 runs `make install-process-size` and `make uninstall-process-size` with `K3DM_AGENT_LOAD=0` and a scratch `HOME`. Qualify line 149 with *"against the real `HOME` (outside T10's scratch `HOME` with `K3DM_AGENT_LOAD=0`)"*.
   - **Timezone in tests:** Note that tests should invoke `bin/k3dm-process-size` as a subprocess with `TZ=America/Los_Angeles` (or call `time.tzset()` if calling library functions in-process) so `datetime.astimezone()` uses `America/Los_Angeles` on both macOS and `ubuntu-24.04`.

---

### Verification against the six brief checks

1. **Facts vs code:** Verified against `bin/k3dm-codex-dispatch:11,80,86,697,1280,1282,1729,1980,2187`, `bin/k3dm-dispatch-metrics:845,929,945-949`, `scripts/lib/spec_intent.py:229-243`, `bin/k3dm-slack-notify:5`, `bin/k3dm-power-watch:42`, `com.k3d-manager.test-metrics.plist.tmpl:16-22`, `Makefile:147-164,190-205,1823`, `bin/k3dm-hub-deploy:249-250`, `scripts/tests/bin/hub_deploy.bats:1185-1197`, `scripts/tests/bin/machine_setup.bats:264-276`, and `scripts/tests/tripwire.sh:46,96-117`. Prototype repo numbers match `HEAD` (`2026-10`: `n/a`/79/214; `2026-11`: 277/524/339; `2026-12`: 380/247/443, +1 approval from rev 2 itself). All Facts hold except the `--before` inclusivity gap (`R2-B1`) and `standing rule` dead-code nuance (`R2-B4`).
2. **Counts & Signal (`Change` 1):** Checked; gaps reported in `R2-B1`, `R2-B4`, `R2-B5`, `R2-NB1`, and `R2-NB2`.
3. **`must_not` (`PS-N1`–`PS-N4`):** `PS-N2` (T6) and `PS-N4` (T9) go red on both missing-protection and named mutants. `PS-N1` (T7) catches `Path.glob` (`os.scandir` audit event, proven live) and `open` inside `try/except OSError` (`open` audit event, proven live) **only** once `R2-B3` ensures the hook actually ran inside `bin/k3dm-process-size`. `PS-N3` (T3/T4) catches single-repo and bad-line silent skips; all-repos-failed needs `R2-B5`.
4. **Operator policy answers:** No contradictions. Separate tool + Makefile targets; never opens `~/.claude`; `make process-size` never posts (`--post` only via `make process-size-post` / monthly LaunchAgent).
5. **T1–T10 on macOS, `ubuntu-24.04` CI, and `tripwire.sh`:** Portable across BSD/GNU `sed` (no `-i`), `plistlib`, `tzdata` (`America/Los_Angeles`), and `sitecustomize.py` on `PYTHONPATH` (no `sitecustomize.py` exists in the repo; `PYTHONPATH` precedes stdlib on both macOS and Ubuntu), provided `R2-B1`, `R2-B2`, `R2-B3`, and `R2-B6` are fixed.
6. **Worker guesses:** Covered in `R2-B2`, `R2-B6`, `R2-NB1`, and `R2-NB2`.

---

### Completion report

- **Host verified:** `m4-air.local` (`hostname && uname -n`)
- **Files modified:** none (read-only review; `git status --short` empty)
- **Rules gates / test output:** none defined in the read-only review brief (`review-2026-12-20-process-size-check-rev2.md`); no `.sh` files touched (`shellcheck` N/A); no tests deleted or weakened; no credentials, tokens, or secrets in any changed file.
