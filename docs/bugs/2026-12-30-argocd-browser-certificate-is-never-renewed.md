# The browser certificate of Argo CD on the hub is expired, and nothing renews it

**Status:** LIVE-VERIFIED — `5028c265`, 2026-12-30 (Luna; verified by Claude: AC-E1 green in Bash 5, 6 of 6 planted mistakes caught; in Bash 3.2 the same 55 tests fail as before, because `vault.sh` needs Bash 4, and the new freshness test is in one of these files); AC-E2 passed on the hub
**Fix commit:** `5028c265`
**Live evidence:** 2026-12-30 · run argocd-local-address-ac-e2 · env hub · scenario AC-E2 · commit 22e79380 · proves fix
**Evidence file:** [`docs/assets/2026-12-30-argocd-local-address-live-ac-e2.txt`](../assets/2026-12-30-argocd-local-address-live-ac-e2.txt)
**Priority:** P2 (raised from P3 on 2026-12-30: the security lead calls it a security finding, and these are never below P2) — a local address only, the public name has its own certificate
**Introduced by:** `82c1d9c8` (v1.43.14) for the Hostinger provider; `bin/cluster-refresh:497` has the same condition
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.1
**Branch:** `k3d-manager-v1.52.1`
**Intent approval words:** "yes" to "Do you approve these two checks, AC-E1 and AC-E2, so that the build can start?" (checks-af6d071cd2)
**Intent approved:** operator, 2026-12-30
**Prior art:** exact slug and identifiers (`18443`, `argocd-browser-https-tls` with "expire"/"renew") searched, docs/bugs/2026-11-06-hostinger-refresh-skips-argocd-keycloak-browser-agents.md read: it brought this code, other cause; similarity search not run

## What happened

Hub, 2026-12-30: `127.0.0.1:18443` shows a certificate of our own Vault for `argocd.shopping-cart.local`, valid from 2026-11-06 to
2026-12-06. It is expired for 24 days. The lifetime is 720 h (`VAULT_PKI_ROLE_TTL`).

A new certificate is made only when the file is missing or empty (`scripts/lib/providers/k3s-hostinger.sh:604`,
`bin/cluster-refresh:497`). No job looks at its age, so each certificate runs out after 30 days and stays.

## Fix options (for triage)

1. Make a new one when less than a third of the lifetime is left (`openssl x509 -checkend`), in both places, and run it on a schedule.
2. Remove the local address, if nobody uses it any more: the public name and later the tailnet do the same.

## Decision

Operator, 2026-12-30: "yes" to "Shall I plan to remove the local Argo CD address on the hub?". Earlier the same day, asked if it is still
used: "I am not sure. shopping-cart apps are for demo purpose. no really activies".

**Correction, found while writing the spec.** The question said that the sandbox keeps its address, and that a step with the administrator
password removes the relay for port 443. Both cannot be: `bin/cluster-up:32` runs only on the hub, so the sandbox uses the same listener
label and the same relay on the same machine. So the relay stays, no password is needed, and the address exists only while a sandbox is up.

## Facts (branch `k3d-manager-v1.52.1`, 2026-12-30)

- Two writers make the listener `com.k3d-manager.browser.argocd-https`: the sandbox (`bin/cluster-up:912-985`, `bin/cluster-refresh:490-505`)
  and each Hostinger refresh (`scripts/lib/providers/k3s-hostinger.sh:585-625`, restart at `:773`). Because of the second one it is always there.
- `bin/cluster-down:338-354` stops the listener and deletes the plist, the wrapper and the certificate of the sandbox.
- `bin/cluster-up:924` leaves all as it is when the address answers. The look uses `curl -k` (`scripts/plugins/argocd.sh:142`), so an expired
  certificate counts as healthy.
- A new certificate alone changes nothing for the running listener: `cluster-up:965` starts it again only when the wrapper or the plist
  changed, and `cluster-refresh` only when it is not loaded. The wrapper names the same files.

## Change

1. **`scripts/lib/providers/k3s-hostinger.sh`:** the refresh does not make, renew or start the Argo CD listener any more: out go its lines in
   `_hostinger_refresh_browser_listener_files` and `_hostinger_refresh_access_layer`, and the locals that only they use. It also does not stop
   or delete one that is there; that one belongs to a sandbox. Keycloak, the frontend, the Argo CD port-forward on 8080 and the tunnel stay as they are.
