# `make hub-rollback` stops with "promotion tag … is not available" because it reads `FETCH_HEAD` after a separate fetch

**Status:** LANDED `9d6603c7`, 2026-12-19; verified offline by Claude (HR-E1: 165 tests, old code and 4 planted faults red); live check HR-E2 after the next hub update
**Priority:** P2 (proposed) — the undo for a bad hub update can fail; it stops before changing anything, so the workaround is to run it again
**Introduced by:** `aa1196ed` (v1.43.15; first commit with the line, by `git log -S`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-19
**Branch:** k3d-manager-v1.51.0
**Prior art:** `ls docs/bugs/*hub-rollback*` — `2026-11-11-hub-rollback-confirmation-hides-dropped-commits.md`, different problem (by title); similarity search unavailable (no embeddings credential in this session)
**Implementer:** Luna; **Verifier:** Claude
**Intent approval words:** "approved" (operator, 2026-12-19, to "Do you approve HR-E1 and HR-E2, so Luna can start on the rollback fix?")
**Intent approved:** operator, 2026-12-19

## Seen (m5, 2026-12-19, operator's run)

    * tag hub-promote/20261108T134641Z -> FETCH_HEAD
    fatal: Not a valid object name FETCH_HEAD
    [hub-promote] ERROR: promotion tag refs/tags/hub-promote/20261108T134641Z is not available

The tag exists on origin (`6ec88938`). `deploy/hub` stayed at `6a78b8db`.

## Cause

`bin/k3dm-hub-promote:360`, in `rollback`, loops over every promotion tag (99 on 2026-12-19) and runs `git fetch <tag>`, then
`git cat-file -p FETCH_HEAD`. `FETCH_HEAD` is one file per worktree; any other fetch in that checkout rewrites it between the two
commands. On m5 the likely other fetch is repo-sync (`bin/k3dm-repo-sync:281-286`); that it was repo-sync that time is **not proven**.

**Measured** (m4, git 2.56.1, 2026-12-19, scratch repos, 40 annotated tags): alone, 0 of 40 reads failed. With a second process
fetching `deploy/hub` in a loop, 22 of 40 reads failed or returned the wrong object; reading from private refs, as below, 0 of 40, twice.

## Change

Only `rollback` in `bin/k3dm-hub-promote`:

1. Replace the `ls-remote` list and the per-tag fetch by one fetch before the loop:
   `git_cmd fetch --no-tags --no-write-fetch-head --prune "$REMOTE" "+refs/tags/${TAG_PREFIX}*:refs/k3dm/rollback-read/*"`.
   If it fails: `die 'cannot read the promotion tags from origin'`. Nothing has changed at that point.
2. List the tags with `for-each-ref --sort=refname --format='%(refname)' refs/k3dm/rollback-read`; no tags: refuse as today.
3. Read each one with `cat-file -p <that ref>`. Never read `FETCH_HEAD`. Error and warning messages keep naming the tag as
   `refs/tags/hub-promote/<stamp>` (`hub_promote.bats:888` pins the warning text).
4. Everything after the read (stack replay, checks, confirmation, push) stays byte for byte the same.

`refs/k3dm/rollback-read/` is a new name; `refs/k3dm/witness/`, `refs/k3dm/remote/` and `refs/k3dm/repo-sync-backup/` belong to other tools.

## Files

`bin/k3dm-hub-promote`, `scripts/tests/bin/hub_promote.bats`.

## New tests (`hub_promote.bats`, existing scratch repo and bare origin)

1. `rollback works while FETCH_HEAD is replaced after every fetch` — a `git` wrapper first on `PATH` runs the real git, then empties
   `FETCH_HEAD` after each `fetch`; history A, B, C; rollback reaches B. Assert the wrapper ran at least once. Red on the current code.
2. `rollback reads each promotion tag, not another fetch's object` — after each `fetch` the wrapper writes a synthetic annotated tag's object
   into `FETCH_HEAD` that records `action: promote`, old A, new C. The confirmation must show B; the current code proposes A. (The newest real
   tag would not do: its `old` is B, so the current code passes.) Assert the wrapper ran at least once.
3. `rollback refuses without changes when the tags cannot be fetched` — first fill `refs/k3dm/rollback-read/` with A, B, C, as an earlier
   rollback would; then the wrapper fails that one fetch: non-zero, the message of step 1, `deploy/hub` and the tag count unchanged.
   Control: the same wrapper without the failure rolls back.
4. `a tag deleted on origin is not replayed from an old local copy` — a leftover ref under `refs/k3dm/rollback-read/` that origin lacks is
   gone after the run and does not change the target.

The wrapper is on `PATH` only for the run of the command itself: the helper `_rollback_to` (`:338-341`) reads `FETCH_HEAD` on its own.

All existing rollback tests stay green unchanged.
Mutants for the verifier: H-a (read `FETCH_HEAD` again) red on 1 and 2; H-b (no `--prune`) red on 4; H-c (`|| true` on the fetch) red on 3.

## Contract readers

- `refs/tags/hub-promote/*`: writers `record_move` here and `scripts/lib/promote_mover.py`; format unchanged; this stays a reader.
- `FETCH_HEAD`: no other reader in `bin/k3dm-hub-promote`, `bin/k3dm-hub-deploy`, `bin/k3dm-repo-sync`, `scripts/lib/*.sh` (grep 2026-12-19). The
  tests' own reads follow a fetch in the same test and stay. `Makefile:572` and `:1528` read it too: own bug,
  `2026-12-19-hub-deploy-targets-read-shared-fetch-head.md`.

## Rules

bash 5 as today (the script uses `mapfile`); `shellcheck -S warning bin/k3dm-hub-promote`; the whole `hub_promote.bats` and `hub_deploy.bats` pass.
No change outside `## Files`.

## What NOT to Do

- Do not change `promote`, the confirmation text, the lease push or the stack rules. Do not retry in a loop instead of fixing the read.
- Do not run any command against the real `origin` or `deploy/hub`. No `memory-bank/` change, no `--no-verify`, no PR.

## Definition of Done

- [ ] Change and 4 new tests done, suites above green; report the files changed.

## Acceptance

```yaml
must:
  - id: HR-M1
    text: A rollback finds its target even when other git fetches run in the same checkout.
must_not:
  - id: HR-N1
    text: A rollback uses a record that came from another fetch.
    red_on_prefix: tests 1 and 2 red on the current code
  - id: HR-N2
    text: A rollback that cannot read the history changes the hub.
    red_on_prefix: invariant; mutant H-c red on test 3
evidence:
  - id: HR-E1
    proves: [HR-M1, HR-N1, HR-N2]
    kind: offline
    how: "tests 1-4, the existing rollback tests and mutants H-a..H-c, run by Claude"
    intent: "Claude shows with tests that the undo command finds the right earlier version even while the background sync is fetching, and that it changes nothing when it can't read the history."
  - id: HR-E2
    proves: [HR-M1]
    kind: live
    how: "after a hub update, the operator runs make hub-rollback on m5, sees the target, and cancels at the confirmation"
    intent: "After the next hub update, you start the undo on m5, check that it shows the right earlier version, and cancel it before anything changes."
interface:
  - "make hub-rollback: same output and confirmation as today"
```
