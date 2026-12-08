# Blind review brief — v1.49.0 P2 security fix (/ask command audit log, claude tool lockdown)

**Status:** REVIEW BRIEF round 5 — 2026-12-08 (spec rev 5 applies round 4, see its Rev 5 table; spec rev 4 applies round 3, see its Rev 4 table; spec rev 3 applies round 2, see its Rev 3 table; spec rev 2: round 1 findings applied, see the spec's Rev 2 table; scope widened to P1 Write confinement and hooks) · reviewer: Neon high (blind; touches two security controls)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "go ahead to write the specc for P2 allowed-command audit bug" (covers writing and blind-reviewing this spec; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-fix-ask-command-audit-log.md` (the spec under review); `docs/bugs/2026-12-07-ask-allowed-commands-not-audited.md`; `docs/bugs/2026-12-07-codex-ask-commands-not-audited.md`; `bin/k3dm-ask-bash` (whole); `scripts/lib/webhook/agent.py` (claude argv ~:960-1005, codex ~:1005-1060); `scripts/lib/webhook/job_output.py`; `scripts/tests/bin/ask_bash_scope.bats` (setup, helper, C1-C4); `scripts/tests/bin/test_webhook_ask_claude_argv.py`; `scripts/tests/lib/webhook.bats` (k3dm-ask-bash tests ~:899-1021); `bin/k3dm-webhook` (job retention ~:1887, ~:2070); `docs/process/rules.md` | read only |

## Questions

1. Completeness of the log: after the change, can an /ask claude agent read or run anything that leaves no line in
   `ask-commands.log`? Consider: built-in tools left by `--tools Bash` (and `Bash,Write` in filing), subagents, MCP,
   commands Bash runs that never reach the wrapper (does the claude CLI ever spawn a shell other than `$SHELL`, e.g. a
   login shell or `/bin/sh`?), background processes, and the wrapper paths that `exec` without passing the new line.
2. Is placing the `allowed` record before `exec` correct, and is "allowed = passed wrapper checks" honest enough? Any
   path where one invocation writes two lines or none?
3. Record safety: can a crafted command make the record fail the command (DoS under `set -euo pipefail`), write outside
   the job dir, inject a fake line (newline, tab, CR, other control characters, very long input), or keep a secret the
   redaction misses that is more likely in allowed commands than in refused ones (e.g. `kubectl get --raw` URLs,
   `curl -H`, environment assignments)?
4. Part T: does `--tools` + `--strict-mcp-config` on the deployed claude (hub 2.1.337; proof on m4 2.1.339) break
   anything /ask needs (filing's Write, the ANSWER/OBSERVATIONS output, `--add-dir`, `--max-turns`)? Is the version gap a
   risk? Should `--disallowedTools` or `--permission-mode` be set too?
5. Tests: is each must_not red on pre-change code or tied to a named, non-equivalent mutant? Are the A4/A5 pins
   non-vacuous (does A5's `chmod 500` actually make the append fail on macOS and Linux CI, and not as root)? Are the
   named C1-C4 edits the only existing-test changes needed?
6. The rename `ask-blocked.log` → `ask-commands.log`: any reader the Contract readers list missed (grep)?

Also check generally: every file:line citation is accurate at HEAD; every new test is named; ## Files is complete;
contract readers found by grep; bash 3.2 safety.

7. Round 2: is each round-1 finding actually fixed by rev 2 (Rev 2 table)? New in rev 2: `Edit(docs/issues/**)` as the
   filing Write confinement, `--setting-sources ""` with pinned `--model`/`--effort`/telemetry env, head+tail truncation,
   the case-insensitive redaction pattern, the reordered sandbox-exec check, A6's `uname` stub. Can any be bypassed or
   break /ask (e.g. Write to `docs/issues/../bin/x`, symlinks under docs/issues, a value the new pattern over- or
   under-masks, behaviour lost with user settings dropped)?

8. Round 3: is each round-2 finding fixed (Rev 3 table)? Check the new redaction lines, W4, A7, the `CLAUDE_CODE_SHELL`
   set and `CLAUDE_CODE_SHELL_PREFIX` pop, and that fact 13 (pipe-to-shell, egress) is correctly left to its own spec.

9. Round 4: is each round-3 finding fixed (Rev 4 table)? Above all W4's locale guard: can any check still run outside
   `LC_ALL=C`, can the restore leak C into the command or skip a path to `exec`, does A7 kill both its mutants?

10. Round 5: is each round-4 finding fixed (Rev 5 table)? Read Part W top to bottom as one patch (W1-W4 together): is
    every block present, in file order, and consistent with the others?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
