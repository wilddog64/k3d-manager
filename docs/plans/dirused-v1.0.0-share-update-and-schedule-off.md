# dirused v1.0.0 plan 1 — update from the team share; no internet by default; scheduling off in 1.0

**Status:** DRAFT — intent approval pending
**Parent:** [`dirused-v1.0.0-team-release.md`](dirused-v1.0.0-team-release.md)
**Repo / branch:** `wilddog64/dirused` (private), task branch from `release-v1.0.0`
**Risk:** medium (changes the self-update path)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** pending
**Intent approval words:** pending

## Why

The repo is private, so the built-in update check (`src/Dirused.Common/Update/GitHubReleaseSource.cs:22`, anonymous
GitHub API) now gets 404, and teammates cannot reach GitHub releases anyway. Releases will live on an internal share the
security team approves. Scheduled purges triggered the corporate XDR and stay out of 1.0.

## Change

### 1. Folder release source (new `src/Dirused.Common/Update/FolderReleaseSource.cs`)

`FolderReleaseSource(string folder) : IReleaseSource`:

- `FindLatestAsync(current, rid)`: list the folder (not recursive). A package is a file named exactly
  `dirused-v<X>.<Y>.<Z>-<rid>.zip` with a sibling `<same name>.sha256`. Pick the highest version with the existing
  `ReleaseSelector`/`GitHubReleaseSource.Parse` ordering (build `ReleaseInfo` records from the file names; `Draft=false`).
  Return `null` when none. URIs are `file://` URIs of the two files.
- `DownloadAsync(uri, maxBytes)`: only a `file://` URI whose full path's directory equals the configured folder's full
  path (case-insensitive) and whose file name matches the package pattern or its `.sha256`; otherwise
  `InvalidDataException("Asset path is not allowed.")`. Enforce `maxBytes` before reading the whole file.
- `SelfUpdater` (`src/Dirused.Common/Update/SelfUpdater.cs:39`) validates asset URLs for GitHub: accept the folder
  source's `file://` URIs through the source itself (move the check into `IReleaseSource` as
  `bool IsAllowedAsset(Uri)`, implemented by both sources with today's GitHub rule unchanged). The SHA-256 check at
  `:43` stays as is.

### 2. Where the source comes from (new `src/Dirused.Common/Update/UpdateSourceConfig.cs`)

- The saved source is one line in `%LOCALAPPDATA%\dirused\update-source.txt`: a folder path (UNC or local).
- `ReleaseSourceFactory.Create(string localAppData)` returns a `FolderReleaseSource` for the saved folder, or `null`
  when none is saved. **It never returns a `GitHubReleaseSource`.** `Program.Main`
  (`src/Dirused.Cli/Program.cs:18`) uses the factory instead of `new GitHubReleaseSource(version)`. The GitHub class
  and its tests stay (unused in 1.0).
- With no saved source, the background update check does not run (no network or share access at all).

### 3. `/update` switches (`src/Dirused.Cli/Program.cs:39-44`, `src/Dirused.Common/ArgParser.cs`)

- `/update` alone: update from the saved source; with none, print
  `No update source set. Run: dirused /update /from \\server\share\dirused (ask your team for the path).` and exit 1.
- `/update /from <folder>`: the folder must exist and hold at least one package for this machine's rid, else print
  `No dirused package for <rid> in <folder>.` and exit 1, saving nothing. On success, save the folder to
  `update-source.txt` (creating `%LOCALAPPDATA%\dirused`), then update as `/update` does.
- `/update` with anything else is still refused (`/update must be used by itself, or as /update /from <folder>.`).
- Add `from` to `KnownSwitches`.

### 4. Scheduling off in 1.0

- `/schedule …` (any form) and `/runplan <id>` print
  `/schedule is not available in dirused 1.0; scheduled purges are pending security approval.` (or the same with
  `/runplan`) and exit 1, before any schedule or Task Scheduler code runs.
- Gate: `Program.Main` and `Program.Run(...)` pass `scheduleEnabled: false`; `RunWithSchedule` (test seam,
  `src/Dirused.Cli/Program.cs:24`) passes `true`, so the existing schedule tests keep exercising that code for a later
  release.
- Usage text (`src/Dirused.Common/ArgParser.cs:70-75`): remove the five `/schedule` lines; add
  `  /update /from <folder>  Update from a team share and remember it`. Update `README.md` so `DocsDriftTests` stays
  green.

## Tests (`tests/Dirused.Tests.Portable`)

