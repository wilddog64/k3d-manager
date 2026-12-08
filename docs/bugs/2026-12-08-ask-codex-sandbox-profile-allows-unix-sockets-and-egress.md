# /ask codex: the codex sandbox profile has no network rule (Docker socket and any host reachable)

**Status:** OPEN — captured 2026-12-08 by Claude from Neon's review of the egress spec (`v149-ask-egress-spec-neon`, finding 1)
**Priority:** P1 (security; same escape as the /ask claude docker-socket bug, through the codex child)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-08 (design: what codex itself needs on the network)
**Prior art:** `docs/bugs/2026-12-08-ask-sandbox-reaches-docker-daemon-via-unix-socket.md` (manual) — same class, other child; `make find-similar-docs` unavailable (no embeddings credential)
**Category:** security, OWASP A01 / A05; zero-trust track

## What

`/ask codex` does not use `bin/k3dm-ask-bash`. `scripts/lib/webhook/agent.py:1055-1067` runs
`codex exec --dangerously-bypass-approvals-and-sandbox` under `sandbox-exec -p _codex_sandbox_profile(...)`. That profile
(`agent.py:288-305`) is `(allow default)` plus file rules and
`(deny file-write-flags file-write-acl job-creation appleevent-send lsopen user-preference-write)`. It has **no
`network-*` rule**.

So a command the codex agent runs can reach:
- the Docker daemon (`~/.orbstack/run/docker.sock`; a unix-socket connect is not a file read), giving a full escape;
- any outside host.

Not exercised live. This follows from the profile text and from the m4 probes on 2026-12-08 that underpin
`docs/plans/v1.49.0-fix-ask-sandbox-network-egress.md`.

## Why it is not the same fix

The codex process itself runs inside this profile. It needs outbound HTTPS to its API, and DNS (the mDNSResponder
unix socket), so `(deny network-outbound)` would stop codex working. SBPL cannot allow by remote hostname, only
`localhost` or `*` with a port.

## Fix direction (needs proof first)

1. Deny unix-socket connects except `/private/var/run/mDNSResponder` (and any others codex proves it needs), which
   closes the Docker escape.
2. For outbound TCP:
   - either allow only `*:443`, which narrows egress but still reaches any host on 443;
   - or route codex through a local egress proxy that allows only its API host, so the profile allows only
     `localhost:<proxy port>`.
3. Deny `network-bind` / `network-inbound`.
4. Probe each rule with a real `codex exec` under the profile on the hub's macOS before speccing.
