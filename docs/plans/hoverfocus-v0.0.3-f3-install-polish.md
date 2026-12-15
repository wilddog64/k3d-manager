# hoverfocus v0.0.3 F3 — install polish: restart a loaded agent from SSH without sudo; explain the Keychain key prompt

**Status:** LANDED — hoverfocus@dc9bff0d (auto: land 2026-11-29; verify pending); Luna `hf003-f3`, 2026-11-29
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Parent:** [`hoverfocus-v0.0.3-plan.md`](hoverfocus-v0.0.3-plan.md); fixes
[`2026-11-26-hoverfocus-install-background-session-needs-sudo.md`](../hoverfocus/bugs/2026-11-26-hoverfocus-install-background-session-needs-sudo.md) (option 1) and
[`2026-11-26-hoverfocus-signing-key-prompts-for-keychain-password-each-install.md`](../hoverfocus/bugs/2026-11-26-hoverfocus-signing-key-prompts-for-keychain-password-each-install.md) (option 2)
**Approval:** operator 2026-11-29 ("approved and go with your suggestion to send to Luna"; triage of both bugs into v0.0.3)
**Repo / branch:** `wilddog64/hoverfocus-private`, task branch from `v0.0.3` (head `47e2685`)
**Risk:** low (install path and messages; no Swift source, no Keychain writes)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-29
**Intent approved:** operator, 2026-11-29

## Problem (self-contained; the worker cannot read the bug docs)

1. **SSH install asks for sudo when it does not need to.** In `Makefile` `install`, when `launchctl managername` is not
   `Aqua` (SSH prints `Background`), the recipe installs the files, prints two `sudo launchctl asuser … bootout/bootstrap`
   lines to stderr and exits 0, so the old binary keeps running. When the agent is **already loaded** in `gui/$UID`,
   `launchctl kickstart -k gui/$UID/com.wilddog64.hoverfocus` restarts it from the SSH session with no sudo, and the
   restarted agent runs the newly copied binary (same plist path).
2. **The Keychain prompt during signing is unexplained.** When `bundle` signs with the local identity
   ("HoverFocus Local Signing") at the keyboard, macOS may show "codesign wants to access key "id" in your keychain" and
   wait for the login password. Entering it with **Always Allow** once stops the prompt for later installs. Nothing in the
   `make` output or the README's Installation section says this.

## External behaviour (proof, before dispatch)

- m2, macOS 26.5.1, 2026-11-26, Claude over SSH (`launchctl managername` = `Background`), agent already loaded in
  `gui/501`: `launchctl kickstart -k gui/501/com.wilddog64.hoverfocus` → rc 0, pid 35871 → 54312, `state = running`;
  `launchctl print gui/501/com.wilddog64.hoverfocus` readable from the same session.
- m2, macOS 26.5.1, 2026-11-26, keyboard `make install` at 12:38 and 12:43: the "codesign wants to access key "id""
  dialog appeared each time; after entering the password with **Always Allow** (12:46), `make install` at the keyboard
  ran with no prompt (operator screenshot).
- Not proven, so out of scope: changing the key's label from "id"; setting the key partition list.

## Before You Start

1. Read `Makefile` (whole), `tests/install_test.sh` (launchctl stub :26-66, `reset_scratch` :242-260, case 4 :405-452,
   cases 7-12) and `README.md` (Installation).
2. `git log --oneline -3`; confirm HEAD is `47e2685`.
3. Run the suite once before changing anything and record its rc:
   `sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/sudo") (literal "/bin/launchctl"))' env SWIFT_BUILD_FLAGS=--disable-sandbox bash tests/install_test.sh`

## Behaviour

1. **`install`, non-Aqua session, agent already loaded** (`"$$LAUNCHCTL" print gui/$$(id -u)/com.wilddog64.hoverfocus`
   succeeds): run `"$$LAUNCHCTL" kickstart -k gui/$$(id -u)/com.wilddog64.hoverfocus`. On rc 0 print to stdout
   `hoverfocus: restarted the running agent from this session (launchctl kickstart); no sudo needed.` and exit 0. Print no
   `sudo` text. Do not call `bootout` or `bootstrap`.
2. **`install`, non-Aqua session, kickstart fails** (rc ≠ 0): print `hoverfocus: launchctl kickstart failed (rc N).` to
   stderr, then today's not-loaded message and the two `sudo launchctl asuser` lines unchanged; exit 0.
3. **`install`, non-Aqua session, agent not loaded** (`print` fails): today's behaviour, unchanged (message and the two
   `sudo` lines on stderr; exit 0).
4. **`install`, Aqua session:** unchanged.
5. **`bundle`, signing with a named identity (not `-`):** immediately before the `codesign` call print to stdout
   `hoverfocus: signing with "<id>". If macOS asks for your login password to let codesign use a key named "id", enter it and choose Always Allow; later installs then sign without asking.`
   Print nothing new for `-`. The failure handling added in F2b is unchanged.
6. **README Installation:** one sentence after the existing `make install` sentence: the first keyboard install after
   `make signing-identity` may show "codesign wants to access key "id" in your keychain"; enter the login password and
   choose **Always Allow** once. And one sentence: from SSH, `make install` restarts an already-running HoverFocus with
   `launchctl kickstart` (no sudo); if HoverFocus is not running it prints the commands to load it.
