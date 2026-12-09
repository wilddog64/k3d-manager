# Plan stub: defensive adversary-checks harness against AI-driven attacks (private repo, OOB)

**Status:** STUB — not started; starts after the v1.50.0 security items land (honeytokens, guard audit)
**Project:** OOB (own private repository; not a k3d-manager release item; operator 2026-12-09: "might treat this as a out of band project")
**Approval:** operator 2026-12-09 — "private repo, and only for testing our k3d-manager or our customers if any"
**Security:** standing security track applies (`docs/security/zero-trust.md`); dual-use tooling
**Origin:** `docs/security/threat-intel/2026-12-09-artex.md`

## Goal (operator, 2026-12-09)

**Defense against AI-driven attacks, not attacking others:** "the goal is to help prevent AI driven attack not
attacking others". The harness rehearses what an AI attacker (e.g. ARTEX) would try, against systems we own or are
asked to protect, so that our defenses (secret hygiene, small exposure, sandbox, tripwires, alerts) are proven to hold
and keep holding. Success is measured in defense terms: a check fails when a defense is missing, a tripwire stays
silent, or detection is slow.

## What NOT to do

- Never point it at a system we do not own or lack written authorization for; the target allowlist refuses anything else.
- No exploitation beyond what proves a defense gap: no data exfiltration, persistence, or lateral movement, and no
  use of a real credential it finds (a found secret is reported for rotation, never tried).
- No autonomous target discovery outside the allowlist; no general-purpose attack features.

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
