# Hub Argo CD v3.5.5 lacks the security fixes of November and December 2026

**Status:** LIVE-VERIFIED — 2026-12-19: the hub runs v3.5.13 in all five parts, no app unhealthy, page away for about 10 s (`docs/captures/2026-12-19-argocd-upgrade-hub/README.md`). Helm reported the upgrade as failed because of two field conflicts: `docs/bugs/2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md`. Found and fix spec rev 2 2026-12-19 (Claude), review `docs/reviews/2026-12-19-argocd-image-patch-neon.md`
**Live evidence:** 2026-12-19 · run operator-make-argocd-upgrade-165750-pst · env hub-m5 · scenario argocd-v3-5-5-to-v3-5-13 · commit ba5b195da63836b790a6fbe4c4192cdc227f5d66 · proves fix
**Fix commit:** ba5b195da63836b790a6fbe4c4192cdc227f5d66
**Priority:** P1 (operator, 2026-12-19: "approved", to "Do you agree with P1 and v3.5.13, so I can write the upgrade plan next?") — one request without a login can crash the Argo CD server, which is public; two critical fixes of 2026-12-15 are missing, both need a login or push access
**Introduced by:** pre-existing (chart pinned at 10.10.5 on 2026-10-25, never upgraded)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Branch:** k3d-manager-v1.51.0
**Implementer:** Luna; **Verifier:** Claude
**Intent approval words:** "aproved" (operator, 2026-12-19, to "Do you approve the three checks for the ArgoCD security patch on the hub (my tests, a repeat of the upgrade trial on a throwaway cluster on m4, then your own upgrade on m5), so Luna can start building it?"; AU-E1, AU-E2, AU-E3)
**Intent approved:** operator, 2026-12-19
**Prior art:** `docs/plans/v1.43.7-hub-argocd-pinned-upgrade.md` (the upgrade command; its first live run never happened) and `docs/plans/argocd-ha-zero-downtime-upgrade.md` (backlog) — read; similarity search unavailable in this session

## Facts (2026-12-19)

- Running: `v3.5.5` (`https://argocd.3ai-talk.org/api/version`, which answers without a login). Pin: `scripts/etc/argocd/vars.sh:9`, chart 10.10.5.
- Public: `scripts/etc/cloudflared/config.yml:11`. Whether Cloudflare blocks the crash request was not tested.

| Advisory | Severity | Fixed in | Needs | Here |
|---|---|---|---|---|
| GHSA-w7rw-fg89-2cjf, one request crashes the API server | high | 3.5.9 | nothing | Applies: default setup, public. Apps keep running; UI, API and Hermes' checks go down |
| GHSA-32j2-vqvw-hj3m, symlinks into `.git` run commands on the repo-server | critical | 3.5.13 | view right plus push to a tracked repo, or push to a repo with two Helm apps | Applies; only people with push access |
| GHSA-43vj-mr2c-f2gw, Kustomize Helm release name runs commands | critical | 3.5.13 | view right and `--enable-helm` | Not set in our values; live setting not read |
| GHSA-88wr-8qw5-5gwv, status badge XSS | high | 3.5.13 | badge enabled | Not set in our values |
| GHSA-fjhc-m6c2-3224, proxy extension headers | high | 3.5.13 | proxy extensions | Not set in our values |

Other fixes between 3.5.6 and 3.5.13 are not assessed one by one.


## Proof (Claude, m4, 2026-12-19)

- v3.5.13 exists on quay.io for amd64 and arm64. No chart has it: the last 3.5 chart is 10.11.7 (v3.5.7), the newest 10.20.12 (v3.6.6, also without the December fixes).
- Chart 10.10.5 rendered with our `values.yaml.tmpl`, with and without `--set-string global.image.tag=v3.5.13`: the only differences are seven images and the
  `app.kubernetes.io/version` labels. Between v3.5.5 and v3.5.13 upstream's `manifests/` changed no CRD and no RBAC, only the image and Bitbucket host keys.
- `argocd_upgrade` would do nothing: it compares chart versions only and answers `already at 10.10.5` (`scripts/plugins/argocd.sh:399`).

- **First trial (plain helm, before the fix):** page gone about 2 s, rollback works: `docs/captures/2026-12-19-argocd-upgrade-trial/README.md`. AU-E2 repeats it with the built command.

## Change

1. **`scripts/etc/argocd/vars.sh`:** `export ARGOCD_IMAGE_TAG="${ARGOCD_IMAGE_TAG-v3.5.13}"` (no colon: a caller may set it empty) below the chart pin, with a comment: security override, empty means the chart's own version.
   By tag, not by digest: `cve-scan.sh:121` takes the version from the text after the last colon.
