# /ask cannot read Vault seal status: the wrapper's path-scope check treats `kubectl get --raw /api/...` as a file path

**Status:** VERIFIED (offline, Claude, m4, 2026-12-20: tests R1-R5 of `scripts/tests/bin/ask_bash_scope.bats` pass on `k3d-manager-v1.52.0`; fixed by `docs/plans/fix-ask-bash-raw-seal-status-path.md`)
**Fix commit:** `495308fd` (released in v1.50.0 as `decd29f0`)
**Priority:** P2 (degraded with a workaround: /ask infers seal state from vault-0 readiness, but cannot report seal details, key threshold or progress)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Blocks documented Vault seal-status command in `/ask`; workaround is inferring state from pod readiness."
**Introduced by:** 73614c69 (P1 read-only kubeconfig: added the seal-status command to `_CLUSTER_FACTS`, `scripts/lib/webhook/agent.py:56`) on top of the token scope check from cc88386c (v1.42.0, `bin/k3dm-ask-bash:289-310`)
**Should have been caught by:** offline test (no test runs the `_CLUSTER_FACTS` seal-status command through `bin/k3dm-ask-bash`; `test_webhook_ask_context.py:197` only checks the text is present)
**Introducing change reviewed:** yes (Neon)
**Waiting on:** live check — since 2026-12-20 (an /ask about Vault status on the hub answers from seal-status)
**Prior art:** none above threshold (exact-slug glob over docs/bugs and docs/issues; find-similar-docs not run: embeddings credential unavailable in this session, Keychain rc 36)

## Symptom (Claude, read-only on m5-air.local, 2026-12-10)

Operator Slack `/ask what's the valut status on the hub`, job `f9794578` (deployed `0975e6ca`): the answer said Vault is
"running, and almost certainly unsealed" from the pod's readiness probe, and that the direct `sys/seal-status` call "was
blocked by the /ask permission hook as out of scope". The job's `ask-commands.log`:

```
out-of-scope  -c kubectl --context k3d-k3d-cluster get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status; echo; kubectl --context k3d-k3d-clust…
allowed       -c kubectl --context k3d-k3d-cluster get pod vault-0 -n secrets -o wide
allowed       -c kubectl --context k3d-k3d-cluster get pod vault-0 -n secrets -o jsonpath={.spec.containers[0].readinessProbe}
```

The read-only kubeconfig itself permits it: E2 of the P1 fix (2026-12-07, run directly with the ask kubeconfig, not
through the wrapper) returned seal-status JSON, and the `ask-vault-seal-status` Role grants exactly that proxy path.

## Cause (read from the deployed code)

`bin/k3dm-ask-bash:289-310` splits the command into words and treats every word starting with `/` as a filesystem path:
it canonicalises it and refuses it unless it lies under an allowed directory (repo, shopping-cart root, kube cache …).
`/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status` is an API path, not a file, so `_deny_scope`
fires (`:308`) and records `out-of-scope`. The agent prompt (`_CLUSTER_FACTS`, `agent.py:56`) tells every /ask agent to use
exactly this command, so the documented way to read Vault status can never run.

## Red command (offline, no cluster needed)

Run the wrapper on the `_CLUSTER_FACTS` command with a scratch HOME and ask kubeconfig fixture (as the existing
`scripts/tests/bin/ask_bash_scope.bats` setup does) and a stub kubectl that prints `{"sealed":false}`: today it exits 1
with `❌ Out of scope` and logs `out-of-scope`; fixed, it prints the stub output and logs `allowed`.

## Fix direction (for the spec; security track: least privilege, no widening)

- Exempt only the argument of `kubectl … get --raw` when it matches the exact read-only proxy path the Role allows
  (`/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status`), or more generally an `--raw` value that
  starts with `/api/` or `/apis/` **and** contains no `..`, `//`, `~` or shell metacharacters, and only in the kubectl
  command position. RBAC still decides what the API returns; the wrapper keeps refusing real file paths.
- Tests: positive (seal-status allowed), negatives (`--raw /etc/passwd`, `--raw /api/../../etc`, `cat /api/x`,
  `kubectl get --raw /api/v1/namespaces/secrets/secrets`, which RBAC refuses but the wrapper may pass, documented).

## Found alongside (not this bug)

The same Slack session showed `⚠️ Fix actions require operator role — ran read-only` for the operator's fix question.
Cause: the Slack relay sends `X-K3DM-Role: reader` for every `/ask` (`workers/slack-relay/index.js:19`) and
`_effective_make_role` (`scripts/lib/webhook/policy.py:135-143`) keeps the lower of that and the mapped Slack role, so
fix mode cannot be reached from Slack by anyone. Recorded on the P1 read-only bug as an operator decision (by design or
gap), not a defect of this one.
