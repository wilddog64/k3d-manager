# dirused M10b scheduled purge — VM rehearsal (Layer 2), 2026-11-30

**Artifact:** `dirused.exe` single-file, self-contained, win-arm64, published on the VM from `m10b-scheduled-purge` `eaa51be`
(clean tree; `dotnet publish src\Dirused.Cli -c Release -r win-arm64 --self-contained -p:PublishSingleFile=true`), reports `0.0.0-dev`.
**Environment:** `dirused-dev` Vagrant VM on m4 (Windows 11 Enterprise ARM64, .NET SDK 10.0.404, VirtualBox), time zone set to
`Pacific Standard Time` to match the jump box. Two new local **standard** users: `dutest` (auto-logon console session, SID
`S-1-5-21-4293060452-2335605506-1600608454-1002`) and `dutest2`. Commands run through WinRM as each user (Remote Management
Users added to the WinRM root SDDL on this VM only).
**Run by:** Claude, 2026-11-30 07:20–07:57 PST. Scripts and raw output: session scratchpad (not kept).
**Not covered (needs the jump box):** domain accounts and the profile-root grants (trust refusal naming the sysadmin and the
unresolved SID), a UNC target on `\\fileserver01\d$`, rights under a night-time disconnected token (P3), a file held by a
**service** (Tomcat85 "skipped: held by … scheduled runs do not stop services"), and an overnight disconnect.

## Results

| # | Check (maps to) | Result |
|---|---|---|
| 0 | Full test suite on Windows (`make vm-test`) | Portable 398/398. Windows 112/114: `ScannerTests.UnreadableDirectoryIsIncomplete` and `SummaryTests.E2_SummarySkipsWalkOverDenyAclAndFormatsCsvAndJson` fail (expected 3, got 0) because the Vagrant WinRM session is an elevated admin whose token reads through an `icacls /deny` folder. Same behaviour rerun as standard user `dutest`: scan prints `INCOMPLETE: 1 directories could not be read … Access is denied.`, rc=3 (correct). Windows CI on `eaa51be` (run 45692506305) is green. Pre-existing scanner tests, not M10b |
| 1 | Token | `whoami /groups`: Medium Mandatory Level (not elevated); `/schedule` accepted |
| 2 | `/savelist` | `/largest set1-*.log /purge 1 /minsize 1KB /savelist t1.txt` → 3 files (4 KB each, 3 days old), `keep.log` excluded; list v3 with volume serial and file IDs |
| 3 | Preview | `/fromlist t1.txt /purge /schedule 07:32 PT` → full preview (run PST + UTC, expires +24 h, task name `\dirused\<SID>\purge-…`, plan dir, program copy), "Preview only", rc=0, nothing registered |
| 4 | Confirm (E-B3L1 schedule step) | same + `/confirm /yes` → `Scheduled 20261130-0732-c763 …`, rc=0; task `Ready`, next run 07:32; plan dir holds `dirused.exe, list.txt, plan.txt, task.xml`. Trust check passed (VM profile has only the user, SYSTEM, Administrators) |
| 5 | P12 `AllowStartOnDemand false` | `schtasks /run /tn …` → `ERROR: The task settings do not allow the task to start on demand.`, rc=1; no report, 3 files still present |
| 6 | P10 task security descriptor | as `dutest2`: `/query`, `/query /xml` → "cannot find the path"; `/change /disable` → "does not exist"; `/delete /f`, `/run` → "Access is denied"; reading dutest's plan folder and scratch → Access is denied (positive control: `dutest` lists and queries the task) |
| 7 | P1 disconnected session fires | `tsdiscon 1` at 07:29; `quser` at 07:33 shows `dutest … Disc`. Task Last Run Time 07:32:00, Last Result 0, Logon Mode Interactive only |
| 8 | Run result (E-B3L1) | `/schedule /list` → `done (deleted 3 file(s), 12.0 KB freed; 0 skipped; 0 failed, exit 0)`; `report.txt` (outcome done, exit 0, three `[deleted]` rows, purge-log lines); scratch now `keep.log, set2-x.log, set2-y.log`; `C:\temp\dirused-purge.log` has the `schedule …` line and three `deleted` lines |
| 9 | Cancel (E-B3L1 cancel step) | set2 scheduled for 07:44, `/schedule /cancel 20261130-0744-887a` → `Cancelled …`, rc=0; list shows `cancelled`; task removed from `schtasks /query`; both set2 files remain |
| 10 | File held by a non-service process | `set2-y.log` opened with `FileShare.None` across the 07:37 run → list `done (deleted 1 …; 0 skipped; 1 failed, exit 3)`; report: `set2-x.log [deleted]`, `set2-y.log [failed: in use (no service found)]`, `held files: 1 (other: 1)`; y remains |
| 11 | P2 missed run, no catch-up | plan for 07:41, `logoff 1` at 07:38 (no sessions at 07:42), reboot → auto-logon 07:43. At 07:44: Last Run Time `11/30/1999`, Last Result `267011` (has not run), no `report.txt`, `set2-y.log` still present; list still `scheduled` inside the 15-minute grace (`SchedulePlans.cs:63`). At 07:56:39 (after the grace): `missed (did not run)`; `set2-y.log` still present |

## Verdict

Every scheduled-purge path that a single Windows machine can show behaved as specified: preview, confirm, run in a
disconnected session, report and purge log, cancel, refusal of on-demand start, task invisible and untouchable to another
standard account, a held file not deleted, and a missed run never caught up. The jump-box checks E-B3L1 (domain trust,
share folder) and E-B3L2 (overnight, Tomcat-held logs, service never restarted) remain.

## VM changes to undo after the jump-box run

Auto-logon for `dutest` (Winlogon `DefaultPassword` set), users `dutest`/`dutest2`, WinRM root SDDL entry for
S-1-5-32-580, time zone Pacific, `C:\dirused-pub`. Original auto-logon user: `vagrant`.
