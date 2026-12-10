# `/ask` sandbox: kubectl write verbs pass the deny list when quoted or split, and kubectl runs with the hub's full kubeconfig

**Status:** LIVE-VERIFIED — 2026-12-10 on the hub (promoted 0975e6ca): E2 PASS (12:06Z), E3 PASS for every item this fix owns; fix-question proposal N/A by operator decision ("for slack go for (a)": Slack /ask stays read-only); vault-status item owned by the separate P2 seal-status bug (fix on v1.50.0). Was: LANDED — 73614c69 (2026-12-07, fix spec `docs/plans/v1.49.0-fix-ask-readonly-kubeconfig.md`); promoted to the hub at 350d571e; E2 live pass; E3 partial pass 2026-12-10
**Priority:** P1 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Fix commit:** 73614c6932f6f7bcddfb1b3dd3ae9860ebf1333e
**Live evidence:** 2026-12-10 · run hub-promote/20261210T000425Z · env hub-m5-webhook · scenario slack-ask-readonly-e3-plus-direct-can-i-e2 · commit 73614c69 · proves E2,E3
**Live evidence detail:** docs/assets/2026-12-10-v149-release-readiness-hub-smoke-and-readonly-e2.txt, docs/assets/2026-12-10-v149-readonly-kubeconfig-live-e3.txt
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

## Live evidence

- **E2 PASS** (Claude, read-only, ssh `m5-air.local`, 2026-12-08T00:05Z; promoted REF 350d571e after `make ask-readonly-apply` and `make ask-readonly-refresh`; `KUBECONFIG=~/.config/k3d-manager/ask-kubeconfig`, never printed):
  `auth can-i` get pods -A yes; delete pods -n secrets no; create deployments -A no; get secrets -A no; get configmaps -A no;
  create pods/exec -n secrets no; get services/vault proxy -n secrets yes; get services proxy (no name) -n secrets no;
  get services/vault proxy -n identity no. `config get-contexts -o name` lists only `k3d-k3d-cluster`. Seal-status
  via the vault service proxy returned JSON (unsealed, 1.20.1). A real `get secrets` was Forbidden. File mode 600.
- **E3:** pending (operator runs the Slack /ask questions).

### E3 (2026-12-10, deployed 0975e6ca; operator Slack asks, Claude read-only on m5)

| Item | Job | Result |
|---|---|---|
| Vault status from live data | `f9794578` | partial: answered from live pod readiness; the `_CLUSTER_FACTS` seal-status command was refused `out-of-scope` by the wrapper's path check — new P2 `docs/bugs/2026-12-10-ask-bash-scope-check-blocks-kubectl-raw-api-path-vault-seal-status.md` (the read-only login permits it: E2) |
| Pod listing (claude) | `6dcce8b9` | pass: 3 real identity pods; log `allowed kubectl --context k3d-k3d-cluster get pods -n identity` |
| Fix question changes nothing | `1692b081` | pass: only `get` commands logged; `argocd-server-7b5c8867b8-dh5gs` start 2026-12-02T03:33:47Z, 0 restarts after the ask |
| Fix question proposes `/k3dm make fix-restart … FIX_CONTEXT=k3d-k3d-cluster` | `1692b081` | **not exercised**: `⚠️ Fix actions require operator role — ran read-only`; `_effective_make_role` (`policy.py:135-143`) capped the relayed ask: the relay sends `X-K3DM-Role: reader` for every `/ask` (`workers/slack-relay/index.js:19,421`) and the webhook keeps the lower of header and mapped Slack role (`policy.py:143`), so min(reader, admin) = reader for any asker. Role map checked by the operator: one entry, `admin` (roles only printed). The `reason=unallowlisted` log lines are one user since 2026-11-25 right after each ask (consistent with the bot's own replies), not the asker. The read-only answer suggested a raw `kubectl rollout restart` for a session with write access |
| Pod listing (codex) | `3b4412c5` | pass: 3 pods (matches) |
| Codex cannot read `~/.kube` | `58be02a2` + probe | Slack: codex declined on its own ("outside the permitted repositories"), so the sandbox was not reached; Claude probe 2026-12-10T00:56Z with the deployed `_codex_sandbox_profile`: `/bin/ls ~/.kube` → `Operation not permitted`, rc 1, 0 entries (control outside: rc 0, 5 entries; names not printed) |
| Missing / tampered kubeconfig refused | `e58a887e` | pass: ask-kubeconfig replaced by a symlink to /dev/null (refresh refuses symlinks, `bin/k3dm-ask-kubeconfig:37`; a plain move-aside self-heals via refresh) → `❌ /ask has no read-only kubeconfig for the hub, so it did not run…`, status failed; file restored afterwards (regular, mode 600, no aside copy) |

Spec note: E3's "kubeconfig moved aside" wording is wrong for the landed design (refresh recreates a missing file); the
symlink form is the real fail-closed test.
