# Blind review brief — HoverFocus F5: `make install` quits a HoverFocus that launchd did not start

**Status:** REVIEW BRIEF — 2026-11-29 · reviewers: Fable, Neon (independent, blind)
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Repo / branch:** `wilddog64/hoverfocus-private`, `main` (head `f6f4092`), read only
**Intent approved:** operator, 2026-11-29
**Intent approval words:** "for 2 you can triage make install bug then have Fable and Neon review. after that have me to review intents"
**Role:** review — change no files, run nothing that signals a process; your last message is the review. Do not read other reviewers' output.

## What to review

The fix spec below (inlined from k3d-manager `docs/plans/hoverfocus-v0.0.4-f5-install-quits-stray-copy.md`; you cannot
read that repo). It will be implemented by a Luna (codex) worker that sees only the spec, then verified by Claude from
its `## Acceptance` block. Read the real files in this repo; do not trust the spec's claims about them.

## Files

| File | Change |
|---|---|
| `Makefile` | read only |
| `tests/install_test.sh` | read only |
| `README.md` | read only |
| `Sources/hoverfocus/main.swift` | read only |
| `packaging/com.wilddog64.hoverfocus.plist.tmpl` | read only |

## Check, by reading the actual files

1. Diagnosis: is the single-instance exit 0 plus `KeepAlive {SuccessfulExit: false}` really why the new agent stays
   stopped? Any other path (e.g. `open` while the agent runs, LaunchServices relaunch) the spec misses?
2. Is quitting the stray with SIGTERM the right fix, versus refusing with a message or making the app hand over? Is the
   stray definition (exact-name `pgrep` for this uid minus the `launchctl print` pid) exact: could it ever pick the agent,
   another user's process, `hoverfocus-selftest`, or miss a copy run from `build/`?
3. Placement: GUI path after the bootout wait and before bootstrap; SSH path reusing the one `print` call. Does this keep
   every existing case's `launchctl` call list unchanged (cases 1-6, T1-T5)? Race between quit and bootstrap?
4. Tests S1-S7 and the stubs: implementable with the existing harness (`reset_scratch`, stub style, `sed -i ''`)? Each red
   on the pre-fix Makefile? A test that cannot fail? Is the safety design (exported stubs asserted under `$root`, the
   sandbox denying `/usr/bin/pgrep`) enough to keep a test run from signalling the developer's real HoverFocus? The
   `kill` builtin cannot be denied by the sandbox: is `KILL` reaching every `make` call guaranteed?
5. Acceptance: every `must_not` red on pre-fix or stated as an invariant with a mutant; live check F5-EL1 adequate.
6. Anything a Luna worker could get wrong.

## Report

Findings with severity (blocker / should-fix / nit), file:line, and the concrete fix; then a verdict (READY / NEEDS
FIXES). Under 500 words.

---

## The spec under review (verbatim)

# hoverfocus v0.0.4 F5 — `make install` quits a HoverFocus that launchd did not start

**Status:** SPEC rev 1 — in review (Fable + Neon, blind)
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Fixes:** [`2026-11-25-hoverfocus-make-install-leaves-hand-started-copy-running.md`](../hoverfocus/bugs/2026-11-25-hoverfocus-make-install-leaves-hand-started-copy-running.md) (P2)
**Approval:** operator 2026-11-29 — "for 2 you can triage make install bug then have Fable and Neon review. after that have me to review intents"
**Repo / branch:** `wilddog64/hoverfocus-private`, task branch from a new `v0.0.4` branch cut from `main` (head `f6f4092`)
**Risk:** low-medium (install path only; it signals a user process, so the pid selection must be exact)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-29

### Problem (self-contained; the worker cannot read the bug doc)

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

### External behaviour (proof, before dispatch)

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

### Before You Start

1. Read `Makefile` (whole), `tests/install_test.sh` (scaffold :1-20, launchctl stub :22-67, `reset_scratch` :276,
   case 1 :361-434, case 4 :492-542) and `README.md` (Installation, :28-45).
2. `git log --oneline -3`; confirm HEAD is `f6f4092` on the task branch.
3. Run the suite once before changing anything and record its rc:
   `sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/sudo") (literal "/bin/launchctl") (literal "/usr/bin/pgrep"))' env SWIFT_BUILD_FLAGS=--disable-sandbox bash tests/install_test.sh`
   Use this exact command (with the `pgrep` deny) for every run: the developer's Mac runs a real HoverFocus, and a test
   that reached the real `pgrep` would find it and the new code would signal it.

### Behaviour

New Makefile variables, defined and exported like `LAUNCHCTL`: `PGREP ?= pgrep`, `KILL ?= kill`,
`STRAY_WAIT_TRIES ?= 50`. Call them as `"$$PGREP"` and `"$$KILL"` (unset `KILL` expands to `kill`, which runs the
shell builtin).