7. **Tests** in `tests/install_test.sh`:
   - Extend the launchctl stub: `kickstart` logs its args (already, via the log line) and exits 1 when
     `$root/kickstart.fail` exists, else 0. Add `kickstart.fail` to `reset_scratch`'s rm list and to every snapshot `find`
     exclusion.
   - **case 13a:** `managername` = `Background`, `print_loaded` = 1 → `make install` rc 0; `launchctl.log` has
     `kickstart -k gui/$uid/com.wilddog64.hoverfocus`; no `bootout`/`bootstrap` lines; stderr and stdout contain no `sudo`;
     stdout has `restarted the running agent`; `assert_no_sudo`.
   - **case 13b:** as 13a plus `kickstart.fail` → rc 0; stderr has `launchctl kickstart failed` **and** the case-4
     `sudo launchctl asuser … bootstrap` line.
   - **case 4 stays green unchanged** (not loaded → sudo lines, no kickstart): add an assertion that `launchctl.log` has no
     `kickstart` line.
   - **case 14a:** identity stub present (named identity) → `make bundle` stdout contains `choose Always Allow`.
     **case 14b:** `CODESIGN_IDENTITY=-` → stdout does not contain `Always Allow` (control).
   - README check: `grep -n 'Always Allow' README.md` shows the Installation sentence; `grep -n 'kickstart' README.md`
     shows the SSH sentence.

## Files

| File | Change |
|---|---|
| `Makefile` | `install` non-Aqua branch; one `bundle` message line |
| `tests/install_test.sh` | stub `kickstart.fail` switch; cases 13a, 13b, 14a, 14b; case 4 assertion |
| `README.md` | two Installation sentences |

## Contract readers

- `install` non-Aqua output: read by the operator and by `tests/install_test.sh` case 4 (unchanged when not loaded). New
  stdout line and stderr line as in Behaviour 1-2.
- `bundle` stdout: read by the operator only; cases 7-9 and 11 assert on stderr, the identity file and exit status, not on
  stdout (unchanged).
- `LAUNCHCTL`, `APPDIR`, `AGENTDIR`, `CODESIGN_IDENTITY`: unchanged names and defaults.

## What NOT to Do

- Never run `launchctl`, `codesign`, `security`, `sudo` or `tccutil` for real; tests use the stubs; run every command
  under the `sandbox-exec` profile in Before You Start step 3.
- Do not bootstrap from a non-Aqua session, do not add `sudo` anywhere, do not change the Aqua path, the signing failure
  handling, `packaging/signing-identity.sh` or any Swift source. Do not change the key label or the partition list.
- No `.ONESHELL`, `.SHELLFLAGS` or `$(shell …)` (GNU Make 3.81).

## Acceptance

```yaml
must:
  - id: F3-M1
    text: "make install from a non-Aqua session with the agent already loaded runs launchctl kickstart -k gui/$UID/com.wilddog64.hoverfocus, prints the restarted line, prints no sudo text, calls no bootout/bootstrap, and exits 0"
  - id: F3-M2
    text: "if kickstart fails, install prints the kickstart failure and today's sudo asuser lines, and exits 0"
  - id: F3-M3
    text: "make bundle with a named identity prints the Always Allow hint before signing; README Installation explains the key prompt and the SSH kickstart behaviour"
must_not:
  - id: F3-N1
    text: "a non-Aqua install with the agent loaded prints sudo lines and leaves the old agent running (red on 47e2685: case 13a fails) (paired: case 4, agent not loaded, still prints the sudo lines and calls no kickstart)"
  - id: F3-N2
    text: "the Always Allow hint appears for an ad-hoc (-) build (paired: case 14a shows it for a named identity)"
  - id: F3-N3
    text: "the Aqua install path or the F2b signing-failure behaviour changes (cases 1-3 and 11a-11e still pass)"
evidence:
  - id: F3-E1
    proves: [F3-M1, F3-M2, F3-N1, F3-N3]
    kind: offline
    command: "the sandbox-exec install_test.sh run rc 0 with cases 1-14 PASS; then revert only Makefile to 47e2685 and rerun: 13a fails (no kickstart, sudo text), cases 1-12 pass; restore and show git diff --stat."
    intent: "Shows that reinstalling HoverFocus over SSH now restarts the running app by itself, with no sudo commands to copy, while installs at the keyboard and the signing safety check behave exactly as before."
  - id: F3-E2
    proves: [F3-M3, F3-N2]
    kind: offline
    command: "same run, cases 14a and 14b PASS; revert only Makefile to 47e2685: 14a fails; grep -n 'Always Allow' README.md and grep -n 'kickstart' README.md show the new sentences."
    intent: "Shows the install now tells you, before macOS asks, that a password prompt for a key named \"id\" is expected and that choosing Always Allow once stops it."
  - id: F3-EL1
    proves: [F3-M1]
    kind: live
    command: "on a Mac where HoverFocus is running and make install can sign over SSH (or with the operator's OK for that Mac), Claude runs make install over SSH: output has the restarted line and no sudo text; launchctl print shows a new pid, state running; the menu still shows Running"
    intent: "On a real Mac, an SSH reinstall restarts HoverFocus on the new build without sudo, and it keeps working."
interface: "Makefile install: non-Aqua + loaded → launchctl kickstart -k (new stdout line); kickstart failure → stderr line + existing sudo lines; bundle: Always Allow hint line on stdout for named identities"
```

## Worker definition of done

- Change only the files in the table. Report each command, its rc and the proving lines; list every error seen; show each
  red control's failing output and `git diff --stat` after restoring it. Commit nothing; Claude lands.
