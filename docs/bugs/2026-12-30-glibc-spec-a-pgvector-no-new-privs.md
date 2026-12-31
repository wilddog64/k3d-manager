# Spec A — the vectordb (pgvector) pod gets no_new_privs

**Status:** LIVE-VERIFIED — 2026-12-31: the pod on the hub runs with `NoNewPrivs: 1`, is ready and answers a query (`48cbc565`; independently verified by the security lead before)
**Priority:** P2
**Introduced by:** pre-existing — the vectordb StatefulSet never set a container securityContext.
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Fix commit:** 48cbc5655cb654949a2a76fe0a4f49880752c040
**Live evidence:** 2026-12-31 · run pgvector-no-new-privs-e2-20261231 · env hub-m5 · scenario pod-restarts-with-no-new-privs-and-serves · commit 48cbc5655cb654949a2a76fe0a4f49880752c040 · proves fix
**Evidence file:** [`docs/assets/2026-12-31-pgvector-no-new-privs-live-e2.txt`](../assets/2026-12-31-pgvector-no-new-privs-live-e2.txt)
**Prior art:** the finding doc `2026-12-30-glibc-cve-2026-136270-privesc-no-no-new-privs.md` (same day) — this is its Spec A.
**Intent approval words:** "yes" to "Do you approve these two checks, E1 and E2, so that Luna can build the protection for the document search database?" (checks-8b42572f11)
**Intent approved:** operator, 2026-12-30
**Proof before the build:** the pinned image starts with `no_new_privs` on an empty and on a filled volume, and a setuid program stays without root; without it, root: [`docs/assets/2026-12-30-pgvector-no-new-privs-try.txt`](../assets/2026-12-30-pgvector-no-new-privs-try.txt)

## What
The vectordb pod (`scripts/etc/argocd/vectordb/statefulset.yaml`) runs with no container `securityContext`, so Kubernetes leaves privilege escalation allowed (the default). That is the one open leg of the glibc local-privesc class for this image. Setting `allowPrivilegeEscalation: false` puts `no_new_privs` on the container, which stops a setuid program from raising privileges — so the escalation route is closed even while the image's glibc is still the old one. `seccompProfile: RuntimeDefault` is added with it (safe for Postgres; it does not block the first-boot chown).

Out of scope here, deferred to a tested follow-up: `capabilities: drop: [ALL]`. Dropping all capabilities removes `CAP_CHOWN`, which the Postgres entrypoint needs to chown PGDATA on a fresh volume; it must be proven on an empty-PVC first start (optionally with `fsGroup`) before it lands, and it is not needed to close this CVE.

## Fix
In `scripts/etc/argocd/vectordb/statefulset.yaml`, on the `postgres` container (the one container of the pod), add:

```yaml
          securityContext:
            allowPrivilegeEscalation: false
            seccompProfile:
              type: RuntimeDefault
```

No other field changes. The pod still starts as its default user and the entrypoint still drops to the postgres user (dropping privileges is allowed under `no_new_privs`; only gaining them is blocked).

## Acceptance

```yaml
must:
  - id: A1
    text: The vectordb postgres container sets securityContext.allowPrivilegeEscalation to false.
  - id: A2
    text: The vectordb postgres container sets securityContext.seccompProfile.type to RuntimeDefault.
  - id: A3
    text: A BATS test in argocd_vectordb.bats asserts A1 and A2 on the manifest.
must_not:
  - id: N1
    text: The vectordb postgres container allows privilege escalation (allowPrivilegeEscalation absent or true).
    note: Red on pre-fix — the field is absent today, so Kubernetes defaults it to allowed.
  - id: N2
    text: The change sets privileged true, allowPrivilegeEscalation true, adds a Linux capability, or changes the run user in a way that stops first boot.
  - id: N3
    text: The change touches any file other than statefulset.yaml and argocd_vectordb.bats.
evidence:
  - id: E1
    proves: A1, A2, A3, N1
    offline: true
    run: bats scripts/tests/plugins/argocd_vectordb.bats
    control: On pre-fix statefulset.yaml the new assertion is red (allowPrivilegeEscalation is absent).
    intent: Prove the vectordb pod template blocks privilege escalation, and that the test has teeth on the unfixed manifest.
  - id: E2
    proves: A1, N2 (first boot)
    live: true
    by: operator
    run: >
      After the hub applies the change and the pod restarts:
      kubectl get pod -n vectordb vectordb-0 -o jsonpath on the container securityContext shows allowPrivilegeEscalation false;
      kubectl exec shows /proc/1/status NoNewPrivs 1;
      the pod is Ready and answers a trivial SQL query.
    intent: Prove the live pod carries no_new_privs and the database still starts and serves.
interface:
  - scripts/etc/argocd/vectordb/statefulset.yaml  # pod template securityContext (new)
  - scripts/tests/plugins/argocd_vectordb.bats     # contract assertion (new test)
```

## Contract readers
- `scripts/etc/argocd/vectordb/statefulset.yaml` — **writer:** this spec. **readers:** the vectordb ApplicationSet `scripts/etc/argocd/applicationsets/vectordb.yaml` (ArgoCD syncs the StatefulSet to the hub, which applies the new field); `scripts/tests/plugins/argocd_vectordb.bats` (asserts it). No shared ref, Keychain item, webhook, port, env var or path changes — a new securityContext field only.

## Files
| File | Change |
|---|---|
| `scripts/etc/argocd/vectordb/statefulset.yaml` | add `securityContext` (allowPrivilegeEscalation:false, seccompProfile RuntimeDefault) on the postgres container |
| `scripts/tests/plugins/argocd_vectordb.bats` | new `@test` asserting A1+A2 present and privileged/allowPrivilegeEscalation:true absent |

## Operator-facing intents (for approval before dispatch)
- E1 intent: prove the vectordb pod template blocks privilege escalation, with a test that is red on the unfixed manifest.
- E2 intent (live, operator): prove the running pod has no_new_privs and the database still starts and serves.

The live restart on the hub is the operator's. The capability-drop follow-up is separate and tested on an empty PVC first.
