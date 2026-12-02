# hub_deploy.bats "checkout catches up by the short deadline" races its own background checkout for git's index.lock

**Status:** OPEN — fix spec rev 2 (Neon review applied); intents approved 2026-12-02; dispatching
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "approved" (rev 2 intent lines 1-3 and evidence intents E1, E2 as shown)
**Approval:** operator, 2026-12-02 — `--allow-overlap` at dispatch ("if that's the case then approve that flag", after Claude verified: plan 1's frozen spec (base `2b60c85b`) claims `scripts/tests/bin/`; its diff (12 files) touches none of this fix's 3 files)
**Priority:** P3 — test-only; production is serialized by the repo-sync lock
**Triage:** pulled into v1.48.0 (operator 2026-12-02: "let's take 2" — fix this test before landing v1.48.0 plan 1, whose fast gate failed twice in `hub_deploy.bats`); previously patch → v1.47.1 (retargeted from v1.46.1, never cut — operator, grooming 2026-11-29) (operator, 2026-11-25: "go with patch release v1.46.1"); Argon blind classification, Claude verified
**Branch:** `k3d-manager-v1.48.0`
**Introduced by:** 3b541f3b (test 36 added with the checkout catch-up)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Classified:** P3 by gemini-4-argon-medium, 2026-11-22 (Test-only race condition in `hub_deploy.bats` test 36 where an unlocked background `git checkout` collides with `git status` on `.git/index.lock`.)
**Waiting on:** fix running — since 2026-12-02
**Prior art:** `docs/bugs/2026-11-19-hub-deploy-runs-stale-checkout-copy-of-itself.md` (not scored: `make find-similar-docs` vector store unavailable, cluster context missing) — read, different root cause (that bug added the catch-up this test covers)
**Filed:** 2026-11-21

## Symptom

During `bin/k3dm-codex-dispatch land --slug remote-promote-2c-root-daemon` (fast gate after rebase onto
`k3d-manager-v1.45.0`, 2026-11-21), `scripts/tests/bin/hub_deploy.bats` test 36 failed:

    `wait "$checkout_pid"' failed with status 128
    fatal: Unable to create '.../test/36/scratch-repo/.git/index.lock': File exists.

The same test passed 5 of 5 alone on the release head right after.

## Cause

The test (`scripts/tests/bin/hub_deploy.bats:703`) starts `( sleep 1; git -C "$WORK" checkout -q changed ) &` while
`k3dm-hub-deploy` polls the same repo. The poll loop (`bin/k3dm-hub-deploy:129-142`) runs `git status --porcelain`,
which refreshes the index and briefly holds `.git/index.lock`. When the two overlap, the background checkout exits 128
and the test fails on `wait`. Under full-gate load the overlap window is wider.

In production, the checkout is moved only by `bin/k3dm-repo-sync`, which takes the same `repo-sync/lock` directory that
hub-deploy's `take_lock` takes, so the two never run git in the checkout at the same time. The background checkout in
the test skips that lock, so the race exists only in the test.

## Fix direction

Make the test's background mover behave like repo-sync: take `$HOME/.local/share/k3d-manager/repo-sync/lock`
(mkdir, retrying until free) around the checkout. Do not change hub-deploy for this. Positive control: the test still fails if hub-deploy stops waiting
(`K3DM_HUB_DEPLOY_CHECKOUT_WAIT=0`).

## Recurrence

- 2026-12-02, land of `v148-cloud-bridge-diagnostics` (fast gate after rebase onto `k3d-manager-v1.48.0`):
  `FAIL scripts/tests/bin/hub_deploy.bats 88s`; the fast-gate log records only the file, not the test number. Claude
  reran the file alone right after on the task head (`dd150113`) and on the release head (`75d6d4c1`): 67/67 both. The
  task touches no hub-deploy file. The fast gate does not keep per-test output, so the next recurrence cannot be pinned
  to test 36 either; worth keeping bats TAP output in `land-fast-gate.log`.

## Fix spec (2026-12-02, rev 2)

**Risk:** low — test file and CI gate output only; no production code.
**Implementer:** Luna (codex). **Verifier:** Claude, from `## Acceptance` only.
**Review:** Neon blind, rev 1 NEEDS FIXES — all six findings verified against the code and applied (table at the end).

## Root cause, corrected (rev 2)

