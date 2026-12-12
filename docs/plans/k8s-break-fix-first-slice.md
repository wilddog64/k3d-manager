# Kubernetes break-fix practice — first slice (private): three scenarios from real faults

**Status:** STUB — 2026-12-07; enters v1.50.0 at the next `/release-groom` by displacing a not-started plan (candidate:
merge with `v1.50.0-node-tunnel-fault-drill.md`, already a fault drill)
**Filed:** 2026-12-07, by Claude
**Approval:** operator 2026-12-07 — "go for it" to: finish v1.49.0 first (plan 2 is shopping-cart's last feature work),
then freeze shopping-cart (security fixes only) as the realistic workload to break, and make Kubernetes break-fix the
v1.50.0 theme; private first ("we start with private first because I don't think we have capacity to serve more people
now"). Travel planning dropped (operator: too many restrictions to be useful).
**Intent approved:** pending
**Idea:** `docs/ideas.md` row 2026-12-07 (break-fix, private first). Reference: https://leetops.dev (live broken
clusters; XP only when an automated check confirms the fix).

## Goal

Practise real Kubernetes troubleshooting on a throwaway cluster: a script breaks something the way it broke for real,
the operator finds and fixes it with ordinary tools, and a check script says whether the fix really works.

## First slice (scope to confirm at groom)

- **Three scenarios**, each taken from a real `docs/bugs/` fault (candidates: ESO 403 from a wrong Vault role, a sealed
  Vault behind a healthy-looking pod, a stale kubeconfig/context, cloudflared running a deleted binary, a node tunnel
  drop from the fault-drill plan).
- Each scenario is a directory with `inject` (breaks a fresh cluster), `check` (exit 0 only when the symptom is gone
  and the workload is healthy), a short symptom-only brief, and a hidden write-up linking the original bug doc.
- Runs on a **local, disposable k3d cluster** with the frozen shopping-cart as the workload; never on the hub,
  Hostinger or the ACG sandbox.
- One make target per step (`break-fix-new`, `break-fix-check`, `break-fix-reset`); a local score file, no web UI, no
  browser terminal, no multi-user.
- **Guided mode, never the answer (operator 2026-12-11, "yes", from Google's Guided Learning):**
  - *Hint ladder:* each scenario carries `hints` with three tiers written from its bug doc — where to look, the kind
    of fault, the command that shows it. `make break-fix-hint` unlocks the next tier and costs score.
  - *Socratic coach:* a `/break-fix-coach` skill that answers with questions. It is given only the symptom brief, the
    unlocked hints and the operator's commands; the hidden write-up and the original bug doc are kept out of its
    context (a structural guarantee, not a "don't tell" instruction). `break-fix-check` alone decides when it is fixed.
  - Groom decides whether this rides in the first slice or the next.

## Later (not this slice)

Per-session ephemeral clusters (the friend's 256 GB Ubuntu node), a browser terminal, scoring and ranks, weekly
scenarios, and only after real isolation (separate VMs or vclusters, no network path to the hub or Hostinger).

## Open for the full spec

- Which three scenarios; how `check` proves health without false greens (Acceptance: each check red after `inject`,
  green after the reference fix, positive control).
- Whether the Hostinger public demo stays once shopping-cart is frozen.
