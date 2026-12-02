# Blind diff review brief — lib-foundation v0.5.13 release PR #97

**Status:** review brief, 2026-11-29
**Repo / branch:** `lib-foundation`, `release/v0.5.13` vs `main`, read only
**Intent approved:** operator, 2026-11-29
**Intent approval words:** Copilot is capped until 2026-12-01; a blind Argon diff review satisfies the release-PR review gate (operator, 2026-11-17)
**Reviewer role:** blind, read-only; change no files

## What to review

`git diff main...release/v0.5.13` in lib-foundation (two commits, `7b1b67c` and `3cbebc8`):

1. `scripts/lib/acg/playwright/acg_extend.js` + `scripts/lib/acg/tests/providers/acg_extend.test.js`: env gates
   `K3DM_ACG_NO_GHOST_RECOVERY=1` (no Ghost State delete/restart) and `K3DM_NONINTERACTIVE=1` (no `headless: false`
   fallback when CDP is unreachable). Default behaviour must be unchanged.
2. `scripts/lib/system.sh` + `scripts/tests/lib/system.bats`: `_run_command_handle_failure` masks values of
   `--password`, `--token`, `--docker-password` (`=` and next-word forms) via `_run_command_masked_argv`;
   `_args_have_sensitive_flag` adds `--docker-password`. The executed command must get the real arguments.
3. `CHANGE.md` v0.5.13 entry.

## Files

| File | Change |
|---|---|
| `scripts/lib/acg/playwright/acg_extend.js`, `scripts/lib/system.sh` | read only |
| `scripts/lib/acg/tests/providers/acg_extend.test.js`, `scripts/tests/lib/system.bats` | read only |

## Questions

1. Correctness: any path where the gates do not hold (an early return, another Delete call site, a second browser
   launch path)? Does `process.exit(1)` inside the `try` skip cleanup that matters?
2. Bash 3.2 and `set -u`: any construct in `_run_command_masked_argv` that breaks on macOS `/bin/bash` 3.2 (empty arrays,
   `+=`, `printf -v`)? Is the global `_RCMA_MASKED_ARGV` safe under nested `_run_command` calls?
3. Masking completeness: a secret form that still prints (e.g. `--password` as the last argument, repeated flags,
   values starting with `-`)?
4. Tests: can any new test pass without the change? Any consumer (k3d-manager, rigor-cli, shopping-carts) relying on
   the old failure-message text?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should / nit), file:line,
problem, and a concrete fix. No praise.
