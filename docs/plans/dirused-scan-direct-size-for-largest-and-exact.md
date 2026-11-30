# dirused: read size and last-write from the file itself for `/largest` matches and `/exact`

**Status:** LANDED — dirused@febd749 2026-11-30 (Flash; verified by Claude on dirused-dev: E-SZ-red 5/6 red on pre-fix (plain-scan control green, as designed), E-SZ-green all 6 new tests pass as dutest and as vagrant, mutants (a)-(f) killed, portable 399/399); CI green on febd749 (portable, windows); E-SZ-live owed (jump box, v0.0.28)
**Tracked:** separately from k3d-manager releases (OOB repo). This file sits in k3d-manager only so `codex-dispatch start` can read it.
**Bug:** [`docs/dirused/bugs/2026-11-30-dirused-scan-reports-stale-size-for-file-held-open.md`](../dirused/bugs/2026-11-30-dirused-scan-reports-stale-size-for-file-held-open.md) (P2)
**Repo / branch:** wilddog64/dirused / `m10b-scheduled-purge` (base `eaa51be`), so it ships in v0.0.28 with M10b
**Risk:** medium — changes the sizes and dates the scanner reports and that `/purge` filters on
**Implementer:** Flash (`--agent agy --model gemini-3.8-flash-medium`), operator's choice
**Verifier:** Claude, offline (VM `dirused-dev` for the Windows suite) and live on the jump box
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved"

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
| Same process: **0-byte** file in `logs\`, last-write −3 days, reopened `Append` with **`FileShare.None`**, 8 MiB written, `Flush()` | 0 bytes, `11-27`; `File.OpenRead` refused (sharing violation) | 8388608, `11-30` |

Production match: `tomcat85-stderr.2026-11-24.log`, held by Tomcat85, showed `2.0G 2026-11-25` in one scan and
`50G 2026-11-30` two minutes later (operator screenshots, jump box, 08:06 and 08:08 PST).

Cost (VM, 26,273 files under `C:\Program Files`): enumeration 0.9 s local / 3.6 s SMB; a path query for every file adds
2.1 s / 7.1 s. Querying every file in a plain scan would roughly double scan time on shares, so this change queries only
files that `/largest` matches, and every file under `/exact`. `/exact` already makes one path query per file
(`GetCompressedFileSizeW`, which returns neither logical length nor last-write), so `/exact` goes from one to two path
queries per file; that is accepted.

**Why the date matters:** `/purge [days]` skips files modified within the age limit. A stale date made a log that is
being written right now look 5 days old. Held Tomcat redirect logs are already exempt from the age rule (D1,
`docs/purge.md:368-376`), so their purge behaviour does not change; the fix matters for a log another program writes
while sharing it (not held), which today could pass the age filter and be deleted while active.

## Change

All in `src/Dirused.Core/Scanner.cs` and `src/Dirused.Core/Native/Kernel32.cs`, plus one method on `LargestCollector`.

1. **P/Invoke:** add `GetFileAttributesExW` (`GetFileExInfoStandard = 0`) to `Kernel32.cs` next to
   `GetCompressedFileSize`, with its own `WIN32_FILE_ATTRIBUTE_DATA` struct whose fields are all `uint`
   (`FileAttributes`, then `CreationLow/High`, `LastAccessLow/High`, `LastWriteLow/High`, `FileSizeHigh`, `FileSizeLow`),
   as `Purge.cs:1320` does. Do not reuse `ComTypes.FILETIME` (its low part is a signed `int`; combining it without a
   `(uint)` cast gives a negative time for half of all timestamps).
2. **`private bool TryDirect(string path, out long length, out DateTime? lastWriteUtc)`**, an instance method like
   `Allocated` (`Scanner.cs:203`). It increments `DirectQueries` once per call, calls `GetFileAttributesExW` on
   `Extended(path)`, and returns `false` (never throws) when the call fails, when the result has the directory attribute
   (`0x10`), or when the 64-bit size is above `long.MaxValue`. The time is `DirectoryReader.ToUtcOrNull(((long)high << 32)
   | low)` with both halves `uint`. A `null` time from a successful call is a valid result, not a failure.
3. **`public long DirectQueries { get; private set; }`** on `Scanner`, reset in `Scan` next to `PerFileCalls = 0`. Not
   counted in `PerFileCalls` (`ScannerTests.Test2_FastDefaultNoPerFileCallsVsExact` keeps its meaning).
4. **`public bool Wants(string name) => Largest.Matches(name, patterns);`** on `LargestCollector`
   (`src/Dirused.Common/Largest.cs:40`).
5. **Both file branches of `Walk`** — the fallback branch (`Scanner.cs:105-117`) and the `DirEntry` branch
   (`Scanner.cs:146-168`). In the fallback branch first hoist `placeholder` (today computed at `:116`) above the size
   logic. Then, for a non-duplicate, non-placeholder file:
   - compute `bool wants = largest != null && largest.Wants(name);` once;
   - if `exact || wants`, call `TryDirect` once (one call even when both are set), **before** and independent of the
     `depth + 1 <= maxDepth` row check and of the enumerated length (a 0-byte enumerated length must still be queried);
   - on success use its length and time; on failure keep the enumerated length and time. Track success with a bool;
     do not write `directTime ?? enumeratedTime`;
   - the chosen length feeds `countedLength`, the non-exact `RoundToCluster` allocation, the `files` row, `logical`/`disk`
     (and so every parent folder's total), and the offer, which becomes
     `if (wants && countedLength > 0) largest!.Offer(..., chosenLength, chosenTime, ...)` (no second pattern match).
   Duplicates (hard links already seen) and placeholders get no query and are otherwise unchanged.
6. A plain scan (no `/largest`, no `/exact`) makes no `TryDirect` call.
7. **Docs:**
   - README `/exact` bullet (line 59) and `/largest` paragraph (line 64): one sentence each — a plain scan reads sizes from
     the folder listing, which can show an old size and date for a file another program holds open and is still writing
     (an active log); `/largest` matches and `/exact` read each such file directly and show its current size and date;
     `/exact` makes two queries per file.
   - `docs/purge.md:372` (D1): replace the sentence with: active Tomcat processes hold their redirect logs open; dirused
     reads such a log's current date, which is recent, so D1 is what lets a held redirect log be purged.
   - CHANGELOG `[Unreleased]`: add a `### Fixed` heading (none exists yet) with one line.

