# Check public exposure

The Hostinger hPanel firewall is the first control: it permits TCP 22. Run this check from m4 or another outside host to verify that control; a run inside the probed network proves nothing. It only tests TCP, not UDP (including flannel VXLAN 8472). It opens connections without sending application data and never prints node addresses.

Run `make exposure-check`, optionally setting `CONTEXT`, `ALLOW_FILE`, `EXTRA_PORTS`, or `TIMEOUT`. The check discovers node addresses and TCP ports from Kubernetes, adds the configured extra ports and the allowed ports, and tests every address and port. The allow file `scripts/etc/security/public-ports.tsv` records each allowed port's reason and approval; its first entry for the context is the canary.

From an approved outside address, expect exactly the ports listed for the context in the allow file to be open, each with its reason. Today Hostinger allows 22; the hub reaches its Kubernetes API through the SSH tunnel. From other addresses nothing should answer, so the check reports inconclusive. An unapproved open port fails the check even if the canary does not answer. A closed result means refused or timed out; unreachable means the route or address family is unavailable. A `not checked` family has an unreachable address or a canary that did not answer: check that family from another host that has it. If no canary answers, the result is inconclusive.

ACG and Hostinger Grafana now require login. The ACG sandbox forwards local port 3001 to the Grafana Service. Check the `admin-password` key in Secret `acg-kube-prometheus-stack-grafana` in namespace `monitoring` on the relevant cluster; no `admin.existingSecret` is configured, so the chart default may apply.
See [Hub to Hostinger API access](hub-hostinger-api-access.md) for the tunnel path and certificate setup.
