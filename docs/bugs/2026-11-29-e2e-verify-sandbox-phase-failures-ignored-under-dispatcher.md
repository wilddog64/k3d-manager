# e2e_verify_sandbox ignores a failed phase when called by the dispatcher (relies on set -e, which `||` disables)

**Status:** LIVE-VERIFIED 2026-11-29 — P1-EL1 both paths on the hub (m5, deploy/hub `1818646e`): failure path twice (preflight-cluster with ubuntu-k3s absent; ACG login step during provisioning), each stopped at the failing step with exit 1 and named it; healthy path run `1796011956-23937` (make e2e-sandbox-provision after a manual Pluralsight sign-in): provisioned k3s-aws, switched to Stripe, Tier 2 passed, summary exit_code 0 result pass phase recording-result. Previously: LANDED — `53f29468` (Luna, verified by Claude 2026-11-29: 136/136 bash 5 + 3.2; every T-A/T-B case, :535/:538, T-D, T-E red on pre-fix; 3 mutants caught; bats/bats:1.11.0 lock suite 12/12, test 3 red on pre-fix); P1-E2 CI and P1-EL1 live pending
**Live evidence:** 2026-11-29 · run 1796011956-23937 · env hub-m5-acg-sandbox · scenario make-e2e-sandbox-provision · commit 1818646e · proves fix
**Fix commit:** 53f29468
**Priority:** P1 — release-branch CI red since `217c09fb` (blocks the v1.47.0 promote and release PR); and a Tier 2 run on the hub continues past a failed preflight
**Classified:** P1 by gemini-4-argon-medium, 2026-11-29 — Failed sandbox phases are ignored under the dispatcher's `||` invocation, causing runs to provision and execute against broken states and failing CI without a workaround.
**Introduced by:** pre-existing — `e2e_verify_sandbox` phase calls were unchecked since Tier 2 shipped (`925c43e7`, v1.37.0 era; v1.36.0 release); exposed by v1.47.0 plan 1 child a `217c09fb`, which added `e2e_sandbox_lock.bats` test 3
**Should have been caught by:** offline test (no test called the function the way the dispatcher does, inside `||`)
**Introducing change reviewed:** unknown
**Live P1-EL1 (partial, 2026-11-29 19:30 PST, m5, operator ran make e2e-sandbox; Claude read summary `~/.k3dm/e2e/1796009400-26117.json`):** failure path PASS — preflight found kubecontext `ubuntu-k3s` absent (ACG sandbox not provisioned), the run stopped there with exit 1, summary `phase: preflight-cluster`, `result: fail`; no later phase ran. Healthy path NOT yet shown (needs the sandbox provisioned: `make e2e-sandbox-provision` or `make up` with k3s-aws, operator). Noise: the cleanup trap still runs `kubectl --context ubuntu-k3s ... delete externalsecret` and prints a context error.
**Prior art:** exact-slug pass: none; `make find-similar-docs` not run (embeddings credential unavailable: login keychain locked to this session)
**Approval:** operator 2026-11-29 — "please write P1 and have Fable, Neon, and Carbon review it. after that send intents for me to review"
**Intent approved:** operator, 2026-11-29
**Intent approval words:** "Approve P1 intents" (grooming question set, P1 rev 2 intents P1-E1, P1-E2, P1-EL1 as shown)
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

In production `_err` exits the process (`scripts/lib/foundation/scripts/lib/system.sh:2195`), so a phase that fails
through `_err` already stops. The leaks are phases that fail by returning non-zero: `acg_extend_playwright`
(`scripts/lib/foundation/scripts/lib/acg/acg.sh:598`), the missing Stripe key (`e2e.sh:366`), the gateway wait
(`_e2e_sandbox_wait_gateway`, `:240-241`, called unchecked inside `_e2e_sandbox_enable_stripe` at `:250`), `kubectl`
calls through `_e2e_sandbox_kc`, `mkdir` and `mktemp`.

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

