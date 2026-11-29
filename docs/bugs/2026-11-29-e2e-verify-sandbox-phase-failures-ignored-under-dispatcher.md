# e2e_verify_sandbox ignores a failed phase when called by the dispatcher (relies on set -e, which `||` disables)

**Status:** OPEN — spec written, reviews pending
**Priority:** P1 — release-branch CI red since `217c09fb` (blocks the v1.47.0 promote and release PR); and a Tier 2 run on the hub continues past a failed preflight
**Classified:** P1 by gemini-4-argon-medium, 2026-11-29 — Failed sandbox phases are ignored under the dispatcher's `||` invocation, causing runs to provision and execute against broken states and failing CI without a workaround.
**Introduced by:** pre-existing — `e2e_verify_sandbox` phase calls were unchecked since Tier 2 shipped (`925c43e7`, v1.37.0 era; v1.36.0 release); exposed by v1.47.0 plan 1 child a `217c09fb`, which added `e2e_sandbox_lock.bats` test 3
**Should have been caught by:** offline test (no test called the function the way the dispatcher does, inside `||`)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-11-29 (intents after Fable, Neon and Carbon reviews)
**Prior art:** exact-slug pass: none; `make find-similar-docs` not run (embeddings credential unavailable: login keychain locked to this session)
**Approval:** operator 2026-11-29 — "please write P1 and have Fable, Neon, and Carbon review it. after that send intents for me to review"
**Branch:** `k3d-manager-v1.47.0` · **Worker:** Luna (codex `gpt-6-luna`) · **Verifier:** Claude, from `## Acceptance` only

## What happens

`scripts/k3d-manager:574-578` runs every command as `$function_name "$@" || exit_code=$?` (or
`_try_load_plugin ... || exit_code=$?`). In bash, a function called on the left of `||` runs with `set -e` ignored for
its whole body, even if the function or a callee runs `set -e` itself. `e2e_verify_sandbox`
(`scripts/plugins/e2e.sh:501-601`) depends on `set -e` to stop: after taking the sandbox lock it calls each phase
without checking the result — `_e2e_load_deps` (`:535`), `mkdir -p "$E2E_REPORT_DIR"` (`:550`),
`_e2e_sandbox_preflight_auth` (`:551`), `_e2e_sandbox_preflight_hub` and `_e2e_sandbox_provision_cluster` inside the
provision branch (`:554`, `:556`), `_e2e_sandbox_preflight_cluster` (`:559`), `_e2e_sandbox_preflight_hub` (`:561`),
`acg_extend_playwright` (`:569`), `_e2e_sandbox_kc get nodes` (`:571`), `_e2e_sandbox_hub_apps_ready` (`:573`),
`_e2e_sandbox_provision_secrets` (`:576`), `_e2e_sandbox_provision_keycloak_credentials` (`:578`),
`_e2e_sandbox_enable_stripe` (`:581`), the `mktemp` assignment (`:584`), `_e2e_sandbox_job_manifest` (`:585`) and
`_e2e_sandbox_kc apply` (`:586`). Only `_cdp_ensure_acg_session` (`:566`, `|| exit "$?"`) and the job wait (`:589`)
are checked.

So through `make e2e-sandbox` / `e2e-sandbox-provision` (`Makefile:2331,2335`), Slack `/k3dm` and the cloud bridge
(`scripts/lib/webhook/make_targets.py:42-44`), a failed auth, cluster or hub preflight is ignored and the run goes on to
extend the sandbox, provision secrets and Keycloak credentials, enable Stripe and start Playwright against a state that
just failed its check. The exit code and the summary's `phase` then come from a later step, not the one that failed.

## Evidence (Claude, 2026-11-29)

- CI: every non-cancelled run on `k3d-manager-v1.47.0` since `217c09fb` fails `scripts/tests/plugins/e2e_sandbox_lock.bats`
  test 3 "owned lock is removed after a failed sandbox phase" (`[ "$status" -eq 7 ]`), e.g. runs on `806e89bb`,
  `070ccd78`, `3a86c172` (shard moved from 4 to 1 as tests were added).
