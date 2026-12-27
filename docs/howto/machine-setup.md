# Machine setup

`make machine-setup ROLE=hub|worker|console|control` installs the tools and repositories in the matching `scripts/etc/machine/` manifests. `make machine-check ROLE=...` prints a redacted inventory and exits nonzero when an item is missing. `--check` and `--dry-run` are read-only. Install output (Homebrew, git clone, `make install-*`) goes to `~/.local/state/k3d-manager/machine-setup.log` (mode 600); a failed install reports `missing (see machine-setup.log)`. Run setup from a terminal: secret prompts and the hub setup scripts need it.

Ruff and pytest come from `PATH` or from the setup-managed `${XDG_DATA_HOME:-$HOME/.local/share}/k3d-manager/venv/bin`; add that directory to `PATH` when using the managed venv.

## Starting from a fresh Mac

Download `bin/machine-bootstrap` as a file and read it before running it. Do not pipe it into a shell. It installs Xcode Command Line Tools and signed Homebrew, authenticates GitHub CLI, clones k3d-manager, then runs machine setup. Run from a real terminal so macOS login and Keychain prompts can appear. Keep the M4 account name on the M5 so path-keyed Claude memories continue to resolve.

## Roles

- **hub (M5):** developer and agent tools, hub utilities, and hub LaunchAgents. Do not cut over the hub until the M5 setup and restore are verified.
- **worker (M4):** developer tools, Codex dispatch, tests, ACG sandbox and Playwright. This role does not remove or install hub LaunchAgents; keep the M4 hub services until the cut-over is complete.
- **console (M2):** browser, dashboards and SSH client tools. It does not install hub services.
- **control (M2 when travelling):** k3d-manager development, tests, documentation and Codex dispatch. It installs no cluster runtime, hub services or ACG/Playwright tools.

The hub, console and control roles also install the pinned **promtool 3.1.0** into `~/.local/bin` (CI pins the same
version). The PromQL tests use it and fail with setup instructions when it is missing. `--check` reports `promtool ok`
or `promtool missing`; any other version counts as missing.

## Working away from home

On a `control` Mac, run git, tests (`make test`, bats and pytest), shellcheck, documentation work, bug filing, `make find-similar-docs`, Codex dispatch and cloud requests locally. Run cluster and hub work such as `make up`, `make platform-ops`, `make appsets-reapply` and kubectl commands over SSH on the hub. Hub work requires a network path to the hub; `m5-air.local` resolves only on the home LAN, and this setup does not provide a remote path.

## Linux control node

Linux supports only `ROLE=control`, on Ubuntu 24.04 (`x86_64` or `aarch64`). Create a dedicated `k3dm-control` account without sudo membership. As the administrator account, run the Debian `provision-homebrew` role with `provision_homebrew_scope: prereqs`; it installs `build-essential procps curl file git zsh` and creates `/home/linuxbrew/.linuxbrew` owned by `k3dm-control`, mode 0755. Setup itself never runs sudo. If prerequisites or the writable prefix are missing, it prints the exact administrator commands and exits before changing the account.

Run setup as `k3dm-control`:

```sh
make machine-setup ROLE=control
make test
```

The Linux installer pin is in `scripts/etc/machine/homebrew-install.linux.pin`. To move it, choose a reviewed Homebrew/install commit, fetch that commit's `install.sh`, calculate its SHA-256 with `sha256sum`, then update both `commit=` and `sha256=`. Linux setup verifies the digest before running the installer. Add this line to the dedicated user's shell startup file if interactive shells should find Homebrew (setup does not edit startup files):

```sh
eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
```

The M4 VM test uses Vagrant and VirtualBox from `scripts/etc/machine/vagrant/control-linux`. Keep the `provision-homebrew` checkout on its `k3dm-control-prereqs` branch beside this repository, then run:

```sh
cd scripts/etc/machine/vagrant/control-linux
vagrant up
vagrant reload
vagrant ssh -c 'sudo -iu k3dm-control bash -lc "cd /vagrant/k3d-manager && make machine-setup ROLE=control"'
vagrant ssh -c 'sudo -iu k3dm-control bash -lc "cd ~/src/gitrepo/personal/k3d-manager && git checkout <release branch> && make test"'
vagrant destroy -f
```