1. **In `e2e_verify_sandbox`, check each listed call on the next line, not with an `||` suffix.** After each call at
   `:550`, `:551`, `:554`, `:556`, `:559`, `:561`, `:569`, `:571`, `:573`, `:576`, `:578`, `:581`, `:584`, `:585`,
   `:586`, add on its own line `phase_rc=$?; [[ "$phase_rc" -eq 0 ]] || exit "$phase_rc"`, and add `phase_rc` to the
   `local` list at `:502`. For the `mktemp` assignment (`:584`) the check goes on the line after the assignment.
   Why not `|| exit "$?"`: `f || exit` is itself an `||` context, so `set -e` would also be ignored inside `f` for
   callers that rely on it (it breaks `scripts/tests/plugins/e2e_sandbox_provision_acceptance.bats` M3 and N3), and the
   suffix breaks the end-anchored greps in `scripts/tests/plugins/e2e_sandbox_preflight.bats:342-343`. The next-line
   form leaves each call line unchanged (Fable, on a scratch copy: all 130 existing e2e tests green; a dispatcher-style
   run stopped with status 7, phase `preflight-cluster`, lock gone).
   `exit` (not `return`) is required: it fires the EXIT trap installed at `:530` (`_e2e_sandbox_exit_trap`,
   `:617-630`), which runs `_e2e_sandbox_cleanup`, writes the summary and result event with the failing
   `_E2E_ACTIVE_PHASE` and code, and releases the owned lock.
2. **`:535` (`_e2e_load_deps`) and `:538` (`source "${PLUGINS_DIR}/acg.sh"`)** get the same next-line check. They run
   before `_E2E_RUN_ID` is set (`:544`), so on their failure the trap releases the lock but writes no summary; that is
   intended (cleanup needs the loaded dependencies). Do not move `:540-549`.
3. **In `_e2e_sandbox_enable_stripe` (`:247-255`)**, append `|| return "$?"` to each of its five calls (`:249-254`), so
   a gateway timeout or a failed rollout reaches the check in step 1.
4. No `if` may be added to `e2e_verify_sandbox`: it has 7 and `_agent_audit` allows 8
   (`scripts/lib/foundation/scripts/lib/agent_rigor.sh:124`).

Leave unchanged: `:552` (a condition by design), `:587`-`:599` (result path after the job ran), the EXIT/INT/TERM/HUP
traps, the lock code, `_e2e_sandbox_provision_cluster` and every other function.

## Tests (`scripts/tests/plugins/e2e_sandbox_lock.bats`)

Call the function the way the dispatcher does, through a helper in the test file:
`as_dispatcher() { e2e_verify_sandbox "$@" || return "$?"; }` and `run as_dispatcher`, asserting `$status` (code after
`e2e_verify_sandbox || ...` in the same shell never runs once the fix exits). Do not use `run bash -c` (the `setup()`
stubs are not exported). In each new test, stub **every** phase function (and `_e2e_sandbox_kc`, keyed on its first
arguments, and `_e2e_write_summary`) to append its name to the file `$CALLS` (stubs run in `run`'s subshell, so
variables do not come back); a "later phase absent" assertion is only meaningful when that later phase would log.

- **T-A (each phase stops the run):** one case per guarded step — `_e2e_sandbox_preflight_auth`,
  `_e2e_sandbox_preflight_cluster`, `_e2e_sandbox_preflight_hub`, `acg_extend_playwright`, `_e2e_sandbox_kc get nodes`,
  `_e2e_sandbox_hub_apps_ready`, `_e2e_sandbox_provision_secrets`, `_e2e_sandbox_provision_keycloak_credentials`,
  `_e2e_sandbox_enable_stripe`, `_e2e_sandbox_job_manifest`, `_e2e_sandbox_kc apply`: the failing step returns a
  distinct code; assert `$status` equals it, the next step's name is absent from `$CALLS`, `_e2e_sandbox_wait_job` is
  absent, and the lock directory is gone.
- **T-B (provision branch):** `E2E_SANDBOX_PROVISION=1`, `_e2e_sandbox_cluster_ready` returns 1: (i) failing
  `_e2e_sandbox_preflight_hub` (first call, `:554`) stops before `_e2e_sandbox_provision_cluster`; (ii) failing
  `_e2e_sandbox_provision_cluster` stops before `_e2e_sandbox_preflight_cluster`.
