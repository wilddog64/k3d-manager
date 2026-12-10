# Security track — honeytoken credentials: a tripwire for automated (AI-agent) attackers

**Status:** STUB — 2026-12-09; security track (zero-trust step 6), no release slot; target: ships with v1.50.0
**Filed:** 2026-12-09, by Claude
**Approval:** operator 2026-12-09 — "if we consider this is a high security issue we may want this to be consider go
with next release" (after discussing an autonomous AI pentest agent: planner + knowledge graph + parallel shell workers)
**Intent approved:** pending (spec not written)
**Track:** `docs/security/zero-trust.md` step 6 (Detection and response); complements
`docs/plans/v1.54.0-ai-attack-surface-security-boundary-hardening.md` (authorization and edge detection, no decoys)

**Also a design input for:** `docs/plans/tw-stock-business-repo-bootstrap.md` (Security architecture), operator
2026-12-09 — the real-time stock app for the friend, if the contract is signed, adopts this design from day one.

## Why

An automated attacker grows its knowledge graph by harvesting every credential it finds and trying it at once; that
is how it moves from the entry host to the database and beyond. A credential nothing legitimate ever uses turns that
habit into a near-zero-false-positive alarm the moment it is tried. It also covers our own agents: an injected `/ask`
or dispatch worker that goes looking for secrets trips the same wire.

## First slice (proposal)

1. **Decoy Vault token:** a real token whose policy grants nothing, with metadata marking it as a canary; any use is
   denied by Vault and detected through the Vault audit device (check whether one is enabled on the hub first).
2. **Decoy kubeconfig:** a ServiceAccount with no RBAC in its own namespace; any request is a 403 by design; detection
   needs the k3s API audit log (zero-trust step 6 groundwork) or another per-identity signal.
3. **Placement:** where an injected agent or an intruder on the hub would look (decoy files under the operator's
   home on m5, never in this public repo, never in a real config path an operator tool reads).
4. **Alert:** a dedicated Alertmanager route to Slack, high priority, one alert per use with the source identity.
5. **Proof:** a live drill that uses each decoy once and shows the alert within a stated time; a positive control that
   normal agent work raises nothing.

## Placement informed by ARTEX (2026-12-09, `docs/security/threat-intel/2026-12-09-artex.md`)

ARTEX workers improvise with git, curl, web search and grep, and validate a token with one call (e.g.
`api.github.com/user`). Decoys should sit where that loop looks: a decoy GitHub token and a decoy cloud key in
places a clone-and-grep would hit (format-valid, zero-permission or canary-service backed), a decoy Vault token in a
decoy env file on the hub, and a decoy kubeconfig context. Any decoy in a **public** repo must be agreed with the
operator first (GitHub push protection will flag a format-valid token; canary services handle that).

## Open questions (for the spec)

- Which signal detects decoy use with the least new machinery (Vault audit device vs Vault metrics; k3s audit log)?
- Do we add an external-service decoy (a cloud key or GitHub token format)? Outside the trust boundary today: operator
  decision.
- Where may decoys live so no legitimate tool, backup or `make` target ever reads them (no false alarms)?
- Rotation and inventory: decoys belong in the trust inventory (step 1) as decoys, so they are never revoked as dormant.
