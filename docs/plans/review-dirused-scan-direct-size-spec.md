# Blind spec review brief — dirused: direct size for `/largest` matches and `/exact`

**Status:** REVIEW BRIEF — 2026-11-30 · reviewer: Neon (blind)
**Tracked:** dirused (OOB repo), not a k3d-manager release.
**Repo / branch:** `wilddog64/dirused`, `m10b-scheduled-purge` (head `eaa51be`), read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "can you have Neon review P2, then provide intent back to me for approval. after that dispatch to Flash"
**Role:** review — change no files, build or test nothing that writes outside a temp folder; your last message is the review.

## What to review

The fix spec below (inlined from k3d-manager; you cannot read that repo). Check it against the dirused code in this
worktree. Answer:

1. Is the cause right, and does the change fix the reported symptom in both `Scanner.Walk` file branches?
2. Does anything else read the enumerated size or last-write and stay stale (rendering, `/purge` age and `/minsize`
   filters, `/savelist`, held-file probing, HTML/CSV/JSON output)? Give file:line.
3. Are the tests sound: will the stale-entry fixture reproduce on a Windows CI runner, is each `must_not` red on the
   pre-fix code, and is mutant (c) testable as written?
4. Performance: any path where the new query runs on files it should not, or costs more than one call per file?
5. Anything missing from Files or What NOT to do.

Rank findings blocker / should-fix / nit, each with file:line and a concrete failure. Say "none" for a question with
no finding.

## Files

Read only: `src/Dirused.Core/Scanner.cs`, `src/Dirused.Core/DirectoryReader.cs`, `src/Dirused.Core/Native/Kernel32.cs`,
`src/Dirused.Common/Largest.cs`, `tests/Dirused.Tests/ScannerTests.cs`, and anything they lead to.

---

## Proof of the external behaviour (read-only probes, VM `dirused-dev`, Windows 11 ARM64, NTFS, 2026-11-30, dirused `eaa51be`)

NTFS keeps a copy of each file's size and last-write time in the parent folder's entry. While another handle holds the
file open and writes to it, that copy is not updated. Folder enumeration (`FileIdBothDirectoryInfo`, `FindFirstFile`,
`DirectoryInfo.EnumerateFiles`) returns the copy; a query by path (`GetFileAttributesEx`, what `new FileInfo(path).Length`
calls) returns the file's own record, and also refreshes the folder copy.

| Probe | Enumeration | Query by path |
|---|---|---|
| Same process: 4 KB file, last-write set to 3 days ago, reopened for append, 8 MB written, `Flush()` (not `Flush(true)`), still open | 4096 bytes, `11-27` | 8392704 bytes, `11-30` |
| Then enumerate again | 8392704, `11-30` (refreshed by the path query) | |
| Separate writer process, 1 MB every 100 ms, handle open; local path and `\\localhost\c$` | 0, then lags by one query (`dirused` printed `0B`, then `90M` when the file was 238 MB) | always current |
| Same process with `Flush(true)` after each write | current | current |

Production match: `tomcat85-stderr.2026-11-24.log`, held by Tomcat85, showed `2.0G 2026-11-25` in one scan and
`50G 2026-11-30` two minutes later (operator screenshots, jump box, 08:06 and 08:08 PST).

Cost (VM, 26,273 files under `C:\Program Files`): enumeration 0.9 s local / 3.6 s SMB; a path query for every file adds
2.1 s / 7.1 s. Querying every file in a plain scan would roughly double scan time on shares, so this change queries only
files that `/largest` matches, and every file under `/exact` (which already opens each file).

**Why the date matters:** `/purge [days]` skips files modified within the age limit. A stale date made a log that is
being written right now look 5 days old.

## Change

All in `src/Dirused.Core/Scanner.cs` plus one method on `LargestCollector`.