- **T-C (positive control):** all steps succeed: `$status` is the `_e2e_sandbox_wait_job` result (0, and a second case
  where it returns 3 → status 3), every phase name appears in order (`_e2e_sandbox_kc` three times), lock released.
- **T-D (summary records the failing phase):** under `as_dispatcher`, a failing `_e2e_sandbox_preflight_cluster`:
  the `_e2e_write_summary` stub's 4th argument is `preflight-cluster`, and the cleanup stub ran.
- **T-E (Stripe body):** `_e2e_sandbox_wait_gateway` returns 1 → status non-zero, `rollout restart` absent from
  `$CALLS`, `_e2e_sandbox_wait_job` absent.
- Existing tests 1-6 unchanged (test 3 turns green). Use `run !`, never a bare `! cmd` (`bats_negation_lint`).

Run under `PATH=/opt/homebrew/bin:/usr/bin:/bin` (bash 5) and `/bin/bash` 3.2, plus the existing
`e2e_sandbox_preflight.bats`, `e2e_sandbox_provision_acceptance.bats` and `e2e.bats` (must stay green, unedited);
Claude also reruns in `bats/bats:1.11.0`.

## Files

| File | Change |
|---|---|
| `scripts/plugins/e2e.sh` | next-line checks in `e2e_verify_sandbox`; `|| return "$?"` on the five calls in `_e2e_sandbox_enable_stripe` |
| `scripts/tests/plugins/e2e_sandbox_lock.bats` | `as_dispatcher` helper; T-A to T-E |

## Contract readers