- Reproduced on m4 in `bats/bats:1.11.0` (Linux, the CI bats line) on a scratch copy of HEAD: `status=0 output=<>`.
  The same test passes under macOS bats-core 1.14.0, whose `run` does not put the command in an errexit-ignored context;
  so the local pass is the misleading result and CI matches the dispatcher.
- Probe, `/bin/bash` 3.2.57 and Homebrew bash 5.3.20:
  `set -euo pipefail; pre(){ return 7; }; f(){ pre; echo CONTINUED; return 0; }; f || rc=$?` prints `CONTINUED`, `rc=0`.

## Fix

In `e2e_verify_sandbox`, append `|| exit "$?"` to each unchecked call listed above (`:535`, `:550`, `:551`, `:554`,
`:556`, `:559`, `:561`, `:569`, `:571`, `:573`, `:576`, `:578`, `:581`, `:584`, `:585`, `:586`), following the existing
precedent at `:566`. `exit` (not `return`) fires the EXIT trap already installed at `:530`, which runs
`_e2e_sandbox_cleanup`, writes the summary and result event with the failing `_E2E_ACTIVE_PHASE` and exit code, and
releases the owned lock (`_e2e_sandbox_exit_trap`, `:617-630`). Leave `:552` (`if ... && ! _e2e_sandbox_cluster_ready`,
a condition by design), `:587`-`:599` (after the job ran; the result path) and every other function unchanged.

## Tests (`scripts/tests/plugins/e2e_sandbox_lock.bats`)

Add tests that call the function **the way the dispatcher does**, `e2e_verify_sandbox || rc=$?` inside `run bash -c`
or a helper (no `set -e` reliance), so they are red on pre-fix under every bats version:

- **T-A (each phase stops the run):** for each guarded phase function in turn (`_e2e_load_deps`,
  `_e2e_sandbox_preflight_auth`, `_e2e_sandbox_preflight_cluster`, `_e2e_sandbox_preflight_hub`,
  `acg_extend_playwright`, `_e2e_sandbox_hub_apps_ready`, `_e2e_sandbox_provision_secrets`,
  `_e2e_sandbox_provision_keycloak_credentials`, `_e2e_sandbox_enable_stripe`, `_e2e_sandbox_job_manifest`), stub it to
  log its name to `$CALLS` and return a distinct code; assert `rc` equals that code, the **next** phase's name is absent
  from `$CALLS`, `_e2e_sandbox_wait_job` was never called, and the lock directory is gone.
- **T-B (provision branch):** with `E2E_SANDBOX_PROVISION=1` and `_e2e_sandbox_cluster_ready` returning 1, a failing
  `_e2e_sandbox_provision_cluster` stops the run with its code before `_e2e_sandbox_preflight_cluster`.
- **T-C (positive control):** all phases succeed → `rc` 0, every phase name appears once in order, lock released.
- **T-D (summary records the failing phase):** `_e2e_write_summary` stub records its 4th argument; a failing
  `_e2e_sandbox_preflight_cluster` yields phase `preflight-cluster`.
- Keep existing tests 1-6 unchanged (test 3 turns green with the fix).

Run under `PATH=/opt/homebrew/bin:/usr/bin:/bin` (bash 5) and `/bin/bash` 3.2; Claude also reruns in `bats/bats:1.11.0`.

## Files

| File | Change |
|---|---|
| `scripts/plugins/e2e.sh` | `|| exit "$?"` on the listed lines in `e2e_verify_sandbox` only |
| `scripts/tests/plugins/e2e_sandbox_lock.bats` | T-A to T-D |

## Contract readers

