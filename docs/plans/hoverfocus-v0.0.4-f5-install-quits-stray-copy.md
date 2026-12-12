# hoverfocus v0.0.4 F5 — `make install` quits a HoverFocus that launchd did not start

**Status:** LIVE-VERIFIED 2026-12-06 (F5-EL1 both steps on m4, Claude) — LANDED `ddd0fab` on hoverfocus v0.0.4 (2026-11-29, Luna, one correction round) — Claude verified: suite green under the spec sandbox, red on pre-fix (S1), mutants a-g each red (a,e→S3; b→S1; c→S6; d→static kill assert; f→S5; g→S10). Correction round: asserts that could not fail under set -e rewritten; the "no HoverFocus is running now" line gated on a quit (new S10); the spec's static pgrep assert fixed to ignore echo text (spec defect; worker had dodged it with a no-op, removed). F5-EL1 live check owed.
**Review:** rev 1 — Fable (Agent, model fable) NEEDS FIXES (1 blocker, 6 should-fix); Neon (`gemini-4-neon-high`,
dispatch `hf004-f5-review-neon`) NEEDS FIXES (2 blockers, 4 should-fix). Shared: stub logs break the snapshot asserts;
fixture pids could be real; SSH fallthrough; exact pid parse; kill stub must refuse the agent pid; live check needs an SSH
step and a bootout race guard. Split: Neon would quit the stray in the SSH not-loaded branch; Fable would warn only;
rev 2 takes Fable's (a stale build beats no HoverFocus when recovery needs sudo).
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Fixes:** [`2026-11-25-hoverfocus-make-install-leaves-hand-started-copy-running.md`](../hoverfocus/bugs/2026-11-25-hoverfocus-make-install-leaves-hand-started-copy-running.md) (P2)
**Approval:** operator 2026-11-29 — "for 2 you can triage make install bug then have Fable and Neon review. after that have me to review intents"
**Repo / branch:** `wilddog64/hoverfocus-private`, task branch from a new `v0.0.4` branch cut from `main` (head `f6f4092`)
**Risk:** low-medium (install path only; it signals a user process, so the pid selection must be exact)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-29
**Intent approved:** operator, 2026-11-29
**Intent approval words:** "Approve, dispatch to Luna" (F5-E1 and F5-EL1 as shown, rev 2)

## Problem (self-contained; the worker cannot read the bug doc)

If HoverFocus was started by hand (`open ~/Applications/HoverFocus.app`, or from Finder), `make install` installs the new
build but the old one keeps running:

- `Sources/hoverfocus/main.swift:61-68`: a new process that finds another process with bundle id
  `com.wilddog64.hoverfocus` prints `already running (pid N), exiting` and exits 0.
- The LaunchAgent (`packaging/com.wilddog64.hoverfocus.plist.tmpl`) has `KeepAlive` = `{SuccessfulExit: false}`, so
  launchd does not restart a job that exits 0.
- `make install` (`Makefile:70-119`) boots out and bootstraps the agent (GUI session, `:104-119`) or runs
  `launchctl kickstart -k` (SSH session, `:88-97`). Either way the new agent starts, sees the hand-started copy, exits 0,
  and stays stopped. The old build keeps running; when it is quit, no HoverFocus runs until the next login or a manual
  `launchctl kickstart -k gui/$(id -u)/com.wilddog64.hoverfocus`.
- `README.md:43` says re-installing while HoverFocus runs "is safe", which is false for a hand-started copy.

Observed 2026-11-25 on m2: a hand-started pid kept running the pre-fix binary after `make install`, so a live check first
ran against old code.

## External behaviour (proof, before dispatch)

Read-only capture, Claude on m4-air, macOS 26.5.2 (25F84), 2026-11-29 17:54 PST, HoverFocus agent running:

- `launchctl print gui/$(id -u)/com.wilddog64.hoverfocus` → rc 0; lines include `state = running`,
  `program = /Users/<user>/Applications/HoverFocus.app/Contents/MacOS/hoverfocus`, `pid = 87963` (one tab indent; other
  `state = active` lines are nested deeper). A missing service → rc 113.
- `pgrep -x -U "$(id -u)" hoverfocus` → `87963`, rc 0; no match → no output, rc 1. `ps -o comm=` of that pid is the full
  binary path, and `pgrep -x` still matches the bare name `hoverfocus` (it does not match `hoverfocus-selftest`).
