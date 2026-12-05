# Blind spec review brief — hub_deploy.bats index.lock race fix + fast gate failure output

**Status:** review brief, 2026-12-02
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "let's take 2" (fix the flaky test before landing plan 1)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

The "Fix spec (2026-12-02)" section of the bug doc below (inlined). Verify every code claim in this worktree.

## Files

| File | Change |
|---|---|
| `scripts/tests/bin/hub_deploy.bats`, `scripts/ci/fast_gate.sh`, `scripts/tests/lib/fast_gate.bats`, `bin/k3dm-hub-deploy`, `bin/k3dm-repo-sync` | read only |

## Questions

1. Does the repo-sync lock really serialize the mover with hub-deploy's git calls (`bin/k3dm-hub-deploy:119-172`)?
   Any hub-deploy git call in that test's path made outside the lock?
2. Is the forced-overlap test deterministic and red on today's mover? Is the PATH `git` wrapping feasible in this fixture?
3. Is the fast gate change safe (bash 3.2, BSD tools, `set -u`), and does N3 go red today?
4. Anything that would still make the gate fail on this file that the spec misses?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity, file:line,
problem, concrete fix. No praise.

---

## The bug doc and fix spec (inlined)

## hub_deploy.bats "checkout catches up by the short deadline" races its own background checkout for git's index.lock

**Status:** OPEN — fix spec written 2026-12-02; intents not approved
**Priority:** P3 — test-only; production is serialized by the repo-sync lock
**Triage:** pulled into v1.48.0 (operator 2026-12-02: "let's take 2" — fix this test before landing v1.48.0 plan 1, whose fast gate failed twice in `hub_deploy.bats`); previously patch → v1.47.1 (retargeted from v1.46.1, never cut — operator, grooming 2026-11-29) (operator, 2026-11-25: "go with patch release v1.46.1"); Argon blind classification, Claude verified
**Branch:** `k3d-manager-v1.48.0`
**Introduced by:** 3b541f3b (test 36 added with the checkout catch-up)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Classified:** P3 by gemini-4-argon-medium, 2026-11-22 (Test-only race condition in `hub_deploy.bats` test 36 where an unlocked background `git checkout` collides with `git status` on `.git/index.lock`.)
**Waiting on:** operator decision — intents, since 2026-12-02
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

## Fix spec (2026-12-02)

**Risk:** low — test file and CI gate output only; no production code.
**Implementer:** Luna (codex). **Verifier:** Claude, from `## Acceptance` only.
**Review:** Neon blind (low risk).

### Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator and Claude landing v1.48.0 work, whose fast gate fails in `hub_deploy.bats` for a reason
   that does not reproduce outside the gate and cannot be seen in the gate's log.
2. **Must never:** change `bin/k3dm-hub-deploy` or any production code; weaken what the catch-up test proves (it must
   still fail if hub-deploy stops waiting for the checkout); or drop a failing test's name from the gate log.
3. **Done when:** the catch-up test cannot collide with hub-deploy on git's `index.lock`, and a failing bats suite in
   the fast gate shows which tests failed and why, not the last 20 lines.

### Change 1 — the test's background checkout takes the repo-sync lock

`scripts/tests/bin/hub_deploy.bats:1025-1036` ("P1 checkout catches up by the short deadline"): the background
`( sleep 1; "$REAL_GIT" -C "$WORK" checkout -q changed ) &` becomes a mover that behaves like `bin/k3dm-repo-sync`:
after the 1 s sleep it takes `${K3DM_REPO_SYNC_STATE_DIR:-$HOME/.local/share/k3d-manager/repo-sync}/lock` (the
directory hub-deploy uses, `bin/k3dm-hub-deploy:107`) by `mkdir`, retrying every 0.1 s for at most 5 s, writes its pid
to `lock/pid`, runs the checkout, and removes the lock directory. hub-deploy takes and releases that lock on each poll
and runs `git status` while holding it (`bin/k3dm-hub-deploy:161-172`, `:119`), so the two can no longer run git in
the checkout at once. No change to `bin/k3dm-hub-deploy`.

Add a **forced-overlap test** beside it: same setup, but hub-deploy's `git` (the fixture's PATH `git`) is wrapped so that
`git status` creates `$WORK/.git/index.lock`, sleeps 2 s, and removes it. Without Change 1 the mover's checkout hits
the lock and exits 128 every time; with it the mover waits for the repo-sync lock and the test passes.

