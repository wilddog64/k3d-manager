# t-rex: the busy pane test runs out of time on a slow Mac

**Status:** LANDED — t-rex@6b3a878 on `v0.0.2`, 2026-12-20 (Luna; Claude: three deliberate runs as in the table, full suite on m4); three green GitHub runs in a row still running (run 50642651000)
**Priority:** P2 (test only, but it turns GitHub red, and the row updates' three green runs, RO-E2, wait for it)
**Severity:** Low
**Introduced by:** t-rex `6983acc` (row updates, 2026-12-20)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Waiting on:** scheduled run
**Parent:** [`t-rex-v0.0.2-child-a1b2b2-rows.md`](../plans/t-rex-v0.0.2-child-a1b2b2-rows.md) (child: needed to meet its evidence RO-E2)
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "approved" (2026-12-20, to "Do you approve RO-E1 and RO-E2, so Luna can build the live row updates for t-rex?"; this fix serves RO-E2, whose intent is repeated below unchanged; no separate go was asked for it)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Prior art:** `docs/bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md` (read from the list of t-rex documents; find-similar-docs has no credential on m4) — other tests, same kind of cause: a time limit near the normal duration

## Facts

- GitHub run 50641631912 (`6983acc`), macOS: `a_busy_pane_is_paced_and_ends_in_the_latest_state` failed with `busy pane did not exit; rows=402`. Linux and every other test were green.
- The test's program counts to 1500 and starts `sleep 0.002` each time. The test gives up after 10 s.
- Measured on m4, 2026-12-20, in a copy of `6983acc`:

| Test | Result |
|---|---|
| as landed | green in 9.3 s of the 10 s |
| as landed, program slowed to 20 ms | red with the same message |
| new (count to 300, limit 60 s), three times | green in 1.5 to 1.9 s |
| new, program slowed to 100 ms | green in 33 s |
| new, pacing removed from `reporter_loop`, three times | red: 301 frames, at most 93 allowed |

So t-rex is right, and the limit measures the speed of the machine.

## Fix

In `tests/pane.rs`, only in `a_busy_pane_is_paced_and_ends_in_the_latest_state`:

1. The program counts to 300 (`-le 300`) and no longer to 1500.
2. The last frame must contain `0300`, and the message says `0300`.
3. The limit of the loop is 60 s and no longer 10 s.

The bounds (at least 5 frames, at most elapsed ms / 16 + 10) stay.

## Files

| File | Change |
|---|---|
| `tests/pane.rs` | 1 to 3 |

## Rules

1. Change only these lines. Leave the changes uncommitted.
2. Run `cargo fmt --check`, `cargo clippy --offline -j 2 --all-targets -- -D warnings`, `cargo test --offline -j 2`. If your sandbox has no sockets, run `tests/pane.rs` with `--no-run` and say so.

## What NOT to do

- No change under `src/`, to another test or to the bounds. No `--no-verify`, no pull request, nothing in k3d-manager.

## Contract readers

None: one test.

## Acceptance

```yaml
must:
  - id: M1
    text: The test is green on a machine that needs 100 ms for each step of the program.
must_not:
  - id: N1
    text: The test stays green when the pause between two updates is removed.
    red_on_prefix: the landed test is red on a slowed program; the new one is red without the pause
evidence:
  - id: RO-E2
    proves: [M1, N1]
    kind: offline
    how: "Claude: the table above again on the landed commit; then three green GitHub runs in a row, Ubuntu and macOS"
    intent: "The same tests pass three times in a row on Linux and macOS, so the live updates are steady before the screen program is built on them."
interface: []
```