The catch-up test (`scripts/tests/bin/hub_deploy.bats:1025-1036`) starts `$WORK` on `original` at `$BASE_SHA`, an
ancestor of `$CHANGED_SHA`. On its first poll hub-deploy fast-forwards the checkout itself
(`bin/k3dm-hub-deploy:166-169`), so it never waits for the background mover, and execs the promoted copy, whose stage 2
runs `checkout_ok` (`git status`, takes `.git/index.lock`) **outside the repo-sync lock** (`bin/k3dm-hub-deploy:191-192`).
The mover's `git checkout -q changed` at t≈1 s collides with that unlocked `git status`. The test also does not prove what
its name says: with `K3DM_HUB_DEPLOY_CHECKOUT_WAIT=0` it still passes (the previous test, `:999-1006`, is the same setup
at wait 0 and passes).

## Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator and Claude landing v1.48.0 work, whose fast gate fails in `hub_deploy.bats` for a reason
   that does not reproduce outside the gate and cannot be seen in the gate's log.
2. **Must never:** change `bin/k3dm-hub-deploy` or any production code; leave the catch-up test passing when hub-deploy
   does not wait; or drop a failing test's name from the gate log.
3. **Done when:** the catch-up test really waits for the checkout to move and cannot collide with hub-deploy on git's
   `index.lock`, and a failing bats suite in the fast gate shows which tests failed and why.

## Change 1 — catch-up test starts on a diverged commit; mover behaves like repo-sync

`scripts/tests/bin/hub_deploy.bats:1025-1036`:

- Start `$WORK` on `other` (`$OTHER_SHA`, created in `setup()` at `:229-233`, diverged from `$BASE_SHA`) instead of
  `original`. `merge-base --is-ancestor HEAD "$new"` is then false, so hub-deploy cannot fast-forward itself: it polls
  under the repo-sync lock until the mover has moved the checkout, and reaches stage 2 only after the mover is done.
- The mover, in the background subshell: `mkdir -p "$K3DM_REPO_SYNC_STATE_DIR"` (setup does not create it), then
  `mkdir "$K3DM_REPO_SYNC_STATE_DIR/lock"` retried every 0.1 s for at most 5 s (fail the test if not acquired), write `$$`
  to `lock/pid` (bash 3.2 has no `$BASHPID`; `$$` is the bats test pid, alive until `wait`), `trap 'rm -rf
  "$K3DM_REPO_SYNC_STATE_DIR/lock"' EXIT` once acquired, `sleep 1` before taking the lock (as today), then
  `"$REAL_GIT" -C "$WORK" checkout -q changed`.
- Keep `K3DM_HUB_DEPLOY_CHECKOUT_WAIT=2` (one 1 s mover delay plus hub-deploy's poll sleep fits).

**Forced-overlap test** (new, beside it): same start on `other`. The fixture's PATH `git` stub (`:26-35`, which hub-deploy
uses while the mover uses `$REAL_GIT`) gets a **one-shot** hold: on the first `git status`, it creates
`$WORK/.git/index.lock`, touches `$BATS_TEST_TMPDIR/status-holding`, sleeps 2 s, removes the lock (a trap removes it on
exit or signal too), and creates a sentinel so later calls pass straight through. The mover waits for
`status-holding` (bounded, 10 s) instead of `sleep 1`, then takes the repo-sync lock and checks out.
`K3DM_HUB_DEPLOY_CHECKOUT_WAIT=5`. With Change 1 the mover waits for the lock (held by hub-deploy across the held
`git status`) and the test passes; with today's lock-less mover the checkout hits `index.lock` and exits 128 every time.

No change to `bin/k3dm-hub-deploy`.

## Change 2 — the fast gate keeps the failing tests, not the last 20 lines

`scripts/ci/fast_gate.sh:83-84` (`tail -n 20 "$work/output.$index"` after `FAIL`), for **bats** suites, using `awk`
(bash 3.2, BSD tools, `set -euo pipefail` safe):

1. Drop warning noise first: the line `The following warnings were encountered during tests:` and each `BW02:` block
   (the `BW02:` line and its following indented `(from function …` / `from function …` / `in test file …` lines).
2. For each line matching `^not ok `, print it and the immediately following lines that start with `#`, at most 15 per
   failure, stopping at the first line not starting with `#` (`ok `, `not ok `, blank, anything else).
3. At most 120 lines in total. If no `^not ok ` line exists (crash), print the last 40 lines of the cleaned output.
4. When the suite timed out (`rc == 124`), also print the `timed out after …` line from the output if not already printed.

**pytest** keeps `tail -n 20`. The first line `FAIL <file> <n>s` is unchanged.

## Files

| File | Change |
|---|---|
| `scripts/tests/bin/hub_deploy.bats` | Change 1 (catch-up test, mover, forced-overlap test, one-shot stub hold) |
| `scripts/ci/fast_gate.sh` | Change 2 |
| `scripts/tests/lib/fast_gate.bats` | fixtures for Change 2 |
| `bin/k3dm-hub-deploy` | read only |

