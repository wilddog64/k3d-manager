# How-To: Keycloak

Keycloak provides identity federation for the infra cluster — SSO for Jenkins, ArgoCD, and other services. k3d-manager deploys Keycloak and can connect it to the OpenLDAP or Active Directory directory service.

## Prerequisites

- Infra cluster running (`deploy_cluster`)
- LDAP/AD deployed (`deploy_ldap` or `deploy_ad`) if using directory federation

## Deploy Keycloak

```bash
./scripts/k3d-manager deploy_keycloak --confirm
```

Installs Keycloak via Helm into the `identity` namespace (`KEYCLOAK_NAMESPACE`). Admin credentials are stored in Vault.

## Smoke Test

```bash
./scripts/k3d-manager test_keycloak
```

Verifies the Keycloak pod is healthy and the admin API responds.

## Common Operations

```bash
# Access Keycloak admin UI (port-forward)
kubectl port-forward svc/keycloak -n identity 8443:443
# then open https://localhost:8443/auth/admin

# Get admin password from Vault
vault kv get secret/keycloak/admin
```

For live troubleshooting, use the shared identity helpers:

```bash
bin/keycloak-logs
bin/ldap-search --filter '(mail=admin@shopping-cart.local)' mail uid cn sn givenName
bin/vault-exec -- vault status
```

## LDAP Federation

To connect Keycloak to the OpenLDAP instance deployed by `deploy_ldap`:

1. Open the admin UI → User Federation → Add provider → LDAP
2. Connection URL: `ldap://openldap.identity.svc.cluster.local:389`
3. Bind DN and credentials: retrieve from Vault (`secret/ldap/openldap-admin`)
4. User DN: `ou=users,dc=home,dc=org` (adjust to your `LDAP_BASE_DN`)

## Notes

- Keycloak uses `AD_TLS_CONFIG=TRUST_ALL_CERTIFICATES` in dev — never use in production
- Admin credentials are managed via Vault/ESO — do not hardcode in manifests