2. **`scripts/plugins/argocd.sh`:**
   - `_argocd_helm_deploy_release` and `_argocd_ensure_servicemonitors` add `--set-string global.image.tag=<tag>` when `ARGOCD_IMAGE_TAG` is not empty. A value that is not
     `vX.Y.Z` (digits) stops both before any helm call, and `argocd_upgrade` as its first step: one shared helper `_argocd_validate_image_tag`. In the ServiceMonitor
     render the flag comes after `--api-versions …` (`argocd_servicemonitors_ensure.bats:53`).
   - `argocd_upgrade`: the wanted version is `ARGOCD_IMAGE_TAG`, or else `appVersion` from `helm show chart`; the running one is the image tag of `deployment/argocd-server`.
     - `appVersion` is read without its YAML quotes. "Older" always means different **and** lower: today's `sort -V` test (`:401-402`) also refuses an equal chart.
     - `already at` only when chart **and** running version match. Same chart with another image is an upgrade.
     - A wanted version older than the running one needs `--allow-downgrade`, like an older chart.
     - An override older than the target chart's `appVersion` is refused ("remove ARGOCD_IMAGE_TAG"), so it cannot hold back a newer chart unnoticed.
     - A running version or `appVersion` that cannot be read stops the command.
     - `metadata.json` also records the previous and the wanted version; the dry run prints the image flag; the final check also needs the wanted version
       in the pod template of `argocd-server`, `argocd-repo-server`, `argocd-applicationset-controller`, `argocd-notifications-controller` and `argocd-application-controller`
       (not Redis), and otherwise fails with the rollback hint.
   - **Old bug, same command:** it waits for `deployment/argocd-dex-server` (`:417`), but `values.yaml.tmpl:268-269` disables Dex, so every upgrade would wait 600 s and then
     report failure. Wait for Dex only when `get … --ignore-not-found` shows it; a failed read counts as not ready.
   - **Old bug, same command:** `_argocd_helm_deploy_release` ignores the result of `helm upgrade` (`:490-505`). It must return that failure after removing its values file;
     `deploy_argocd` (`:365`) stops on it. A ServiceMonitor failure only warns. Every failure of `argocd_upgrade` after helm has started (`:413`, `:424`, `:429`) prints the rollback hint.
3. **`scripts/plugins/dev_hub.sh:247-251`, `:352`, `:366`:** the dev hub installs the same image tag, read from `vars.sh` like the chart version (`:11-17`) but with `${…-…}`,
   checked against the same pattern. The dry-run line gets ` (Argo CD image <tag>)` at its **end** (`dev_hub.bats:799` pins the beginning).
4. **`docs/howto/hub-argocd-upgrade.md`:** when and how to use the override, and that it goes away once a chart carries the version.

5. **Found by the trial with the built command (AU-E2, 2026-12-19, Helm v4.3.3), both older than this patch (v1.43.7):**
   - The installed chart version is read from `helm status -o json`, which has no `chart` field, so it is always empty: a second run upgrades again and an older chart is not refused.
     Read it from `helm list --filter -o json`; stop when it is not `argo-cd-X.Y.Z`.
   - The wait for the Applications uses a jq expression with a syntax error, so every upgrade waits the full 600 s. Both need tests whose stubs answer like real Helm.

## Files

- `scripts/etc/argocd/vars.sh`
- `scripts/plugins/argocd.sh`
- `scripts/plugins/dev_hub.sh`
- `docs/howto/hub-argocd-upgrade.md`
- `scripts/tests/plugins/argocd_upgrade.bats` (new tests; the shared stub and the inline `_helm` stubs at `:57-59` and `:75` gain `appVersion`, the kubectl stub the images)
- `scripts/tests/plugins/dev_hub.bats`

## New tests

In `argocd_upgrade.bats`:

1. `same chart with a newer image upgrades and passes the image flag` — running v3.5.5, override v3.5.13: one `helm upgrade` with `global.image.tag=v3.5.13`. Control: running
   v3.5.13 gives `already at` and no upgrade.
2. `no override uses the chart's own version` — no image flag; the chart's `appVersion` decides `already at`.
3. `an older image is refused without --allow-downgrade` — running v3.5.14; with the flag it runs.
4. `an override older than the target chart is refused` — `appVersion` v3.6.6 and override v3.5.13; control: v3.5.7 passes.
5. `an invalid or unreadable version stops before helm upgrade` — `latest`, `v3.5`, `v3.5.13;x`, `v3.5.13@sha256:…`, empty running image, empty `appVersion`; the two helm functions are also called directly with `latest`.
6. `the final check fails when a workload still runs the old image` — rollback hint printed; control: all new passes.
7. `dry run shows the image flag and changes nothing`.
8. `an upgrade without Dex completes` — `deployment/argocd-dex-server` does not exist: success with `ARGOCD_UPGRADE_SETTLE_SECONDS=2`. Control: Dex exists and is not ready: failure.
9. `a failed helm upgrade is reported with the way back` — helm exits 1: non-zero, rollback hint with revision 7, values file removed, no "completed".