1. Add `internal static` (or `private`) `bool TryDirect(string path, out long length, out DateTime? lastWriteUtc)` in
   `Scanner` that calls `GetFileAttributesExW` (`GetFileExInfoStandard`, `WIN32_FILE_ATTRIBUTE_DATA`) on `Extended(path)`.
   Add the P/Invoke to `src/Dirused.Core/Native/Kernel32.cs` next to `GetCompressedFileSize`, same style. On failure
   return `false`; never throw and never add a `ScanError` for it. Convert the time with the existing
   `DirectoryReader.ToUtcOrNull`.
2. Add `public long DirectQueries { get; private set; }` to `Scanner`, reset in `Scan` next to `PerFileCalls = 0`,
   incremented once per `TryDirect` call. Do **not** count these in `PerFileCalls` (existing test
   `ScannerTests.Test2_FastDefaultNoPerFileCallsVsExact` keeps its meaning).
3. Add `public bool Wants(string name) => Largest.Matches(name, patterns);` to `LargestCollector`
   (`src/Dirused.Common/Largest.cs:40`).
4. In **both** file branches of `Walk` (the fallback branch at `Scanner.cs:~105-117` and the `DirEntry` branch at
   `~146-168`), for a non-duplicate, non-placeholder file: when `exact` is true, or `largest != null && largest.Wants(name)`,
   call `TryDirect`. If it succeeds, use its length and last-write in place of the enumerated ones for `countedLength`,
   the non-exact `RoundToCluster` allocation, the `files` row, the folder totals, and the `largest?.Offer(...)` call. If
   it fails, keep the enumerated values. Duplicates (hard links already seen) and placeholders are unchanged and get no
   query.
5. A plain scan (no `/largest`, no `/exact`) makes no `TryDirect` call.
6. Docs: README `/exact` bullet (line 59) and the `/largest` paragraph (line 64) each gain one sentence: a plain scan
   reads sizes from the folder listing, which can show an old size and date for a file that another program holds open
   and is still writing (an active log); `/largest` matches and `/exact` read each such file directly and show its
   current size and date. CHANGELOG `[Unreleased]`: one `Fixed` line.

## Files

| File | Change |
|---|---|
| `src/Dirused.Core/Scanner.cs` | `TryDirect`, `DirectQueries`, both file branches |
| `src/Dirused.Core/Native/Kernel32.cs` | `GetFileAttributesExW` + `WIN32_FILE_ATTRIBUTE_DATA` |
| `src/Dirused.Common/Largest.cs` | `LargestCollector.Wants` |
| `tests/Dirused.Tests/ScannerTests.cs` | Windows tests below |
| `tests/Dirused.Tests.Portable/` (existing Largest test file, or a new `LargestWantsTests.cs`) | `Wants` matches like `Offer` |
| `README.md`, `CHANGELOG.md` | item 6 |

Existing tests that touch this code and must stay green unchanged: `ScannerTests.Test2_FastDefaultNoPerFileCallsVsExact`,
the `/largest` tests in `ScannerTests.cs:30-60`, and the whole portable suite.

## Tests (Windows project `tests/Dirused.Tests`)

Shared fixture helper: in a temp folder create `held.log` with 4096 bytes, set its last-write to now − 3 days, open it
with `FileMode.Append, FileAccess.Write, FileShare.ReadWrite`, write 8 MiB, call `Flush()` (**not** `Flush(true)`), and
keep the stream open until the test ends. Then, **before any dirused call and without any path query on the file**,
assert the fixture is stale: `new DirectoryInfo(dir).EnumerateFiles().Single()` has `Length == 4096` and
`LastWriteTimeUtc` older than now − 2 days; fail with `could not reproduce a stale folder entry` otherwise. Create a fresh
folder per test (a path query in one test refreshes the entry).

- `Largest_match_reports_current_size_and_date_of_held_file`: scan with `LargestCollector(20, ["*.log"])`; the snapshot
  holds `held.log` with `LogicalBytes == 4096 + 8 MiB` and last-write within 10 minutes of now; the scan's total logical
  size is at least 8 MiB; `DirectQueries == 1`.
- `Exact_reports_current_size_of_held_file`: `Scan(dir, deep: 1, exact: true)`; the `held.log` file row has logical size
  `4096 + 8 MiB`.