- Exit status of `e2e_verify_sandbox` (now the failing step's code, earlier): `scripts/k3d-manager:576-578`
  (`exit_code`), `Makefile:2317` `_e2e_recorded`, `Makefile:2331`, `:2335`; `scripts/lib/webhook/make_targets.py:42-44`
  and `scripts/lib/webhook/lifecycle.py:206-234` (make job exit and tail), `bin/k3dm-webhook:666`, `:2929` —
  **unchanged** code, more accurate result.
- Summary `phase` (now the failing phase, written by the EXIT trap through `_e2e_write_summary`): writer
  `scripts/plugins/e2e.sh:1075-1134` (copies `phase` into the result event); readers
  `scripts/lib/hermes/e2e_triage.py:119` (triage routing), `bin/k3dm-hermes:426` ("FAIL — before tests (phase …)")
  and `:464`, `scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml:178-179` ("aborted at <phase>")
  — **unchanged** code; failures now report the preflight phase instead of a later one.
- Tier 2 behaviour on the hub: a failing `acg_extend_playwright` or gateway wait, tolerated until now under the
  dispatcher, now ends the run (intended; checked live in P1-EL1).
- Tests that read `e2e.sh` source or behaviour, all **unchanged** and green: `e2e_sandbox_lock.bats` 1-6,
  `e2e_sandbox_preflight.bats:342-343` (end-anchored greps; call lines are unchanged), `e2e_sandbox_provision_acceptance.bats`
  M3/N3 (strict `set -e` driver), `e2e.bats:310` (cleanup before `trap - EXIT`).

## What NOT to Do

- Do not use `|| exit "$?"` on the call lines, and do not add `if` to `e2e_verify_sandbox`.
- Do not add `set -e` anywhere or change `scripts/k3d-manager`'s `|| exit_code=$?`.
- Do not touch other functions (except `_e2e_sandbox_enable_stripe`), the traps, the lock code, `:552`, `:587`-`:599`,
  or move `:540-549`.
- Do not edit `e2e_sandbox_preflight.bats`, `e2e_sandbox_provision_acceptance.bats` or `e2e.bats`.
- Tests stay offline: no real `kubectl`, `aws` or Playwright. Commit nothing; Claude lands.

## Out of scope (captured separately)

Other phase bodies still ignore internal failures under the dispatcher: `_e2e_sandbox_provision_secrets` (`:354-392`;
the final `if (( restore_xtrace ))` returns 0 after unchecked `kubectl` calls), `_e2e_sandbox_set_profile`
(`:222-230`), `_e2e_load_deps` (`:28-37`, unchecked `source`), and the same `set -e`-under-`||` hazard in other
plugin functions run by the dispatcher. Claude captures one P2 audit bug after this fix lands. A manifest temp file
left by a failure at `:585`/`:586` holds no secret values (secretKeyRefs only).

## Acceptance

```yaml
must:
  - id: P1-M1
    text: "When e2e_verify_sandbox is called inside || (as scripts/k3d-manager does), a guarded step that returns non-zero stops the run with that step's exit code, before any later step runs."
  - id: P1-M2
    text: "On a failed step from :550 on, the EXIT trap runs cleanup, writes a summary whose phase is the failing phase, and releases the owned lock; on a failure at :535 or :538 it releases the lock."
  - id: P1-M3
    text: "When every step succeeds, behaviour is unchanged: all steps run in order, the job result is returned (0 or the wait-job code), the lock is released."
  - id: P1-M4
    text: "A Stripe gateway timeout or failed rollout inside _e2e_sandbox_enable_stripe stops the run before Playwright."
must_not:
  - id: P1-N1
    text: "A failed preflight (auth, cluster, hub) lets the run continue (red on pre-fix: T-A preflight cases give status 0 and later steps in CALLS)."
  - id: P1-N2
    text: "A failed later step (extend, get nodes, hub apps, secrets, Keycloak credentials, Stripe, manifest, apply) lets the job start (red on pre-fix: those T-A cases and T-E)."
  - id: P1-N3
    text: "e2e_sandbox_lock.bats test 3 fails under Linux bats 1.11 (red on pre-fix in bats/bats:1.11.0: status 0)."
  - id: P1-N4
    text: "Any existing e2e test changes or goes red (e2e_sandbox_preflight.bats, e2e_sandbox_provision_acceptance.bats, e2e.bats unedited and green; red against a mutant using an || exit suffix on :551 and :556)."
evidence:
  - id: P1-E1
    proves: [P1-M1, P1-M2, P1-M3, P1-M4, P1-N1, P1-N2, P1-N4]
    kind: offline
    command: "bats e2e_sandbox_lock.bats e2e_sandbox_preflight.bats e2e_sandbox_provision_acceptance.bats e2e.bats green under bash 5 and /bin/bash 3.2; T-A/T-B/T-D/T-E red against pre-fix e2e.sh (scratch copy); mutants, each proven applied: remove the check after :573 (its T-A case red); drop || return from the gateway wait (T-E red); replace the next-line checks at :551 and :556 with || exit suffixes (preflight and provision acceptance tests red)."
    intent: "Shows a Tier 2 sandbox run now stops at the step that failed (for example a failed sandbox extend, missing Stripe key or gateway timeout) instead of carrying on to run tests against a broken setup, and that every existing e2e test still passes unchanged."
  - id: P1-E2
    proves: [P1-N3]
    kind: offline
    command: "Claude: docker run --rm -v <scratch copy>:/code -w /code bats/bats:1.11.0 on the four files: green with the fix, test 3 red on pre-fix; then CI green on the pushed head (every check-run on the SHA)."
    intent: "Shows the release branch's CI goes green again on the same Linux test runner that caught the problem, so the release can be promoted."
  - id: P1-EL1
    proves: [P1-M3]
    kind: live
    command: "After promote, the operator runs make e2e-sandbox on the hub (or approves it from Slack); Claude reads the summary read-only: on a healthy sandbox the run completes as before; if a step fails, the run ends at that step and the summary phase names it."
    intent: "On the hub, a real Tier 2 run still completes when everything is healthy, and if something fails it now stops and names the step, instead of being quietly tolerated as before."
interface:
  - "e2e_verify_sandbox exit status and summary phase on a failed step"
  - "_e2e_sandbox_enable_stripe returns non-zero when a step fails"
```

**Review record:** rev 1 `473b24a7` — Fable, Neon (`gemini-4-neon-high`), Carbon (`gemini-4-carbon-high`), blind,
2026-11-29: all NEEDS FIXES; shared blockers: `|| exit` suffix breaks existing tests and disables `set -e` inside the
called phase; tests' `|| rc=$?` unreachable after `exit`. Rev 2 applies them (next-line checks, `as_dispatcher`,
Stripe body guards, :535/:538 summary exemption, missed contract readers, required live check).