| ID | Test |
|---|---|
| P1-T1 | `FolderReleaseSource` picks the highest version for the rid; ignores a zip without `.sha256`, other rids, near-miss names (`dirused-v1.0-win-x64.zip`, `dirused-v1.0.0-win-x64.zip.bak`) |
| P1-T2 | `DownloadAsync` refuses a URI outside the folder (`..\` escape, another folder, an `https://` URI) and a file over `maxBytes`; positive control: reads a package file inside the folder |
| P1-T3 | `SelfUpdater` with a folder source: good zip + matching `.sha256` → updated; mismatching `.sha256` → refused, exe unchanged (existing fake file ops) |
| P1-T4 | `ReleaseSourceFactory.Create` with no `update-source.txt` → `null`; with a saved folder → `FolderReleaseSource`; never a `GitHubReleaseSource` (type check over both cases) |
| P1-T5 | `/update` with no saved source → the exact message, exit 1, no file created; `/update /from <empty folder>` → exit 1, nothing saved; `/update /from <folder with package>` → saved path equals the folder, update attempted |
| P1-T6 | A normal scan with no saved source makes no source call (fake source counting calls, through the factory path) |
| P1-T7 | `Program.Run` with `/schedule 20:00 /fromlist x /purge`, `/schedule /list` and `/runplan id` → the 1.0 message, exit 1, and the fake schedule seam records no call; `RunWithSchedule` still works (one existing schedule test unchanged) |
| P1-T8 | usage text has no `/schedule` line and has the `/update /from` line; `DocsDriftTests` green |

## What NOT to Do

- No new network destination; no change to the GitHub URL rule or the SHA-256 check.
- Do not delete schedule code or its tests.
- Do not touch scan, largest, purge or service-control behaviour.
- No secrets, no real server names (use `\\server\share\dirused` in text and tests).

## Files

| File | Change |
|---|---|
| `src/Dirused.Common/Update/FolderReleaseSource.cs` | new |
| `src/Dirused.Common/Update/UpdateSourceConfig.cs` | new |
| `src/Dirused.Common/Update/IReleaseSource.cs` | edit |
| `src/Dirused.Common/Update/GitHubReleaseSource.cs` | edit |
| `src/Dirused.Common/Update/SelfUpdater.cs` | edit |
| `src/Dirused.Common/ArgParser.cs` | edit |
| `src/Dirused.Cli/Program.cs` | edit |
| `README.md` | edit |
| `tests/Dirused.Tests.Portable/FolderReleaseSourceTests.cs` | new |
| `tests/Dirused.Tests.Portable/UpdateTests.cs` | edit |
| `tests/Dirused.Tests.Portable/ArgParserTests.cs` | edit |
| `tests/Dirused.Tests.Portable/ScheduleCommandsTests.cs` | edit |

## Contract readers

| Contract | Readers / writers | Change |
|---|---|---|
| `IReleaseSource` | `GitHubReleaseSource`, `SelfUpdater`, `UpdateCheck`, `Program` (`:23` `RunWithReleaseSource`, `:262`), test fakes in `UpdateTests.cs` | gains `IsAllowedAsset` |
| `%LOCALAPPDATA%\dirused\` | `update-check.json` (`Program.cs:263`), plans (`ScheduleWindows.cs:172`) | adds `update-source.txt` |
| usage text | `DocsDriftTests.cs:40` against `README.md` | `/schedule` lines out, `/update /from` in |

## Acceptance

```yaml
must:
  - id: P1-M1
    text: dirused updates from a folder on a share, verified by SHA-256, and remembers the folder
  - id: P1-M2
    text: with no saved folder dirused makes no network or share access, and /update says how to set one
  - id: P1-M3
    text: /schedule and /runplan are refused in 1.0 before any scheduling code runs
must_not:
  - id: P1-N1
    text: a default build contacting GitHub or any network
  - id: P1-N2
    text: an update applied from a zip whose SHA-256 does not match, or read from outside the saved folder
  - id: P1-N3
    text: /schedule or /runplan reaching Task Scheduler in 1.0
evidence:
  - id: P1-E1
    proves: [P1-M1, P1-M2, P1-M3, P1-N1, P1-N2, P1-N3]
    kind: offline
    command: dotnet test tests/Dirused.Tests.Portable (Claude, m4) and CI windows + portable on the PR
    intent: >-
      Teammates can update dirused from the team share with the file checked against its fingerprint, the tool never
      reaches the internet on its own, and scheduled purges cannot be started in this version.
  - id: P1-E2
    proves: [P1-N1, P1-N2, P1-N3]
    kind: offline
    command: Claude mutants (a) factory falls back to GitHubReleaseSource, (b) skip the folder-path check in DownloadAsync, (c) drop the 1.0 schedule gate
    intent: >-
      I break each safety rule on purpose and confirm a test catches it.
  - id: P1-E3
    proves: [P1-M1, P1-M3]
    kind: live
    command: plan 4, lab VM as a non-admin user — /update /from a local folder holding a test package, /schedule refused
    intent: >-
      On the lab machine, under a normal user account, updating from a shared folder works and scheduling is refused.
interface:
  - dirused /update
  - dirused /update /from <folder>
```

## Worker definition of done

`dotnet test tests/Dirused.Tests.Portable` green (report counts). Do not commit (the worktree `.git` is read-only); list
the changed files in your last message.