## Files

| File | Change |
|---|---|
| `src/Dirused.Core/Scanner.cs` | `TryDirect`, `DirectQueries`, both file branches |
| `src/Dirused.Core/Native/Kernel32.cs` | `GetFileAttributesExW` + `uint` `WIN32_FILE_ATTRIBUTE_DATA` |
| `src/Dirused.Common/Largest.cs` | `LargestCollector.Wants` |
| `tests/Dirused.Tests/ScannerTests.cs` | Windows tests below |
| `tests/Dirused.Tests.Portable/LargestTests.cs` | `Wants` agrees with `Offer` (match, non-match, `+` list, `*`) |
| `README.md`, `docs/purge.md`, `CHANGELOG.md` | item 7 |

Existing tests that touch this code and must stay green unchanged: `ScannerTests.Test2_FastDefaultNoPerFileCallsVsExact`,
the `/largest` tests in `ScannerTests.cs:30-60`, the fallback test at `ScannerTests.cs:344-361`, and the whole portable
suite (`DocsDriftTests` included).

## Tests (Windows project `tests/Dirused.Tests`, `ScannerTests.cs`)

**Stale fixture helper** (one fresh folder per test; a path query in one test refreshes the entry): create
`<dir>\logs\held.log` with **0 bytes**, set its last-write to now − 3 days, open it with `FileMode.Append,
FileAccess.Write, FileShare.None`, write 8 MiB, call `Flush()` (**not** `Flush(true)`), and keep the stream open inside a
`using` that ends before the test returns (the class `Dispose` deletes the root). Then, **before any dirused call and
without any path query on the file**, assert the fixture is stale: `new DirectoryInfo(<dir>\logs).EnumerateFiles().Single()`
has `Length == 0` and `LastWriteTimeUtc` older than now − 2 days; otherwise fail with
`could not reproduce a stale folder entry`. (Proved on Windows 11 NTFS, table above.)

