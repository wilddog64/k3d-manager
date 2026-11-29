# Review: P1 fix spec — e2e_verify_sandbox ignores failed phases under the dispatcher (blind spec review, read-only)

**Status:** REVIEW BRIEF — 2026-11-29 · reviewers: Fable, Neon, Carbon (independent, blind)
**Intent approved:** operator, 2026-11-29
**Intent approval words:** "please write P1 and have Fable, Neon, and Carbon review it. after that send intents for me to review"
**Role:** review — change no files; your last message is the review.

## What to review

`docs/bugs/2026-11-29-e2e-verify-sandbox-phase-failures-ignored-under-dispatcher.md` — a bug doc that is also the fix
spec: append `|| exit "$?"` to the unchecked phase calls in `e2e_verify_sandbox`, plus bats tests that call the function
inside `||` as the dispatcher does. Repo rules: `docs/process/rules.md` (Acceptance block, Contract readers, Test
controls) and `CLAUDE.md`.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-11-29-e2e-verify-sandbox-phase-failures-ignored-under-dispatcher.md` | read only (the spec) |
| `scripts/plugins/e2e.sh` | read only |
| `scripts/k3d-manager` | read only |
| `scripts/tests/plugins/e2e_sandbox_lock.bats` | read only |
| `scripts/tests/plugins/e2e.bats` | read only |

## Check, by reading the actual files (do not trust the spec's claims)

1. Is the diagnosis right? Does `scripts/k3d-manager` call functions inside `||`, and does bash then ignore `set -e`
   inside them (bash 3.2 and 5)? Is every listed line in `e2e_verify_sandbox` really unchecked, and is any unchecked
   call missing from the list?
2. Is `|| exit "$?"` the right fix inside this function? Check what `exit` does with the EXIT/INT/TERM/HUP traps set at
   `e2e.sh:530-533`, `_e2e_sandbox_exit_trap` (`:617-630`): summary phase, result event, cleanup, lock release. Any case
   where `exit` from inside the function is wrong for a caller (webhook, Makefile `_e2e_recorded`, bats)?
3. Lines left alone (`:552`, `:587`-`:599`): is that safe?
4. Tests T-A to T-D: implementable with the existing `setup()` stubs? Is each red on pre-fix under any bats version
   (the CI bats is 1.11 on Linux; local is bats-core 1.14 on macOS)? Is the positive control sufficient? Is there a test
   that cannot fail?
5. Contract readers: anything else that reads the exit status or summary phase of a Tier 2 run that the spec missed?
6. Anything a Luna worker could get wrong.

## Report

Findings with severity (blocker / should-fix / nit), file:line, and the concrete fix; then a verdict (READY / NEEDS
FIXES). Under 500 words.