The VM uses arm64 Ubuntu 24.04; the Hostinger run separately covers x86_64. On Apple Silicon (M4), VirtualBox exposes SVE and SME features in the guest CPU capabilities, but the host M4 lacks non-streaming SVE instructions, which causes Homebrew's portable Ruby installer to crash with `SIGILL (Illegal instruction)` while pouring bottles. The Vagrantfile includes a shell provisioner that prepends `arm64.nosve arm64.nosme` to `GRUB_CMDLINE_LINUX` (put at the start of `GRUB_CMDLINE_LINUX` rather than `GRUB_CMDLINE_LINUX_DEFAULT` because Bento's default line ends with an unquoted semicolon in autoinstall arguments, causing grub to drop anything appended after it) and runs `update-grub` on aarch64 guests. Running `vagrant reload` after `vagrant up` reboots the VM into the updated kernel flags before machine setup installs Homebrew. Vagrant provisions prerequisites via the Ansible PPA (`install_mode = "default"`). The role's `prereqs` scope is idempotent and does not install Homebrew or edit sudoers or system profiles.

Linux skips the macOS Homebrew package and notarization check, Keychain and `secrets.*.list`, LaunchAgents and `agents.*.list`, `FROM=` file copy, operator SSH include, shell links and agent-settings repositories, and smartcd. These skips keep credentials and SSH keys off the internet-facing control node. `make test` labels its OS-only skips `macOS-only`; the current skipped BATS cases are `machine secrets: real throwaway keychain round trip is macOS only` and `M6: stream unlock round trip uses throwaway keychains on macOS`.

## M5 hub cut-over

For the staged one-command build and safe agent cut-over, follow the [M5 hub migration guide](m5-hub-migration.md).

1. Read and run the bootstrap. Enable **Remote Login** in Sharing settings on the M4, then run `make machine-setup ROLE=hub FROM=m4-air.local SECRETS=skip AGENTS=skip` on the M5 in a local terminal before cut-over. This copies existing items without offering commands that create or rotate credentials and leaves hub LaunchAgents off the new Mac. It prompts for this Mac's login Keychain password if that Keychain is locked (common in SSH sessions), then for the M4 login password and old Mac Keychain unlock password (normally the same password). Items requiring GUI approval are reported by name; run the file-based export below in a GUI terminal on the M4 for those items.
2. Open OrbStack once (`open -a OrbStack`), accept its first-run screens and approve its helper with your admin password; setup installs the cask but cannot do this step, and `machine-check` does not test it. Wait for `orbctl status` to print `Running`.
3. At cut-over, stop the old Mac's agents first, then rerun `make machine-setup ROLE=hub FROM=m4-air.local` without `AGENTS=skip` to install the hub agents on the new Mac. Run `make machine-check ROLE=hub` twice and confirm the second report is all `ok`.
4. Restore the hub by following [Hub snapshots](hub-snapshots.md). This tool does not move cluster data.
5. Verify the restored hub services and operator access before moving responsibility from the M4. Only then explicitly retire the former hub services.

## Secrets and machine-only keys

### Copy secrets from the old machine

Hub setup generates its own EC2 SSH key at `~/.ssh/k3d-manager-key.pem` and reports its presence in machine-check. Each node has its own key; private keys are never copied between nodes.

The preferred M5 workflow is `make machine-setup ROLE=hub FROM=m4-air.local`. It streams missing Keychain items through SSH without creating a transfer file. Both Macs need k3d-manager v1.51.2 or newer for this stream. Enable **Remote Login** in Sharing settings on the M4. If the M5 login Keychain is locked, including in an SSH session, pull prompts to unlock this Mac's Keychain before asking for the M4 SSH login password and M4 Keychain unlock password; the latter two are normally the same. Use `SECRETS=skip` on a new Mac to suppress all missing-secret setup prompts while the `FROM=` pull still runs. `FROM=` also copies, with `scp`, each file listed in `scripts/etc/machine/files.<role>.list` that is missing on this Mac (for a hub: the Cloudflare tunnel credentials and origin cert under `~/.cloudflared`). It saves them with mode 600, never overwrites a file that is present, and copies nothing in check mode or a dry run. When the operator SSH fragment is installed, setup adds its Include to `~/.ssh/config` and preserves a one-time backup of the previous config.

If SSH is unavailable, an item needs GUI approval, or you prefer a file, run `make machine-secrets-export ROLE=hub` on the old Mac in a local terminal with the login Keychain unlocked. Enter and confirm a strong passphrase. Transfer the encrypted `.enc` file to the new Mac with AirDrop or `scp`, then run `make machine-secrets-import FILE=<path>` there and enter the passphrase. A successful import deletes the encrypted transfer file; if an item fails, the file is kept for another attempt. Add `FORCE=1` only when intentionally replacing an existing item.

An import refuses a transfer file exported by an older k3d-manager; update the old Mac's checkout and export again.