2. **`scripts/plugins/argocd.sh`:** `_argocd_browser_tls_is_fresh DIR`: true only when certificate and key are there and
   `openssl x509 -checkend 864000` (10 days, a third of 720 h) says yes. A file that cannot be read is not fresh.
3. **`bin/cluster-up:924`:** leaves all as it is only when the address answers **and** the certificate is fresh. After a new certificate
   the listener is started again, also when wrapper and plist did not change.
4. **`bin/cluster-refresh:497`:** makes a new one when it is not fresh, and then starts the listener again. When that fails, the old
   files and the running listener stay, with the warning of today.
5. **Docs:** `docs/howto/argocd.md` and `docs/howto/launchd-daemons.md`: the local address exists only while a sandbox is up; without one use the public name.

Not changed: `bin/install-browser-relays.sh`, `bin/cluster-down`, `/etc/hosts`, the lifetime of the certificate, the public name.

## Contract readers

| What | Writers | Readers |
|---|---|---|
| listener `com.k3d-manager.browser.argocd-https`, port 18443 | `cluster-up`, `cluster-refresh`; **no more** `k3s-hostinger.sh` | relay `com.k3d-manager.relay.argocd-https` (443 to 18443, stays; without a sandbox it has nothing behind it and closes the connection); `cluster-up` waits for it; `cluster-down` removes it |
| certificate in `<state>/k3s-hostinger/argocd-browser-https-tls` | **no more** `k3s-hostinger.sh` | nobody after the change; deleted once by the operator |
| certificate in the state folder of the sandbox | `_argocd_issue_browser_tls_material` | the wrapper, `_acg_trust_vault_ca` in `cluster-up`, `cluster-down` |

## Acceptance

```yaml
must:
  - a Hostinger refresh succeeds without the Argo CD listener, and Keycloak, the frontend, the port-forward on 8080 and the tunnel are started as before
  - cluster-up and cluster-refresh make a new certificate when less than 10 days are left, and the listener is started again after it
  - a certificate with more than 10 days left stays the same file, and the listener is not started again because of it
must_not:
  - a Hostinger refresh writes the plist, the wrapper or a certificate of the Argo CD listener, or asks Vault for one
  - a Hostinger refresh stops, deletes or changes a listener that a sandbox has made
  - an expired certificate counts as healthy in cluster-up
  - a failed renewal in cluster-refresh deletes the old certificate or ends the refresh
evidence:
  - id: AC-E1
    kind: offline
    proves: all must and must_not in Bash 5 and Bash 3.2 where the suite runs there, with real certificates of 5 and 20 days from openssl and stand-ins for launchctl and Vault; each must_not red on the code before the change or with a named planted mistake
    intent: The hub no longer opens the local Argo CD address by itself, and a sandbox never shows you an expired certificate.
  - id: AC-E2
    kind: live
    proves: must 1 and must_not 1 on the hub; the operator removes the listener once and runs one Hostinger refresh
    intent: After you remove the local address on the hub, it stays away, and the public Argo CD page and the other pages still open.
interface:
  - _argocd_browser_tls_is_fresh DIR
```

## Files

`scripts/lib/providers/k3s-hostinger.sh`, `scripts/plugins/argocd.sh`, `bin/cluster-up`, `bin/cluster-refresh`, `docs/howto/argocd.md`,
`docs/howto/launchd-daemons.md`, `scripts/tests/lib/provider_contract.bats`, `scripts/tests/bin/cluster_up.bats`,
`scripts/tests/bin/cluster_refresh.bats`, `scripts/tests/bin/browser_user_listeners.bats`, `scripts/tests/plugins/argocd.bats`

`provider_contract.bats:1036-1160` asserts today that the Hostinger refresh makes the listener. These lines turn into the opposite; the same
checks for Keycloak and the frontend stay.

## Live step on the hub (operator, after the deploy, only when no sandbox is up)

Stop the listener and delete its plist, its wrapper and the folder of the old certificate. No administrator password. Way back: the code before
this change, and a Hostinger refresh. The exact commands come with the deploy.

## What not to do

- No change to the relay script, to `cluster-down` or to the names of labels and files.
- No scheduled job for the renewal: a sandbox lives for hours, and `cluster-refresh` looks at each run.
- No test talks to the real launchd, Vault or a cluster.
