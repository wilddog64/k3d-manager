# Hub component inventory

Run `make component-inventory` on the hub for a read-only table of the pinned, installed and running versions of the closed allowlist in `scripts/etc/component-inventory/components.tsv`. `make component-inventory-push` publishes the same snapshot to the existing hub Pushgateway forward.

`desired` is the version in Git; `installed` is what the host, Helm or an Argo CD Application reports; `running` comes from the named running pod container (or the host process for cloudflared). `drift` compares desired and installed only when both were measured. `freshness` uses the oldest measured installed or running observation. `unknown` means the source could not be measured or had no valid version token. `unpinned` means the repository deliberately has no pin; `—` means the component has no desired-version concept.

For cloudflared, `running` is read from the executable path reported by `lsof` for the tunnel process. After a Homebrew upgrade, it can differ from `installed` until the tunnel restarts; drift still compares desired with installed only, so compare those two columns to see whether a restart is owed. For non-Homebrew installs, replacing the executable in place while its old process is running can make `running` report the replacement binary's version.

To add a row, use a closed, explicit component id and role in the TSV, specify the desired parser and file anchor (or `none`/`unpinned`), and specify exact installed and running references including namespace, workload/pod prefix and container name. Keep each new probe within the read-only argv allowlist and add fixture-backed tests for its parsers and failure behavior.

Application image vulnerabilities remain the responsibility of the Trivy vulnerability-inventory exporter; this report tracks component versions and does not make security or advisory claims. The desired pins can later supply evidence for the quarterly pin review in `docs/process/rules.md`; this report does not replace that policy.
