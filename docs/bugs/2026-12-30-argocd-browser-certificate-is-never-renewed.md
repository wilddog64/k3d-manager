# The browser certificate of Argo CD on the hub is expired, and nothing renews it

**Status:** OPEN — captured, not triaged
**Priority:** P2 (raised from P3 on 2026-12-30: the security lead calls it a security finding, and these are never below P2) — a local address only, the public name has its own certificate
**Introduced by:** `82c1d9c8` (v1.43.14) for the Hostinger provider; `bin/cluster-refresh:497` has the same condition
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** spec — since 2026-12-30
**Prior art:** exact slug and identifiers (`18443`, `argocd-browser-https-tls` with "expire"/"renew") searched, docs/bugs/2026-11-06-hostinger-refresh-skips-argocd-keycloak-browser-agents.md read: it brought this code, other cause; similarity search not run

## What happened

Hub, 2026-12-30: `127.0.0.1:18443` shows a certificate of our own Vault for `argocd.shopping-cart.local`, valid from 2026-11-06 to
2026-12-06. It is expired for 24 days. The lifetime is 720 h (`VAULT_PKI_ROLE_TTL`).

A new certificate is made only when the file is missing or empty (`scripts/lib/providers/k3s-hostinger.sh:604`,
`bin/cluster-refresh:497`). No job looks at its age, so each certificate runs out after 30 days and stays.

## Fix options (for triage)

1. Make a new one when less than a third of the lifetime is left (`openssl x509 -checkend`), in both places, and run it on a schedule.
2. Remove the local address, if nobody uses it any more: the public name and later the tailnet do the same.

## Direction (2026-12-30)

Operator, asked if the local address is still used: "I am not sure. shopping-cart apps are for demo purpose. no really activies".
Read on the hub: no connection open at the time of the look; the log of the listener has only its own starts and failed connections (it
does not record visits, so this is no proof). No program in the repository reads the address, except the check of the listener itself.

- **Hub:** take the listener away (`scripts/lib/providers/k3s-hostinger.sh:589-625,672`), with its relay for port 443
  (`bin/install-browser-relays.sh:49`) and the lines in `docs/howto/argocd.md` and `docs/howto/launchd-daemons.md`. The public name stays, later the tailnet.
- **Sandbox:** keeps it, because `bin/cluster-up` names it as the address of Argo CD. `bin/cluster-up` and `bin/cluster-refresh:497`
  make a new certificate also when the old one is close to its end, not only when the file is missing.
- **Live step on the hub, the operator's:** stop the listener, remove the relay (needs the administrator password). Way back: start both again.