- `Largest_match_reports_current_size_and_date_of_held_file`: `Scan(dir, deep: 1, largest: new LargestCollector(20, ["*.log"]))`.
  The snapshot holds `held.log` with `LogicalBytes == 8 MiB` and last-write within 10 minutes of now;
  `result.Directories.Single()` (the `logs` row) has logical size `8 MiB` (folder totals, file deeper than `deep`);
  `DirectQueries == 1`.
- `Exact_reports_current_size_of_held_file`: `Scan(dir, deep: 2, exact: true)`; the `held.log` row in `result.Files` has
  logical size `8 MiB`; `DirectQueries == 1`.
- `Fallback_branch_reports_current_size_of_held_file`: `new Scanner(_ => throw new Win32Exception(87))` (pattern of
  `ScannerTests.cs:351-356`) with `largest: new LargestCollector(20, ["*.log"])`; `FallbackDirectories >= 1`,
  `DirectQueries == 1`, snapshot size `8 MiB` and last-write within 10 minutes of now.
- `Plain_scan_makes_no_direct_query` (positive control for the three above): `Scan(dir, deep: 2)`; `DirectQueries == 0`,
  `PerFileCalls == 0`, and the `held.log` row still has logical size `0` (proves no hidden path query, such as
  `new FileInfo(path).Length`, slipped in).
- `Largest_non_match_is_not_queried`: fixture plus `<dir>\logs\other.bin` (4096 bytes, not held);
  `LargestCollector(20, ["*.log"])`; `DirectQueries == 1`.
- `Failed_direct_query_keeps_listing_values_without_error`: in a real temp folder with no `ghost.log`, use
  `new Scanner(_ => [new DirEntry("ghost.log", FileAttributes.Normal, 4096, 1, expectedUtc)])` and
  `Scan(dir, deep: 1, largest: new LargestCollector(20, ["*.log"]))` with `exact: false` (under `/exact`, `Allocated`
  already records an error for a missing file). Assert `result.Complete`, `result.Errors` empty, `DirectQueries == 1`,
  and the snapshot's `ghost.log` has `4096` bytes and `expectedUtc`.

## What NOT to do

- Do not query files in a plain scan, and do not query non-matching files under `/largest`.
- Do not skip the query when the enumerated length is 0, and do not put it inside `if (depth + 1 <= maxDepth)`.
- Do not open the file for read or write; use the attribute query only (the fixture holds it with `FileShare.None`).
- Do not combine `ComTypes.FILETIME` parts; use the `uint` struct.
- Do not change `PerFileCalls`, `Allocated`, duplicate/hard-link handling, placeholder handling, purge, held-file probing
  or rendering.
- Do not add a `ScanError` or change exit codes when the direct query fails.
- Do not edit any existing test.

## Land

`land --test "dotnet test tests/Dirused.Tests.Portable"` on m4 (portable suite). Claude runs the Windows suite on
`dirused-dev` as the standard user `dutest`, where every test passes (the two deny-ACL tests fail only under the elevated
`vagrant` account; `docs/dirused/evidence/2026-11-30-m10b-vm-rehearsal.md` row 0), and checks Windows CI on the pushed head.

## Acceptance

