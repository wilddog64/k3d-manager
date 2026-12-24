**Verdict: NOT READY**

Read-only blind review of `docs/plans/process-size-check.md` against the repository at HEAD (`e086f712`, host `m4-air.local`). No files were modified.

---

### Blocking findings

1. **B1 — Approvals rule targets the wrong header (`**Intent approval words:**` instead of `**Intent approved:**`), misses ~80% of intent approvals, and retroactively inflates December on standing-rule quotes**
   - **Evidence:**
     - The canonical dated approval header enforced by `scripts/lib/spec_intent.py:229-243` is `^\*\*Intent approved:\*\*\s*[^,\n]+,\s*\d{4}-\d{2}-\d{2}\s*$`.
     - Across all 4,236 `docs/**/*.md` files at HEAD:
       - `**Intent approved:**` appears on **1,007 lines** (885 with `operator, YYYY-MM-DD`: 3 in `2026-10`, **403 in `2026-11`**, **479 in `2026-12`**), yet is omitted from both Facts and Change.
       - `**Intent approval words:**` appears on **535 lines** (not 528), of which **439 lines (82%) have no `operator, YYYY-MM-DD`** (e.g. `docs/bugs/2026-11-09-bats-python-yaml-picks-first-python3-on-path.md:13-14`). Only 96 lines match `operator, YYYY-MM-DD` (**1 in `2026-11`**, **95 in `2026-12`**), creating a fake 95x jump from formatting drift alone. All 96 files already carry a dated `**Intent approved:**` line.
       - **25 of those 95** `**Intent approval words:**` lines (and **56** `**Intent approved:**` lines) are review briefs repeating the standing rule from `2026-12-15` (e.g. `docs/plans/review-2026-12-20-process-size-check.md:5-6`). Every review brief written in 2027 will keep inflating `2026-12`.
       - `**Approval:**` appears on 943 lines, of which **516 have no `operator, YYYY-MM-DD`** (older format `explicit YYYY-MM-DD ... (operator)`, e.g. `docs/bugs/2026-10-06-shopping-cart-order-go-dependabot-coverage-gap.md:96`), and 21 lines contain multiple `operator, YYYY-MM-DD` tokens—including cross-month lines like `docs/plans/fleet-host-cpu-memory-alerts.md:4` (`2026-10-31` and `2026-11-01`).
       - Scanning all `docs/**/*.md` with substring matching already hits 2 lines in `docs/reviews/` (reviewers quoting a spec header) and scans `docs/process/size/` (the tool's own output directory).
   - **Fix:** Replace `**Intent approval words:**` with `**Intent approved:**` in `Facts` and `Change` item 1; anchor the match to line start (`^\*\*(?:Intent approved|Scope addition|Approval):\*\*`); exclude review briefs (`docs/plans/review-*.md`) and lines citing a standing rule (`standing rule`); restrict the scan to `docs/plans/` and `docs/bugs/` (excluding `docs/reviews/`, `docs/retro/`, `docs/assets/`, and `docs/process/size/`); define whether a line with multiple `operator, YYYY-MM-DD` dates counts once per distinct month on that line or once per occurrence; and fix Fact 2's counts and "Each carries `operator, YYYY-MM-DD`" claim.

2. **B2 — PR metrics contradict the `gh api` GET-only rule and `resources.core` budget by naming GraphQL fields (`committedDate`, `createdAt`) without specifying endpoints, pagination, or aggregation**
   - **Evidence:** `docs/plans/process-size-check.md:32` and `docs/plans/process-size-check.md:84` mandate `gh api` **read-only GET** calls, and the rider (`docs/plans/process-size-check.md:11`) checks `resources.core.remaining < 1000`. However, `:32` names `committedDate` and `createdAt`, which are **GitHub GraphQL** fields (`gh api graphql` is HTTP **POST** and bills `resources.graphql`, not `resources.core`). GitHub REST (`GET /repos/{owner}/{repo}/pulls?state=closed&sort=updated&direction=desc&per_page=100`) uses `created_at`, `merged_at`, `GET .../pulls/{n}/commits` (`commit.committer.date`), and `GET .../pulls/{n}/reviews`. In addition, the spec does not specify pagination (REST defaults to 30/page), review filtering (GitHub review thread replies create `COMMENTED` review objects and Copilot posts auto-reviews), or how per-repo `"not read"` failures combine with the report's single table (per-repo rows vs combined median across readable repos + partial-read note).
   - **Fix:** Pick REST `GET` explicitly (matching `GET`-only and `resources.core`), list the exact endpoints, pagination/early-stop rule (`updated_at < start_of_prev_month`), exact JSON fields (`created_at`, `merged_at`, `commit.committer.date`), review filter (e.g., exclude `PENDING` and decide on bot/comment-only reviews), and the exact representation of aggregate medians + unreadable repo names in the report and in T4's stub fixture.

3. **B3 — Adding a LaunchAgent template and `install-process-size` target breaks three existing repository contract checks omitted from `Files` and `Contract readers`**
   - **Evidence:**
     - `scripts/tests/bin/machine_setup.bats:264-276` fails on any `install-*` target in `Makefile` and any `scripts/etc/launchd/com.k3d-manager.*.plist.tmpl` not listed in `scripts/etc/machine/agents.*.list` or `scripts/etc/machine/not-installed.list`.
     - `scripts/tests/bin/hub_deploy.bats:1185-1197` asserts an exact hardcoded sorted list of all `scripts/etc/launchd/com.k3d-manager.*.plist.tmpl` files and checks that excluded non-hub agents appear in both `not-installed.list` and `bin/k3dm-hub-deploy`.
     - `bin/k3dm-hub-deploy:249-250` excludes non-hub agents (`webhook-token-rotate|dispatch-stall-watch|dispatch-metrics|power-watch`) from hub reinstall.
   - **Fix:** Add `scripts/etc/machine/not-installed.list` (`install-process-size|...` and `process-size|...`), `bin/k3dm-hub-deploy` (add `process-size` to the line-249 exclusion case), and `scripts/tests/bin/hub_deploy.bats` (add `process-size` to `:1186` and `:1192`) to `Change`, `Files`, and `Contract readers`.

4. **B4 — `scripts/tests/lib/test_process_size.py` is never run by `make test-pytest` or CI**
   - **Evidence:** `Makefile:1823` runs `scripts/tests/tripwire.sh "$$@" scripts/tests/hermes scripts/tests/bin/test_*.py`, and `.github/workflows/ci.yml:234-238` runs `make test-pytest`. Neither collects `scripts/tests/lib/test_*.py`.
   - **Fix:** Move the new suite to `scripts/tests/bin/test_process_size.py` (matching existing `bin/k3dm-*` tests), or add `scripts/tests/lib/test_*.py` to `Makefile:1823` (keeping `scripts/tests/tripwire.sh "$$@" scripts/tests/hermes` intact per `scripts/tests/bin/test_test_tripwire.py:34`).

5. **B5 — `git rev-list -1 --before=<first day of next month> HEAD` leaks 1st-of-next-month commits, and missing `rules.md` in `2026-10` breaks `PS-E2` (`MONTH=2026-11`)**
   - **Evidence:**
     - Proven live on this repo: `git rev-list -1 --before=2026-12-10 HEAD` returns `9ed8ced0` (`2026-12-10 07:44:27 -0800`) because bare `YYYY-MM-DD` inherits the current wall-clock time-of-day, whereas `--before=2026-12-10T00:00:00` returns `f59895ae` (`2026-12-04 18:57:00 -0800`).
     - `git log --diff-filter=A -- docs/process/rules.md` shows `docs/process/rules.md` was first added on `2026-11-15` (`46ec5b36`). Running `PS-E2` (`make process-size MONTH=2026-11`) inspects `2026-10` as the prior month, where `git show <sha>:docs/process/rules.md` exits 128 (`path does not exist in <sha>`).
     - Timezones are inconsistent across sources (`--month` default uses local time; ledger `ts` has no timezone specified; GitHub `merged_at` is UTC).
   - **Fix:** Use an explicit midnight cutoff (`YYYY-MM-01T00:00:00` in one documented timezone—UTC or local time—applied consistently to Rules, Dispatch `ts`, and PR `merged_at`), define the year rollover (`YYYY-12` → `(YYYY+1)-01-01`, `YYYY-01` prior → `(YYYY-1)-12`), specify fallback when `rules.md` or any commit is absent at `<sha>` (e.g. `0` or `n/a`, no crash), and note that T2 must set `GIT_COMMITTER_DATE`.

6. **B6 — Dispatch counting misclassifies review dispatches and drops the `(version, slug)` key**
   - **Evidence:**
     - `bin/k3dm-codex-dispatch:1280-1282`, `bin/k3dm-codex-dispatch:697`, `bin/k3dm-codex-dispatch:1756`, `bin/k3dm-codex-dispatch:1894`, `bin/k3dm-codex-dispatch:2092`, and `bin/k3dm-codex-dispatch:2187` identify reviews by `role == "review"`, not only `slug.startswith("review-")` (real reviews exist without the `review-` prefix, e.g. `wcb-c8-api-routes-rev1-neon`, while older pre-`--role` reviews only have the prefix).
     - `bin/k3dm-dispatch-metrics:947` keys tasks by `(version, slug)`. Joining `resume` events on `slug` alone mixes resumes across versions or abandoned prior attempts, and duplicate `land` events for the same `(version, slug)` are undefined.
     - Both `bin/k3dm-codex-dispatch:11` and `bin/k3dm-dispatch-metrics:845` honour `K3DM_WORKTREE_ROOT`, but `Change` specifies neither `K3DM_WORKTREE_ROOT` nor `--ledger` (needed by T3/T7), nor what happens when the ledger is missing or 0 slugs landed (`statistics.median([])` raises `StatisticsError`).
   - **Fix:** Key tasks by `(version, slug)` (deduplicating multiple `land` events for one `(version, slug)` in a month, and counting `resume` events belonging to that `(version, slug)` cycle up to `land`); classify a task as review when `role == "review"` (on `start`/`link`/`close`) OR `slug.startswith("review-")` (and state whether `role == "verify"` is excluded from landed builds); honour `K3DM_WORKTREE_ROOT` plus optional `--ledger`; define `0` landed slugs (`n/a` for median) and missing ledger file behavior (report `"not read"` per PS-N3 rather than silently guessing 0); fix Fact 1's claim that review dispatches always start with `review-`.

7. **B7 — Signal formula has an ambiguous resume metric and an undefined zero-baseline rule**
   - **Evidence:** `docs/plans/process-size-check.md:31` says "the median and the total resumes per landed slug", T3 (`docs/plans/process-size-check.md:48`) asserts raw sum (`resumes total 4, median 2`), and `:33` triggers Signal when "approvals or rules lines or resumes-per-landed rose by more than 20% while landed slugs did not rise". A worker must guess: (a) median vs mean (`total / landed`), (b) whether `0 → >0` (which occurs in `PS-E2` for `rules.md` from `2026-10` to `2026-11`) counts as `>20%` or `n/a`, and (c) whether "did not rise" is `curr_landed <= prev_landed` (including drops and `0 → 0`).
   - **Fix:** Specify exact Signal inputs (e.g. `median resumes per landed slug`), exact strict inequality (`curr * 5 > prev * 6` when `prev > 0`; `prev == 0` or missing yields change `n/a` and does not fire Signal), and `curr_landed <= prev_landed`.

8. **B8 — The GitHub budget-floor rider (`gh api rate_limit`, exit 3) is unintegrated across `Change`, `New tests`, `Contract readers`, and `Acceptance`**
   - **Evidence:** `docs/plans/process-size-check.md:11` adds the rider ("reads `gh api rate_limit` first and stops with 'GitHub budget low' (exit 3, no report) when core remaining is below 1000"), and child B (`docs/plans/shared-budget-limits.md:41`) expects `--no-github` to skip it and failed `rate_limit` calls to fail closed. None of this is in child A's `Change`, `New tests`, `Contract readers`, or `Acceptance`: T4's stub does not answer `rate_limit`, and no test checks exit 3, no-report/no-post on low budget, or failed `rate_limit`.
   - **Fix:** Move the rider into `Change`, `Contract readers` (`gh api rate_limit`), `New tests` (add T9 covering remaining < 1000 → exit 3, no file written, no Slack post, no repo calls; failed `rate_limit` → fail closed; `--no-github` skips `rate_limit`), update T4's stub to respond to `gh api rate_limit` with remaining ≥ 1000, and add `PS-N4` to `Acceptance`.

9. **B9 — `PS-N1` (T7) misses `Path.glob` / `os.walk` / `except OSError` transcript reads, and `PS-N2` (T6) omits the `k3dm-slack-notify` override and `--dry-run --post` rule**
   - **Evidence:**
     - Verified with Python 3: `Path.glob("*")` on a mode-`000` directory silently returns `[]` without raising `PermissionError` (and `os.walk` or `try ... except OSError` also pass silently). Thus T7 goes red only on an unguarded `os.listdir` mutant and misses realistic mutants; T7 also lacks a positive control verifying `os.listdir` raises `PermissionError` in the test environment (non-root) and pairs `--dry-run` with no positive control showing a report IS written without `--dry-run`.
     - Existing callers inject a stub notifier via an env var (`bin/k3dm-power-watch:42` `K3DM_SLACK_NOTIFY_BIN`, `scripts/lib/waiting_queue.py:236` `K3DM_WAITING_NOTIFY_BIN`), whereas this spec specifies no env var or CLI flag for T6 to substitute `bin/k3dm-slack-notify`.
     - Combining `--dry-run` with `--post` is unspecified; if `--post` still ran under `--dry-run`, it would violate dry-run semantics and post a non-existent report path.
   - **Fix:** In T7, assert `pytest.raises(PermissionError)` on `os.listdir(home / ".claude/projects")` as the precondition, add a **readable** decoy `HOME/.claude/projects/decoy.jsonl` containing a dated approval line (in a separate case/home) and assert the approval count is unchanged, and give `--dry-run` a positive control. In `Change` item 2 and `Contract readers`, specify `K3DM_SLACK_NOTIFY_BIN` (default `<repo>/bin/k3dm-slack-notify`) and specify that `--dry-run` suppresses `--post` (or rejects `--dry-run --post` with exit 2).

10. **B10 — LaunchAgent template omits `EnvironmentVariables` (`HOME`, `PATH`), breaking `gh` and `ledger.jsonl` under `launchd`, and `uninstall-test-metrics` does not exist**
    - **Evidence:** `scripts/etc/launchd/com.k3d-manager.test-metrics.plist.tmpl:18-24` sets `HOME` and `PATH` including `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin`. Launchd's default `PATH` (`/usr/bin:/bin:/usr/sbin:/sbin`) omits `/opt/homebrew/bin` where `gh` lives on m4, and `Change` item 4 does not mention `EnvironmentVariables`—a worker omitting them produces a LaunchAgent that fails on Jan 1 (`PS-M2`/`PS-E3`). Also, `Makefile:189-205` (`install-test-metrics`) has no `uninstall-test-metrics` target and omits `mkdir -p "$(HOME)/Library/LaunchAgents"`; the `uninstall-*` target honouring `K3DM_AGENT_LOAD=0` is `Makefile:147-150` (whereas `Makefile:166-169` ignores `K3DM_AGENT_LOAD=0`).
    - **Fix:** Require `EnvironmentVariables` (`HOME` = `{{HOME}}`, `PATH` = `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin` plus any needed Python shim path) in `com.k3d-manager.process-size.plist.tmpl`, require `mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/Library/Logs"` in `install-process-size`, and cite `uninstall-power-watch` (`Makefile:147-150`) for `uninstall-process-size`.

---

### Non-blocking findings

1. **NB1 — Minor stale/unused items in `Facts` (`docs/plans/process-size-check.md:19-23`)**
   - `docs/process/rules.md` is now **380 lines** (not 374; `e086f712` added 6 lines after the spec was drafted), still 26 `##`/`###` headings.
   - `Makefile:189` is `.PHONY: install-test-metrics`; the recipe starts at `Makefile:190`.
   - `wait_seconds` (Fact 1) and roadmap `(operator, YYYY-MM-DD` quotes (Fact 2) are listed in `Facts` but unused in `Change`.
   - **Fix:** Update the line count (or remove the point-in-time count), cite `Makefile:190`, and drop unused `wait_seconds` / roadmap quotes from `Facts` (or explicitly include roadmap quotes in `Change`).

2. **NB2 — CLI and test details a worker must otherwise guess**
   - No `--repo DIR` flag (or `cwd` contract) is listed in `Change` item 1 even though T1/T2/T7 run on `tmp_path` scratch repos.
   - Input validation for `--month` (reject malformed values like `2026-13` with exit 2), creating missing `--out` directories (`mkdir(parents=True, exist_ok=True)`), exit code when `k3dm-slack-notify` exits non-zero, exact rendering location of bad ledger lines (T3), and which rows comprise the ≤ 8-line Slack summary are unspecified.
   - Safe `Makefile` variable passing: pass `MONTH` safely (`--month "$$MONTH"` via exported env or quoted shell var, never unquoted `$(MONTH)` per A03) and add all four targets to `.PHONY`.
   - Under `make test-pytest` (`scripts/tests/tripwire.sh`), `scripts/tests/tripwire.sh:46` does **not** whitelist `gh api ...` as a safe read, so T1–T3 and T5–T7 must pass `--no-github` (or stub `gh`) or tripwire will fail the suite.
   - **Fix:** Document `--repo` (default `cwd`/repo root), `--month` validation, `--out` creation, bad-line report line format, the exact ≤ 8 Slack summary lines, `k3dm-slack-notify` error propagation, `.PHONY` + quoted `MONTH`, and `--no-github` in non-GitHub tests.

3. **NB3 — Heading parser edge case in `docs/process/rules.md`**
   - Counting `##`/`###` with a naive prefix check would match `####` or comments inside fenced code blocks (```` ``` ```` / `~~~`).
   - **Fix:** Specify `^#{2,3} ` outside fenced code blocks.

4. **NB4 — Known measurement caveats to document in `docs/process/size/README.md`**
   - Rebased PRs rewrite `committer.date` (inflating post-open commit counts), force-pushes erase dropped intermediate pushes, and reopened PRs count closed time in hours-to-merge.
   - The fixed 6-repo list omits `wilddog64/dirused` and `wilddog64/hoverfocus` from `scripts/etc/projects.list:3-4` while adding `wilddog64/lib-foundation` and `wilddog64/ai-communication`; confirm this subset is intentional.
   - Scanning the working tree `docs/` for approvals (unlike git-pinned `rules.md`) means historical months can shift if docs are later moved or edited.
   - **Fix:** State these caveats briefly in `docs/process/size/README.md` (and confirm the 6-repo list).

---

### Completion report

- **Host verified:** `m4-air.local` (`hostname && uname -n`)
- **Changed files:** none (read-only review; `git status --short` clean)
- **Rules gates:** none defined in the read-only review brief (`docs/plans/review-2026-12-20-process-size-check.md`); no `.sh` files touched; no tests deleted or weakened; no credentials, tokens, or secrets introduced.