- `ps -o pid=,ppid=,command=` → `87963     1 /Users/<user>/Applications/HoverFocus.app/Contents/MacOS/hoverfocus`:
  a launchd job and an `open`-started app both have ppid 1, so parentage cannot identify the agent.
- `man launchd.plist`, `SuccessfulExit`: "If true, the job will be restarted as long as the program exits and with an
  exit status of zero. If false, the job will be restarted in the inverse condition."
- The app installs no SIGTERM handler (`grep -rn 'SIGTERM\|signal(' Sources` is empty), so SIGTERM ends it.

## Before You Start

1. Read `Makefile` (whole), `tests/install_test.sh` (scaffold :1-20, launchctl stub :22-67, `reset_scratch` :276,
   case 1 :361-434 with its path snapshot :367/:426, case 4 :492-542 (SSH, agent not loaded), case 5 snapshot
   :550/:565, :593/:606, cases 13a/13b :897-930 (SSH, agent loaded; kickstart ok / fails)) and `README.md`
   (Installation, :28-45). `.github/workflows/ci.yml:30` runs the suite without the sandbox; the stubs make that safe.
2. `git log --oneline -3`; confirm HEAD is `f6f4092` on the task branch.
3. Run the suite once before changing anything and record its rc:
   `sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/sudo") (literal "/bin/launchctl") (literal "/usr/bin/pgrep") (literal "/bin/kill"))' env SWIFT_BUILD_FLAGS=--disable-sandbox bash tests/install_test.sh`
   Use this exact command (with the `pgrep` deny) for every run: the developer's Mac runs a real HoverFocus, and a test
   that reached the real `pgrep` would find it and the new code would signal it.

## Behaviour

New Makefile variables, defined and exported like `LAUNCHCTL`: `PGREP ?= /usr/bin/pgrep` (absolute, as `OPENSSL`
at `:9`, so the sandbox deny applies), `KILL ?= kill`, `STRAY_WAIT_TRIES ?= 50`. Call them only as `"$$PGREP"` and
`"$$KILL"` (`KILL=kill` expands to the shell builtin); no bare `kill` or `pgrep` anywhere in the Makefile. Write the
listing and quitting once, as a shell function (e.g. `quit_strays`) defined at the top of the recipe's shell block, and
call it from the places in step 3.

