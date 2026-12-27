# `find-similar-docs` retrieval is unavailable on m4: the hub context it needs no longer exists there

**Status:** LANDED — `4c242d44`, v1.51.2 batch 8b/10, checked offline by Claude 2026-12-26; was: OPEN — reopened 2026-12-13: the dispatcher's own lookup works from m4, but `make find-similar-docs`, the command the dedup rule names, still fails there
**Priority:** P2
**Classified:** P2 by Neon (gemini-4-neon-medium), 2026-12-06
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** unknown (the hub cluster moved to m5; m4's kubeconfig kept only `ubuntu-hostinger` and `ubuntu-k3s`)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Decision (operator, 2026-12-05):** "go with your recommendation" — option 1, route m4 lookups through the hub webhook's find-similar-docs job; no kube access added to m4. Enabling work for v1.49.0 plan 3 (child spec).
**Transport (operator, 2026-12-05):** a third forward in `scripts/etc/machine/hub-push-forwards.list` (m5 webhook `127.0.0.1:7443`, which binds loopback only) plus a client using m4's existing `k3dm-webhook-token-reader`; the plan 3 dispatcher waits about 30 s for it.
**Prior art:** `make find-similar-docs` itself unavailable on m4 (this bug); exact-slug glob `docs/bugs/*similar*` / `*vector*`: 14 neighbours read by name (index refresh, metrics cluster, Slack parsing, k option, Keychain hint, link rendering) — none covers the missing context; `docs/bugs/2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob.md` noted the symptom in passing

## What happened

Read-only, 2026-12-05 (Claude):

- **m4** (`k3d-manager-v1.49.0`): `make find-similar-docs Q="cosign signature gate off in deployed cronjob"` →
  `retrieval unavailable — vector store error: error: context "k3d-k3d-cluster" does not exist`, then the
  exact-slug fallback notice. `kubectl config get-contexts -o name` on m4: `ubuntu-hostinger`, `ubuntu-k3s`.
- **m5** (hub, `k3d-manager-v1.48.0` checkout): the same query returns ranked results (top 0.748,
  `docs/bugs/2026-08-30-kyverno-verify-401-private-ghcr.md`). The vector store is healthy.
- `scripts/lib/hermes/prior_art.py:59,68` default both `K3DM_VAULT_CONTEXT` and `K3DM_VECTORDB_CONTEXT` to
  `k3d-k3d-cluster` and read the store's credentials through `kubectl --context` (`:323,:360`).

Agents filing bugs from m4 sessions (this one included) have been recording `Prior art: ... not run` or relying on
the slug glob alone; the fallback message makes it look deliberate.

## Fix options (for triage)

1. Route m4 lookups through the hub's existing webhook job for `find-similar-docs` (no kube access added to m4).
2. Run the lookup over ssh on m5 from the client.
3. Give m4 a read-only kube context for the hub. Least preferred: widens m4's cluster access.

Enabling work for `docs/plans/v1.49.0-dispatch-prior-art-usage.md` (its D1 depends on a working lookup from the
dispatch host).

**Fix commit:** ac78c5cb (A0c lookup client, landed head; transport A0b `f6e8b100`)
**Live evidence:** 2026-12-06 · run operator-m4-prior-art-client · env m4-m5 · scenario m4-lookup-through-webhook-forward · commit ac78c5cb · proves E2
Details: plan 3 A0c live check — from m4, `scripts/lib/prior_art_client.py` returned `state: ok` with 5 results through the 19443 forward (hub job 54835933, quiet).

## Recurrence — 2026-12-13 (Claude, m4)

- `make find-similar-docs Q="one slack thread per hermes incident"` → `retrieval unavailable — vector store error: error:
  context "k3d-k3d-cluster" does not exist`. `Makefile:1754` runs `scripts/find-similar-docs.py`, which reads the store
  through the kube context.
- Same Mac, same query: `python3 scripts/lib/prior_art_client.py "<symptom>"` → `"state": "ok"` with ranked results.
  Only `bin/k3dm-codex-dispatch:126` calls it.
- Cost: of 431 bug docs dated 2026-11-08 or later, 328 say the similarity pass was not run or not reachable
  (86 of them in December).
- Why the close was wrong: the live evidence covered the new client, not the command in the symptom.

Fix: `make find-similar-docs` uses the client when the hub context is absent, with the same output and exit codes.
Acceptance must run the make target itself on m4. Workaround until then: call the client directly.
