# Blind review brief — laptop power watch rev 5 (v1.50.0, reliability track)

**Status:** review brief, 2026-12-10 (round 2)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "So can we send to iMessage when battery is lower than 15%, and possible to turn on lower battery mode?" and "once battery come back to 60% turn off lower battery mode" (spec extended; blind review before intents)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/v1.50.0-laptop-power-watch.md` (rev 5) against the code it names. Rev 4-5 add three security-relevant
pieces; check them hardest:
- `bin/k3dm-imessage-notify`: recipient from the Keychain, passed to `osascript` only through the environment; message
  as an argument; quoted heredoc AppleScript with `with timeout`. Can message text reach AppleScript or shell code?
  Can the recipient reach argv, stderr, logs or fixtures? Is test 14 able to fail?
- Low Power Mode: two exact passwordless `pmset` rules added to `bin/install-sudoers.sh`, called through
  `_run_command --require-sudo` (read `scripts/lib/foundation/scripts/lib/system.sh` and
  `scripts/lib/system_overrides.sh`). Are the rules exact? Does `_run_command` run exactly `sudo -n /usr/bin/pmset ...`
  so the rule matches? Do existing sudoers tests (`install_sudoers.bats:132`, `web_console_sshd.bats:1028`) break?
- State machine: `notified`, `texted`, `lpm` across plug and unplug; ordering of sends and state writes; retries.

Also: every `must_not` red on a named mutant; Files, Regression tests and Contract readers complete (by grep);
anything the worker cannot do from the spec alone; bash 3.2 compatibility of the new scripts.

## Output

Verdict READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with file:line evidence.

## Files

Read only: `docs/plans/v1.50.0-laptop-power-watch.md`, the bug doc it fixes, and the files it names.
