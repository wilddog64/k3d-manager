# Bug: webhook stale-sandbox cleanup inherits an ambient `CONFIRM=1`, so a preview can apply

**Status:** LANDED — `e5247ef5` on `k3d-manager-v1.47.0` (2026-12-01, dispatch `v1470-bug-stale-cleanup-confirm`, Luna); offline-verified by Claude (both shells, must_not red on pre-fix, 7/7 named mutants killed); no live check by design (spec: destructive path)
**Priority:** P2 — a "preview" could run the destructive local cleanup; exposure today is limited (see Severity); set at the 2026-11-29 grooming carry
**Introduced by:** `d48e465f` (2026-08-19, `bin/cleanup-stale-sandbox` reads `CONFIRM`) meeting `scripts/lib/webhook/proc.py:23` (child env defaults to the parent's)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Intent approved:** operator, 2026-12-01
**Intent approval words:** "Approve, Fable only (Recommended)" (answer to: approve wave 1 intents and dispatch all three to Luna with Fable's blind review only, Neon skipped because this session's Keychain is locked)
**Review:** Fable blind (NEEDS FIXES, folded in rev 2); Neon skipped by operator 2026-12-01 (Keychain locked in Claude's session; review later)
**Operator decisions:** 2026-12-01 — accepted as specified: hub-side keys kept (accepted risk), manual `CONFIRM=1` without a flag only previews, unreachable branch `:143-144` left in place; bash 3.2 empty-array fix folded in ("let's do what you recommend")
**Worker:** Luna
**Release:** v1.47.0 (carried bug; does not count toward the five-plan cap); wave 1 of the carried-bug distribution (operator 2026-12-01: "go with your suggestion")
**Branch:** `k3d-manager-v1.47.0`
**Also fixes:** `docs/bugs/2026-12-01-cleanup-stale-sandbox-empty-array-unbound-under-bash-3-2.md` (P3, same file; operator triage 2026-12-01: "let's do what you recommend")
**Triage:** carry → v1.47.0 — operator, grooming 2026-11-29
**Classified:** P2 by gemini-4-argon-medium, 2026-11-29 — Preview unexpectedly executes destructive local cleanup when webhook starts with ambient CONFIRM=1; workaround is running via standard LaunchAgent or unsetting CONFIRM.
**Prior art:** exact-slug glob: none; `docs/bugs/2026-09-25-deploy-app-cluster-confirm-bats-mutates-live-cluster.md` read — same class (ambient confirm reaching a live action), different command; `make find-similar-docs` not run
**Severity:** medium if reached, low exposure: the webhook LaunchAgent template does not set `CONFIRM` (no match in `scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl`), so it takes a webhook started by hand or by a test harness with `CONFIRM=1` in its environment. The cleanup boots out three LaunchAgents, removes their plists and deletes a kube context (`bin/cleanup-stale-sandbox:119-140`); it does not touch AWS
**Filed:** 2026-11-26, found in the blind reviews of v1.46.0 plan 3 (Fable subagent; Neon dispatch `v1460-plan3-review-neon`), Claude confirmed in code; operator: "File as bugs (Recommended)"
**Component:** `bin/k3dm-webhook` `_run_stale_sandbox_cleanup` (cmd build `:551-553`, spawn `:554`), `bin/cleanup-stale-sandbox:4-5,20`

## Symptom (from code)

`_run_stale_sandbox_cleanup` builds `[cleanup-stale-sandbox]` and appends `--confirm` only when confirm is true
(`bin/k3dm-webhook:551-553`), then calls `_spawn_capture_text(cmd, timeout=30)` with no `env` (`:554`), which copies
`os.environ` (`scripts/lib/webhook/proc.py:23`). The script starts with `confirm="${CONFIRM:-0}"`
(`bin/cleanup-stale-sandbox:5`), so a preview applies whenever the webhook's environment has `CONFIRM=1`. The script
also reads `CLUSTER_PROVIDER` and `ACG_KUBE_CONTEXT` from the same environment (`:4`, `:20`).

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
| B1 `bats scripts/tests/bin/cleanup_stale_sandbox.bats` under bash 3.2.57 (`/usr/bin` first) | tests 8-12 **not ok**: `candidate_sets[@]: unbound variable` (the expansion is `:74`; bash 3.2 reports the enclosing block's end, `:103`). Bash 5.3: 13/13 ok |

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
`delete-context` removes, `:138`) and `ARGOCD_APP_CLUSTER_NAME` (`:23`). No production code sets `ACG_KUBE_CONTEXT`
(git grep, 2026-12-01: only `scripts/tests/bin/cleanup_stale_sandbox.bats:50`). `ARGOCD_APP_CLUSTER_NAME` **is** set in
production, but for other commands, never for the webhook: `scripts/etc/argocd/vars.sh:68` (exported default
`ubuntu-k3s`), `scripts/plugins/hub_recovery.sh:344`, `scripts/lib/providers/k3s-hostinger.sh:164`,
`bin/cluster-preflight:599` (each a per-command assignment or a sourced vars file). The webhook LaunchAgent sets none of
these keys (`com.k3d-manager.webhook.plist.tmpl:13-23`), so the webhook only carries one if started by hand from a shell
that had it — exactly the ambient case this fix removes.

**Second bug (folded in):** under bash 3.2 with `set -u`, `"${candidate_sets[@]}"` (`:74`) and
`"${delete_sets[@]}"` (`:149`) abort with "unbound variable" when the array is empty (no ApplicationSet targets the
sandbox, or none is deletable). `${#arr[@]}` (`:84`, `:115`) is safe under 3.2 (checked: `/bin/bash -c 'set -u;
declare -a a=(); echo ${#a[@]}'` prints 0). Make and the webhook use Homebrew bash 5, so today it shows only as bats
tests 8-12 failing under bash 3.2.

## Change

1. **Webhook (`bin/k3dm-webhook`, `_run_stale_sandbox_cleanup`):** always pass exactly one mode flag: `--confirm` when
   confirming, otherwise `--dry-run`. Call `_spawn_capture_text(cmd, env=<env>, timeout=30)` with `env` = a copy of
   `os.environ` without the three keys `CONFIRM`, `ACG_KUBE_CONTEXT`, `ARGOCD_APP_CLUSTER_NAME`, so the script uses its
   own defaults for the sandbox target (`ubuntu-k3s` context and cluster name). `CLUSTER_PROVIDER` is **kept**: the
   webhook treats it as real configuration (`bin/k3dm-webhook:192`), and in the script it can only cause a refusal
   (`bin/cleanup-stale-sandbox:16-19`: anything but `k3s-aws` exits 1 "k3s-aws-only"); scrubbing it would turn today's
   refusal under `CLUSTER_PROVIDER=k3s-gcp` into a run. `PATH`, `HOME`, `KUBECONFIG` and the hub-side keys are kept
   (accepted risk, see What NOT to do). A module-level tuple of the three names is fine; no new helper module.
2. **Script (`bin/cleanup-stale-sandbox:5`):** `confirm=0`. Only `--confirm` / `--apply` enable changes; `CONFIRM` in
   the environment is ignored. The usage line is unchanged. Do not touch the ArgoCD branch at `:142-156` (its
   "CONFIRM env is not enough" line becomes unreachable; leave it, removing it is out of scope).
2b. **Script, bash 3.2 (second bug):** guard the two empty-array loops: `for set_name in ${candidate_sets[@]+"${candidate_sets[@]}"}`
   (`:74`) and the same for `delete_sets` (`:149`). Nothing else in the loops changes. Any other `"${arr[@]}"` expansion
   of a possibly-empty array that the worker finds under `set -u` gets the same guard and is listed in the report.
3. **Acceptance scenario (`scripts/lib/acceptance/scenarios/cleanup.py`, `cleanup_confirm`):** both runs append to the
   same `stub.log` (`scripts/lib/acceptance/guard.py:30,39`). Run the ambient case first (`CONFIRM=1`, no flag) and
   evaluate "no `bootout`" on the log **before** the second run; record the log length; then run the positive control
   with `--confirm` and evaluate "every launchctl call came from the scratch stub" (and at least one call) only on the
   lines added after that point. Remove the `cleanup-ambient-confirm` entry from `BUGS`
   (`scripts/lib/acceptance/scenarios/k3dm_tests.py:19`) and its expected `known_failing` line from
   `scripts/tests/bin/test_operator_acceptance.py:41`. In `docs/guides/operator-acceptance.md`: `:18` status →
   `passed`; `:23` "Four scenarios are registered as `known_failing`" → "Three"; delete the `:27` bullet (a fixed bug
   does not stay under Known failing). The scenario stays as a regression guard.
4. **Tests** as in Files.

## Files

| File | Change |
|---|---|
| `bin/k3dm-webhook` | `_run_stale_sandbox_cleanup` (`:539-569`): mode flag always, scrubbed `env` (Change 1) |
| `bin/cleanup-stale-sandbox` | `:5` `confirm=0` (Change 2); `:74`, `:149` empty-array guards (Change 2b) |
| `scripts/tests/bin/test_webhook_stale_cleanup.py` | new tests M1 (parametrized per scrubbed key), M2, N1a, N1b, N1, N3 (real script + stubs for N1/M2/N3: `monkeypatch.setenv` `PATH` = stub dir then `/opt/homebrew/bin` then the rest, scratch `HOME`, stub log path; assert `shutil.which("launchctl")` and `shutil.which("kubectl")` resolve to the stubs and `HOME` differs from `Path.home()` of the real user before calling; the kubectl stub answers `config get-contexts -o name` with both `ubuntu-k3s` and `k3d-k3d-cluster` regardless of env, with a capture comment `# shape of kubectl config get-contexts -o name, m4-air 2026-12-01`; the script header is read from `<job_dir>/output`); **existing** `test_cleanup_thread_header_uses_confirm_label` stubs `_spawn_capture_text` as `lambda cmd, timeout=None:` (`:264`), which a new `env=` keyword breaks: widen it to accept `env` (keep its assertion); `_run` (`:25`) already takes `*_args, **_kwargs` |
| `scripts/tests/bin/cleanup_stale_sandbox.bats` | **existing** test "environment CONFIRM alone never authorizes ArgoCD deletion" (`:97-106`) pins the old no-flag behaviour (it expects the confirm-branch line "ArgoCD deletes need --confirm"); change its no-flag half to expect `DRY RUN: no changes made`, no `bootout` in `launchctl.log`, no ` delete` in `kubectl.log`; keep its `--dry-run` half (it becomes M5's bats test); add the N2 test **at the end of the file** (it calls `_write_argocd_fixtures` first) so tests 1-13 keep their numbers |
| `scripts/lib/acceptance/scenarios/cleanup.py` | Change 3 |
| `scripts/lib/acceptance/scenarios/k3dm_tests.py` | drop the `cleanup-ambient-confirm` `BUGS` entry (`:19`) |
| `scripts/tests/bin/test_operator_acceptance.py` | drop the expected `known_failing` entry for `cleanup-ambient-confirm` (`:41`) |
| `docs/guides/operator-acceptance.md` | `:18` → `passed`; `:23` "Four" → "Three"; delete the `:27` bullet |
| `docs/bugs/2026-12-01-cleanup-stale-sandbox-empty-array-unbound-under-bash-3-2.md` | Status / Waiting on at land (Claude) |
| this doc | Status / Waiting on at land |

Not changed: `Makefile:348-349` (already passes `--confirm` or `--dry-run`), `Makefile:364`,
`scripts/lib/webhook/proc.py` (its `env=None` default stays; other callers rely on it).

## Contract readers

Contract: how `bin/cleanup-stale-sandbox` decides to change things (`CONFIRM` env, `--confirm`/`--apply`, `--dry-run`, no
flag), and what environment the webhook gives it. `git grep` on 2026-12-01 at `a0f58bdf`:

| Reader / writer | file:line | What changes |
|---|---|---|
| reader: the script itself | `bin/cleanup-stale-sandbox:5,7-9,105,143-144` | `:5` stops reading `CONFIRM`; flags unchanged |
| reader: `CLUSTER_PROVIDER` | `bin/k3dm-webhook:192` (webhook's own provider), `bin/cleanup-stale-sandbox:4,16-19` (refusal) | none: still inherited |
| setters of `ARGOCD_APP_CLUSTER_NAME` (other commands) | `scripts/etc/argocd/vars.sh:68`, `scripts/plugins/hub_recovery.sh:344`, `scripts/lib/providers/k3s-hostinger.sh:164`, `bin/cluster-preflight:599` | none: they never reach the webhook's spawn; the scrub only removes an inherited copy |
| writer: webhook thread / slash path | `bin/k3dm-webhook:1151-1164` (parses `preview` / `confirm`, starts `_run_stale_sandbox_cleanup`) | none; still passes `confirm=` |
| writer: webhook REST route | `bin/k3dm-webhook:2437,2890-2905` (`/api/v1/cleanup-stale-sandbox`, admin) | none; same function |
| writer: the spawn | `bin/k3dm-webhook:551-554` | always a mode flag; explicit `env` |
| `_spawn_capture_text` env default | `scripts/lib/webhook/proc.py:16,23` | unchanged; this call stops relying on it |
| writer: make target | `Makefile:348-349` (`CONFIRM=$(CONFIRM)` in env **and** `--confirm`/`--dry-run` from it), `Makefile:364` (calls that target) | none: the flag already carries the decision; the env copy becomes ignored |
| reader/writer: acceptance scenarios | `scripts/lib/acceptance/scenarios/cleanup.py:6-17`, `k3dm_tests.py:19`, `runner.py:40-41` | Change 3 |
| tests | `scripts/tests/bin/cleanup_stale_sandbox.bats:70-202`, `scripts/tests/bin/test_webhook_stale_cleanup.py:17-27,183-267`, `scripts/tests/bin/test_operator_acceptance.py:38-43` | as in Files |
| policy names (no change) | `scripts/lib/webhook/policy.py:69,94` | none |
| docs | `docs/howto/makefile.md:20` (`make cleanup-stale-sandbox` … `CONFIRM=1`: still true, make maps it to `--confirm`), `docs/guides/operator-acceptance.md:18,23,27` | the guide only |

## What NOT to do

- Do not change `scripts/lib/webhook/proc.py` or the `env=None` default: other callers depend on inheriting the
  environment.
- Do not build the child environment from an allowlist of a few keys: `PATH`, `HOME`, `KUBECONFIG`, `CLUSTER_PROVIDER`
  and the hub-context keys must still reach the script. Remove exactly the three keys named in Change 1.
- Accepted risk, not changed here: `ARGOCD_HUB_CONTEXT`, `INFRA_CONTEXT` and `ARGOCD_NAMESPACE` stay inherited; on a
  confirm they choose where the ApplicationSet delete lands (`bin/cleanup-stale-sandbox:21-22,150`). That delete still
  needs `--confirm`, a matching set whose Applications are all on the sandbox, and an unreachable sandbox API.
- Not in scope: `bin/k3dm-webhook:2891` `bool(body.get("confirm", False))` makes the string `"false"` confirm on the REST
  route; the relay sends a boolean today (`workers/slack-relay/index.js:520-522`), so it is not reached. Tracked as
  `docs/bugs/2026-12-01-webhook-stale-cleanup-confirm-string-truthy.md` (being captured by Claude).
- Do not change `Makefile`, the usage text, the flag names, or the ArgoCD logic (`:35-103`, `:114-117`, `:142-156`).
- Do not fix the bash 3.2 abort by dropping `set -u`, by `declare`-ing placeholder elements, or by re-execing into
  bash 5: guard the expansions only (Change 2b).
- Do not call real `launchctl` or `kubectl` in any test; every test that runs the real script puts stubs first on `PATH`
  and a scratch `HOME`, and asserts both before acting.
- Do not commit; Claude commits and lands.

## Acceptance

```yaml
must:
  - id: M1
    text: "_run_stale_sandbox_cleanup(confirm=False) spawns the cleanup script with argv ending in exactly '--dry-run' and an env (keyword argument, not None) that lacks each of CONFIRM, ACG_KUBE_CONTEXT, ARGOCD_APP_CLUSTER_NAME when that key is set in os.environ (one parametrized case per key), and still has PATH, HOME, KUBECONFIG and CLUSTER_PROVIDER (set to k3s-gcp in os.environ, it reaches the env unchanged)"
  - id: M2
    text: "_run_stale_sandbox_cleanup(confirm=True) passes argv ending in exactly '--confirm' with the same scrubbed env; with the real script, stub launchctl/kubectl first on PATH then /opt/homebrew/bin (bash 5), a scratch HOME (both asserted before the call), the stub log records 3 'bootout' calls and kubectl.log contains 'config delete-context ubuntu-k3s' (positive control)"
  - id: M3
    text: "bin/cleanup-stale-sandbox --confirm and --apply still run the local cleanup (existing bats tests 'reports successful removals', 'removes the sandbox Prometheus agent' and the --confirm ArgoCD tests stay green under bash 5); make cleanup-stale-sandbox CONFIRM=1 still passes --confirm (Makefile unchanged)"
  - id: M4
    text: "bin/k3dm-operator-acceptance --scenario cleanup-ambient-confirm reports 'passed' (not known_failing): the ambient run's 'no bootout' is judged before the second run, and the --confirm positive control's launchctl calls (only lines added after the ambient run, at least one) all come from the scratch stub"
  - id: M5
    text: "CONFIRM=1 bin/cleanup-stale-sandbox --dry-run records no bootout and no ' delete' (existing bats :97-106 --dry-run half; already true on pre-fix via :9, so it is a must, not a must_not)"
must_not:
  - id: N1
    text: "a webhook preview (confirm=False) with CONFIRM=1 in the parent environment records any 'launchctl bootout' or 'kubectl config delete-context' in the stub log (real webhook function, real script, stubs first on PATH then /opt/homebrew/bin, scratch HOME, both asserted first). Pre-fix red: 3 bootouts (case W1 above). Layer tests so each end is caught alone — N1a: preview argv lacks '--dry-run' (named mutant: drop the else-branch append); N1b: spawn env is None or contains CONFIRM (named mutant: env=None)"
  - id: N2
    text: "CONFIRM=1 bin/cleanup-stale-sandbox with no flag records any 'bootout' in launchctl.log or ' delete' in kubectl.log, or exits without printing 'DRY RUN: no changes made'. Pre-fix red: 3 bootouts (case S1). Named mutant: restore confirm=\"${CONFIRM:-0}\""
  - id: N3
    text: "the webhook-spawned script runs with ACG_KUBE_CONTEXT from the parent environment (test: ACG_KUBE_CONTEXT=k3d-k3d-cluster in os.environ, confirm=True, real script, stubs first on PATH then /opt/homebrew/bin, scratch HOME asserted first; the kubectl stub lists both ubuntu-k3s and k3d-k3d-cluster): the header line in <job_dir>/output says context=k3d-k3d-cluster, or kubectl.log has 'config delete-context k3d-k3d-cluster'. Positive assertion in the same test: kubectl.log has 'config delete-context ubuntu-k3s'. Pre-fix red: header context=k3d-k3d-cluster (case N3 above). Named mutant: drop ACG_KUBE_CONTEXT from the scrub tuple. ARGOCD_APP_CLUSTER_NAME is covered by M1's per-key case and its own mutant"
  - id: N4
    text: "under bash 3.2 (/usr/bin first on PATH), any cleanup_stale_sandbox.bats test fails, in particular tests 8-12 (no ApplicationSet targets the sandbox: empty candidate_sets / delete_sets). Pre-fix red: tests 8-12 not ok, 'candidate_sets[@]: unbound variable' (case B1). Named mutant: remove the :74 guard"
evidence:
  - id: E1
    proves: [M1, M2, N1, N3]
    kind: offline
    intent: "the Slack/REST 'cleanup-stale-sandbox' preview can no longer remove anything, even if the webhook was started by hand with CONFIRM=1 or with another kube context in its environment; 'confirm' still removes the stale sandbox's agents"
    how: "pytest scripts/tests/bin/test_webhook_stale_cleanup.py (bash 5 first on PATH), outside the worker sandbox; named mutants N1a, N1b, N3, and one per scrubbed key (drop CONFIRM / ACG_KUBE_CONTEXT / ARGOCD_APP_CLUSTER_NAME from the tuple) each turn at least one test red, applied with an asserted substitution count, git diff --stat unchanged after"
  - id: E2
    proves: [M3, M5, N2, N4]
    kind: offline
    intent: "running the cleanup script by hand with CONFIRM=1 but no flag only previews; --dry-run always previews; --confirm and --apply still clean up; and the script no longer aborts under macOS's built-in bash when no ArgoCD set matches"
    how: "bats scripts/tests/bin/cleanup_stale_sandbox.bats under bash 5 and under bash 3.2: ALL tests pass in both (14, no known failures); named mutants N2 and N4 (:74 guard removed)"
  - id: E3
    proves: [M4]
    kind: offline
    intent: "the operator acceptance check that was marked 'known failing' for this bug now passes"
    how: "with /opt/homebrew/bin (bash 5) first on PATH: bin/k3dm-operator-acceptance --scenario cleanup-ambient-confirm --scenario cleanup-preview --run-root <scratch>; pytest scripts/tests/bin/test_operator_acceptance.py; then the same acceptance command with /usr/bin first (bash 3.2) also passes, now that the empty-array guard is in"
interface:
  - "bin/k3dm-webhook _run_stale_sandbox_cleanup(job_id, confirm=False, channel_id='') -> _spawn_capture_text([<bin>/cleanup-stale-sandbox, '--dry-run'|'--confirm'], env=<os.environ minus CONFIRM, ACG_KUBE_CONTEXT, ARGOCD_APP_CLUSTER_NAME; CLUSTER_PROVIDER kept>, timeout=30)"
  - "bin/cleanup-stale-sandbox [--dry-run|--confirm|--apply]; no flag = dry run; CONFIRM env ignored"
```

No live evidence: the change is a local preview/confirm decision, fully exercised offline with the real script; a live
run would need a stale sandbox and would execute the destructive path.

## Worker environment

- Repo k3d-manager, branch `k3d-manager-v1.47.0`. No network in the sandbox; pytest and bats run locally.
- Run bats under bash 5 (`/opt/homebrew/bin` first) and bash 3.2 (`/usr/bin` first); both must be all green.

## Definition of done (worker)

All Files changes made; `pytest -q scripts/tests/bin/test_webhook_stale_cleanup.py scripts/tests/bin/test_operator_acceptance.py`
and `bats scripts/tests/bin/cleanup_stale_sandbox.bats` green under bash 5 and bash 3.2; `shellcheck -S warning bin/cleanup-stale-sandbox`
clean; `git status --short` shows only the Files rows; no commit.

## Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

Fable blind review of rev 1: NEEDS FIXES. Claude re-checked every cited line on 2026-12-01 before folding.

1. **Blocker — N4 green on pre-fix by design** (every must_not must be red on pre-fix): taken. The `--dry-run` regression
   guard is now **M5**, proven by E2; N4 is reused for the bash 3.2 abort, which is red on pre-fix.
2. **Scrubbing `CLUSTER_PROVIDER` removes a refusal** (`bin/k3dm-webhook:192` uses it as config;
   `bin/cleanup-stale-sandbox:16-19` refuses anything but `k3s-aws`): taken. Scrub tuple is three keys; M1, interface and
   What NOT to do updated; M1 asserts `CLUSTER_PROVIDER=k3s-gcp` passes through.
3. **Acceptance rewrite under-specified** (both runs share `stub.log`, `guard.py:30,39`): taken. Ambient verdict before
   the second run; positive control judged on new lines only; E3 names bash 5 first (and a bash 3.2 rerun); guide `:23`
   "Four" → "Three" and the `:27` bullet deleted, both in Files.
4. **N3 delete-context clause vacuous**: taken. The pytest kubectl stub lists both contexts (capture comment); positive
   assertion `config delete-context ubuntu-k3s`; header read from `<job_dir>/output`; M1 parametrized per key with
   per-key mutants in E1.
5. **False grep claim about `ARGOCD_APP_CLUSTER_NAME`**: taken. Corrected in Root cause with the four setters
   (`vars.sh:68`, `hub_recovery.sh:344`, `k3s-hostinger.sh:164`, `cluster-preflight:599`) and added to Contract readers;
   conclusion unchanged (none reaches the webhook's spawn).
6. **Stale line numbers**: taken. Header and Symptom now `:551-553` / `:554` / `:20`; Severity `:119-140`; the unbound
   expansion is `:74` (bash 3.2 reports `:103`, the enclosing block's end).
7. **N2 bats test placement**: taken. Appended at the end of the file, calls `_write_argocd_fixtures` first.
8. **pytest real-script hygiene**: taken. `monkeypatch.setenv` PATH/HOME/stub log, `shutil.which` and HOME assertions
   before calling; bash 5 precondition stated in M2, N1, N3.
9. **`bool("false")` confirms on the REST route** (`bin/k3dm-webhook:2891`; relay sends a boolean,
   `workers/slack-relay/index.js:520-522`): taken as a "Not in scope" line citing the separate bug doc.
10. **Hub-side keys kept**: taken as an explicit accepted-risk line (`:21-22,150`).

Also folded in (operator triage 2026-12-01, "let's do what you recommend"):
`docs/bugs/2026-12-01-cleanup-stale-sandbox-empty-array-unbound-under-bash-3-2.md` — Change 2b, N4, E2 all-pass under
bash 3.2, header `**Also fixes:**`.