- `Plain_scan_makes_no_direct_query` (positive control pairs with the two above): same fixture, `Scan(dir, deep: 1)`;
  `DirectQueries == 0` and `PerFileCalls == 0`.
- `Largest_non_match_is_not_queried`: fixture plus a second file `other.bin`; `LargestCollector(20, ["*.log"])`;
  `DirectQueries == 1` (only `held.log`).

## What NOT to do

- Do not query files in a plain scan, and do not query non-matching files under `/largest`.
- Do not open the file for read or write; use the attribute query only (it must work on a file another process holds
  with `FileShare.None`).
- Do not change `PerFileCalls`, `Allocated`, duplicate/hard-link handling, placeholder handling, purge, held-file probing
  or rendering.
- Do not add a `ScanError` or change exit codes when the direct query fails.
- Do not edit `ScannerTests.Test2_FastDefaultNoPerFileCallsVsExact` or any other existing test.

## Land

`land --test "dotnet test tests/Dirused.Tests.Portable"` on m4 (portable suite). Claude runs `make vm-test` on
`dirused-dev` as the standard user `dutest` for the Windows suite (the two deny-ACL tests fail only under the elevated
Vagrant account; see `docs/dirused/evidence/2026-11-30-m10b-vm-rehearsal.md` row 0), and checks Windows CI on the pushed
head.

## Acceptance

```yaml
must:
  - id: SZ-M1
    text: "A /largest scan reports the current size and last-write time of a matching file that another handle holds open and is writing, and folder totals include that size"
  - id: SZ-M2
    text: "An /exact scan reports the current size of such a file"
  - id: SZ-M3
    text: "README and CHANGELOG say a plain scan can show an old size for an active log and that /largest and /exact show the current one"
must_not:
  - id: SZ-N1
    text: "A /largest scan reports the folder-listing size or date (4096 bytes, 3 days old) for the held fixture file"
  - id: SZ-N2
    text: "A plain scan, or a /largest scan for a non-matching file, makes a direct per-file query"
  - id: SZ-N3
    text: "A failed direct query adds a scan error or changes the exit code"
evidence:
  - id: E-SZ-red
    proves: [SZ-N1]
    kind: offline
    command: "on dirused-dev as dutest: the new tests on eaa51be plus only the test files (TryDirect/DirectQueries/Wants stubbed to compile as no-ops) -> Largest_match_reports_current_size_and_date_of_held_file and Exact_reports_current_size_of_held_file fail on size 4096; the fixture's stale precondition passes"
    intent: "Before the fix, the test reproduces the 2.0 GB-instead-of-50 GB case on a real Windows file."
  - id: E-SZ-green
    proves: [SZ-M1, SZ-M2, SZ-N2]
    kind: offline
    command: "on dirused-dev as dutest: make vm-test passes except the two known deny-ACL tests (which pass as dutest); dotnet test tests/Dirused.Tests.Portable 0 failed on m4; Windows CI green on the pushed head"
    intent: "After the fix, /largest and /exact show the real size, and a plain scan is still as fast as before."
  - id: E-SZ-mutants
    proves: [SZ-N2, SZ-N3]
    kind: offline
    command: "scratch copy, one at a time, each makes the named test fail: (a) query every file regardless of Wants -> Largest_non_match_is_not_queried; (b) query in a plain scan -> Plain_scan_makes_no_direct_query; (c) TryDirect throws on failure instead of returning false -> a portable or Windows test that scans a path whose direct query fails (worker adds one using a file deleted between enumeration and query, or a TryDirect seam)"
    intent: "The speed guarantee and the never-fail-on-a-query rule are each held by a test."
  - id: E-SZ-live
    proves: [SZ-M1]
    kind: live
    command: "operator, jump box, after v0.0.28: dirused \\\\us03p02ffm01\\d$ /largest *.log run twice back to back shows the same tomcat85-stderr size and today's date both times, and the size matches Explorer's Properties"
    intent: "On the real server, the first scan already shows the true size of Tomcat's active log."
interface:
  - "Scanner.DirectQueries"
  - "LargestCollector.Wants(string)"
```
