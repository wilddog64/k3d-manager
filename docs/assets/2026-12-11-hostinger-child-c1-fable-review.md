# Fable blind review — Hostinger child c1 rev 1 (2026-12-11)

Verdict READY WITH FIXES; no consumer breakage found (Linux unaffected: agents load only on Darwin, `tunnel.sh:232`).
Blocking, each checked by Claude:
1. `tunnel.sh:8-11` sources `vars.sh` before `:15`, so test 1 only exercised `vars.sh` → test 1b without `vars.sh`.
2. A wrapper-reading check fails open (wrappers only since `401e4eca`; `K3DM_AGENT_LOAD=0` leaves a stale wrapper) →
   decide from the running process, fail closed, test 4b.
3. Validation placement unspecified → `tunnel_start` before the early return and top of `_tunnel_write_plist`.
Should-fix folded: refresh paths stop first (E2 proves M1 only; M2 offline); readers `k3s-aws.sh:159,453`,
`cluster-down:131`, `hub-new:100`, `cluster-refresh:227-228`; `docs/howto/launchd-daemons.md:109,122`; stop a non-launchd
autossh before rewrite; fixture details; m4 agents checked live; existing test `tunnel.bats:144` must stub the check.
