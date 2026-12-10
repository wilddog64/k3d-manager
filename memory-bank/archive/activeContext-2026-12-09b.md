# Archived activeContext sections (2026-12-09 evening)

## Handoff — 2026-12-09 ~16:20 PST — v1.49.0 promoted, demo host Postgres blocked — START HERE

- **Operator:** home tonight. Only they can: hub promote, sudo on kgi-vm, Grafana login/screenshots, approvals.
  Said "wait for ci" (no pushes until CI on `0975e6ca` is green and promoted).

1. **v1.49.0 PROMOTED** `0975e6ca` (CI 7/7 green; tag hub-promote/20261210T000425Z; operator: hub-deploy "done").
   Next for Claude, no operator needed: hub smoke (read-only), readonly-kubeconfig E3, docker-socket live check,
   codex egress E3 (m5 probe). Operator: codex egress E2 (`/ask codex` cluster question). Then release PR (normal,
   Copilot, CI, scope check). Never pull m5 past the promoted REF. Detail: memory-bank/progress.md, docs/plans/v1.49.0-*.
2. **tw-stock-demo v0.0.21 demo host (kgi-vm, friend's VMware, Ubuntu 26.04.1, sudo-rs).** Tailscale grant
   `group:operator → tag:kgi tcp:30300` saved with tests and confirmed on the VM (netmap count 8). Operator ran
   `bootstrap.sh install` + `check` (all PASS = child A E2b) from checkout `~/src/gitrepo/bunsiness/tw-stock-demo`
   (HTTPS origin, `4794e81`, clean). Claude's first `deploy.sh deploy` (as deployer) timed out at 303 s: Grafana
   Running, **`stock-demo-pg-0` never ready** — new P1 docs/bugs/2026-12-09-tw-stock-demo-demo-host-postgres-apparmor-signal-denied.md
   (pg_ctl "could not send stop signal: Permission denied", then stuck "in recovery mode"; 177 kernel AppArmor
   DENIED signal events; AppArmor 5.0.2, k3s runc 1.5.3). Next: /diagnose (red command, kernel DENIED lines via
   operator sudo or a deployer test pod), fix spec as a v0.0.21 child, proof on kgi-vm. Then redo deploy, child A
   E2a (Claude) + E3 (operator Grafana screenshot), child B E2–E4. Every kubectl on the VM warns
   `/etc/rancher/k3s/config.yaml: permission denied` (harmless, k3s multicall kubectl) — capture as P3.
3. **Child C (one-command install)** docs/plans/tw-stock-demo-v0.0.21-child-c-demo-host-one-command-install.md rev 2
   READY, intents approved ("approved", incl. Claude's live E3). Fable round 1 READY WITH FIXES, Neon NEEDS REWORK —
   all folded; proofs P1–P5 (ssh -t tty, sudo-rs, macOS nc: unresolvable = rc 1 like closed). **DISPATCHED** to Luna
   12-09 ~16:15 PST, slug `tsd-v0021c-demo-host-one-command-install` (tw-stock-demo v0.0.21): watch its exit, then
   /verify-dispatch (test 12 under /bin/bash 3.2 on m4, shellcheck 0.9.0 image, mutants). Its E2 needs the Postgres fix first.
4. **Friend access:** waits on operator's talk with friend; ready recipe = share kgi-vm + `autogroup:shared` →
   tag:kgi tcp:30300 (+ deny 22 test), or group:friend if tagged-node sharing is refused. Viewer account only;
   no admin before contract. Off-host backup after contract / before KGI intraday collection.

- **Dispatches:** tw-stock-demo 1/6 (child C running); k3d-manager counter 11/3 (stale; check before next dispatch).
  Review run `tsd-v0021c-spec-neon` closed.
- **Owed / carried:** quote-escape P2 intents; dr-drill no-path (N1/N2) at next `DR_DRILL_KEEP=1` run; 4 Dependabot
  alerts on main (cross-spawn fix on release branch); KGI SUBINDEX market-hours test; Cloudflare/Hostinger
  outside-in check plan; honeytoken spec; next groom: shellcheck version parity in verification.
- **Standing facts:** archives `memory-bank/archive/activeContext-2026-12-09.md` (today's earlier blocks),
  `-2026-12-08b.md`, `-2026-12-08.md`. Hub ssh host `m5-air.local`. Landing model `anthropic/claude-opus-5-5`.
  kgi-vm identifiers (IP, user, tailnet name) never in repos or memory files. Doc text is pinned by tests: grep
  `scripts/tests` before editing a doc. Operator's `rm` is `rm -i`: use `rm -f`. Lint shell with CI's shellcheck
  0.9.0 (pinned image) when verifying. Live evidence lines must match `prior_art.py` `_LIVE_EVIDENCE_RE` plus
  `**Fix commit:**`. Webhook.bats under bash 3.2 can hang at test 24 (port 17443).