In `dev_hub.bats`:

10. `the dev hub installs the image tag of the hub` — from `vars.sh`; control: an empty tag gives no flag.

Mutants for the verifier: U-a (chart-only comparison) red on 1; U-b (flag not passed) red on 1; U-c (image downgrade not checked) red on 3; U-d (old override accepted) red on 4;
U-e (tag pattern not checked) red on 5; U-f (final check ignores the image) red on 6; U-g (dev hub without the tag) red on 10; U-h (Dex always waited for) red on 8;
U-i (helm's result ignored) red on 9; U-j (equal chart counts as older) red on 1.

## Contract readers

- `ARGOCD_IMAGE_TAG`: new; writer `vars.sh`; readers the two helm functions, `argocd_upgrade`, `dev_hub.sh`.
- `ARGOCD_HELM_CHART_VERSION`: unchanged; readers `argocd.sh:377`, `:413`, `:465`, `:525`, `dev_hub.sh:15-17`, `argocd_upgrade.bats:39-43`, `dev_hub.bats:516`, `:1430`, `:1447`.
- Image of `argocd-server`: `cve-scan.sh:55-58`, `:120-127` read the tag; a plain tag keeps working. Its search for newer charts is not changed here.
- `scripts/etc/component-inventory/components.tsv:7` (`test_component_inventory.py:72`, `:86`) reads the chart pin and the running tag: unchanged. `observability.sh:832-870`
  renders ServiceMonitors from `helm get values`, which holds the tag: unchanged.
- **Out of scope:** `applicationsets/platform-helm.yaml` (`ARGOCD_CHART_VERSION`, `argocd.sh:1769`, `k3s-oci.sh:648`) installs Argo CD on app clusters; its version needs its own look.
- `metadata.json`: written by `argocd_upgrade` only; keys are added, none removed.

## Rules

bash 3.2 and bash 5; shellcheck clean. LF endings. No change outside `## Files`. Existing tests stay green; only their stubs may gain answers.

## What NOT to Do

- Do not run `argocd_upgrade`, `helm` or `kubectl` against a cluster. Do not change the chart version, replicas, RBAC or Redis. No automatic upgrade.
- Do not change `memory-bank/`, `CLAUDE.md`, `AGENTS.md` or `GEMINI.md`. Do not commit with `--no-verify`. No PR.

## Definition of Done

- [ ] Changes 1-4, 10 new tests green, `argocd*.bats` and `dev_hub.bats` green in both shells, shellcheck clean; report the files changed.

## Trial and live order

1. Claude, on m4: a throwaway k3d cluster with its own kubeconfig, chart 10.10.5 with our values, then the same upgrade; page probed every 2 s; cluster deleted.
2. Operator, after the hub has the change: `make argocd-upgrade DRY_RUN=1`, Claude reads it, then `make argocd-upgrade`. Claude probes the public page every 2 s meanwhile.
3. Back: the printed `helm rollback` command.

## Acceptance

```yaml
must:
  - id: M1
    text: The hub runs Argo CD v3.5.13 with the same chart and settings, through the normal upgrade command.
  - id: M2
    text: A new environment and the dev hub install the same Argo CD version.
must_not:
  - id: N1
    text: The command says "already at" while the running Argo CD is not the wanted version.
    red_on_prefix: test 1 red on the current code
  - id: N2
    text: The version override silently keeps an older Argo CD under a newer chart, or downgrades without the flag.
    red_on_prefix: new behaviour; mutants U-c and U-d red on tests 3 and 4
  - id: N3
    text: The command reports success while a part still runs the old version.
    red_on_prefix: new behaviour; mutant U-f red on test 6
evidence:
  - id: AU-E1
    proves: [M2, N1, N2, N3]
    kind: offline
    how: "tests 1-10, the existing argocd and dev hub tests and mutants U-a..U-j, run by Claude in bash 5 and 3.2"
    intent: "Claude shows with tests that the upgrade command now installs the patched ArgoCD, refuses to go backwards by accident, and only reports success when every part runs the new version, and tells you how to go back if anything fails."
  - id: AU-E2
    proves: [M1]
    kind: offline
    how: "real upgrade v3.5.5 to v3.5.13 on a throwaway cluster on m4, page probed every 2 s, cluster deleted afterwards"
    intent: "Before your hub is touched, Claude does the same upgrade on a temporary cluster on m4, measures how long the ArgoCD page is gone, and tells you."
  - id: AU-E3
    proves: [M1]
    kind: live
    how: "operator runs the dry run and the upgrade on m5; Claude compares version, applications and the probe log"
    intent: "You run the upgrade on m5. Afterwards ArgoCD shows v3.5.13, every app that was healthy before is healthy again, and Claude tells you how long the page was away."
interface:
  - "make argocd-upgrade [DRY_RUN=1]; ARGOCD_IMAGE_TAG"
```
