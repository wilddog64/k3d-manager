# Hub to Hostinger API access

The hub reaches the Hostinger Kubernetes API through the SSH tunnel. On m5, kubectl uses `127.0.0.1:6443`; the tunnel forwards that connection over SSH to Hostinger. In-cluster readers use `host.k3d.internal:6443`, which CoreDNS maps to the host address where the tunnel listens on loopback. Both paths verify the API certificate.

## Certificate name

On the Hostinger server, add the following to `/etc/rancher/k3s/config.yaml`, preserving any existing keys, then restart k3s with `systemctl restart k3s`:

```yaml
tls-san:
  - host.k3d.internal
```

Do not redeploy k3s to add this name. Verify the certificate from m5:

```sh
openssl s_client -connect 127.0.0.1:6443 -servername host.k3d.internal </dev/null 2>/dev/null | openssl x509 -noout -ext subjectAltName
```

After deployment, check that ArgoCD is Synced/Healthy, ESO can refresh from Vault, the CVE scan reaches Hostinger, and `make exposure-check` reports only port 22 for Hostinger.

Old m4 kubeconfigs that point directly at the public API address will lose access when the 6443 firewall rule is removed. Use m5 or a configured tunnel.

## Rollback

Restore the 6443 firewall rule, revert the c2 change, then refresh on m5. The additional certificate SAN can remain in the k3s config.