### Change 2 — the fast gate keeps the failing tests, not the last 20 lines

`scripts/ci/fast_gate.sh:83-84` (`tail -n 20 "$work/output.$index"` after `FAIL`): for a **bats** suite, record every
`not ok` line with the diagnostic lines that follow it (up to 15 each, at most 120 lines in total), skipping bats
`BW02` warning blocks (the line starting `BW02:` and its indented `(from function …` / `from function …` / `in test file …`
lines); if the output has no `not ok` line (crash, timeout), fall back to the last 40 lines. **pytest** keeps today's
`tail -n 20`. The full output is not printed (the land log stays short).

### Files

| File | Change |
|---|---|
| `scripts/tests/bin/hub_deploy.bats` | Change 1 mover; forced-overlap test |
| `scripts/ci/fast_gate.sh` | Change 2 |
| `scripts/tests/lib/fast_gate.bats` | fixtures for Change 2 |
| `bin/k3dm-hub-deploy` | read only |

### Contract readers

- **`repo-sync/lock` directory** — writers `bin/k3dm-repo-sync`, `bin/k3dm-hub-deploy:123-142` (unchanged), and now the
  test mover (test fixture `HOME` only); readers the same.
- **Fast gate result lines** — writer `scripts/ci/fast_gate.sh` worker; readers `bin/k3dm-codex-dispatch:1578`
  (tees into `land-fast-gate.log`, checks the exit code only), the operator. The `PASS`/`FAIL`/`SKIP <file> <n>s` first
  line is unchanged.

### What NOT to do

- No change to `bin/k3dm-hub-deploy`, `bin/k3dm-repo-sync` or `bin/k3dm-codex-dispatch`.
- No retry, skip or `--deselect` of the catch-up test; no longer deadline to hide the race.
- Tests never touch the real `~/.local/share/k3d-manager`: the fixture `HOME` is asserted first (as the file does today).

### Acceptance

```yaml
must:
  - id: M1
    text: "the catch-up test's mover takes the repo-sync lock around its checkout; the catch-up test and the new forced-overlap test pass"
  - id: M2
    text: "a failing bats suite's fast-gate record lists each not ok line with up to 15 following lines, without BW02 warning blocks, at most 120 lines; with no not ok line it shows the last 40 lines; pytest records are unchanged"
must_not:
  - id: N1
    text: "the mover's checkout collides with hub-deploy's git status on index.lock"
    red_on_prefix: "the forced-overlap test (hub-deploy's git status holds index.lock for 2 s) fails on today's mover with exit 128 from the checkout"
  - id: N2
    text: "the catch-up test passes when hub-deploy does not wait for the checkout"
    red_on_prefix: "positive control, invariant: with K3DM_HUB_DEPLOY_CHECKOUT_WAIT=0 the catch-up test fails before and after"
  - id: N3
    text: "a failing test's not ok line is missing from the fast-gate record"
    red_on_prefix: "a fixture bats suite with one failing test followed by 25 lines of BW02 warnings: today's record (tail -n 20) has no not ok line, so the new fast_gate.bats case fails"
evidence:
  - id: E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    command: "Claude on m4: bats scripts/tests/bin/hub_deploy.bats and scripts/tests/lib/fast_gate.bats under bash 5 and 3.2 PATHs; N1 and N3 red on pre-fix; N2 control; the catch-up and forced-overlap tests 20 times each while scripts/tests/bin/hub_promote.bats, hub_new.bats and makefile_test_all.bats run in parallel; mutant removing the mover's lock fails the forced-overlap test"
    intent: "The tests fail if the catch-up test can still collide with hub-deploy on git's lock, if it would pass without hub-deploy waiting, or if the gate log hides which test failed."
  - id: E2
    proves: [M2]
    kind: offline
    command: "Claude: land of v148-cloud-bridge-diagnostics after this lands; its fast gate passes, or its log names the failing test and its error"
    intent: "Plan 1 lands, or if the gate still fails, the log says exactly which test failed and why."
interface:
  - "fast_gate.sh FAIL record body for bats suites; hub_deploy.bats test names unchanged"
```

### Worker definition of done

Changes 1-2 in the listed files; `bats scripts/tests/bin/hub_deploy.bats scripts/tests/lib/fast_gate.bats` green;
`shellcheck -S warning scripts/ci/fast_gate.sh` clean. Last message: diff summary, exact commands and counts.
