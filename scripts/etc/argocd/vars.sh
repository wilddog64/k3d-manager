# Argo CD configuration variables

# Namespace and Helm configuration
export ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-cicd}"
export ARGOCD_HELM_RELEASE="argocd"
export ARGOCD_HELM_REPO_NAME="argo"
export ARGOCD_HELM_REPO_URL="https://argoproj.github.io/argo-helm"
export ARGOCD_HELM_CHART_REF="argo/argo-cd"
export ARGOCD_HELM_CHART_VERSION="10.10.5"  # pinned; bump via docs/howto/hub-argocd-upgrade.md
export ARGOCD_IMAGE_TAG="${ARGOCD_IMAGE_TAG-v3.5.13}"  # security override; empty uses the chart's appVersion
export ARGOCD_UPGRADE_SETTLE_SECONDS="${ARGOCD_UPGRADE_SETTLE_SECONDS:-600}"

# Deployment Feature Flags
export ARGOCD_LDAP_ENABLED="${ARGOCD_LDAP_ENABLED:-0}"    # 0 = disabled by default, use --enable-ldap to deploy
export ARGOCD_VAULT_ENABLED="${ARGOCD_VAULT_ENABLED:-0}"  # 0 = disabled by default, use --enable-vault to deploy

# Istio ingress configuration
export ARGOCD_VIRTUALSERVICE_HOST="${ARGOCD_VIRTUALSERVICE_HOST:-argocd.shopping-cart.local}"
# Canonical browser/OIDC origin; the internal Istio routing host may differ.
export ARGOCD_PUBLIC_URL="${ARGOCD_PUBLIC_URL:-https://argocd.3ai-talk.org}"
export ARGOCD_VIRTUALSERVICE_GATEWAY="${ARGOCD_VIRTUALSERVICE_GATEWAY:-istio-system/default-gateway}"

# LDAP/Dex configuration (for LDAP authentication)
export ARGOCD_LDAP_HOST="${ARGOCD_LDAP_HOST:-openldap.identity.svc.cluster.local}"
export ARGOCD_LDAP_PORT="${ARGOCD_LDAP_PORT:-389}"
export ARGOCD_LDAP_BASE_DN="${ARGOCD_LDAP_BASE_DN:-dc=home,dc=org}"
export ARGOCD_LDAP_BIND_DN="${ARGOCD_LDAP_BIND_DN:-cn=ldap-admin,dc=home,dc=org}"
export ARGOCD_LDAP_USER_SEARCH_BASE="${ARGOCD_LDAP_USER_SEARCH_BASE:-ou=users}"
export ARGOCD_LDAP_USER_SEARCH_FILTER="${ARGOCD_LDAP_USER_SEARCH_FILTER:-'(cn={0})'}"
export ARGOCD_LDAP_GROUP_SEARCH_BASE="${ARGOCD_LDAP_GROUP_SEARCH_BASE:-ou=groups}"
export ARGOCD_LDAP_GROUP_SEARCH_FILTER="${ARGOCD_LDAP_GROUP_SEARCH_FILTER:-'(|(memberUid={1})(member={0})(uniqueMember={0}))'}"

# Vault/ESO integration for admin credentials
export ARGOCD_ESO_SERVICE_ACCOUNT="${ARGOCD_ESO_SERVICE_ACCOUNT:-eso-argocd-sa}"
export ARGOCD_ESO_SECRETSTORE="${ARGOCD_ESO_SECRETSTORE:-vault-kv-store}"
export ARGOCD_ESO_ROLE="${ARGOCD_ESO_ROLE:-eso-argocd-admin}"
export ARGOCD_ESO_API_VERSION="${ARGOCD_ESO_API_VERSION:-external-secrets.io/v1}"
export ARGOCD_VAULT_KV_MOUNT="${ARGOCD_VAULT_KV_MOUNT:-secret}"
export ARGOCD_ADMIN_SECRET_NAME="${ARGOCD_ADMIN_SECRET_NAME:-argocd-admin-secret}"
export ARGOCD_ADMIN_VAULT_PATH="${ARGOCD_ADMIN_VAULT_PATH:-argocd/admin}"
export ARGOCD_ADMIN_PASSWORD_KEY="${ARGOCD_ADMIN_PASSWORD_KEY:-password}"
export ARGOCD_VAULT_POLICY_PREFIX="${ARGOCD_VAULT_POLICY_PREFIX:-argocd/admin}"
export ARGOCD_DEPLOY_KEY_SECRETSTORE="${ARGOCD_DEPLOY_KEY_SECRETSTORE:-argocd-deploy-key-store}"
export ARGOCD_DEPLOY_KEY_ESO_SA="${ARGOCD_DEPLOY_KEY_ESO_SA:-eso-argocd-deploy-keys-sa}"
export ARGOCD_DEPLOY_KEY_VAULT_ROLE="${ARGOCD_DEPLOY_KEY_VAULT_ROLE:-argocd-deploy-key-reader}"
export ARGOCD_GITHUB_ORG="${ARGOCD_GITHUB_ORG:-wilddog64}"

