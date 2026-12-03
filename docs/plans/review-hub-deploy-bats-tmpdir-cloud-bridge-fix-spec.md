# Blind spec review brief — hub_deploy.bats agents test TMPDIR fix

**Status:** review brief, 2026-12-02
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "go with your recommendation" (fix the test before plan 1 lands; intent lines are Claude's draft)
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| `scripts/tests/bin/hub_deploy.bats`, `bin/k3dm-hub-deploy` | read only |

## Questions

1. Are `bin/k3dm-hub-deploy:386,392` the only places hub-deploy prints cloud-bridge in this test's path? Would the new assertion still catch a wrong cloud-bridge restart?
2. Is the positive control right, and do N1/N2 go red as claimed?
3. Any other assertion in the file that a temp path could break?

## Output

Verdict, then numbered findings: severity, file:line, problem, fix. No praise.

---

## hub_deploy.bats "agents: changed webhook code restarts once" fails whenever TMPDIR contains "cloud-bridge"

**Status:** OPEN — fix spec rev 1 written 2026-12-02; intents not approved
**Priority:** P2 (proposed; blocks the land of any task whose slug contains `cloud-bridge`, e.g. v1.48.0 plan 1; workaround exists)
**Introduced by:** unknown (the `!= *'cloud-bridge'*` assertion at `scripts/tests/bin/hub_deploy.bats:318`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now in v1.48.0 — operator, 2026-12-02 ("go with your recommendation": fix this test before plan 1's land rather than skip the fast gate)
**Branch:** `k3d-manager-v1.48.0`
**Waiting on:** operator decision — intents, since 2026-12-02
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
`…/v148-cloud-bridge-diagnostics.run`, so every bats temp path contains `cloud-bridge`. hub-deploy's `agent_changed`
runs `git diff --quiet` through `_run_command --soft`, which prints `git command failed (1): git -C <fixture path> …`
when the diff is non-empty (exit 1 is the normal "changed" answer). The test's substring check then matches the
task's own slug in that path. Same test, plan 1 worktree: `TMPDIR=…/plain-name.run/state/tmp` → ok;
`TMPDIR=…/x-cloud-bridge-x.run/state/tmp` → not ok, every run. Plan 1 touches no hub-deploy file.

## Fix options (for triage)

1. Tighten the assertion to hub-deploy's own cloud-bridge messages: `!= *'and cloud-bridge (pid'*` and
   `!= *'cloud-bridge is '*` (the success and failure lines, `bin/k3dm-hub-deploy:386,392`); add a control that runs
   the test with `cloud-bridge` in `TMPDIR` and still passes.
2. Also consider whether `_run_command --soft` should print a "failed" line for `git diff --quiet` exit 1, which is not
   a failure (hub-deploy production output; separate decision).

## Fix spec (2026-12-02, rev 1)

**Risk:** low — one test assertion; no production code. **Implementer:** Luna (codex). **Verifier:** Claude.
**Review:** Neon blind (low risk).

## Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator and Claude landing v1.48.0 plan 1 (`v148-cloud-bridge-diagnostics`), whose fast gate fails
   only because the task's own name contains `cloud-bridge`.
2. **Must never:** change `bin/k3dm-hub-deploy` or any production code; stop the test from catching hub-deploy wrongly
   restarting or reporting cloud-bridge when it is not installed.
3. **Done when:** the test passes whatever the temp path is called, and still fails if hub-deploy prints either of its
   cloud-bridge messages when cloud-bridge is not installed.

## Change 1 — assert hub-deploy's cloud-bridge messages, not the bare word

`scripts/tests/bin/hub_deploy.bats:318`: `[[ "$output" != *'cloud-bridge'* ]]` becomes
`[[ "$output" != *'and cloud-bridge (pid'* && "$output" != *'cloud-bridge is '* ]]` — the success line
(`bin/k3dm-hub-deploy:386`, "restarted webhook (pid N) and cloud-bridge (pid M)") and the failure line (`:392`,
"webhook is …; cloud-bridge is …"), the only places hub-deploy prints cloud-bridge in this path. Add the same
assertion's positive control as a new test: with cloud-bridge installed (the fixture used by the test at `:485`), the
output does contain `and cloud-bridge (pid`, so the strings asserted absent are the ones hub-deploy really prints.

## Files

| File | Change |
|---|---|
| `scripts/tests/bin/hub_deploy.bats` | Change 1 (line 318 assertion; positive control test) |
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
    text: "the agents test passes when TMPDIR contains cloud-bridge, and the new positive control passes"
must_not:
  - id: N1
    text: "the agents test fails because the temp path contains cloud-bridge"
    red_on_prefix: "today's test fails when run with TMPDIR=<scratch>/x-cloud-bridge-x.run/state/tmp (proved 2026-12-02), passes with the fix"
  - id: N2
    text: "the agents test passes when hub-deploy wrongly prints a cloud-bridge restart or status line"
    red_on_prefix: "invariant, pinned by mutants: hub-deploy changed to always print the cloud-bridge success line, and separately the failure line, each make the agents test fail with the fix in place"
evidence:
  - id: E1
    proves: [M1, N1, N2]
    kind: offline
    command: "Claude on m4: bats scripts/tests/bin/hub_deploy.bats under bash 5 with TMPDIR containing cloud-bridge and with a plain TMPDIR; N1 red on pre-fix; N2 mutants applied (count asserted) and caught"
    intent: "The test no longer trips over the task's own name, and still catches hub-deploy wrongly restarting or reporting cloud-bridge."
  - id: E2
    proves: [M1]
    kind: offline
    command: "Claude: land of v148-cloud-bridge-diagnostics after this lands; its fast gate passes, or the log names the next failing test"
    intent: "Plan 1 lands, or the gate log names exactly what fails next."
interface:
  - "hub_deploy.bats test names unchanged; one test added"
```

## Worker definition of done

Change 1; `bats scripts/tests/bin/hub_deploy.bats` green. Last message: diff, exact commands and counts.