- Exit status of `e2e_verify_sandbox` (now the failing phase's code, earlier): `scripts/k3d-manager:576-578`
  (`exit_code`), `Makefile:2317` `_e2e_recorded` (records the make result), `Makefile:2331`, `:2335`;
  `scripts/lib/webhook/make_targets.py:42-44` (Slack/bridge `e2e-sandbox*` targets) and `bin/k3dm-webhook:666`,
  `:2929` (Tier 2 job handling) — read the make exit only; **unchanged** code, more accurate result.
- Summary `phase` (now the failing phase, written by the EXIT trap): `scripts/lib/hermes/e2e_triage.py:119`
  (`summary.get("phase")` routes triage), `bin/k3dm-hermes:464` (fallback summary) — **unchanged** code; failures now
  triage to the preflight phase instead of a later one.
- `scripts/tests/plugins/e2e_sandbox_lock.bats` tests 1-6 and `scripts/tests/plugins/e2e.bats:310` (awk check that
  `_e2e_sandbox_cleanup` precedes `trap - EXIT`) — **unchanged**; the fix touches neither line.

## What NOT to Do

- Do not add `set -e` anywhere or change `scripts/k3d-manager`'s `|| exit_code=$?` (other commands rely on it).
- Do not touch other functions, the EXIT trap, the lock code, or lines `:552`, `:587`-`:599`.
- Do not stub with real `kubectl`, `aws` or Playwright; tests stay offline.
- Commit nothing; Claude lands.

## Out of scope (captured separately)

The same `set -e`-under-`||` hazard may exist in other plugin functions run by the dispatcher. Claude captures a P2
audit bug after this fix; this spec fixes only `e2e_verify_sandbox`.

## Acceptance

```yaml
must:
  - id: P1-M1
    text: "When e2e_verify_sandbox is called inside || (as scripts/k3d-manager does), a failing phase stops the run with that phase's exit code, before any later phase runs."
  - id: P1-M2
    text: "On a failed phase, the EXIT trap runs: cleanup, a summary whose phase is the failing phase, and release of the owned lock."
  - id: P1-M3
    text: "When every phase succeeds, behaviour is unchanged: all phases run in order, the job result is returned, the lock is released."
must_not:
  - id: P1-N1
    text: "A failed preflight (auth, cluster, hub) lets the run continue to extend, provision secrets or Playwright (red on pre-fix: T-A for _e2e_sandbox_preflight_auth shows rc 0 and later phases in CALLS)."
  - id: P1-N2
    text: "A failed later phase (hub apps, secrets, Keycloak credentials, Stripe, job manifest) lets the job start (red on pre-fix: T-A for each of those)."
  - id: P1-N3
    text: "e2e_sandbox_lock.bats test 3 fails under Linux bats 1.11 (red on pre-fix in the bats/bats:1.11.0 container: status 0)."
evidence:
  - id: P1-E1
    proves: [P1-M1, P1-M2, P1-M3, P1-N1, P1-N2]
    kind: offline
    command: "bats scripts/tests/plugins/e2e_sandbox_lock.bats green under bash 5 and /bin/bash 3.2; the new T-A/T-B/T-D tests red against pre-fix e2e.sh (scratch copy); mutant removing the guard from one phase (e.g. :573) turns that phase's T-A case red, proven applied."
    intent: "Shows a Tier 2 sandbox run now stops at the step that failed — for example a failed login or cluster check — instead of carrying on to provision secrets and run tests against a broken setup."
  - id: P1-E2
    proves: [P1-N3]
    kind: offline
    command: "Claude: docker run --rm -v <scratch copy>:/code -w /code bats/bats:1.11.0 scripts/tests/plugins/e2e_sandbox_lock.bats — all green with the fix, test 3 red on pre-fix; then CI green on the pushed head (every check-run on the SHA)."
    intent: "Shows the release branch's CI goes green again on the same Linux test runner that caught the problem, so the release can be promoted."
  - id: P1-EL1
    proves: [P1-M1]
    kind: live
    command: "Optional, operator's call: the next real make e2e-sandbox on the hub after promote — if a preflight fails, the run ends at that phase with its exit code and the summary names it; if all pass, the run completes as before."
    intent: "On the hub, a real Tier 2 run behaves the same when healthy and stops cleanly at the failed step when not."
interface:
  - "e2e_verify_sandbox exit status and summary phase on a failed phase"
```
