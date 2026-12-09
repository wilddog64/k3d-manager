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

## Delivery and interface (operator approved 2026-12-09)

- **Headless, CLI first, no listening port.** Runs on a schedule in the m2 VM-style runner (untrusted tools never on
  a laptop). Outputs: exit code + JSON results (source of truth); Grafana panel via pushgateway (pass rate, time to
  detect); Slack alert on a newly failing check; a static HTML/PDF report per run (customer deliverable). No native app:
  shipping it would put attack tooling outside our control. A security tool with a public UI is itself a target
  (ARTEX's panel answers `/api/health` with `"service": "artex"`).
- **Customer portal (only when self-service is offered):** request-and-report, not a scan console — behind
  authentication (Cloudflare Access or Tailscale), shows only the customer's verified targets and reports, can only
  queue a job; the runner enforces every limit.

## Customer engagements

Firm rule: a customer can request a run, and inside an approved scope trigger one, but never gets the tool and never
names a target whose ownership we have not verified.

1. **Managed ("help me"):** request → **ownership verification** per target (DNS TXT `k3dm-verify=<token>` or a
   `/.well-known/` file; read-only role for cloud accounts) → signed rules of engagement (targets, checks, time window,
   contacts, emergency stop) → run from our infrastructure inside the window → report.
2. **Self-service ("I start it"):** same verification and signed rules; the portal lists only verified targets and
   pre-approved check profiles; "Run now" queues a job; limits: runs per day, inside the signed window only,
   rate-limited scanning, kill switch for both sides; every run logged (who, targets, profile).
3. **Not offered:** shipping the scanner to run on customer machines. Only on real demand: a read-only agent inside the
   customer network that pulls approved jobs from us, never accepts targets locally, and stops when it cannot reach us.

Why verification matters most: without it, self-service lets anyone point our infrastructure at a third party's
systems, making us the attacker and liable.

## Trigger

`docs/plans/security-honeytoken-credentials.md` and `docs/plans/security-guard-audit-and-change-alerts.md` landed
(nothing to measure without tripwires). Complements the external pentest trial row in `docs/ideas.md`.
