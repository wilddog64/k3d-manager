# tw-stock-demo: `make demo-host-install` deploy phase always fails — `install-remote.sh` sets KUBECONFIG without exporting it

**Status:** LIVE-VERIFIED — 2026-12-10, fix tw-stock-demo@3a7c7233 (v0.0.21 child E)
**Priority:** P2 (proposed; Neon classifies) — the one-command install cannot deploy; workaround: run `deploy.sh` over ssh with `export KUBECONFIG`
**Introduced by:** tw-stock-demo c2ae1236 (v0.0.21 child C, `deploy/demo-host/install-remote.sh:36`)
**Should have been caught by:** offline test (the stub-ssh harness runs phases locally with a kubectl stub that ignores KUBECONFIG; no test asserts the deploy/status/drill commands see `KUBECONFIG` in their environment)
**Introducing change reviewed:** no
**Fix commit:** 3a7c723319246ed3ee97204aa44f24cbe85b36ae (tw-stock-demo, v0.0.21 child E)
**Live evidence:** 2026-12-10 · run tsd-v0021e-live-e2-20261210T015308Z · env demo-host-k3s-v1.37.3 · scenario make-demo-host-install-at-3a7c723-deploy-and-status-pass · commit 3a7c7233 · proves E2
**Prior art:** none above threshold (exact-slug glob over docs/bugs and docs/issues; find-similar-docs not run: embeddings credential unavailable in this session)

## Symptom (operator, demo host, 2026-12-10 01:22Z, child D E2 run)

`make demo-host-install HOST=<demo host> REF=688ddf2679e172af653f3c578e624d7dbf82abda` (m4, tw-stock-demo v0.0.21):

```
checkout: PASS
install: PASS
deploy: FAIL (rc 1)
status / drills / public-probe: NOT RUN (earlier phase failed)
```

Nothing was rolled out: `stock-demo-pg-0` stayed the 91-minute-old pod (0/1), so postgres AppArmor denials continued.

## Cause (Claude, read-only on the demo host, 2026-12-10)

`install-remote.sh:36`: `base="cd -- $qdir && KUBECONFIG=\"\$HOME/.kube/config\""`, then every phase runs
`remote "$base && bash deploy/demo-host/deploy.sh <cmd>"`. `KUBECONFIG=…` as its own `&&` list element is a plain
shell assignment, not exported, so `deploy.sh`'s kubectl gets no KUBECONFIG and k3s's kubectl falls back to
`/etc/rancher/k3s/k3s.yaml` (root-only).

## Red command (read-only, demo host as deployer)

```
cd ~/tw-stock-demo && KUBECONFIG="$HOME/.kube/config" && bash -c "kubectl -n stock-demo get sts stock-demo-pg --no-headers"
→ error: error loading config file "/etc/rancher/k3s/k3s.yaml": open /etc/rancher/k3s/k3s.yaml: permission denied
control: same with `export KUBECONFIG=…` → stock-demo-pg   0/1   92m
```

Offline seam: the stub-ssh harness in `tests/test_demo_host_install_remote.py`; a deploy.sh stand-in that records
`${KUBECONFIG-unset}` goes red today and green with the fix.

## Fix direction

`base="cd -- $qdir && export KUBECONFIG=\"\$HOME/.kube/config\""` (or `env KUBECONFIG=… bash …` per phase), plus the
test above for every phase that calls kubectl (deploy, status, backup-now, backups, restore). v0.0.21 child of the
demo-host plan (enabling work for child D's E2 and child C's own E2/E3).

## Live result (2026-12-10)

`make demo-host-install HOST=<demo host> REF=3a7c723…` from m4: checkout, install, deploy and status PASS; host record
`current: 3a7c723…`; Postgres, Grafana Ready and backfill Succeeded under the pinned profile; 0 postgres/pg_ctl denials.
Evidence: `docs/assets/2026-12-10-tsd-v0021e-live-e2.txt`.
