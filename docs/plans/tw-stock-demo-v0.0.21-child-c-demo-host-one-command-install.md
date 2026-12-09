# tw-stock-demo v0.0.21 child C — demo host one-command install from the operator's Mac

**Status:** DRAFT — stub, 2026-12-09 (Claude); full spec after the first manual `bootstrap.sh install` on kgi-vm passes (child A live E2), so the wrapper is built from a run that worked
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on child A (bootstrap) and child B (undo)
**Approval:** operator 2026-12-09: "I wonder how can we automate this?"; "this is an out of band project (also potential business contract). we can't do ideas.md. that will be too slow"
**Repo / branch:** `tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (wraps a root install on a customer-facing host)

## Goal

One command on the operator's Mac takes kgi-vm from "Tailscale + ssh only" to "Grafana serving the dashboard, undo
drills passed", with the operator's only manual act being the sudo password typed into their own terminal.

## Shape (to be specified in full)

- Entry point in tw-stock-demo (e.g. `make demo-host-install HOST=kgi-vm REF=<40-hex>`), run by the operator.
- Remote checkout pinned to an exact commit: clone or fetch, check out `REF`, refuse if `HEAD` differs.
- `ssh -t` so `sudo bash deploy/demo-host/bootstrap.sh install` and `check` prompt in the operator's terminal; the
  password never passes through a script, file, log or Claude.
- Then, without sudo, as the deployer kubeconfig: `deploy.sh`, child B drills (rollback, backup-now, restore check).
- Public exposure probe from off-tailnet (no port reachable) and a one-page summary of each step's result.
- Idempotent re-run (child B datastore copy before a bootstrap re-run already covers the risky path).

## What NOT to do

- No passwordless sudo, no stored sudo password, no `sudo -S`, no `NOPASSWD` drop-in.
- No hub link: no ArgoCD registration, no hub kubeconfig, no k3sup (see k3d-manager `k3s-hostinger` comparison,
  2026-12-09: unpinned install, remote root, 1-year hub token).
- No persistent agent on the VM (the planned pull agent stays rollback-only).
- No host identifiers (IP, user, domain, tailnet name) in the repo; `HOST` is an ssh alias.

## Later (not this child)

- First-boot rebuild (cloud-init / VM template on the friend's VMware) — with the off-host backup child, after the
  contract is signed.
