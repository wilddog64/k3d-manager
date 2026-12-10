# M5 hub migration

This guide moves the single-instance services from the M4 hub to a freshly built M5 hub. Run commands from a local terminal on the M5. The cut-over requires a recent passing `hub-new` report and typed confirmation.

## Build and prepare the M5

1. Complete [one-command machine setup](machine-setup.md), enable Remote Login on the M4, and confirm the M5 has its copied Keychain records and authenticated GitHub CLI. You do not need to copy the Cloudflare tunnel files or install `k3d` yourself: `hub-new` copies the files listed in `scripts/etc/machine/files.hub.list` from the M4 during its machine-setup stage, and its `hub-up` stage installs `k3d`.
2. Set up key-based SSH from the M5 to the old hub. `hub-cutover` connects with `BatchMode=yes` and refuses to run if a password is needed. The old hub's `~/.ssh/authorized_keys` must include the M5's public key, and the M5's `~/.ssh/known_hosts` must include the old hub's host key. If needed, run `ssh-copy-id <old>` once from the M5, accept the host key, and then confirm that `ssh -o BatchMode=yes <old> true` exits 0.
3. Open OrbStack on the M5 and wait until it is running. Confirm sleep prevention is enabled: `pmset -g` must show a `SleepDisabled 1` line (set it with `sudo pmset -a disablesleep 1`).
4. Pull the release branch, then run `make hub-migrate HUB_OLD_HOST=<old>` with the old hub hostname. This runs hub-new and hub-cutover in sequence and retains both typed confirmations. It copies the Cloudflare tunnel credentials and origin cert from the M4 if missing (you may be asked for the M4 login), takes the Hostinger tunnel target from `scripts/etc/hostinger/vars.sh` (an exported `HOSTINGER_HOST` overrides it), builds the fresh local cluster, restores credentials without starting the Cloudflare tunnel, recovers the newest export (type the approval at its prompt), reconciles the hub (identity, Vault root token, smoke user, ArgoCD admin mirror, Cloudflare tunnel config) against the restored Vault data and the M5's own local Keycloak and ArgoCD port-forwards, prepares the single-instance plists without loading them, applies platform state, and waits for the read-only verification checks. The data stage now runs `make hub-data-export-setup`. Review `~/.local/share/k3d-manager/hub-new/hub-new-report.json`; it must report `status: pass` and be less than 24 hours old before cut-over.

### e2e publish-back

On the M5, run `make machine-setup ROLE=hub FROM=<old hub> SECRETS=skip AGENTS=skip` to install the publish-back configuration and restricted publisher entry in `~/.ssh/authorized_keys`. Then run `make e2e-replay` to drain the M2's retained `publication_pending` results.

After setup, run the required `agy` CLI in the operator shell on the new hub and complete its interactive Google login. Gemini is optional and no longer installed by setup; if already installed, it remains a fallback and can be logged in separately. After cutover, ask the Slack bot a question outside the count matcher and confirm it returns an AI answer.

If the MacPaw Gemini disk cleaner was installed by an earlier setup, remove it separately if desired.

For Slack bot threads and analyzer status posts, run `SLACK_CHANNEL_ID=<id> K3DM_STATUS_CHANNEL_ID=<id> make update-webhook-slack` on the new hub in a local terminal: it reads the login Keychain and writes both channel IDs to the webhook plist. After cutover, ask `/ask-docs` in the bot channel and confirm the reply appears in a thread. Also run an analyzer job and confirm its status post arrives in the configured status channel; `make webhook-doctor` should report `status_channel: configured`.

For the step-by-step path, run `make hub-new HUB_OLD_HOST=<old>` followed by `make hub-cutover HUB_OLD_HOST=<old>`. `HUB_OLD_HOST` is required for hub-new; cutover can also use the host recorded in its passing report. If a stage stops, resolve its stated cause and rerun `make hub-new HUB_OLD_HOST=<old>`. Passed stages are retained; use `HUB_NEW_FROM=<stage>` only when intentionally restarting from a named stage. Never run bare `make up` for this process.

## Agent classifications

The manifests under `scripts/etc/machine/` define ownership:

- `hub-local.list` contains agents that only reach their own Mac's cluster. These may run on both hubs during migration.
- `hub-singletons.list` contains agents that must run on exactly one Mac. Cut-over stops loaded entries on the M4 in reverse list order and loads the M5 entries in list order. `cloudflare-tunnel` remains last.
- `not-installed.list` records agents that this flow does not install, including sandbox lifecycle agents managed by the ACG sandbox and the uninstalled webhook token rotator.

