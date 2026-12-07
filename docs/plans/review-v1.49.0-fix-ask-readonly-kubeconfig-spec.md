# Blind review brief — v1.49.0 P1 fix (/ask read-only kubeconfig, hub only)

**Status:** REVIEW BRIEF round 1 — 2026-12-07 (spec rev 1) · reviewer: Neon high (blind; security control)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "Read-only kubeconfig (Recommended)" and "Hub only (Recommended)" (covers writing and blind-reviewing this spec; its own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-fix-ask-readonly-kubeconfig.md` (the spec under review); `docs/bugs/2026-12-07-ask-bash-kubectl-write-deny-bypassed-by-quoting-no-readonly-credential.md`; bin/k3dm-ask-bash; scripts/lib/webhook/agent.py; scripts/lib/webhook/vault_status.py; scripts/plugins/hub_data.sh (:190 create token precedent); scripts/tests/bin/ask_bash_scope.bats; scripts/tests/bin/test_webhook_ask_claude_argv.py; docs/plans/v1.49.0-fix-ask-claude-stale-context-a-agent.md and -b-wrapper.md (dispatched after this one); `docs/process/rules.md` | read only |

## Questions

1. Is the ClusterRole truly read-only and minimal? Any listed resource that exposes secret material (e.g. pods/log with env dumps, CRDs that carry credentials, events), any escalation path (impersonate, bind, escalate, token, proxy subresources)? Is the services/proxy Role correctly scoped (resourceNames forms for a service proxy)?
2. Can /ask still reach the full kubeconfig in read mode by any route: KUBECONFIG override by the model, `--kubeconfig` flag, `~/.kube` paths still readable through the profile, the `~/.kube/cache` grant, env inherited from the webhook, `argocd`/`helm` reading `~/.kube/config`?
3. Fail closed: if the file is missing, stale, or the refresh fails, does every path refuse rather than fall back? Is refresh-from-the-webhook safe (concurrency, partial writes, token never in argv/logs, mode 0600, atomic replace)?
4. Fix mode keeps the full kubeconfig (open question 1): is that a gap the spec must close or clearly bound?
5. Are N1–N7 each red on pre-fix or tied to a named non-equivalent mutant; are tests named; does ## Files include every existing test that must change (ask_bash_scope.bats, test_webhook_ask_claude_argv.py, and the a/b child fixtures)?

Also check generally: file:line citations accurate at HEAD; contract readers complete by grep (every reader of ~/.kube, KUBECONFIG, the profile, vault_status).

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
