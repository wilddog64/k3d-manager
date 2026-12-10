# Incident: hub (m5) ran down its battery and shut down — 2026-12-10

**Status:** RESOLVED — full service restored 2026-12-10T20:03:36Z
**Severity:** hub outage, about 4.5 h dark (lab/dev hub, no external users)
**Detected by:** the operator, by chance ("m5 accidentally unplugged and lost power then shutdown"); no alert fired
**Recovery checks:** Claude, read-only, plus one operator-approved action (`orb start`)

Operator, 2026-12-10: "a true production incident for labtop only, and good way to proof our system recoverbility".

## Timeline (UTC; m5 local is PST, UTC-8)

| Time | Event | Source |
|---|---|---|
| 12-10 00:26 | m5 switches to battery at 80% (unplugged) | `pmset -g log`: `Using Batt(Charge: 80)` 2026-12-09 16:26:42 PST |
| 00:26-15:07 | about 14.7 h on battery; no warning anywhere | — |
| 15:07 | last power-log entry, charge 1%; m5 shuts down | `pmset -g log`: `Using AC(Charge: 1)` 07:07:19 PST, then silence |
| 15:26 | Hostinger `ClusterSecretStore vault-backend` not ready: `vault-bridge:8201 ... lookup-self: EOF` (m5 Vault gone) | store condition `lastTransitionTime` |
| 17:42 | Claude cannot reach `m5-air.local` (thought to be off the home network) | session |
| 19:43:09 | operator plugs m5 in; it boots; operator unlocks FileVault at the console | `kern.boottime` |
| 19:51 | ssh works; k8s API refused; OrbStack `Stopped` | `orb status` |
| ~19:53 | `orb start` (operator go: "yes"); 5 k3d containers restart | `docker ps` |
| ~19:55 | 4/4 nodes Ready; 68 pods Running/Completed; Vault unsealed | kubectl, `vault status` |
| 19:59:42 | Hostinger store Ready again (no action) | store condition |
| 20:03:36 | all 20 Hostinger ExternalSecrets synced; all 31 ArgoCD apps Synced/Healthy | watch loop |

## What recovered by itself

- launchd services: webhook (7443), Cloudflare tunnel, SSH tunnels (API `-L 6443`, Vault `-R 8200:127.0.0.1:18200`),
  all port-forwards.
- k3d cluster containers, once Docker was up (restart policy); nodes Ready; no pod left unready.
- Vault: came back unsealed with no manual unseal.
- ArgoCD: 29/31 apps healthy at once; the 2 Hostinger apps (`ubuntu-hostinger-data-layer`,
  `ubuntu-hostinger-shopping-cart-namespace`) went Healthy once ESO resynced.
- Hostinger ESO: the store revalidated on its own retry about 4 min after Vault's port-forward returned; ExternalSecrets
  resynced within 4 more minutes. Running pods kept their existing secrets throughout (no pod failed).
- Grafana public endpoint 200.

## What needed a human

1. **FileVault unlock at boot** — by design (FileVault on, so no auto-login). Accepted: the one human step.
2. **OrbStack did not start** — `app.start_at_login: false` (OrbStack 2.2.5). Nothing on the hub ran until `orb start`.
   Bug: `docs/bugs/2026-12-10-hub-orbstack-not-started-after-boot.md`.
3. **No one was told** — 14.7 h on battery and 4.5 h dark with no alert: alerting runs on m5 and died with it.
   Bug: `docs/bugs/2026-12-10-hub-no-off-host-liveness-or-power-alert.md`.

## Side findings

- `m5-air.local` did not resolve for several minutes after boot; ssh to the Tailscale name failed host-key
  verification because only `m5-air.local` has a stored key. Claude compared fingerprints (ED25519
  `SHA256:DTT0sY+NWwjTbUurAarRST+IJGcL2biC8MWkYud1XPs`, identical under both names) and connected with
  `HostKeyAlias=m5-air.local`. Tooling that hard-codes `m5-air.local` fails in that window.
- Hostinger API reads timed out twice at 20:00Z (body read), then succeeded; transient, watched, not filed.
- `hub-promote-status`: `deploy/hub` = `0975e6ca` (v1.49.0) before and after; nothing to re-promote.

## Recovery proof

Read-only commands, outputs in this session: `orb status`, `docker ps -a`, `kubectl get nodes/pods/applications`,
`vault status -format=json` (sealed false), `kubectl --context ubuntu-hostinger get clustersecretstore,externalsecrets`,
ESO controller log (`lookup-self: EOF`, tokens redacted), `launchctl list`, `pmset -g log`, `sysctl kern.boottime`,
Grafana `/api/health` 200.

## Follow-ups

- [x] OrbStack starts after login on m5: `app.start_at_login: true` set 2026-12-10 (proof at next restart).
- [ ] Off-host liveness and power alert (bug above).
- [ ] Add a cold-boot item to the DR drill: power-cycle m5, time unlock → serving, assert no other manual step.
- [ ] Optional: a stored host key for the Tailscale name, so the fallback path needs no alias.
