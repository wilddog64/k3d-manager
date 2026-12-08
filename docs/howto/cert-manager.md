# How-To: cert-manager

cert-manager handles TLS certificate issuance and renewal. k3d-manager deploys cert-manager and configures a Let's Encrypt ACME ClusterIssuer (staging by default, production with `--production`) for public-facing endpoints. No code creates a Vault-backed ClusterIssuer.

## Prerequisites

- Infra cluster running (`deploy_cluster`)
- A valid email address for Let's Encrypt registration

## Deploy cert-manager

```bash
ACME_EMAIL=you@example.com \
  ./scripts/k3d-manager deploy_cert_manager --confirm
```

Installs cert-manager via Helm and creates the `letsencrypt-staging` ClusterIssuer (Let's Encrypt ACME HTTP-01 challenge). Add `--production` to create `letsencrypt-production` instead; production needs an internet-accessible domain. `--skip-issuer` installs cert-manager only.

## Issue a Certificate

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: myservice-tls
  namespace: myservice
spec:
  secretName: myservice-tls
  issuerRef:
    name: letsencrypt-staging  # or letsencrypt-production (deployed with --production)
    kind: ClusterIssuer
  dnsNames:
    - myservice.example.com
```

```bash
kubectl apply -f myservice-cert.yaml
kubectl describe certificate myservice-tls -n myservice
```

## Common Operations

```bash
# List all certificates and their status
kubectl get certificates -A

# Check a certificate's renewal schedule
kubectl describe certificate <name> -n <namespace>

# Force renewal
kubectl delete secret <tls-secret-name> -n <namespace>
# cert-manager re-issues automatically within ~1 minute

# Check cert-manager logs
kubectl logs -n cert-manager deploy/cert-manager -f
```

## Notes

- Let's Encrypt rate limits apply in production — use `letsencrypt-staging` (the default) for testing
- `--insecure` and `insecureSkipVerify: true` are dev-only flags — never use against production endpoints
