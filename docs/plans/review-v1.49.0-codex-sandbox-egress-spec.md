# Blind review brief — /ask codex sandbox: deny network except a per-job allowlisting proxy (P1)

**Status:** review brief, 2026-12-09
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "Please spec the fix"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/bugs/2026-12-08-ask-codex-sandbox-profile-allows-unix-sockets-and-egress.md`, section "Fix spec (rev 2)" (round 2: check every round-1 finding is resolved, and look for new gaps; P6-P10 are the new proofs). Risk:
high (security boundary for an agent that runs shell commands on the hub). Code it changes: `scripts/lib/webhook/agent.py`
(`_codex_sandbox_profile`, the /ask codex launch), new `scripts/lib/webhook/codex_egress.py`. Compare with the claude
path's landed sandbox in `bin/k3dm-ask-bash` (network rule near the kubeconfig parse).

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-08-ask-codex-sandbox-profile-allows-unix-sockets-and-egress.md` | read only (review this) |
| `scripts/lib/webhook/agent.py`, `bin/k3dm-ask-bash`, `scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py` | read only (context) |

## Questions

1. **Escape paths left:** with `(allow default)` plus `(deny network*)` and two localhost TCP allows, is there any way
   for a codex child to reach the Docker daemon, another unix socket, the internet, or a local service (e.g. other
   localhost ports, XPC/mach services that proxy network)? Is the residual (children can use the proxy to reach
   chatgpt.com, and can read the job's CODEX_HOME copy) acceptable or does it need a mitigation?
2. **Proxy:** is the CONNECT parser safe (header size, host normalisation, IP literals, IDN, case, trailing dot,
   slowloris, tunnel limits)? Any SSRF via the proxy's own resolution?
3. **Fail closed:** every failure (proxy start, bad port, kubeconfig parse) refuses rather than running unsandboxed?
4. **Acceptance:** every `must_not` red on pre-fix with a named mutant; intents true to the checks; missing tests;
   Files and Contract readers complete?

## Output

Findings tagged `BLOCKING | SHOULD FIX | NIT` with section and a one-line fix; verdict `READY`, `READY WITH FIXES` or
`NEEDS REWORK`.