```yaml
must:
  - id: SZ-M1
    text: "A /largest scan reports the current size and last-write time of a matching file that another handle holds open (FileShare.None) and is writing, at any depth and in both scanner branches, and its folder's total includes that size"
  - id: SZ-M2
    text: "An /exact scan reports the current size of such a file"
  - id: SZ-M3
    text: "README, docs/purge.md D1 and CHANGELOG say a plain scan can show an old size for an active log and that /largest and /exact show the current one"
must_not:
  - id: SZ-N1
    text: "A /largest or /exact scan reports the folder-listing size or date (0 bytes, 3 days old) for the held fixture file"
  - id: SZ-N2
    text: "A plain scan, or a /largest scan for a non-matching file, makes a direct per-file query"
  - id: SZ-N3
    text: "A failed direct query adds a scan error, marks the scan incomplete, or loses the listing values"
evidence:
  - id: E-SZ-red
    proves: [SZ-N1]
    kind: offline
    command: "on dirused-dev as dutest: eaa51be plus only the new tests and compile-only stubs (DirectQueries property, Wants, TryDirect returning false) -> Largest_match_..., Exact_..., Fallback_branch_... fail on size 0 and Largest_non_match_is_not_queried fails on DirectQueries 0; the stale precondition passes in each"
    intent: "Before the fix, the tests reproduce the 2.0 GB-instead-of-50 GB case on a real Windows file."
  - id: E-SZ-green
    proves: [SZ-M1, SZ-M2, SZ-N2, SZ-N3]
    kind: offline
    command: "on dirused-dev as dutest: dotnet test tests/Dirused.Tests 0 failed; dotnet test tests/Dirused.Tests.Portable 0 failed on m4; Windows CI green on the pushed head"
    intent: "After the fix, /largest and /exact show the real size, a plain scan is as fast as before, and a failed lookup never fails the scan."
  - id: E-SZ-mutants
    proves: [SZ-N2, SZ-N3, SZ-M1]
    kind: offline
    command: "scratch copy on dirused-dev, one at a time, each makes the named test fail: (a) query every file regardless of Wants -> Largest_non_match_is_not_queried; (b) query in a plain scan -> Plain_scan_makes_no_direct_query; (c) TryDirect throws Win32Exception on failure -> Failed_direct_query_keeps_listing_values_without_error; (d) query only inside depth + 1 <= maxDepth -> Largest_match_... (folder total); (e) no query in the fallback branch -> Fallback_branch_...; (f) skip the query when the enumerated length is 0 -> Largest_match_..."
    intent: "Each way this fix could quietly go wrong (slow scans, a failed lookup failing the scan, deep files or the fallback path missed) is caught by a test."
  - id: E-SZ-live
    proves: [SZ-M1]
    kind: live
    command: "operator, jump box, after v0.0.28: dirused \\\\fileserver01\\d$ /largest *.log run twice back to back shows the same tomcat85-stderr size and today's date both times, the size matches Explorer's Properties, and the \\Tomcat folder total includes it"
    intent: "On the real server, the first scan already shows the true size of Tomcat's active log."
interface:
  - "Scanner.DirectQueries"
  - "LargestCollector.Wants(string)"
```

## Verification (Claude, 2026-11-30, `dirused-dev`, Windows 11 ARM64)

| Check | Result |
|---|---|
| Diff vs spec | 8 files as listed; `TryDirect` instance method, `uint` struct, one query per wanted file, offer gated on `wants`; 0 removed lines in tests |
| E-SZ-red (pre-fix `Scanner.cs`/`Kernel32.cs` + stub `DirectQueries`, as dutest) | 5 new tests fail: Largest_match (collection empty: stale size 0 never offered), Exact (expected 8388608, actual 0), Fallback, Non_match, Failed_query (DirectQueries 0); Plain_scan passes (invariant) |
| E-SZ-green | post-fix as dutest: all 6 new tests pass; 7 failures are admin-only tests that fail identically on pre-fix as dutest (service control, admin share, UNC, remote). Post-fix as vagrant (admin): 118/120, the 2 known deny-ACL tests only. Portable 399/399 (land gate, m4) |
| Mutants (as dutest) | (a) query every file, (b) query in plain scan, (c) TryDirect throws, (d) only inside depth check, (e) no query in fallback (`exact && !wants`; `if (false)` does not compile: CS0162 as error), (f) skip length 0: all KILLED; Scanner.cs restored (hash equal) |
