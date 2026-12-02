# Blind diff review brief — dirused v0.0.28 PR #41 (scheduled purge M10b + stale-size fix)

**Status:** review brief, 2026-11-30
**Repo / branch:** `dirused`, `m10b-scheduled-purge` vs `main`, read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "I didn't see PR presented so I suppose Argon is still reviewing it?" (to opening the PR with a blind Argon review)
**Reviewer role:** blind, read-only; change no files

## What to review

`git diff main...HEAD` in this worktree (20 commits, 46 files). dirused is a Windows disk-usage CLI (.NET 10) run by
sysadmins on jump boxes against local folders and admin shares (`\\server\d$`). This release adds:

1. **Scheduled purge.** `/schedule <time> PT` with `/fromlist <savelist>` builds a one-time Windows scheduled task that
   runs `dirused /runplan <plan>` as the same user, interactive-only, at that time; preview unless `/confirm`.
   `/schedule /list`, `/cancel`, `/trust`, `/untrust`. Code: `src/Dirused.Core/Schedule/` (or wherever `TaskXml`,
   `SchtasksTaskScheduler`, `PlanRunner`, `SchedulePlans`, trust store and ACL seams live), `src/Dirused.Cli/Program.cs`
   wiring, purge scheduled mode (never stops a service).
2. **Stale size.** `src/Dirused.Core/Scanner.cs` `TryDirect` (`GetFileAttributesExW` in `src/Dirused.Core/Native/Kernel32.cs`)
   for `/largest` matches (`src/Dirused.Common/Largest.cs` `Wants`) and `/exact`.
3. Tests under `tests/Dirused.Tests` (Windows) and `tests/Dirused.Tests.Portable`, `README.md`, `docs/`, `CHANGELOG.md`, CI workflows.

## Files

| File | Change |
|---|---|
| everything in the diff | read only |
| `src/Dirused.Core/DirectoryReader.cs`, `src/Dirused.Cli/` | read only (context) |

## Questions

1. Security: can another standard user read, change, run or delete the task, the plan folder, the copied program or the
   list? Can a plan, list or task XML be swapped (TOCTOU, reparse point, junction) between `/confirm` and the run so the
   run deletes files outside the saved list? Are task names, paths and times passed to `schtasks` safely (no argument
   injection)?
2. Deletion safety: can `/runplan` delete a file not in the saved list, a file whose identity (volume serial, file ID)
   changed, or anything under a folder the list did not name? Does scheduled mode ever stop or restart a service?
3. Time: Pacific time with DST changes, a missed run, the 15-minute grace, expiry; any path that runs twice or late?
4. Stale size: can `TryDirect` throw, return a wrong size for a directory, reparse point, or a path longer than 260
   characters, or change folder totals inconsistently with the reported file sizes?
5. Tests: which behaviour above has no test that would fail if it were removed? Do any tests depend on admin rights
   without saying so?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should / nit), file:line,
problem, and a concrete fix. No praise.
