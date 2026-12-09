# Plan stub: ethical adversary-checks harness (private repo, OOB)

**Status:** STUB — not started; starts after the v1.50.0 security items land (honeytokens, guard audit)
**Project:** OOB (own private repository; not a k3d-manager release item; operator 2026-12-09: "might treat this as a out of band project")
**Approval:** operator 2026-12-09 — "private repo, and only for testing our k3d-manager or our customers if any"
**Security:** standing security track applies (`docs/security/zero-trust.md`); dual-use tooling
**Origin:** `docs/security/threat-intel/2026-12-09-artex.md`

## Decisions so far (operator, 2026-12-09)

- **Private repository only**, never public. This public stub stays general: check scripts, target lists, findings and
  any customer detail live only in the private repo; the full spec is written there, with a pointer back here.
- **Scope:** k3d-manager and its infrastructure; customers only with written authorization per engagement (signed
  scope, target list, time window).

## Shape (to settle in the private spec)

A red-team regression suite, not a general autonomous attack agent: fixed, scripted checks that report pass/fail
against our own defenses — secret exposure in our repos and history, outside-in exposure of our hosts, `/ask`
injection attempts, honeytoken trip and time-to-detect, guard-drift alert. Runs on our dispatch workflow; untrusted
tools only in the m2 VM; a hard target allowlist enforced in code.

## Trigger

`docs/plans/security-honeytoken-credentials.md` and `docs/plans/security-guard-audit-and-change-alerts.md` landed
(nothing to measure without tripwires). Complements the external pentest trial row in `docs/ideas.md`.
