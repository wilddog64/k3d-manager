# Blind review brief — tw-stock-demo v0.0.21 child E: one-command install exports KUBECONFIG

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only (the tw-stock-demo code it changes is at `~/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21` @ `688ddf2`, read only)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "yes" (to writing child E and dispatching it; Neon blind review is the standing step for a low-risk spec)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/tw-stock-demo-v0.0.21-child-e-install-remote-export-kubeconfig.md` (rev 1). Child C's wrapper
`deploy/demo-host/install-remote.sh` builds `base="cd -- $qdir && KUBECONFIG=\"\$HOME/.kube/config\""` and runs every
deployer phase as `$base && bash deploy/demo-host/deploy.sh <verb>` over ssh; the assignment is not exported, so
`deploy.sh`'s kubectl falls back to the root-only k3s kubeconfig and the deploy phase fails (bug:
`docs/bugs/2026-12-10-tw-stock-demo-install-remote-kubeconfig-not-exported-deploy-fails.md`). The spec exports it and
makes the stub-ssh harness (`tests/test_demo_host_install_remote.py`) fail the way the host does. Risk: low.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.21-child-e-install-remote-export-kubeconfig.md` | read only (review this) |
| `docs/bugs/2026-12-10-tw-stock-demo-install-remote-kubeconfig-not-exported-deploy-fails.md`, `docs/plans/tw-stock-demo-v0.0.21-child-c-demo-host-one-command-install.md` | read only (context) |
| tw-stock-demo `deploy/demo-host/install-remote.sh`, `deploy/demo-host/deploy.sh`, `tests/test_demo_host_install_remote.py` | read only (context) |

## Questions

1. Is `export` in `base` the whole fix (every deployer phase, ssh's remote shell, `$HOME` expansion on the remote side, quoting)? Any other unexported variable the phases rely on?
2. Does the harness change make the tests fail like the host (stand-in, `Rig.env()` leak of the caller's KUBECONFIG), and are tests 1–3 and mutants M-a..M-d enough to guard N1/N2? Are the claims about existing tests (red on pre-fix with the new harness, no assertion changes) true?
3. Files, Contract readers, What NOT to do, Acceptance and intents: complete and true to the checks?

## Output

Findings tagged `BLOCKING | SHOULD FIX | NIT` with section and a one-line fix; verdict `READY`, `READY WITH FIXES` or
`NEEDS REWORK`.
