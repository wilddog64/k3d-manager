# A finished Vault call can wait its full 60 seconds, and then fails the app-cluster login switch

**Status:** VERIFIED — 2026-12-14, `03b284db`; offline tests pass in both shells, the new tests fail on the old line, and CI run 49295708533 is green on every check (test shard 1: 904 s before, 504 s after)
**Priority:** P2 (proposed; security track: the code stores the app clusters' Vault login; it fails before any change)
**Introduced by:** 34f29e76
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (both)
**Fix commit:** `03b284db378dbf58b1e30eae65c06be22e896bc9`
**Branch:** `k3d-manager-v1.50.0`
**Intent approved:** operator, 2026-12-14
**Intent approval words:** "approved", to: a finished command returns at once even if its timer refuses to stop, and a command that really hangs is still cut off; no cluster is touched
**Prior art:** none by name (`ls docs/bugs`, 2026-12-13); similarity search not run (not available on this Mac)

## Symptom

CI on `3cec2cda` (run 49211747814): three tests failed with `[vault] command timed out after 60s: kubectl` and `failed to create secrets namespace`: `provider_contract.bats` 64, `vault_app_token.bats` 11, `vault_app_token_integration.bats` 1. The commit changed only documents; the
four CI runs before it were green with the same code.

## Cause (proven)

`_vault_app_limited` (`scripts/plugins/vault_app_token.sh:30`) starts the command and a `perl` timer in the background. When the command is done it sends the timer `TERM` and waits for it. When the command is faster than the start of the timer, the signal reaches the
forked bash before it has become `perl`, and is lost. The timer then runs its full limit, and `wait "$timer"` with it. In `_shopping_cart_app_namespace_ensure` (`scripts/plugins/shopping_cart.sh:619`) two limited calls form a pipe: the left one still holds the pipe open,
the right one waits for its end and is stopped by its own timer.

Measured 2026-12-13 on the m4, container `ubuntu:24.04`, bash 5.2.21 (as CI), 16 bats runs in parallel, limit 3 s, commands `echo` and `cat`:

| Version | Pipe calls that failed | Single calls that took the full limit |
|---|---|---|
| now (`kill`) | 35 of 4,000 | 7 of 4,000 |
| `kill -KILL` | 0 of 8,000 | 0 of 8,000 |

**Not rare in CI (2026-12-14).** `provider_contract.bats` test 64 lost whole minutes in every run looked at, the green ones too: 180, 240, 120 s (green), 420 s (red, `3cec2cda` and run 49282411590). There `kubectl` is a shell function that ends faster than any program, so most of its
limited calls lose the race. Same test in `ubuntu:24.04`, limit 5 s: 30 to 40 s with the old line, 0 to 1 s with `kill -KILL`. The fix also makes CI a few minutes shorter.

Outside bats: 0 slow in 7,200 single calls and 0 failed in 2,400 pipe calls. So a live switch is unlikely to hit it. If it does, a call takes 60 s longer, or the switch stops with an error before it changes anything (namespace step) or in the store step, which has its own rollback.

## Change

`scripts/plugins/vault_app_token.sh`, `_vault_app_limited`: `kill "$timer"` becomes `kill -KILL "$timer"`. The timer has nothing to clean up, and `KILL` cannot be lost. Nothing else changes; the command itself is still stopped with `TERM`.

## Files

| File | Change |
|---|---|
| `scripts/plugins/vault_app_token.sh` | the one line above |
| `scripts/tests/plugins/vault_app_token.bats` | two new tests |
| `CHANGELOG.md` | one line |

## Tests (each by this name)

1 `a finished command does not wait for its timer, even when the timer ignores TERM`: stub `perl` as a script with `trap '' TERM` and then `exec /bin/sleep 20`, limit 20; one single call and one pipe of two limited calls return rc 0 in under 10 s. Must fail with the old line.
2 `no timer process is left after a limited call`: the stub writes its process number to a file; after the call that process is gone. Control: it was running during the call.

The existing tests for a command that really hangs must stay green, in bash 5 and bash 3.2.

## What NOT to do

- Do not change the limit, the process group handling or any caller. No retry. No `sleep` before the cancel. Do not raise a test's time limit.

## Acceptance

```yaml
must:
  - id: TC-1
    text: A limited call ends as soon as its command ends, alone and in a pipe.
  - id: TC-2
    text: A command that hangs is still stopped at the limit and reported.
must_not:
  - id: TC-N1
    text: A finished call waits for its timer, or leaves the timer running.
evidence:
  - id: TC-E1
    proves: [TC-1, TC-2, TC-N1]
    kind: offline
    intent: Show that a finished Vault command returns at once even when its timer refuses to stop, and that a command that really hangs is still cut off. No cluster is touched.
    command: bats scripts/tests/plugins/vault_app_token.bats scripts/tests/plugins/vault_app_token_integration.bats scripts/tests/lib/provider_contract.bats
interface:
  - _vault_app_limited <command> [args]
```
