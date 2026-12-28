# dev_hub.bats fails 25 of 76 cases under macOS /bin/bash 3.2

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (scripts/tests/plugins/dev_hub.bats:345, scripts/plugins/vault.sh:36-37), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3
**Classified:** P3 by Neon (gemini-4-neon-medium), 2026-12-06
**Triage:** close — operator, 2026-12-27 (was: carry → v1.50.0)
**Branch:** `k3d-manager-v1.50.0`
**Introduced by:** unknown
**Should have been caught by:** offline test (one bats run under `/bin/bash` 3.2 shows it)
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-11-12-dev-hub-bats-tmpdir-unset-on-linux-ci.md — read, different root cause (TMPDIR unset on Linux CI, not bash 3.2); identifier pass `dev_hub.bats` + `3.2` found no match

## What happened

Found while verifying `v149-inventory-a2` on m4, 2026-12-06. A2 lists `dev_hub.bats` as a reader of `prometheusrule.yaml`.
On the **untouched base** `693b16fb`, under the bash 3.2 shim (`/bin/bash` 3.2.57 first on PATH, then
`/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin`, `env -i`), `bats scripts/tests/plugins/dev_hub.bats` gives `1..76`
with 25 `not ok`. The failures include:
- 1-6: argocd/Grafana proxy loss and retry;
- 8, 10, 13, 16, 21, 22, 25: dev hub up and its chart installs;
- 35, 40, 42, 50, 51, 62, 66-69, 71, 74.

The first failure is `[ "${status}" -eq 0 ]` after `run dev_hub_up` (`dev_hub.bats:343`). Under bash 5.3 the same file
passes 76/76. CI runs Linux bash 5, so CI is green. The verify-dispatch ladder runs bats under bash 3.2 too, so every
change that touches a dev_hub reader carries this noise. Root cause not investigated.

## Fix options (for triage)

- Find the bash 4+ construct in `scripts/plugins/dev_hub.sh` (or its test stubs) that `run dev_hub_up` trips on under
  3.2, and make it 3.2-safe, per the k3d-manager rule that bash changes stay 3.2-compatible.
- Or record dev_hub as bash 5 only (if the plugin needs bash 4 by design) and skip the suite under 3.2 with a reason.

## Related finding (2026-12-06, v149-p2-b verification)

Under the same bash 3.2 shim, 37 cases in `argocd_appset_rollout_stage.bats`, `argocd_appset_live_overrides.bats` and
`argocd_tw_stock_demo.bats` fail identically on base `d465c50a` and with the change. Their cause is known:
`scripts/plugins/argocd.sh:25` sources `scripts/plugins/vault.sh`, whose lines 33-34 use `declare -Ag` (bash 4.2+),
so setup fails with `declare: -A: invalid option`. `dev_hub.sh` does not use `declare -A` or source `vault.sh`
directly, so dev_hub's failures may have a different cause; not verified. A fix that makes `vault.sh` 3.2-safe (or
declares these plugins bash 4+ and skips under 3.2) should be checked against both sets.

