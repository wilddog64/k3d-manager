# `/ask` sandbox: kubectl write verbs pass the deny list when quoted or split, and kubectl runs with the hub's full kubeconfig

**Status:** OPEN — captured, not triaged
**Priority:** P1 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-07
**Classified:** P1 by Neon, 2026-12-07 (agrees with Claude; P0 only if untrusted input routinely reaches /ask with admin access to sensitive clusters)
**Prior art:** docs/bugs/2026-11-09-ask-bash-respelled-interpreter-name-bypasses-deny.md (read) — same class (text deny list vs shell quoting) for interpreter names, fixed there by an OS-level check; kubectl verbs were not covered. Also docs/bugs/2026-10-08-ask-bash-shell-string-bypasses-path-scope.md (read, different root cause).

## What happened

Found by the Neon high blind review of `docs/plans/v1.49.0-fix-ask-claude-stale-context-b-wrapper.md` (round 1,
2026-12-07) and confirmed offline by the spec drafter against a scratch copy of `bin/k3dm-ask-bash` (bash 5 and
`/bin/bash` 3.2, m4, 2026-12-07; no cluster contacted). These read-mode commands are not refused by the current wrapper:

- split-word quoting: `kubectl d''elete pod x`
- a newline between `kubectl` and the verb
- extra whitespace: `kubectl rollout  restart deploy/x`
- `kubectl auth can-i -n x --list`

`bin/k3dm-ask-bash` greps the raw command text (`:41` fix mode, `:62` read mode); bash removes the quotes afterwards, so
the program actually runs `kubectl delete pod x`.

There is no second layer for kubectl:

- the macOS sandbox profile grants read of `~/.kube` (`bin/k3dm-ask-bash:234`, `_KUBE`) and kubectl needs network to
  reach the API server, so the sandbox does not stop an API write;
- no read-only kubeconfig, ServiceAccount or RBAC role for `/ask` exists (grep of `scripts/lib/webhook/agent.py`,
  `bin/k3dm-ask-bash`, `scripts/etc` for KUBECONFIG / ask role: no hits), so kubectl uses the hub user's default context.

Not exploited and not tested against a cluster. Reaching it needs the `/ask` model to emit an obfuscated write, e.g. under
prompt injection from content it reads (job output, docs, thread text).

## Blast radius (Claude, read-only, m5, 2026-12-07)

`kubectl config get-contexts -o name` on the hub user: `k3d-k3d-cluster` (current, the hub), `ubuntu-hostinger`
(public demo), `ubuntu-k3s` (ACG sandbox). A bypassed write could therefore reach the public Hostinger demo as well as
the hub. Credential privilege per context not inspected (no credential read). `/ask` is invoked from the operator's
Slack; untrusted text reaches the model via job output, docs and thread text. Kept at P1: not exploited, operator-only
trigger, no workaround short of disabling `/ask`.

## Fix options (for triage)

1. **Read-only credential (recommended):** give `/ask` its own kubeconfig bound to a `view`-style Role/ClusterRole with
   no `secrets` read, set `KUBECONFIG` in the sandbox env, and drop `~/.kube` from the profile. The deny list becomes
   defence in depth instead of the only barrier.
2. Normalise the command before matching (strip quotes/backslashes, collapse whitespace and newlines) — still a text
   filter; 2026-11-09 showed this class keeps finding new spellings.
3. Both.

Related open spec: the wrapper child keeps the kubectl regexes byte-identical (only `--show-labels` is exempted), so it
neither fixes nor worsens this.