1. **Strays.** A stray is a process listed by `"$$PGREP" -x -U "$$(id -u)" hoverfocus` whose pid is not the agent's pid.
   The agent's pid comes from the stdout of `"$$LAUNCHCTL" print gui/$$(id -u)/com.wilddog64.hoverfocus 2>/dev/null`,
   parsed with exactly `awk '/^\tpid = [0-9]+$$/ { print $$3; exit }'` (one leading tab; deeper-indented lines are not
   the job's pid; do not use `sed` with `\t`, which BSD `sed` does not understand). No such line, or the call failed:
   no agent pid, and every listed process is a stray.
   `pgrep` rc 1 means none. Any other non-zero `pgrep` rc: print
   `hoverfocus: could not list running HoverFocus processes (pgrep rc N); not loading the new build.` to stderr and exit
   1 before any bootstrap or kickstart (fail closed, as F4 does for `security find-identity`).
2. **Quit.** For each stray: `"$$KILL" -TERM <pid>` (ignore its rc: the process may already be gone); then poll `"$$KILL" -0 <pid>` every 0.1 s up to
   `STRAY_WAIT_TRIES` times until it fails. If every stray is gone, print one stdout line per pid:
   `hoverfocus: quit a HoverFocus that launchd did not start (pid N) so the new build can run.`
   If any is still alive: print
   `hoverfocus: a HoverFocus that launchd did not start (pid N) did not quit; quit it from its menu bar icon, then run make install again.`
   to stderr and exit 1 without bootstrap or kickstart. Never send any signal other than TERM, and never signal the
   agent's pid.
3. **Where.** GUI session (`mgr = Aqua`): after the bootout wait loop succeeds (`:105-118`, agent unloaded, so there is
   no agent pid and no extra `launchctl print` call) and before the bootstrap (`:119`). SSH session: in the branch at
   `:88-97`, reuse the existing `"$$LAUNCHCTL" print` call (capture its output instead of discarding it; do **not** add a
   second `print` call) and quit strays before `kickstart -k`. If that `kickstart` then fails (case 13b's path), also
   print to stderr `hoverfocus: no HoverFocus is running now (the old copy was quit and the agent did not restart).`
   before the existing lines. When that `print` fails (agent not loaded), do **not** quit: list strays and, for each,
   print to stderr `hoverfocus: a HoverFocus that launchd did not start (pid N) is still running the old build; quit it, then load the agent with the commands below.`
   before the existing "not a GUI login session" lines (a `pgrep` error there prints the "could not list" line and
   carries on with the existing message and exit 0, since nothing is loaded either way). The listing and quitting must
   sit inside the branches named here (the `if`/`else` of the `print` test), never after the branch, so a kickstart
   failure falling through to `:98` cannot run it again without the agent pid. The number and order of `launchctl`
   calls in every existing case stay the same.
4. **README** `:43`: replace "is safe: it unloads the existing agent and waits for it to stop before bootstrapping the new
   one" with a sentence that also says `make install` quits a HoverFocus that was started by hand (not by launchd) so the
   new build is the one running, and stops with a message if that copy does not quit.

`make uninstall`, the Swift sources, the plist template and signing are unchanged.

## Tests (`tests/install_test.sh`)

- **Every new fixture and log lives under `$root/stubs/`** (already excluded from the path snapshots at :367/:426,
  :550/:565, :593/:606): `$root/stubs/pgrep_pids`, `pgrep.rc`, `agent_pid`, `alive_<pid>`, `term_ignored_<pid>`,
  `pgrep.log`, `kill.log`, `order.log`. Nothing new is written directly under `$root`. Do not edit the snapshot lines.
- **Fixture pids are above the macOS maximum (99998):** stray `4000001`, second stray `4000003`, agent `4000002`, so
  an accidental real `kill` gets "no such process".
- **Safety first.** At the top (next to `CODESIGN`/`OPENSSL`), create the `pgrep` and `kill` stubs under
  `$root/stubs` and export `PGREP` and `KILL` pointing at them, then assert both paths start with `$root/` before the
  first `make` call. Every existing and new `make install` / `make uninstall` invocation gets them through the
  environment. Static assert: `grep -n 'kill ' Makefile | grep -v '"$$KILL"'` and `grep -n 'pgrep' Makefile | grep -v
  -e '"$$PGREP"' -e 'PGREP ?='` print nothing.
- Both new stubs carry the `HF_TEST_ROOT` guard (exit 97 without it), as the launchctl stub does at :28-30, and append
  `<tool> <args>` to `$root/stubs/order.log` as well as their own log.
- **`pgrep` stub:** prints the lines of `$root/stubs/pgrep_pids` and exits 0 when that file is non-empty; exits
  `$(cat "$root/stubs/pgrep.rc")` when that file exists; otherwise exits 1. Header comment cites the capture above
  (host, date).
- **`kill` stub:** logs first; then exits 97 for the pid in `$root/stubs/agent_pid` and for any pid not in
  `$root/stubs/pgrep_pids`; `-0 <pid>` exits 0 while `alive_<pid>` exists; `-TERM <pid>` removes `alive_<pid>` unless
  `term_ignored_<pid>` exists.
- **launchctl stub:** also appends `launchctl <args>` to `$root/stubs/order.log`. On a successful `print` with
  `$root/stubs/agent_pid` present, print `\tstate = running`, `\t\tstate = active`, `\t\tpid = 4000099` (a
  synthetic deeper-indented decoy) and `\tpid = <agent>` (use `printf`), keeping the counter behaviour and rc unchanged.
- `reset_scratch` clears the new files.

New cases (each asserts on the logs, the exit status and the message):

- **S1 GUI stray:** `pgrep_pids` = 4000001, `alive_4000001`; install exits 0; `order.log` has `kill -TERM 4000001`
  before `launchctl bootstrap`; stdout has the quit line with 4000001; the launchctl calls of this one install are
  `managername`, `bootout`, `print`, `bootstrap` (the same as one case-1 install).
- **S2 GUI stray ignores TERM:** as S1 plus `term_ignored_4000001`, `STRAY_WAIT_TRIES=3`; install exits non-zero; no
  `bootstrap`; stderr has the "did not quit" line with 4000001; `kill.log` has one `-TERM` and between one and three (`STRAY_WAIT_TRIES`) `-0` calls for 4000001.
- **S3 SSH loaded, agent and stray:** `managername` = Background, `print_loaded` = 1, `agent_pid` = 4000002,
  `pgrep_pids` = 4000002 and 4000001, `alive_4000001`; install exits 0; `kill.log` never names 4000002 (nor the decoy
  4000099); `kill -TERM 4000001` before `launchctl kickstart` in `order.log`; exactly one `print` (as case 13a).
- **S4 SSH loaded, agent not running:** as S3 without `agent_pid`, `pgrep_pids` = 4000001, `alive_4000001`:
  `-TERM 4000001` before `kickstart`.
- **S5 SSH not loaded:** `managername` = Background, no `print_loaded`, `pgrep_pids` = 4000001, `alive_4000001`: no
  `kill.log`; stderr has the "still running the old build" line with 4000001 before the "not a GUI login session"
  lines; exit 0.
- **S6 pgrep error (GUI):** `pgrep.rc` = 2; install exits non-zero; stderr has the "could not list" line; no
  `bootstrap`; no `kill.log` (paired with S1, where `kill.log` is written).
- **S7 positive control, no strays:** no `pgrep_pids`: `pgrep.log` shows one call `-x -U <uid> hoverfocus`; no
  `kill.log`; launchctl calls `managername`, `bootout`, `print`, `bootstrap`.
- **S8 SSH loaded, stray, kickstart fails:** as S3 plus `kickstart.fail`: `-TERM 4000001` before `kickstart`; stderr
  has the "no HoverFocus is running now" line and then case 13b's existing lines; `kill.log` has no second `-TERM`
  and never names 4000002.
- **S9 two strays:** GUI, `pgrep_pids` = 4000001 and 4000003, both alive: both quit lines, both `-TERM` before
  `bootstrap`.
- Existing cases 1-6, the F4 cases T1-T5 and the regression checks stay unchanged and green (only the new exported
  `PGREP`/`KILL` reach them).

Red controls (Claude also repeats them): pre-fix `Makefile` with the new test file → S1-S6 red; S7's call-shape assert
red (no `pgrep` call). Mutants: (a) drop the agent-pid exclusion → S3 red (stub exits 97 and `kill.log` names
4000002); (b) bootstrap before the quit → S1 order assert red; (c) ignore `pgrep` rc ≥ 2 → S6 red; (d) a bare `kill`
in place of `"$$KILL"` → static assert red; (e) loose parse (`grep 'pid ='`) → S3 red on the 4000099 decoy;
(f) quit in the SSH not-loaded branch → S5 red.

## Files

| File | Change |
|---|---|
| `Makefile` | `PGREP`, `KILL`, `STRAY_WAIT_TRIES`; stray quit in both `install` paths |
| `tests/install_test.sh` | `pgrep`/`kill` stubs and exports with the `$root` assert; static Makefile asserts; launchctl stub `order.log` and `print` lines; `reset_scratch`; cases S1-S9 |
| `README.md` | `:43` sentence |

## Contract readers

- New Make variables `PGREP`, `KILL`, `STRAY_WAIT_TRIES` (writer: `Makefile`): readers `tests/install_test.sh` only.
  `grep -rn 'PGREP\|STRAY_WAIT' .` in hoverfocus is empty before the change.
- `launchctl print` output (outside contract, read-only): parsed for `pid = N` (format proven above). Existing readers
  in `Makefile` use only its exit status (`:90`, `:108`); the SSH branch keeps one call.
- `make install` output: two new stdout/stderr lines; no other tool parses `make install` output
  (`grep -rn 'make install' tools tests packaging` shows only `tests/install_test.sh`).
- README Installation section: human readers only.

## What NOT to Do

- Do not run any test without the `sandbox-exec` command above; do not call the real `pgrep` or `kill` on the
  developer's Mac, and do not quit or signal the running HoverFocus.
- Do not match processes with `pgrep -f <path>` (paths with regex characters, see case 5) or by parent pid.
- Do not add a `launchctl print` call to the GUI path or a second one to the SSH path; do not change the bootout wait,
  the bootstrap/kickstart commands, `make uninstall`, Swift sources or the plist.
- Do not use `SIGKILL` or `killall`; do not signal the agent's pid; do not quit a stray in the SSH not-loaded branch.
- Do not edit existing case assertions or snapshot `find` lines (cases 1-14b, T1-T5, regression checks); new fixtures
  go under `$root/stubs/`. Commit nothing; Claude lands.

## Acceptance

```yaml
must:
  - id: F5-M1
    text: "After make install in a GUI session, or over SSH with the agent loaded, a HoverFocus process that launchd did not start is sent SIGTERM and gone before the new agent is bootstrapped or kickstarted, and make install says which pid it quit. Over SSH with the agent not loaded it is left running and named in a warning."
  - id: F5-M2
    text: "If that process does not quit within STRAY_WAIT_TRIES polls, or pgrep fails (rc >= 2), make install exits non-zero with a message and does not bootstrap or kickstart."
  - id: F5-M3
    text: "With no stray process, make install behaves exactly as before (same launchctl calls in the same order, no kill)."
  - id: F5-M4
    text: "If the old copy was quit and the SSH kickstart then fails, make install says no HoverFocus is running now."
must_not:
  - id: F5-N1
    text: "make install leaves a hand-started HoverFocus running after loading the new agent (red on pre-fix: S1, S3, S4, S5 show no -TERM)."
  - id: F5-N2
    text: "make install signals the launchd agent's own pid, or a deeper-indented pid from launchctl print (S3, S8: kill.log never names 4000002 or 4000099; invariant on pre-fix, which signals nothing; red against mutants a and e)."
  - id: F5-N3
    text: "make install loads the new build while a stray is still alive or when pgrep errored (red on pre-fix: S2 and S6 bootstrap anyway)."
  - id: F5-N4
    text: "Any test run reaches the real pgrep or kill, or a real pid (PGREP/KILL exports asserted under $root before the first make call; static assert finds no bare kill/pgrep, red against mutant d; fixture pids above 99998; the sandbox denies /usr/bin/pgrep and /bin/kill)."
  - id: F5-N5
    text: "Over SSH with the agent not loaded, make install quits the old copy and leaves nothing running (red against mutant f: S5)."
evidence:
  - id: F5-E1
    proves: [F5-M1, F5-M2, F5-M3, F5-M4, F5-N1, F5-N2, F5-N3, F5-N4, F5-N5]
    kind: offline
    intent: "Shows that reinstalling HoverFocus now replaces a copy you started by hand instead of leaving the old build running, never touches the copy launchd runs, and stops with a clear message if the old copy will not quit. Over SSH when HoverFocus is not loaded, it leaves the old copy running and tells you, rather than leaving you with nothing; and the tests can never touch the HoverFocus running on your Mac."
    text: "tests/install_test.sh under the sandbox-exec command: all cases PASS; S1-S4, S6, S8, S9 and S7's call-shape assert red on the pre-fix Makefile (Claude, scratch copy; S5 is red only against mutant f); mutants a-f each applied (diff shown) and caught by S3, S1, S6, the static assert, S3, S5."
  - id: F5-EL1
    proves: [F5-M1]
    kind: live
    intent: "On your Mac, with HoverFocus started by hand, make install ends with one HoverFocus running and it is the new build that launchd owns, both at the keyboard and over SSH; nothing else changes about how you install."
    text: "Step 1, GUI (operator at m4's keyboard): launchctl bootout gui/$(id -u)/com.wilddog64.hoverfocus; wait until launchctl print of it fails; open ~/Applications/HoverFocus.app; Claude confirms (read-only) pgrep shows that hand-started pid; make install. Step 2, SSH, the reported state (agent loaded but exited 0 beside a hand-started copy): operator at the keyboard quits HoverFocus and opens it by hand while the agent is loaded and not running (Claude confirms launchctl print has no pid line and pgrep shows one pid), then runs make install over SSH. After each step Claude reads: the quit line names the hand-started pid; pgrep -x -U $(id -u) hoverfocus prints exactly one pid, different from the quit pid, equal to the pid in launchctl print; ps start time is after the install."
interface:
  - "Makefile: PGREP, KILL, STRAY_WAIT_TRIES; make install quit line and two failure lines"
  - "README.md: Installation, re-install sentence"
```

## Worker definition of done

- Change only the files in the table. Report each command, its rc and the proving lines; list every error seen; show each
  red control's failing output and `git diff --stat` after restoring it. Commit nothing; Claude lands.