# LDAP secret (for Dex connector)
export ARGOCD_LDAP_SECRET_NAME="${ARGOCD_LDAP_SECRET_NAME:-argocd-ldap-secret}"
export ARGOCD_LDAP_VAULT_PATH="${ARGOCD_LDAP_VAULT_PATH:-ldap/openldap-admin}"
export ARGOCD_LDAP_BINDDN_KEY="${ARGOCD_LDAP_BINDDN_KEY:-LDAP_BIND_DN}"
export ARGOCD_LDAP_PASSWORD_KEY="${ARGOCD_LDAP_PASSWORD_KEY:-LDAP_ADMIN_PASSWORD}"

# Keycloak OIDC integration
export ARGOCD_KEYCLOAK_REALM_URL="${ARGOCD_KEYCLOAK_REALM_URL:-https://keycloak.3ai-talk.org/realms/shopping-cart}"
export ARGOCD_KEYCLOAK_CLIENT_ID="${ARGOCD_KEYCLOAK_CLIENT_ID:-argocd}"

# Argo CD server configuration
export ARGOCD_SERVER_INSECURE="${ARGOCD_SERVER_INSECURE:-true}"  # Run behind Istio, so insecure=true
export ARGOCD_SERVER_REPLICAS="${ARGOCD_SERVER_REPLICAS:-1}"
export ARGOCD_REPO_SERVER_REPLICAS="${ARGOCD_REPO_SERVER_REPLICAS:-1}"
export ARGOCD_APPLICATIONSET_REPLICAS="${ARGOCD_APPLICATIONSET_REPLICAS:-1}"

# RBAC defaults
export ARGOCD_RBAC_DEFAULT_POLICY="${ARGOCD_RBAC_DEFAULT_POLICY:-role:readonly}"  # Default policy for users
export ARGOCD_RBAC_ADMIN_GROUP="${ARGOCD_RBAC_ADMIN_GROUP:-cn=admins,ou=groups,dc=home,dc=org}"
# App cluster registration (ubuntu-k3s)
export ARGOCD_APP_CLUSTER_SECRET_NAME="${ARGOCD_APP_CLUSTER_SECRET_NAME:-cluster-ubuntu-k3s}"
export ARGOCD_APP_CLUSTER_NAME="${ARGOCD_APP_CLUSTER_NAME:-ubuntu-k3s}"
export ARGOCD_APP_CLUSTER_SERVER="${ARGOCD_APP_CLUSTER_SERVER:-https://host.k3d.internal:${TUNNEL_SANDBOX_LOCAL_PORT:-16443}}"
export ARGOCD_APP_CLUSTER_INSECURE="${ARGOCD_APP_CLUSTER_INSECURE:-true}"
export ARGOCD_APP_CLUSTER_TOKEN="${ARGOCD_APP_CLUSTER_TOKEN:-}"

# Istio ambient mesh chart version (consumed by istio-ambient.yaml ApplicationSet).
# Must be defaulted here, not only in istio_ambient.sh — the ArgoCD bootstrap path
# applies that ApplicationSet without loading the istio_ambient plugin.
export AMBIENT_ISTIO_VERSION="${AMBIENT_ISTIO_VERSION:-1.24.2}"

# istio-cni host paths, same rule as above — the bootstrap path derives its envsubst
# allowlist from the ApplicationSet file and refuses to apply it if either is unset.
# Defaults are the Cilium paths; bare k3s flannel needs the /var/lib/rancher pair.
export AMBIENT_CNI_CONF_DIR="${AMBIENT_CNI_CONF_DIR:-/etc/cni/net.d}"
export AMBIENT_CNI_BIN_DIR="${AMBIENT_CNI_BIN_DIR:-/opt/cni/bin}"
