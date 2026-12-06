# dev_hub.bats fails 25 of 76 cases under macOS /bin/bash 3.2

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; test-only; Neon classifies at triage)
**Introduced by:** unknown
**Should have been caught by:** offline test (one bats run under `/bin/bash` 3.2 shows it)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-06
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