iCloud does not sync these credentials: `security add-generic-password` writes to each Mac's local file-based login Keychain. When setup later prompts to create missing secrets, answer **N** for secrets being copied; the transfer command copies existing values without rotating tokens or changing their live consumers.

The script checks Keychain **presence only**; it never reads values. It reports `keychain:login` as missing when the login Keychain is locked in the current session (for example over SSH), because later reads would fail; run setup from a local Terminal. Missing credentials are re-entered or rotated on the new Mac, never copied from another Mac. Without a TTY, prompts are skipped and the report remains missing. Sign in to Claude (`/login`), Codex (`codex login`), agy (Gemini is an optional fallback), and GitHub (`gh auth login`) at the terminal.

SSH and cosign private keys are not copied or read by machine setup. Transfer/recreate them using the operator's approved secure process, then verify their file names and permissions manually. Keep the Bitbucket SSH key available before setting up Bitbucket repositories. Existing checkouts are left untouched; unavailable branches and inaccessible remotes are reported as skipped.

The agent-state sync scripts target shared backup repositories. Until the two-machine `pull --rebase` sync change has been reviewed and merged, let only the M4 run the sync chain. Resolve conflicts manually; never force-push.

## Tracked workstation files

After reviewing each file for secrets, the operator places the workstation files in `zshdotfiles` at these paths:

- `envrc/personal.envrc`, `envrc/k3d-manager.envrc`, and `envrc/ansible.envrc` for the corresponding `.envrc` files.
- `smartcd/src/bash_enter`, `smartcd/personal/bash_enter`, `smartcd/k3d-manager/bash_enter`, and `smartcd/provision-win-tomcat/bash_enter` for the four smartcd hooks. smartcd maps an absolute directory under `~/.smartcd/scripts` to its `bash_enter` file.
- `workspace/CLAUDE.md` for the shared workspace instructions. Setup links all three names `CLAUDE.md`, `AGENTS.md`, and `GEMINI.md` to that one file.

Missing source files are reported as skipped. Existing destination files are left for operator review. The worker role includes `install-sudoers` for the scoped host, launchd, CA, and local cluster operations used by ACG. `make setup-worker` configures and deploys the Cloudflare Slack Worker; it is not a workstation worker setup step.

Heartbeat setup renders disabled candidates for review; it does not install a scheduler job. Follow [Independent Heartbeats](independent-heartbeats.md) to enroll checks, review the candidate, and install it separately.

## After the cutover: old-hub forwards

A successful cutover re-points the old hub’s Pushgateway and Loki forwards, adds the webhook forward, and checks all three endpoints. Set `HUB_NEW_HOST` if the new hub’s local hostname is not reachable from the old hub; key-based SSH login from old to new is required. For an already completed cutover, run `make hub-cutover-forwards` on the new hub and type `forwards` when prompted. `make hub-cutover-forwards` runs `make hub-cutover-verify` first, which re-runs the cutover verification without changing anything and records a fresh result, so a cutover whose verification failed on a check that has since recovered is unblocked in the same command. The tunnels run `ssh -F /dev/null` so they ignore `~/.ssh/config`: a `RemoteForward` there for the new hub (a clipboard or notification relay) is taken by the first tunnel and, under `ExitOnForwardFailure=yes`, kills every later one. `make hub-cutover-rollback` restores the pre-existing forward plists before reloading the old hub’s singletons and disables a forward it created by renaming it to `.disabled-by-rollback`.

## GitHub remotes and completion folders

After GitHub SSH authentication is available, setup switches managed wilddog64 HTTPS remotes to SSH and verifies each remote, restoring HTTPS if verification fails. Without a key it reports HTTPS without failing. Check mode flags HTTPS when SSH is available. Setup removes group and world write access from completion directories under the home directory and reports insecure Homebrew completion paths without changing them. A linked SSH config keeps its link when the operator Include is added; an unwritable target is reported for manual editing.

## Last step: check the login shell

As the last new-Mac setup step, run `make machine-check-shell HOST=<new-Mac-hostname>` from the connecting Mac. This read-only check opens an SSH login shell, exits immediately, and fails on credential prompts, command errors, insecure completion directories, a nonzero exit or a 60-second timeout. Matched output is redacted.

Machine setup records the selected role in `${XDG_CONFIG_HOME:-$HOME/.config}/k3d-manager/machine-role`. Hub operations require `hub`; on the hub, run `make machine-setup ROLE=hub` to record it. `K3DM_ALLOW_LOCAL_HUB=1` overrides the check.
When Homebrew does not manage `antigravity-cli`, machine setup accepts a working `agy --version` executable already on `PATH`.