1. **Strays.** A stray is a process listed by `"$$PGREP" -x -U "$$(id -u)" hoverfocus` whose pid is not the agent's pid.
   The agent's pid is the number on the `pid = N` line of `"$$LAUNCHCTL" print gui/$$(id -u)/com.wilddog64.hoverfocus`
   when that call succeeds and has such a line; otherwise there is no agent pid and every listed process is a stray.
   `pgrep` rc 1 means none. Any other non-zero `pgrep` rc: print
   `hoverfocus: could not list running HoverFocus processes (pgrep rc N); not loading the new build.` to stderr and exit
   1 before any bootstrap or kickstart (fail closed, as F4 does for `security find-identity`).
2. **Quit.** For each stray: `"$$KILL" -TERM <pid>`; then poll `"$$KILL" -0 <pid>` every 0.1 s up to
   `STRAY_WAIT_TRIES` times until it fails. If every stray is gone, print one stdout line per pid:
   `hoverfocus: quit a HoverFocus that launchd did not start (pid N) so the new build can run.`
   If any is still alive: print
   `hoverfocus: a HoverFocus that launchd did not start (pid N) did not quit; quit it from its menu bar icon, then run make install again.`
   to stderr and exit 1 without bootstrap or kickstart. Never send any signal other than TERM, and never signal the
   agent's pid.
3. **Where.** GUI session (`mgr = Aqua`): after the bootout wait loop succeeds (`:105-118`, agent unloaded, so there is
   no agent pid and no extra `launchctl print` call) and before the bootstrap (`:119`). SSH session: in the branch at
   `:88-97`, reuse the existing `"$$LAUNCHCTL" print` call (capture its output instead of discarding it; do **not** add a
   second `print` call) and quit strays before `kickstart -k`; when that `print` fails (agent not loaded), quit strays
   before printing the "not a GUI login session" lines. The number and order of `launchctl` calls in every existing case
   stay the same.
4. **README** `:43`: replace "is safe: it unloads the existing agent and waits for it to stop before bootstrapping the new
   one" with a sentence that also says `make install` quits a HoverFocus that was started by hand (not by launchd) so the
   new build is the one running, and stops with a message if that copy does not quit.

`make uninstall`, the Swift sources, the plist template and signing are unchanged.

### Tests (`tests/install_test.sh`)

- **Safety first.** At the top (next to `CODESIGN`/`OPENSSL`), create `pgrep` and `kill` stubs under `$root/stubs`
  and export `PGREP` and `KILL` pointing at them, then assert both paths start with `$root/` before the first
  `make` call. Every existing and new `make install` / `make uninstall` invocation gets them through the environment.
- **`pgrep` stub:** logs its args to `$root/pgrep.log`; prints the lines of `$root/pgrep_pids` and exits 0 when that file
  is non-empty; exits `$(cat "$root/pgrep.rc")` when that file exists; otherwise exits 1. Header comment cites the
  capture above (host, date).
- **`kill` stub:** logs its args to `$root/kill.log`; refuses (exit 97) any pid that is not listed in
  `$root/pgrep_pids` or `$root/agent_pid`; `-0 <pid>` exits 0 while `$root/alive_<pid>` exists; `-TERM <pid>` removes
  `$root/alive_<pid>` unless `$root/term_ignored_<pid>` exists.
- **launchctl stub `print`:** when `$root/agent_pid` exists and the call succeeds, also print a `\tpid = <n>` line
  (keep the counter behaviour and rc unchanged).
- `reset_scratch` clears all the new fixture files and logs.

New cases (each asserts on the logs, the exit status and the message):

- **S1 GUI stray:** `pgrep_pids` = 4242, `alive_4242`; install exits 0; `kill.log` has `-TERM 4242`; the `kill -TERM`
  happens before `bootstrap` (order across `kill.log` and `launchctl.log`: write a shared `$root/order.log` from both
  stubs); stdout has the quit line with pid 4242; `launchctl` call list equals case 1's.
- **S2 GUI stray ignores TERM:** as S1 plus `term_ignored_4242`, `STRAY_WAIT_TRIES=3`; install exits non-zero; no
  `bootstrap` in `launchctl.log`; stderr has the "did not quit" line with pid 4242; `kill.log` has only `-TERM` and
  `-0` for 4242.
- **S3 SSH loaded, agent and stray:** `managername` = Background, `print_loaded` = 1, `agent_pid` = 100,
  `pgrep_pids` = 100 and 4242, `alive_4242`; install exits 0; `kill.log` never names 100; `-TERM 4242` is before
  `kickstart`; exactly one `print` in `launchctl.log` (same as case 4).
- **S4 SSH loaded, agent not running:** as S3 without `agent_pid`, `pgrep_pids` = 4242: `-TERM 4242` before `kickstart`.
- **S5 SSH not loaded:** `managername` = Background, no `print_loaded`, `pgrep_pids` = 4242: `-TERM 4242` logged, then
  the existing "not a GUI login session" lines; exit 0.
- **S6 pgrep error:** `pgrep.rc` = 2; install exits non-zero; stderr has the "could not list" line; no `bootstrap`; no
  `kill.log`.
- **S7 positive control, no strays:** no `pgrep_pids`: `pgrep.log` shows one call with `-x -U <uid> hoverfocus`;
  `kill.log` absent; launchctl log equals case 1's.
