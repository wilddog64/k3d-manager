# Bug: dirused scan reports a stale size and date for a log held open and still growing (50 GB shown as 2.0 GB)

**Status:** LIVE-VERIFIED — dirused v0.0.28 (`febd749`), jump box 2026-11-30 ~11:00 PST: first run shows the held stderr log at 51G dated 11-30
**Priority:** P2 (proposed by Claude) — the largest disk consumer on a server can show as small, defeating "hunt down big files"; workaround: run the scan twice, or scan the folder with `/largest`
**Introduced by:** pre-existing (scanner reads sizes from directory enumeration since M1)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Severity:** high for the tool's goal (fewer disk alerts, less hunting)
**Filed:** 2026-11-30
**Detected by:** operator screenshots on the jump box, 2026-11-30 ~08:06 and ~08:08 PST, read by Claude
**Prior art:** `ls docs/dirused/bugs/*stale*`, `*size*` — none; `make find-similar-docs` not run
**Affected:** `src/Dirused.Core/Scanner.cs:107` (`((FileInfo)entry).Length` from enumeration), `src/Dirused.Core/DirectoryReader.cs:47-70` (`FileIdBothDirectoryInfo` `EndOfFile`/`LastWriteTime` from the directory index)

## What happened

1. ~08:06 `dirused /top 3 /warn 30 /crit 45 /html /largest /purge \\us03p02ffm01\d$`:
   `d$` used 67G; top folders `$RECYCLE.BIN 12G`, `tomcat 2.5G`, `Java 899M`;
   `2.0G 2026-11-25 \\us03p02ffm01\d$\tomcat\tomcat\logs\tomcat85-stderr.2026-11-24.log [would delete after stopping Tomcat85]`;
   `held files: 1 (Tomcat: … 1 file(s), 2.0 GB)`.
2. ~08:08 `dirused \\us03p02ffm01\d$\Tomcat /largest *.log /purge 3 /minsize 100MB /savelist m10b.txt`:
   `d$` used 67G (unchanged); `\Tomcat\tomcat 51G`;
   `50G 2026-11-30 …\tomcat85-stderr.2026-11-24.log`, `126M 2026-11-25 …\tomcat85-stdout.2026-11-24.log`;
   `held files: 2 (… 50.5 GB)`.

The same file went from 2.0 GB / 11-25 to 50 GB / 11-30 in two minutes while volume usage stayed 67 GB, so run 1 was
stale, not run 2. Run 1's top folders account for ~15 GB of 67 GB used.

## Cause (proven on the VM 2026-11-30; see the spec's proof table)

NTFS keeps a copy of size and timestamps in the parent directory's index entry and updates it lazily; for a file held
open and appended to (Tomcat's procrun stderr redirect), the index copy can lag until a handle on the file is closed.
Directory enumeration (`FileIdBothDirectoryInfo`, `FindFirstFile`) returns the index copy; opening the file
(`GetFileInformationByHandle`, `GetFileAttributesEx` on the path) returns the MFT record. Run 1's held-file check opened
the file, which plausibly refreshed the index entry for run 2.

## To prove (VM, no servers)

On `dirused-dev`: a process appends to a file with the handle kept open; compare `dirused <folder>` size,
`Get-ChildItem` (enumeration) and `[IO.File]::Open(...).Length` / `GetFileAttributesEx`; then open and close a second
handle and rescan.

## Fix direction (for triage, not a spec)

For files whose index entry may be stale (at least `/largest` candidates and the top N files, or all files when cheap),
read size and last-write from the file itself (`GetFileAttributesEx` by path, no read handle) and report the larger;
keep folder totals consistent with the corrected file sizes. Also show unaccounted space (volume used minus scanned)
so a gap this large is visible.

## Operator note

The 50 GB log is the active Tomcat stderr; only a Tomcat stop frees it (M9b attended `/confirm`, or M10d unattended,
draft). The 11 GB `$RECYCLE.BIN\S-1-5-21-…-8290\$RAZQ9R0.log` (11-24) is a teammate's Explorer delete in the Recycle
Bin; emptying it frees 11 GB.

## Live verification (E-SZ-live, 2026-11-30 ~11:00 PST, operator screenshot)

`dirused \\us03p02ffm01\d$ /largest /top 3` on 0.0.28 (win-x64), first run: `d$` used 68G; top folders `tomcat 54G`,
`$RECYCLE.BIN 12G`, `Java 899M` (≈67G of 68G accounted); `51G 2026-11-30 …\tomcat85-stderr.2026-11-24.log`,
`3.1G 2026-11-30 …\tomcat85-stdout.2026-11-24.log`. Before the fix the first run showed 2.0G / 11-25 and `tomcat 2.5G`.
The stderr log grew 50G → 51G between 08:08 and ~11:00 (volume 67G → 68G).