## Contract readers

- **`repo-sync/lock` directory** — writers `bin/k3dm-repo-sync`, `bin/k3dm-hub-deploy:123-142` (unchanged), and now the
  test mover (fixture `K3DM_REPO_SYNC_STATE_DIR` only); readers the same.
- **Fast gate result lines** — writer `scripts/ci/fast_gate.sh` worker; readers `bin/k3dm-codex-dispatch:1578`
  (land log, exit code only) and the operator. The first line format is unchanged.

## What NOT to do

- No change to `bin/k3dm-hub-deploy`, `bin/k3dm-repo-sync` or `bin/k3dm-codex-dispatch`.
- No retry, skip or `--deselect` of the catch-up test; no longer deadline to hide the race.
- Tests never touch the real `~/.local/share/k3d-manager`: the fixture `HOME` and `K3DM_REPO_SYNC_STATE_DIR` are used.

## Acceptance

```yaml
must:
  - id: M1
    text: "the catch-up test starts on other, its mover takes the repo-sync lock around its checkout, and it passes; the forced-overlap test passes"
  - id: M2
    text: "a failing bats suite's fast-gate record has each ^not ok line with up to 15 following # lines, no BW02 blocks or warnings banner, at most 120 lines; with no not ok line the last 40 cleaned lines; a timeout keeps its timed out line; pytest records unchanged"
must_not:
  - id: N1
    text: "the mover's checkout collides with hub-deploy's git status on index.lock"
    red_on_prefix: "the forced-overlap test (one-shot 2 s index.lock hold, ready-file handshake) fails with today's lock-less mover: checkout exits 128"
  - id: N2
    text: "the catch-up test passes when hub-deploy does not wait for the checkout"
    red_on_prefix: "with K3DM_HUB_DEPLOY_CHECKOUT_WAIT=0 the revised catch-up test fails (checkout-catch-up); today's test (starting on original) passes at wait 0, so the check is red on pre-fix"
  - id: N3
    text: "a failing test's not ok line is missing from the fast-gate record"
    red_on_prefix: "a fixture bats suite with one failing test followed by 25 lines of BW02 warnings: today's tail -n 20 has no not ok line, so the new fast_gate.bats case fails"
evidence:
  - id: E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    command: "Claude on m4: bats scripts/tests/bin/hub_deploy.bats and scripts/tests/lib/fast_gate.bats under bash 5 and bash 3.2 PATHs; N1-N3 red on pre-fix; the catch-up and forced-overlap tests 20 times each while hub_promote.bats, hub_new.bats and makefile_test_all.bats run in parallel; mutant removing the mover's lock fails the forced-overlap test"
    intent: "The tests fail if the catch-up test can still collide with hub-deploy on git's lock, if it would pass without hub-deploy waiting, or if the gate log hides which test failed."
  - id: E2
    proves: [M2]
    kind: offline
    command: "Claude: land of v148-cloud-bridge-diagnostics after this lands; its fast gate passes, or its log names the failing test and its error"
    intent: "Plan 1 lands, or if the gate still fails, the log says exactly which test failed and why."
interface:
  - "fast_gate.sh FAIL record body for bats suites; hub_deploy.bats test names unchanged"
```

## Neon rev 1 findings (2026-12-02)

| Finding | Disposition |
|---|---|
| 1 blocker: test starts on an ancestor, hub-deploy fast-forwards itself; stage 2 `git status` outside the lock; N2 false | **Applied** (verified at `bin/k3dm-hub-deploy:166-169,191-192`, `hub_deploy.bats:999-1006`): start on `other`; root cause rewritten |
| 2 blocker: 2 s hold on every `git status` breaks the deadline | **Applied**: one-shot hold with trap and sentinel; wait 5 |
| 3 should: `sleep 1` race in the forced-overlap test | **Applied**: ready-file handshake (`status-holding`) |
| 4 should: state dir not created; `$BASHPID`; lock leak | **Applied**: `mkdir -p`, `$$`, EXIT trap |
| 5 should: TAP boundaries undefined | **Applied**: anchored `^not ok `, `#` lines only, banner stripped |
| 6 nit: timeout line dropped | **Applied** |

## Worker definition of done

Changes 1-2 in the listed files; `bats scripts/tests/bin/hub_deploy.bats scripts/tests/lib/fast_gate.bats` green;
`shellcheck -S warning scripts/ci/fast_gate.sh` clean. Last message: diff summary, exact commands and counts.