Do not manually start a `hub-singletons.list` agent on either host during the move. The cut-over command checks the M4 is quiet before loading any singleton on the M5.

## Cut over (step-by-step and recovery)

1. Review the printed agent plan with `make hub-cutover DRY_RUN=1`.
2. Run `make hub-cutover` and type `cutover` when prompted. It disables the listed singleton agents on the M4 over SSH, so a reboot of the M4 cannot start them again, and stops those that are loaded. It then confirms that none remain loaded there, stops the old ArgoCD application controller, hands Hostinger to the new hub’s ArgoCD, loads the agents on the M5, and performs read-only checks for webhook health, public hostnames, the Cloudflare connector, Hostinger SSH tunnels and Hermes status.
3. Run `kubectl -n cicd get applications | grep ubuntu-hostinger` and confirm the applications are Synced. Confirm a Hermes message arrives in Slack. Hermes delivery is an operator check because the command does not send a test message.
4. Review `~/.local/share/k3d-manager/hub-cutover/stopped-on-old` and `hub-cutover-report.json`. If verification failed only on a check that has since recovered, `make hub-cutover-verify` re-runs it without changing anything and records the new result; a pass unblocks `make hub-cutover-forwards`. Verification retries for about three minutes while the webhook starts and Cloudflare drops the M4 connector. If it still fails it prints the rollback command; run `make hub-cutover-rollback` and type `rollback` to stop the M5 controller, restore the M4 controller, unload the M5 agents and restore exactly the recorded agents on the M4. Rollback restores the pre-existing forward plists.
5. Once the cut-over has passed, stop the M4 cluster on the M4 with `k3d cluster stop k3d-cluster`. The old controller has already stopped; the running M4 cluster would still have alerts firing next to the M5’s. The M4's `hub-local.list` port-forward agents will then fail to connect, which is expected.

6. From the M5, run `make hub-cutover-forwards`. This creates or reuses `~/.ssh/k3dm_hub_forward` on the M4 and authorizes its public key on the M5 for three loopback forwards in `scripts/etc/machine/hub-push-forwards.list`. The webhook forward listens on m4 `127.0.0.1:19443` for the dispatcher's prior-art lookup. Rerunning `make hub-cutover-forwards` updates the key's allowed ports and briefly reloads all three tunnels. The key is dedicated to these tunnels; it has no interactive shell or remote command access. The launch agents use this key directly and do not depend on a logged-in SSH agent, so they can reconnect after an M4 reboot. Rollback restores the previous plist files and disables a forward it created by renaming it to `.disabled-by-rollback`, while leaving restricted key authorization in place.

After the old cluster has been deleted, run `HUB_OLD_CLUSTER_DELETED=1 make hub-cutover-forwards`. Verification checks that no context, no k3d cluster and no container of that name remain on the old host. Without the variable, a missing cluster still fails verification, which protects against a wrong context name.

To remove the tunnel access after it is no longer needed, remove the `k3dm-hub-forward` entry from `~/.ssh/authorized_keys` on the M5 and remove `~/.ssh/k3dm_hub_forward` plus `~/.ssh/k3dm_hub_forward.pub` on the M4. Check the key body before removing the authorization if another installation may use the same comment.

To roll back after step 5, start the M4 cluster first with `k3d cluster start k3d-cluster` on the M4, wait for its pods to be ready, then run `make hub-cutover-rollback` on the M5. Rollback enables on the M4 only the agents the cut-over disabled, loads only those it stopped, and disables every listed agent on the M5. An agent already disabled on the M4 before the cut-over stays disabled; a cut-over stops it if it is loaded and names it in a warning, and rollback does not restore it.

The command deletes no plists, clusters or data. Rollback disables a forward it created by renaming it to `.disabled-by-rollback`. Keep the M4 cluster stopped and intact for **7 days** as the rollback path. Do not run hub singletons on both Macs.

## After the 7-day rollback window

After the new hub has remained healthy for seven days:

1. Run `make machine-setup ROLE=worker` on the M4.
2. Remove the M4's hub LaunchAgent plists as a separate, deliberate operator step.
3. Update remaining `HUB_*` defaults, SSH aliases and `docs/howto` pages that still name the M4 as the hub.

These retirement steps are not automated by `hub-cutover` or its rollback command.

On the old hub, installing a Pushgateway or Loki port-forward refuses while its `.pre-cutover` backup exists. Run `make hub-cutover-rollback` on the new hub to restore the old configuration, or explicitly set `HUB_FORWARD_OVERWRITE=1` to overwrite the tunnel while retaining the backup.
