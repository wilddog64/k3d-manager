# /ask sandbox: commands can reach the Docker daemon through its unix socket (full sandbox escape)

**Status:** LANDED — 5ba0937b, deny-by-default /ask sandbox (offline_tested 2026-12-08); live check after the next promote. Was: OPEN — captured 2026-12-08 by Claude while proving the egress P1's sandbox rules
**Priority:** P1 (security; an injected /ask could run a container that mounts the host or reaches the network, so every sandbox rule is bypassed; needs injected text, same precondition as the egress P1)
**Introduced by:** pre-existing (the OS sandbox profile never denied network or unix-socket connects)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-09 (sandbox rule proven on the deployed profile, below; remaining: the post-promote live check of 5ba0937b)
**Prior art:** `docs/bugs/2026-12-08-ask-bash-denylist-bypassed-by-shell-reading-code-network-egress-open.md` (grep `docker.sock|unix socket` in docs/bugs/*ask*: none; `make find-similar-docs` unavailable, no embeddings credential) — related, different path; same fix
**Category:** security, OWASP A01 / A05; zero-trust track

## Evidence (m4-air, macOS 26.5.2, 2026-12-08, local, read-only)

- **The production wrapper allows `docker`, and it reaches the daemon** (`K3DM_ASK_OS_SANDBOX=1`):
  - `bin/k3dm-ask-bash -c "docker ps --format '{{.Names}}'"` printed the running container names; the log mode was
    `allowed`.
  - `docker version` printed the server version 29.8.2.
  - The only error was that `~/.docker/config.json` could not be read. The socket connect itself was not blocked.
- **Why:** the profile denies file reads under `$HOME`, but connecting to a unix socket is a network operation, not a
  file read. A scratch socket under `$HOME` was reachable through the same profile (`curl --unix-socket` → `ok`). OrbStack's socket
  `~/.orbstack/run/docker.sock` (linked from `/var/run/docker.sock`) is therefore open.
- **The denylist has no `docker`, `podman`, `nerdctl`, `orb` or `limactl` entry** (grep of `bin/k3dm-ask-bash`).
- **Hub:** `/opt/homebrew/bin/docker` and `/var/run/docker.sock` exist on m5-air. Not exercised there: no container
  was started anywhere.

## Impact

Through the Docker API, a command can start a container with the host's files mounted, or one with ordinary network
access. Both get around the `$HOME` read deny, the interpreter exec deny and the (missing) egress rule. Only the Slack
operator can start an /ask. The risk is untrusted text (pod logs, issue text) steering the agent.

## Fix

Proven 2026-12-08 on m4 (macOS 26.5.2): `(deny network-outbound)` in the profile blocks unix-socket connects
(`curl --unix-socket` → rc 7) as well as TCP, UDP and DNS. It is part of the egress P1 spec
(`docs/plans/v1.49.0-fix-ask-sandbox-network-egress.md`), with a `docker` test. Add `docker|podman|nerdctl|orb|limactl`
to the denylist as a first filter only; the OS rule is the boundary.

## Proof on the deployed profile (Claude, m5, 2026-12-09T15:41Z; operator OK "you can run two readonly probe")

The command filter stops `nc`/`curl` before the sandbox, so the profile was tested directly. A scratch copy of the deployed
`bin/k3dm-ask-bash` (hub head `7cddf5a45`) in `/tmp/k3dm-probe.*`, with only its final `exec … sandbox-exec` line replaced by
`printf %s "$_profile" > <file>` (paths come from `$HOME`/env, so the profile is identical to the deployed one; 3786 bytes,
`(deny default)`), run with `KUBECONFIG=<ask kubeconfig>`; scratch removed after.

| Check | Result |
|---|---|
| `curl --unix-socket ~/.orbstack/run/docker.sock http://x/_ping` outside (control) | `OK`, rc 0 |
| same, inside the deployed profile | rc 7 `Couldn't connect to server` |
| `--unix-socket /var/run/docker.sock` (symlink) inside | rc 7 |
| `curl https://example.com` inside | rc 6 `Could not resolve host` |
| `/bin/ls <repo>/README.md` inside (positive control) | listed, rc 0 |

The hub's `nc` is GNU netcat without `-U`, so `curl` is the socket client. The deny-by-default profile refuses the Docker
socket itself, independent of the command filter.
