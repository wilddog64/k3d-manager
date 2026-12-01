# Bug: webhook stale-sandbox cleanup inherits an ambient `CONFIRM=1`, so a preview can apply

**Status:** OPEN — fix spec written 2026-12-01 (rev 1), not dispatched; blind review (Fable + Neon) then intents
**Priority:** P2 — a "preview" could run the destructive local cleanup; exposure today is limited (see Severity); set at the 2026-11-29 grooming carry
**Introduced by:** `d48e465f` (2026-08-19, `bin/cleanup-stale-sandbox` reads `CONFIRM`) meeting `scripts/lib/webhook/proc.py:23` (child env defaults to the parent's)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-29
**Intent approved:** pending
**Worker:** Luna
**Release:** v1.47.0 (carried bug; does not count toward the five-plan cap); wave 1 of the carried-bug distribution (operator 2026-12-01: "go with your suggestion")
**Branch:** `k3d-manager-v1.47.0`
**Triage:** carry → v1.47.0 — operator, grooming 2026-11-29
**Classified:** P2 by gemini-4-argon-medium, 2026-11-29 — Preview unexpectedly executes destructive local cleanup when webhook starts with ambient CONFIRM=1; workaround is running via standard LaunchAgent or unsetting CONFIRM.
**Prior art:** exact-slug glob: none; `docs/bugs/2026-09-25-deploy-app-cluster-confirm-bats-mutates-live-cluster.md` read — same class (ambient confirm reaching a live action), different command; `make find-similar-docs` not run
**Severity:** medium if reached, low exposure: the webhook LaunchAgent template does not set `CONFIRM` (no match in `scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl`), so it takes a webhook started by hand or by a test harness with `CONFIRM=1` in its environment. The cleanup boots out three LaunchAgents, removes their plists and deletes a kube context (`bin/cleanup-stale-sandbox:35-57`); it does not touch AWS
**Filed:** 2026-11-26, found in the blind reviews of v1.46.0 plan 3 (Fable subagent; Neon dispatch `v1460-plan3-review-neon`), Claude confirmed in code; operator: "File as bugs (Recommended)"
**Component:** `bin/k3dm-webhook` `_run_stale_sandbox_cleanup` (`:549-552`), `bin/cleanup-stale-sandbox:4-5,18`

## Symptom (from code)

`_run_stale_sandbox_cleanup` builds `[cleanup-stale-sandbox]` and appends `--confirm` only when confirm is true
(`bin/k3dm-webhook:549-551`), then calls `_spawn_capture_text(cmd, timeout=30)` with no `env` (`:552`), which copies
`os.environ` (`scripts/lib/webhook/proc.py:23`). The script starts with `confirm="${CONFIRM:-0}"`
(`bin/cleanup-stale-sandbox:5`), so a preview applies whenever the webhook's environment has `CONFIRM=1`. The script
also reads `CLUSTER_PROVIDER` and `ACG_KUBE_CONTEXT` from the same environment (`:4`, `:18`).

## Proven on current code (Claude, m4-air, 2026-12-01T11:52Z, scratch worktree at `a0f58bdf`)

Real `bin/k3dm-webhook` loaded as a module and real `bin/cleanup-stale-sandbox`; stub `launchctl` / `kubectl` first
on `PATH` (asserted with `shutil.which` / `command -v` before any case), scratch `HOME` (asserted different from the real
home), `CLUSTER_PROVIDER=k3s-aws`, bash 5.3 first on `PATH` as in the webhook LaunchAgent
(`scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl:21-22`):

| Case | `launchctl bootout` calls |
|---|---|
| W1 `_run_stale_sandbox_cleanup(confirm=False)`, parent env `CONFIRM=1` | **3** (the bug) |
| W2 same, no `CONFIRM` (control) | 0 |
| W3 `_run_stale_sandbox_cleanup(confirm=True)` (positive control) | 3 |
| N3 `_run_stale_sandbox_cleanup(confirm=True)`, parent env `ACG_KUBE_CONTEXT=k3d-k3d-cluster` | 3; header line says `context=k3d-k3d-cluster` (the context `delete-context` would remove) |
| S1 `CONFIRM=1 bin/cleanup-stale-sandbox` (no flag) | **3** |
| S2 `CONFIRM=1 bin/cleanup-stale-sandbox --dry-run` | 0 (`--dry-run` already wins, `bin/cleanup-stale-sandbox:9`) |
| S3 `bin/cleanup-stale-sandbox --confirm` (positive control) | 3 |

The offline acceptance runner already records it: `bin/k3dm-operator-acceptance --scenario cleanup-ambient-confirm` →
`known_failing (product_contract)` linked to this doc (same host and date).

## Root cause

Two ends, each enough on its own:

1. **Webhook:** `_run_stale_sandbox_cleanup` (`bin/k3dm-webhook:539-569`) appends `--confirm` only when confirming and
   passes nothing for a preview (`:551-553`), then calls `_spawn_capture_text(cmd, timeout=30)` with no `env` (`:554`),
   so the child gets a copy of the webhook's whole environment (`scripts/lib/webhook/proc.py:23`).
2. **Script:** `bin/cleanup-stale-sandbox:5` starts from `confirm="${CONFIRM:-0}"`, so with no flag an ambient
   `CONFIRM=1` turns a preview into the local cleanup (launchd bootout, plist removal, kube-context delete, `:119-140`).
   ArgoCD deletes are already immune (they need `--confirm`, `:6-8,143-144`, v1.46.0 istio-appset sweep).

The same inherited environment also feeds `CLUSTER_PROVIDER` (`:4`), `ACG_KUBE_CONTEXT` (`:20`, the context
`delete-context` removes, `:138`) and `ARGOCD_APP_CLUSTER_NAME` (`:23`). No production code sets `ACG_KUBE_CONTEXT` or
`ARGOCD_APP_CLUSTER_NAME` (git grep, 2026-12-01: only `scripts/tests/bin/cleanup_stale_sandbox.bats:50`), and the
webhook LaunchAgent sets none of the four (`com.k3d-manager.webhook.plist.tmpl:13-23`).

## Change

1. **Webhook (`bin/k3dm-webhook`, `_run_stale_sandbox_cleanup`):** always pass exactly one mode flag: `--confirm` when
   confirming, otherwise `--dry-run`. Call `_spawn_capture_text(cmd, env=<env>, timeout=30)` with `env` = a copy of
   `os.environ` without the four keys `CONFIRM`, `CLUSTER_PROVIDER`, `ACG_KUBE_CONTEXT`, `ARGOCD_APP_CLUSTER_NAME`, so
   the script uses its own defaults for the sandbox target (`k3s-aws`, `ubuntu-k3s`). The hub-side keys
   (`ARGOCD_HUB_CONTEXT`, `INFRA_CONTEXT`, `ARGOCD_NAMESPACE`), `PATH`, `HOME` and `KUBECONFIG` are kept: they only
   select where ArgoCD is read, and ArgoCD deletes stay behind `--confirm` plus the unreachable-sandbox check.
   A module-level tuple of the four names is fine; no new helper module.
2. **Script (`bin/cleanup-stale-sandbox:5`):** `confirm=0`. Only `--confirm` / `--apply` enable changes; `CONFIRM` in
   the environment is ignored. The usage line is unchanged. Do not touch the ArgoCD branch at `:142-156` (its
   "CONFIRM env is not enough" line becomes unreachable; leave it, removing it is out of scope).
3. **Acceptance scenario (`scripts/lib/acceptance/scenarios/cleanup.py`, `cleanup_confirm`):** keep the ambient case
   (`CONFIRM=1`, no flag → no `bootout`), and move the "every launchctl call came from the scratch stub" positive
   control to a second run with `--confirm` (it needs real `launchctl` calls to prove the stubs record; after the fix the
   ambient run makes none). Remove the `cleanup-ambient-confirm` entry from `BUGS`
   (`scripts/lib/acceptance/scenarios/k3dm_tests.py:19`) and its expected `known_failing` line from
   `scripts/tests/bin/test_operator_acceptance.py:41`; update `docs/guides/operator-acceptance.md:18,27` to `passed`
   (the scenario stays as a regression guard).
4. **Tests** as in Files.

## Files

| File | Change |
|---|---|
| `bin/k3dm-webhook` | `_run_stale_sandbox_cleanup` (`:539-569`): mode flag always, scrubbed `env` (Change 1) |
| `bin/cleanup-stale-sandbox` | `:5` `confirm=0` (Change 2) |
| `scripts/tests/bin/test_webhook_stale_cleanup.py` | new tests N1a, N1b, N3, M1, M2 (real script + stubs for N1/M2); **existing** `test_cleanup_thread_header_uses_confirm_label` stubs `_spawn_capture_text` as `lambda cmd, timeout=None:` (`:264`), which a new `env=` keyword breaks: widen it to accept `env` (keep its assertion); `_run` (`:25`) already takes `*_args, **_kwargs` |
| `scripts/tests/bin/cleanup_stale_sandbox.bats` | **existing** test "environment CONFIRM alone never authorizes ArgoCD deletion" (`:97-106`) pins the old no-flag behaviour (it expects the confirm-branch line "ArgoCD deletes need --confirm"); change its no-flag half to expect `DRY RUN: no changes made`, no `bootout` in `launchctl.log`, no ` delete` in `kubectl.log`; keep its `--dry-run` half; add N2 |
| `scripts/lib/acceptance/scenarios/cleanup.py` | Change 3 |
| `scripts/lib/acceptance/scenarios/k3dm_tests.py` | drop the `cleanup-ambient-confirm` `BUGS` entry (`:19`) |
| `scripts/tests/bin/test_operator_acceptance.py` | drop the expected `known_failing` entry for `cleanup-ambient-confirm` (`:41`) |
| `docs/guides/operator-acceptance.md` | `:18` status → `passed`, `:27` note → fixed by this doc |
| this doc | Status / Waiting on at land |

Not changed: `Makefile:348-349` (already passes `--confirm` or `--dry-run`), `Makefile:364`,
`scripts/lib/webhook/proc.py` (its `env=None` default stays; other callers rely on it).

## Contract readers

Contract: how `bin/cleanup-stale-sandbox` decides to change things (`CONFIRM` env, `--confirm`/`--apply`, `--dry-run`, no
flag), and what environment the webhook gives it. `git grep` on 2026-12-01 at `a0f58bdf`:

| Reader / writer | file:line | What changes |
|---|---|---|
| reader: the script itself | `bin/cleanup-stale-sandbox:5,7-9,105,143-144` | `:5` stops reading `CONFIRM`; flags unchanged |
| writer: webhook thread / slash path | `bin/k3dm-webhook:1151-1164` (parses `preview` / `confirm`, starts `_run_stale_sandbox_cleanup`) | none; still passes `confirm=` |
| writer: webhook REST route | `bin/k3dm-webhook:2437,2890-2905` (`/api/v1/cleanup-stale-sandbox`, admin) | none; same function |
| writer: the spawn | `bin/k3dm-webhook:551-554` | always a mode flag; explicit `env` |
| `_spawn_capture_text` env default | `scripts/lib/webhook/proc.py:16,23` | unchanged; this call stops relying on it |
| writer: make target | `Makefile:348-349` (`CONFIRM=$(CONFIRM)` in env **and** `--confirm`/`--dry-run` from it), `Makefile:364` (calls that target) | none: the flag already carries the decision; the env copy becomes ignored |
| reader/writer: acceptance scenarios | `scripts/lib/acceptance/scenarios/cleanup.py:6-17`, `k3dm_tests.py:19`, `runner.py:40-41` | Change 3 |
| tests | `scripts/tests/bin/cleanup_stale_sandbox.bats:70-202`, `scripts/tests/bin/test_webhook_stale_cleanup.py:17-27,183-267`, `scripts/tests/bin/test_operator_acceptance.py:38-43` | as in Files |
| policy names (no change) | `scripts/lib/webhook/policy.py:69,94` | none |
| docs | `docs/howto/makefile.md:20` (`make cleanup-stale-sandbox` … `CONFIRM=1`: still true, make maps it to `--confirm`), `docs/guides/operator-acceptance.md:18,27` | the guide only |

## What NOT to do

- Do not change `scripts/lib/webhook/proc.py` or the `env=None` default: other callers depend on inheriting the
  environment.
- Do not build the child environment from an allowlist of a few keys: `PATH`, `HOME`, `KUBECONFIG` and the hub-context
  keys must still reach the script. Remove exactly the four keys named in Change 1.
- Do not change `Makefile`, the usage text, the flag names, or the ArgoCD logic (`:35-103`, `:114-117`, `:142-156`).
- Do not "fix" the bash 3.2 failures of `cleanup_stale_sandbox.bats` tests 8-12 (`candidate_sets[@]: unbound variable`,
  `:103`, with empty arrays under `set -u`): pre-existing, separate bug; the webhook runs bash 5 from `/opt/homebrew/bin`.
- Do not call real `launchctl` or `kubectl` in any test; every test that runs the real script puts stubs first on `PATH`
  and a scratch `HOME`, and asserts both before acting.
- Do not commit; Claude commits and lands.

## Acceptance

```yaml
must:
  - id: M1
    text: "_run_stale_sandbox_cleanup(confirm=False) spawns the cleanup script with argv ending in exactly '--dry-run' and an env (keyword argument, not None) that has none of CONFIRM, CLUSTER_PROVIDER, ACG_KUBE_CONTEXT, ARGOCD_APP_CLUSTER_NAME even when all four are set in os.environ, and still has PATH, HOME and KUBECONFIG"
  - id: M2
    text: "_run_stale_sandbox_cleanup(confirm=True) passes argv ending in exactly '--confirm' with the same scrubbed env; with the real script, stub launchctl/kubectl first on PATH and a scratch HOME, the stub log records 3 'bootout' calls (positive control)"
  - id: M3
    text: "bin/cleanup-stale-sandbox --confirm and --apply still run the local cleanup (existing bats tests 'reports successful removals', 'removes the sandbox Prometheus agent' and the --confirm ArgoCD tests stay green under bash 5); make cleanup-stale-sandbox CONFIRM=1 still passes --confirm (Makefile unchanged)"
  - id: M4
    text: "bin/k3dm-operator-acceptance --scenario cleanup-ambient-confirm reports 'passed' (not known_failing), and its positive control (a --confirm run) records launchctl calls that all come from the scratch stub"
must_not:
  - id: N1
    text: "a webhook preview (confirm=False) with CONFIRM=1 in the parent environment records any 'launchctl bootout' or 'kubectl config delete-context' in the stub log (real webhook function, real script, stubs). Pre-fix red: 3 bootouts (case W1 above). Layer tests so each end is caught alone — N1a: preview argv lacks '--dry-run' (named mutant: drop the else-branch append); N1b: spawn env is None or contains CONFIRM (named mutant: env=None)"
  - id: N2
    text: "CONFIRM=1 bin/cleanup-stale-sandbox with no flag records any 'bootout' in launchctl.log or ' delete' in kubectl.log, or exits without printing 'DRY RUN: no changes made'. Pre-fix red: 3 bootouts (case S1). Named mutant: restore confirm=\"${CONFIRM:-0}\""
  - id: N3
    text: "the webhook-spawned script runs with ACG_KUBE_CONTEXT or ARGOCD_APP_CLUSTER_NAME from the parent environment (test: set ACG_KUBE_CONTEXT=k3d-k3d-cluster in os.environ, run a confirm with stubs; the script's header line must say context=ubuntu-k3s and kubectl.log must not mention k3d-k3d-cluster in a delete-context). Pre-fix red: the header says context=k3d-k3d-cluster. Named mutant: drop ACG_KUBE_CONTEXT from the scrub tuple"
  - id: N4
    text: "CONFIRM=1 bin/cleanup-stale-sandbox --dry-run records a bootout — regression guard, green on pre-fix by design (bin/cleanup-stale-sandbox:9; existing bats :99)"
evidence:
  - id: E1
    proves: [M1, M2, N1, N3]
    kind: offline
    intent: "the Slack/REST 'cleanup-stale-sandbox' preview can no longer remove anything, even if the webhook was started by hand with CONFIRM=1 or with another kube context in its environment; 'confirm' still removes the stale sandbox's agents"
    how: "pytest scripts/tests/bin/test_webhook_stale_cleanup.py (bash 5 first on PATH), outside the worker sandbox; named mutants N1a, N1b, N3 each turn one test red, applied with an asserted substitution count, git diff --stat unchanged after"
  - id: E2
    proves: [M3, N2, N4]
    kind: offline
    intent: "running the cleanup script by hand with CONFIRM=1 but no flag only previews; --confirm and --apply still clean up"
    how: "bats scripts/tests/bin/cleanup_stale_sandbox.bats under bash 5 (13+ pass) and bash 3.2 (same 5 pre-existing failures, tests 8-12, and no new one); named mutant N2"
  - id: E3
    proves: [M4]
    kind: offline
    intent: "the operator acceptance check that was marked 'known failing' for this bug now passes"
    how: "bin/k3dm-operator-acceptance --scenario cleanup-ambient-confirm --scenario cleanup-preview --run-root <scratch>; pytest scripts/tests/bin/test_operator_acceptance.py"
interface:
  - "bin/k3dm-webhook _run_stale_sandbox_cleanup(job_id, confirm=False, channel_id='') -> _spawn_capture_text([<bin>/cleanup-stale-sandbox, '--dry-run'|'--confirm'], env=<os.environ minus CONFIRM, CLUSTER_PROVIDER, ACG_KUBE_CONTEXT, ARGOCD_APP_CLUSTER_NAME>, timeout=30)"
  - "bin/cleanup-stale-sandbox [--dry-run|--confirm|--apply]; no flag = dry run; CONFIRM env ignored"
```

No live evidence: the change is a local preview/confirm decision, fully exercised offline with the real script; a live
run would need a stale sandbox and would execute the destructive path.

## Worker environment

- Repo k3d-manager, branch `k3d-manager-v1.47.0`. No network in the sandbox; pytest and bats run locally.
- Run bats with `/opt/homebrew/bin` first on `PATH` (bash 5); Claude reruns both shells at verify.

## Definition of done (worker)

All Files changes made; `pytest -q scripts/tests/bin/test_webhook_stale_cleanup.py scripts/tests/bin/test_operator_acceptance.py`
and `bats scripts/tests/bin/cleanup_stale_sandbox.bats` (bash 5) green; `shellcheck -S warning bin/cleanup-stale-sandbox`
clean; `git status --short` shows only the Files rows; no commit.
