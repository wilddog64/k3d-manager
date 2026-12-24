# /ask wrapper scope check is bypassed by backslash, brace and split-dot spellings of a path

**Status:** LANDED — `49bece1c`, 2026-12-20: path words are read the way bash reads them; compared with bash 3.2 and 5.3 on 36,000 random commands, 0 holes; live check after the next hub promote
**Priority:** P2 (security; defence in depth: the OS sandbox still denies reads under HOME and writes outside the kube cache, and RBAC still bounds API calls)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Path-filter bypass in defense-in-depth layer; macOS sandbox and RBAC still enforce the actual security boundary."
**Introduced by:** pre-existing (the token scope check from cc88386c, v1.42.0, `bin/k3dm-ask-bash:289-311`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** live check — since 2026-12-20
**Prior art:** `docs/bugs/2026-10-08-ask-bash-shell-string-bypasses-path-scope.md` (manual) — same check, earlier bypass (paths inside `-c` strings), fixed `b2c45ae3`; `make find-similar-docs` not run (embeddings credential unavailable in this session)
**Category:** security, OWASP A01; zero-trust track

## Symptom (Fable blind review of `docs/plans/fix-ask-bash-raw-seal-status-path.md`, 2026-12-10, m4, `/bin/bash` 3.2.57)

On the unchanged wrapper (`9b101504`, same file as the promoted `0975e6ca`), scratch HOME, stub `kubectl`,
`K3DM_ASK_OS_SANDBOX=0`, each of these exits 0 and the program receives a path the scope check should have refused:

| Command | What the program received |
|---|---|
| `ls \/etc/hosts` | lists `/etc/hosts` |
| `kubectl get --raw \/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health` | `--raw /api/…/sys/health` |
| `kubectl get --raw {/api/v1/namespaces/secrets/secrets,}` | `--raw /api/v1/namespaces/secrets/secrets` |
| `kubectl get --raw /tmp/.''./api/v1/nodes` | `--raw /tmp/../api/v1/nodes` |

## Cause

The scope loop (`bin/k3dm-ask-bash:289-311`) checks only words that start with `/` and words that match
`(^|/)\.\.(/|$)` after turning `;|&()<>"'=` into spaces. Bash removes the backslash, expands the brace and joins the
quoted pieces afterwards, so the word it runs is not the word that was checked. The comment at `:181-183` already
calls the text checks "a first filter … not the boundary"; this bug records the concrete gaps.

## Impact

- Files: bounded by the Darwin OS sandbox profile (`file-read*` denied under HOME except the allowed roots; writes only to
  the kube cache and a few temp paths). Paths outside HOME such as `/etc/hosts` are readable by design.
- API: bounded by the read-only kubeconfig's RBAC (no Secrets, no ConfigMaps, no writes; Vault proxy GET only, no Vault
  token). On a Linux host with `K3DM_ASK_OS_SANDBOX=0` or no sandbox, the text check is the only file guard.

## Fix direction (for a spec)

Refuse, in the scope check, any word containing a backslash, a `{`…`,`…`}` brace group, or quote characters inside a
path-like word (`/` present), before the existing checks; tests for the four rows above plus positive controls.
