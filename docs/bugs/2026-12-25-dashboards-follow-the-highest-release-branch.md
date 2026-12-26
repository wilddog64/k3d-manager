# Bug: dashboards show v1.52.0 as the current release while v1.51.2 is still open

**Status:** OPEN
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing; visible since 2026-12-24, when `k3d-manager-v1.52.0` was cut beside the open `k3d-manager-v1.51.2`
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-25
**Prior art:** `docs/bugs/2026-11-10-hermes-checkout-lag-compares-newest-release-not-deploy-hub.md` and `docs/bugs/2026-11-23-promote-mover-trusts-any-pushed-ref.md` read: same rule "newest branch", other results; similarity search not available on the m4 (login keychain locked for this session)

## Symptom

Operator, 2026-12-25: "why dashboard show v1.52.0 instead of v1.51.2?" Hub Prometheus on that day: `k3dm_bug_current_release_info{release="v1.52.0"}`, and every `k3dm_bug_info` has `branch="k3d-manager-v1.52.0"`.

## Cause

Hermes on the hub reads the bug and plan documents from the release branch with the highest number on GitHub (`bin/k3dm-hermes:845`, `:954`). The rule was right while only one release was open. Now two are open, and the lower one is the one that is worked on.

## Effect

- "Auto (current)" shows v1.52.0.
- A bug document that exists only on `k3d-manager-v1.51.2` is on no dashboard, also not under "Manual". The daily reminder for open P0 and P1 bugs reads the same branch, so a new P1 there gets no reminder.
- Two more places use the same rule: `scripts/lib/waiting_queue.py:61` (CI state in the list of things that wait) and `scripts/lib/promote_mover.py:172` (a remote promote from an older branch is refused; `make hub-deploy` on the hub is not affected).

## Fix idea

The current release is the **lowest** release branch on GitHub without a release tag of its number. On 2026-12-25 that is v1.51.2: v1.51.0 and v1.51.1 have tags. One helper for Hermes and `waiting_queue.py`. The promote mover is a security rule: change it only with its own decision.

**Until then:** merge `k3d-manager-v1.51.2` into `k3d-manager-v1.52.0`, so that its bug documents are there too.