- Existing cases 1-6, the F4 cases T1-T5 and the regression checks stay unchanged and green (only the new exported
  `PGREP`/`KILL` reach them).

Red controls (Claude also repeats them): pre-fix `Makefile` with the new test file → S1-S6 red; S7's call-shape assert
red (no `pgrep` call). Mutants: (a) drop the agent-pid exclusion → S3 red (`kill` stub refuses or `kill.log` names 100);
(b) bootstrap before the quit → S1 order assert red; (c) ignore `pgrep` rc ≥ 2 → S6 red.

### Files

| File | Change |
|---|---|
| `Makefile` | `PGREP`, `KILL`, `STRAY_WAIT_TRIES`; stray quit in both `install` paths |
| `tests/install_test.sh` | `pgrep`/`kill` stubs and exports with the `$root` assert; launchctl `print` pid line; `reset_scratch`; cases S1-S7 |
| `README.md` | `:43` sentence |

### Contract readers

- New Make variables `PGREP`, `KILL`, `STRAY_WAIT_TRIES` (writer: `Makefile`): readers `tests/install_test.sh` only.
  `grep -rn 'PGREP\|STRAY_WAIT' .` in hoverfocus is empty before the change.
- `launchctl print` output (outside contract, read-only): parsed for `pid = N` (format proven above). Existing readers
  in `Makefile` use only its exit status (`:90`, `:108`); the SSH branch keeps one call.
- `make install` output: two new stdout/stderr lines; no other tool parses `make install` output
  (`grep -rn 'make install' tools tests packaging` shows only `tests/install_test.sh`).
- README Installation section: human readers only.

### What NOT to Do

- Do not run any test without the `sandbox-exec` command above; do not call the real `pgrep` or `kill` on the
  developer's Mac, and do not quit or signal the running HoverFocus.
- Do not match processes with `pgrep -f <path>` (paths with regex characters, see case 5) or by parent pid.
- Do not add a `launchctl print` call to the GUI path or a second one to the SSH path; do not change the bootout wait,
  the bootstrap/kickstart commands, `make uninstall`, Swift sources or the plist.
- Do not use `SIGKILL` or `killall`; do not signal the agent's pid.
- Do not edit existing case assertions (1-6, T1-T5, regression checks). Commit nothing; Claude lands.

### Acceptance

```yaml
must:
  - id: F5-M1
    text: "After make install (GUI or SSH session), a HoverFocus process that launchd did not start is sent SIGTERM and gone before the new agent is bootstrapped or kickstarted, and make install says which pid it quit."
  - id: F5-M2
    text: "If that process does not quit within STRAY_WAIT_TRIES polls, or pgrep fails (rc >= 2), make install exits non-zero with a message and does not bootstrap or kickstart."
  - id: F5-M3
    text: "With no stray process, make install behaves exactly as before (same launchctl calls in the same order, no kill)."
must_not:
  - id: F5-N1
    text: "make install leaves a hand-started HoverFocus running after loading the new agent (red on pre-fix: S1, S3, S4, S5 show no -TERM)."
  - id: F5-N2
    text: "make install signals the launchd agent's own pid (S3: kill.log never names the agent pid; invariant on pre-fix, which signals nothing; red against mutant a)."
  - id: F5-N3
    text: "make install loads the new build while a stray is still alive or when pgrep errored (red on pre-fix: S2 and S6 bootstrap anyway)."
  - id: F5-N4
    text: "Any test run reaches the real pgrep or kill (the PGREP/KILL exports are asserted under $root before the first make call; the sandbox denies /usr/bin/pgrep)."
evidence:
  - id: F5-E1
    proves: [F5-M1, F5-M2, F5-M3, F5-N1, F5-N2, F5-N3, F5-N4]
    kind: offline
    intent: "Shows that reinstalling HoverFocus now replaces a copy you started by hand instead of leaving the old build running, never touches the copy launchd runs, and stops with a clear message if the old copy will not quit."
    text: "tests/install_test.sh under the sandbox-exec command: all cases PASS; S1-S6 and S7's call-shape assert red on the pre-fix Makefile (Claude, scratch copy); mutants a, b, c each applied (diff shown) and caught by S3, S1, S6."
  - id: F5-EL1
    proves: [F5-M1]
    kind: live
    intent: "On your Mac, with HoverFocus started by hand, make install ends with one HoverFocus running and it is the new build that launchd owns; nothing else changes about how you install."
    text: "Operator at m4's keyboard: launchctl bootout gui/$(id -u)/com.wilddog64.hoverfocus; open ~/Applications/HoverFocus.app; make install. Claude reads (read-only): the quit line in the output; pgrep -x -U $(id -u) hoverfocus prints exactly one pid; it equals the pid in launchctl print; ps shows the binary started after the install."
interface:
  - "Makefile: PGREP, KILL, STRAY_WAIT_TRIES; make install quit line and two failure lines"
  - "README.md: Installation, re-install sentence"
```

### Worker definition of done

- Change only the files in the table. Report each command, its rc and the proving lines; list every error seen; show each
  red control's failing output and `git diff --stat` after restoring it. Commit nothing; Claude lands.
