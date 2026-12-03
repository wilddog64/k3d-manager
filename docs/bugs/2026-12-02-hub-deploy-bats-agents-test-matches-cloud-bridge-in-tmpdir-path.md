# hub_deploy.bats "agents: changed webhook code restarts once" fails whenever TMPDIR contains "cloud-bridge"

**Status:** VERIFIED (2026-12-02; E2 PASS: plan 1 `v148-cloud-bridge-diagnostics` land passed the fast gate, `5a532fb2`) — LANDED `2d89c7bd` — offline_tested; bash 5 70/70 with plain, cloud-bridge, ls-remote and restart-cloud-bridge temp paths; N1 and N3 (restart-cloud-bridge) red on pre-fix; mutants a-c caught. Deviation: the ls-remote half of N3 stays green on pre-fix (no existing FAIL_REMOTE test notices the old stub misfire) — kept as stub hygiene
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "approved for both" (rev 1 intent lines 1-3, evidence intents E1-E2)
**Approval:** operator, 2026-12-02 — `--allow-overlap` at dispatch ("approved for both"; plan 1's frozen Files row claims `scripts/tests/bin/`, its diff does not touch `hub_deploy.bats`)
**Priority:** P2 (proposed; blocks the land of any task whose slug contains `cloud-bridge`, e.g. v1.48.0 plan 1; workaround exists)
**Introduced by:** unknown (the `!= *'cloud-bridge'*` assertion at `scripts/tests/bin/hub_deploy.bats:318`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now in v1.48.0 — operator, 2026-12-02 ("go with your recommendation": fix this test before plan 1's land rather than skip the fast gate)
**Branch:** `k3d-manager-v1.48.0`
**Prior art:** `docs/bugs/2026-11-21-hub-deploy-bats-catch-up-test-races-git-index-lock.md` — read, different root cause (Claude first attributed plan 1's failures to that race; wrong)

## What happened

`codex-dispatch land` for `v148-cloud-bridge-diagnostics` failed the fast gate in `scripts/tests/bin/hub_deploy.bats`
three times on 2026-12-02. The third run, with the new fast-gate output from `54ffb5c8`, named the test:

```
not ok 1 agents: changed webhook code restarts once and records the promoted sha
# (in test file scripts/tests/bin/hub_deploy.bats, line 318)
#   `[[ "$output" != *'cloud-bridge'* ]]' failed
```

Cause (proved by Claude on m4, 2026-12-02): land runs the gate with `TMPDIR=$run/state/tmp`, and `$run` is
`…/v148-cloud-bridge-diagnostics.run`, so every bats temp path contains `cloud-bridge`. hub-deploy's appsets check
(`bin/k3dm-hub-deploy:200`; `agent_changed` at `:315` behaves the same when `agents` is set) runs `git diff --quiet` through `_run_command --soft`, which prints `git command failed (1): git -C <fixture path> …`
when the diff is non-empty (exit 1 is the normal "changed" answer). The test's substring check then matches the
task's own slug in that path. Same test, plan 1 worktree: `TMPDIR=…/plain-name.run/state/tmp` → ok;
`TMPDIR=…/x-cloud-bridge-x.run/state/tmp` → not ok, every run. Plan 1 touches no hub-deploy file.

## Fix options (for triage)

1. Tighten the assertion to hub-deploy's own cloud-bridge messages: `!= *'and cloud-bridge (pid'*` and
   `!= *'cloud-bridge is '*` (the success and failure lines, `bin/k3dm-hub-deploy:386,392`); add a control that runs
   the test with `cloud-bridge` in `TMPDIR` and still passes.
2. Also consider whether `_run_command --soft` should print a "failed" line for `git diff --quiet` exit 1, which is not
   a failure (hub-deploy production output; separate decision).

## Fix spec (2026-12-02, rev 2)

**Risk:** low — test file only; no production code. **Implementer:** Luna (codex). **Verifier:** Claude.
**Review:** Neon blind, rev 1 NEEDS FIXES — five findings verified and applied (table at the end).

## Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator and Claude landing v1.48.0 plan 1 (`v148-cloud-bridge-diagnostics`), whose fast gate fails
   only because the task's own name contains `cloud-bridge`.
2. **Must never:** change `bin/k3dm-hub-deploy` or any production code; stop the test from catching hub-deploy wrongly
   restarting or reporting cloud-bridge when it is not installed.
3. **Done when:** the test passes whatever the temp path is called, and still fails if hub-deploy prints either of its
   cloud-bridge messages when cloud-bridge is not installed.

## Change 1 — the agents test reads stdout and stderr separately

`scripts/tests/bin/hub_deploy.bats:314-323` ("agents: changed webhook code restarts once…"):

- `run env …` (`:315`) becomes `run --separate-stderr env …` (nine tests in the file already do this). No hub-deploy
  stdout line prints a path; paths reach `$output` today only through `_run_command --soft` failure lines on stderr.
- Keep `[[ "$output" != *'cloud-bridge'* ]]` (stdout, broad) and add `[[ "$stderr" != *'cloud-bridge is '* ]]` (the
  failure line, `bin/k3dm-hub-deploy:392`; stderr carries paths, so it is matched by message, not bare word).
- Add `run ! grep -q 'com.k3d-manager.cloud-bridge' "$CALLS"` (no stray `launchctl print` of the bridge).
- The other assertions of the test read stdout and keep passing (`restarted webhook (pid 701)`, `; agents restarted`).
- Existing positive controls for the two messages stay as they are: `:485` (`… and cloud-bridge (pid 801)`, installed)
  and `:463` (`cloud-bridge is not installed`, failure path).

## Change 2 — two more checks that match the fixture path

- `:488` `[[ "$(<"$CALLS")" != *restart-cloud-bridge* ]]` → `run ! grep -qx restart-cloud-bridge "$CALLS"` (whole
  line, as `:486` does); `stubs/git` logs `git -C <fixture path> …` into `$CALLS`.
- `:31` (git stub) `"$*" != *ls-remote*` → test the git subcommand only (the argument after `-C <dir>`), so a path
  containing `ls-remote` does not fail every git call in `FAIL_REMOTE=1` tests (`:776`, `:1133`, `:1315`).

## Change 3 — regression test with `cloud-bridge` in the fixture path

A new test runs the agents scenario with the fixture checkout and origin under a directory whose name contains
`x-cloud-bridge-x` (e.g. `setup` honours an optional `FIXTURE_SUBDIR`, or the test moves `$WORK` there and
re-points `origin`), asserting the same as the agents test. Red on today's assertion under any ambient `TMPDIR`, so
CI enforces it.

## Files

| File | Change |
|---|---|
| `scripts/tests/bin/hub_deploy.bats` | Changes 1-3 |
| `bin/k3dm-hub-deploy` | read only |

## Contract readers

None: a test assertion only. hub-deploy's message text (`bin/k3dm-hub-deploy:386,392`) is read, not changed; if it
changes later, this test and the existing one at `:485` both fail, which is the intent.

## What NOT to do

- No change to `bin/k3dm-hub-deploy` or `_run_command` output (whether `--soft` should print exit-1 diffs is a
  separate decision, fix option 2 above).
- No change to TMPDIR handling in `bin/k3dm-codex-dispatch` or `scripts/ci/fast_gate.sh`.

## Acceptance

```yaml
must:
  - id: M1
    text: "the agents test passes when TMPDIR contains cloud-bridge, ls-remote or restart-cloud-bridge; the new regression test (fixture path containing x-cloud-bridge-x) passes; the whole file passes under a plain TMPDIR"
must_not:
  - id: N1
    text: "a hub_deploy.bats test fails because the temp or fixture path contains cloud-bridge"
    red_on_prefix: "the new regression test fails against today's line 318 assertion; today's test also fails with TMPDIR=<scratch>/x-cloud-bridge-x.run/state/tmp (proved 2026-12-02)"
  - id: N2
    text: "the agents test passes when hub-deploy wrongly mentions cloud-bridge"
    red_on_prefix: "invariant, pinned by mutants: (a) hub-deploy's confirmed path prints the :386 success line with cloud-bridge even when not installed; (b) the :392 failure printf is appended on the confirmed (exit 0) path after the :387 line, so status and the restarted line still pass; (c) a launchctl print of com.k3d-manager.cloud-bridge is added. Each fails the agents test with the fix in place"
  - id: N3
    text: "the :488 or :31 checks misfire when the path contains restart-cloud-bridge or ls-remote"
    red_on_prefix: "with TMPDIR containing restart-cloud-bridge the :488 test fails today; with TMPDIR containing ls-remote a FAIL_REMOTE=1 test fails today; both pass with the fix"
evidence:
  - id: E1
    proves: [M1, N1, N2, N3]
    kind: offline
    command: "Claude on m4: bats scripts/tests/bin/hub_deploy.bats under bash 5 with a plain TMPDIR and with TMPDIRs containing cloud-bridge, ls-remote, restart-cloud-bridge; N1 and N3 red on pre-fix; N2 mutants (a)-(c) applied (count asserted) and caught"
    intent: "The test no longer trips over the task's own name or other words in the temp path, and still catches hub-deploy wrongly restarting or reporting cloud-bridge."
  - id: E2
    proves: [M1]
    kind: offline
    command: "Claude: land of v148-cloud-bridge-diagnostics after this lands; its fast gate passes, or the log names the next failing test"
    intent: "Plan 1 lands, or the gate log names exactly what fails next."
interface:
  - "hub_deploy.bats test names unchanged; one test added"
```

## Neon rev 1 findings (2026-12-02) — verified before applying

| Finding | Disposition |
|---|---|
| 1 should: positive control duplicated `:485`; no in-suite test with cloud-bridge in the path | **Applied**: Change 3 regression test; `:485`/`:463` cited as existing controls |
| 2 should: failure-line mutant would not reach the `:318` clause | **Applied**: N2 mutant (b) appends on the exit-0 path |
| 3 should: use `run --separate-stderr`, keep the broad stdout check, check `$CALLS` | **Applied** (verified: 9 tests use it; no stdout line prints a path): Change 1 |
| 4 should: `:488` and `:31` also match the fixture path | **Applied** (verified lines): Change 2, N3 |
| 5 nit: path line comes from `:200`, not `agent_changed` | **Applied** in What happened |

## Worker definition of done

Change 1; `bats scripts/tests/bin/hub_deploy.bats` green. Last message: diff, exact commands and counts.
