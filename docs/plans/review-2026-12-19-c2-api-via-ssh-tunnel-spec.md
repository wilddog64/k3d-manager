# Review brief — security child c2 (Hostinger API via ssh tunnel), rev 4 spec (blind, read-only)

**Status:** READY — 2026-12-19 (Claude; first written 2026-12-12, never run)
**Reviewer:** Neon (`gemini-4-neon-medium`) and Helium (`gemini-helium-medium`, first trial, operator 2026-12-19), each blind: do not read `docs/reviews/`, `docs/assets/` or `memory-bank/`. High risk: live access path for the hub's app cluster.
**Intent approved:** operator, 2026-12-12
Approval given in session ("yes", to "Do you want me to read the Hostinger k3s version … and start writing c2 rev 3?"; review is part of that step).
**Spec:** [`v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md`](v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md)

**Intent:** An independent reviewer confirms that after c2 every hub reader of the Hostinger API goes through the ssh
tunnel with certificate verification on, that nothing in the hub breaks when public 6443 closes, and that the spec is
implementable by one worker run with tests that go red on today's code.

## Task

Review the spec read-only against this repo on `k3d-manager-v1.51.0`. Report BLOCKING / SHOULD / NIT findings, each
with the spec section or file:line and a concrete failing input or scenario, and a verdict: READY TO DISPATCH / READY
WITH FIXES / NOT READY. Focus:

- **Missed readers:** grep for every consumer of the `ubuntu-hostinger` context/kubeconfig server, the ArgoCD secret
  `cluster-ubuntu-hostinger`, `host.k3d.internal`, and the Hostinger API port. Any reader that would use the public
  address, or loopback from inside a pod, after c2 is BLOCKING.
- **Ordering:** deploy, refresh_registration, refresh_cluster and the Vault reconcile path — any kubectl call that can
  run before the tunnel answers, or after a tunnel bounce without the wait.
- **Verification bypass:** any route by which an insecure registration or `insecure-skip-tls-verify` survives.
- **Proof P7:** does the cited k3s/dynamiclistener behaviour support "restart adds the SAN to the existing cert"?
- **Tests:** each of the 15 is implementable offline, red on today's code where it says so, and has its positive
  control; fixtures never touch the real HOME, kubeconfig or hub.
- **Scope:** fits one worker run; Files complete (existing tests that call changed functions listed); `_agent_audit`
  if-count risk in the changed functions.

## Files

- `docs/plans/v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md`
- `scripts/lib/providers/k3s-hostinger.sh`
- `scripts/plugins/vault.sh`
- `scripts/plugins/hub_recovery.sh`
- `scripts/lib/hermes/sensors.py`
- `scripts/lib/hub_host_ip.sh`

## What NOT to Do

- Read-only: do not edit any file, commit, push, open a PR, or run anything that touches the network or the hub.
- Report findings only; do not rewrite the spec.

## Acceptance

```yaml
must:
  - id: M1
    text: Every BLOCKING or SHOULD finding names a spec section or file:line and a concrete failing input.
must_not:
  - id: N1
    text: The review edits a file or runs a networked command.
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "Claude reads the review, checks each finding against the code, and the worktree shows no changes."
```
