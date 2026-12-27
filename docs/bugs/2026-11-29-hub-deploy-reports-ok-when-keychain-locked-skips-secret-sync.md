# hub-deploy reports "platform-ops ok" when a locked Keychain made it skip the secret sync

**Status:** LANDED — `9c28e8d1`, `docs/plans/v1.51.2-batch-8a-hub-deploy.md`, checked offline by Claude 2026-12-26; live check after the next hub deploy; was: OPEN — captured, triaged 2026-12-13
**Priority:** P2 (Neon 2026-12-05; was: P2 (Claude proposed P3; Fable P2, higher stands until the operator decides) — the skip is visible only as buried WARN li)
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Classified:** P2 by Fable (blind, doc only), 2026-11-29 — exit 0 with "platform-ops ok" while skipping four Secret syncs is a misleading deploy status beyond cosmetic; workaround: unlock and rerun `make platform-ops`.
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-26
**Prior art:** exact-slug glob: none; keyword grep (`Keychain locked`): `docs/bugs/2026-10-30-machine-secrets-pull-fails-on-locked-local-keychain.md` and `docs/bugs/2026-10-24-platform-ops-notifications-slack-url-lost-on-hub-rebuild.md` read, different component (machine setup; Slack URL seeding); `make find-similar-docs` not run (embeddings credential unreadable, same lock)
**Component:** `bin/k3dm-hub-deploy` (summary line `:400`), `scripts/plugins/argocd.sh:1824` (`_warn ... present in Keychain but unreadable`)
**Filed:** 2026-11-29, Claude, operator question "can our promote process detect keychain lock and warn for it?"

## What happened

m5 (hub), 2026-11-29 ~18:58 PST, `make hub-deploy REF=1818646e` (second run). The login Keychain was locked. In the
platform-ops step, `argocd.sh` printed four lines `WARN: [argocd] <item> present in Keychain but unreadable (login
Keychain locked?)` for `k3dm-webhook-token`, `platform-ops-app-rebuild`, `platform-ops-git-writer` and
`k3dm-platform-ops-slack-url`, skipped syncing those Secrets, and carried on. The run ended with
`hub-deploy: ... appsets-check ok; platform-ops ok; exporter rolled out; ...` and exit 0. Nothing before the run checked
the Keychain, and the summary did not mention the skip.

After the operator unlocked the Keychain, `make platform-ops` synced the three Secrets shown (`unchanged`) with no
`unreadable` lines, so no value had drifted this time. A rotated value would have stayed stale on the hub with a
success summary.

The repo already distinguishes locked from missing: `Makefile:1016` `KEYCHAIN_READ` runs `security show-keychain-info`
and prints "the login keychain is locked or not reachable from this session".

## Fix options (for triage)

1. Preflight in `bin/k3dm-hub-deploy` before the promote: `security show-keychain-info` (no item read); when locked,
   print one clear warning with the unlock command and continue, or refuse unless an explicit acknowledgement is given.
2. Count the `unreadable` skips in platform-ops and put them in the summary (`platform-ops ok; secret sync skipped 4
   (Keychain locked)`), with a non-zero or distinct exit if wanted.

## Recurrence — 2026-12-13 (m5, `make hub-deploy REF=82c92514`)

Same result: four `present in Keychain but unreadable` warnings (`k3dm-webhook-token`, `platform-ops-app-rebuild`,
`platform-ops-git-writer`, `k3dm-platform-ops-slack-url`), then a summary of `platform-ops ok`. After the operator unlocked the
Keychain, `make platform-ops` ran without warnings and the three printed Secrets were `unchanged`. The bug was triaged to
v1.49.0 and not fixed there; the operator moved it to v1.50.1 the same day.
