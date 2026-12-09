# /ask codex: the codex sandbox profile has no network rule (Docker socket and any host reachable)

**Status:** OPEN — captured 2026-12-08 by Claude from Neon's review of the egress spec (`v149-ask-egress-spec-neon`, finding 1); fix spec rev 1 2026-12-09 (proofs P1–P5 on m4), blind review next
**Priority:** P1 (security; same escape as the /ask claude docker-socket bug, through the codex child)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-09 (spec rev 1; Neon review, then intents)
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

## Fix spec (rev 1, Claude, 2026-12-09)

**Operator request (2026-12-09):** "Please spec the fix" (v1.49.0 release blocker).
**Intent approved:** (pending)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`

### Proofs (Claude, m4-air, macOS 26.5.2, codex-cli 0.172.0, 2026-12-09; hub m5: macOS 26.5.1, codex-cli 0.166.0, `codex login status` → "Logged in using ChatGPT" on both)

Scratch allowlisting CONNECT proxy (`127.0.0.1:18181`, outside the sandbox) and the candidate profile
`(version 1)(allow default)(deny network*)(allow network-outbound (remote tcp "localhost:18181"))`:

| # | Question | Result |
|---|---|---|
| P1 | Does codex honour `HTTPS_PROXY` inside the sandbox, and which hosts does it need? | Yes. With an empty allowlist the proxy logged 39× `DENY chatgpt.com:443` and codex failed ("workspace routing discovery failed"). ChatGPT-login codex needs only `chatgpt.com:443`. |
| P2 | Does codex work with only `chatgpt.com` allowed? | Yes: `codex exec "Reply with exactly: pong"` → `pong`, rc 0; proxy log 14× `ALLOW chatgpt.com:443`, 1× `DENY ab.chatgpt.com:443` (experiments host; refusing it did not break the run). |
| P3 | Is the Docker socket closed? | `curl --unix-socket ~/.orbstack/run/docker.sock http://x/_ping` → rc 7 inside; raw `AF_UNIX` connect → `PermissionError: [Errno 1] Operation not permitted` inside, `CONNECTED` outside (control); `_ping` outside → `OK`. |
| P4 | Is other egress closed? | direct TCP `1.1.1.1:443` (no proxy) → rc 7; via proxy to `example.com` → `403` (proxy `DENY example.com:443`); via proxy to `chatgpt.com` → 200 (control); DNS lookup → `gaierror`; UDP to `8.8.8.8:53` → `Operation not permitted`. |
| P5 | Is listening closed? | `bind`+`listen` on `127.0.0.1:18299` → `Operation not permitted`. |

**Owed before dispatch (deployed version):** P2 repeated on the hub (m5, codex 0.166.0) in a scratch directory — one
`codex exec` under the same profile and proxy; needs the operator's OK (it runs on the hub).

### Change

1. **New module `scripts/lib/webhook/codex_egress.py`** — a per-job egress proxy (modular-first):
   - `start(allow_hosts=("chatgpt.com",), idle_timeout=120, max_tunnels=32) -> Proxy` binds `127.0.0.1:0` (OS-chosen
     port), runs an accept thread; `Proxy.port`, `Proxy.stop()` (closes the listener and every tunnel; idempotent),
     context-manager form.
   - Accepts only `CONNECT <host>:443 HTTP/1.x`. Refuses with 403: any host not exactly in `allow_hosts` (case-folded,
     no trailing dot, no IP literal), any port but 443; refuses with 405 any other method; drops headers over 8 KiB.
   - The upstream connect goes through an injectable `connect(host, port)` (default `socket.create_connection` with a
     15 s timeout) so tests use a local fake upstream.
   - Each decision is logged as `ALLOW <host>:443` or `DENY <host>:<port>` to the webhook log; no request body is read
     or logged.
2. **`agent.py` `_codex_sandbox_profile(codex_root, ask_kubeconfig, proxy_port)`** — new required `proxy_port`; returns
   `""` (fail closed) unless it is an int 1–65535. Adds to the profile:
   ```
   (deny network*)
   (allow network-outbound (remote tcp "localhost:<proxy_port>"))
   (allow network-outbound (remote tcp "localhost:<kube_port>"))   ; only if the ask kubeconfig server is https://127.0.0.1|localhost:<port>
   ```
   The kube port is parsed with the same rule as `bin/k3dm-ask-bash:383-394` (first `server:` line; localhost or
   127.0.0.1 only; 1–65535); any other server adds no rule.
3. **`agent.py` /ask codex launch (`:1071-1081`)** — inside the sandbox branch: start the proxy before building the
   profile; if it fails, `_finish("❌ /ask could not sandbox codex, so it did not run.", status="failed")` and return
   (same message as today). Add to the codex `env`: `HTTPS_PROXY` and `HTTP_PROXY` = `http://127.0.0.1:<port>`,
   `NO_PROXY` and `no_proxy` = `localhost,127.0.0.1` (kubectl to the local API must not go through the proxy). Stop the
   proxy in a `finally` after `_posix_spawn_capture` returns (including timeout).
4. The non-sandbox branch (`K3DM_ASK_OS_SANDBOX=0`, dev only) is unchanged.

### What NOT to do

- No `(allow network-outbound (remote tcp "*:443"))` or any `*` remote: that reaches every host.
- No hostname rule in SBPL (not supported); no DNS allowance in the profile (the proxy resolves).
- Do not change `bin/k3dm-ask-bash` or the claude/gemini paths; do not touch `_agent_env`'s allowlist beyond the codex
  env dict.
- Do not log CONNECT payloads, headers beyond the request line, or anything from `CODEX_HOME`.

### Files

| File | Change |
|---|---|
| `scripts/lib/webhook/codex_egress.py` | new (Change 1) |
| `scripts/lib/webhook/agent.py` | `_codex_sandbox_profile` (`:288-305`) and the codex launch (`:1071-1081`) |
| `scripts/tests/bin/test_webhook_ask_codex_egress.py` | new (tests below) |
| `scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py` | existing calls `_codex_sandbox_profile(job, kube)` at `:62,66,72,77,91,278,495` gain a proxy port; the monkeypatched lambdas at `:232,236` accept the new arg. No assertion is weakened. |

### Contract readers

| Contract | Readers (grep 2026-12-09) | Writers | Change |
|---|---|---|---|
| `_codex_sandbox_profile(codex_root, ask_kubeconfig)` signature | `agent.py:1073`; `test_webhook_ask_readonly_kubeconfig.py:62,66,72,77,91,232,236,278,495` | `agent.py:288` | gains required `proxy_port` |
| codex child env `HTTPS_PROXY`/`HTTP_PROXY`/`NO_PROXY` | codex-cli (P1), kubectl/curl in codex's children | `agent.py` codex launch | new; other agents' env unchanged |

### New tests (`scripts/tests/bin/test_webhook_ask_codex_egress.py`)

Behavioural; the sandbox tests run real `/usr/bin/sandbox-exec` and skip off macOS (like the existing ones). Each names
its control and mutant.

1. `test_proxy_allows_only_chatgpt_443` — fake upstream: `CONNECT chatgpt.com:443` → `200` and bytes round-trip;
   `example.com:443`, `chatgpt.com:80`, `1.2.3.4:443`, `chatgpt.com.:443`, `ab.chatgpt.com:443` → `403`; `GET` → `405`.
   Mutant: suffix match instead of exact.
2. `test_proxy_logs_decisions_without_payload` — ALLOW/DENY lines present; a canary sent through the tunnel never
   appears in the log.
3. `test_proxy_stop_closes_listener_and_tunnels` — after `stop()`, connecting to the port fails and an open tunnel is
   closed; `stop()` twice is fine.
4. `test_profile_denies_network_and_allows_only_local_ports` — profile has `(deny network*)`, the proxy rule, the kube
   rule for a localhost kubeconfig, and no other `network` allow; a non-local kube server adds none; bad `proxy_port`
   → `""`. Mutant: drop `(deny network*)`.
5. `test_sandbox_blocks_unix_socket_and_other_tcp` (macOS) — under the generated profile: `AF_UNIX` connect to a temp
   unix-socket server → `EPERM`; TCP to a local listener on another port → `EPERM`; TCP to the proxy port → connects
   (control); the same unix connect outside the sandbox → connects (control). Mutant: drop `(deny network*)` → the
   unix connect succeeds.
6. `test_sandbox_blocks_bind_and_udp` (macOS) — `bind`+`listen` and a UDP `sendto` inside → `EPERM`.
7. `test_codex_launch_sets_proxy_env_and_stops_proxy` — monkeypatch `_posix_spawn_capture` to record `cmd`/`env`:
   `HTTPS_PROXY`/`HTTP_PROXY` point at the proxy port in the profile, `NO_PROXY` has `localhost,127.0.0.1`; the proxy
   is stopped after the call, also when it reports a timeout.
8. `test_codex_refuses_when_proxy_fails` — `codex_egress.start` raises → the job finishes with the "could not sandbox
   codex" message and `_posix_spawn_capture` is never called. Mutant: fall through to launching without the proxy.

### Acceptance

```yaml
must:
  - id: M1
    text: /ask codex runs under a profile that denies all network except TCP to its per-job local proxy and the local kube API port, with the proxy allowing only CONNECT chatgpt.com:443
  - id: M2
    text: codex still answers /ask questions on the hub
must_not:
  - id: N1
    text: a command run by /ask codex connects to the Docker socket or any other unix socket
    red_on_prefix: test 5 (pre-fix profile has no network rule, the unix connect succeeds)
  - id: N2
    text: a command run by /ask codex reaches any host except chatgpt.com, directly or through the proxy
    red_on_prefix: tests 1, 4, 5 (pre-fix has no proxy and no deny)
  - id: N3
    text: a command run by /ask codex listens on a port or sends UDP
    red_on_prefix: test 6
  - id: N4
    text: /ask codex runs without the proxy when the proxy cannot start
    red_on_prefix: test 8
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1, N2, N3, N4]
    command: python3 -m pytest -q scripts/tests/bin/test_webhook_ask_codex_egress.py scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py (on macOS, so the sandbox tests run)
    intent: "On a Mac, the tests start the real sandbox with the new rules and show that a program inside it cannot open the Docker socket, cannot reach any outside host except through the proxy, cannot listen or send UDP, and that the proxy lets through only codex's own service; if the proxy cannot start, /ask codex refuses to run."
  - id: E2
    kind: live
    by: claude (read-only, after the operator promotes)
    proves: [M2]
    check: operator asks one /ask codex question in Slack; Claude reads the job result and the webhook log on m5 — the answer arrived, and the log shows only ALLOW chatgpt.com:443 decisions
    intent: "After the next promote you ask codex one normal question in Slack; it answers as before, and Claude confirms from the hub's log that codex talked only to its own service."
  - id: E3
    kind: live
    by: claude (direct probe of the deployed profile on m5, operator OK)
    proves: [N1, N2]
    check: on m5, build the profile with the deployed agent.py and run, inside it, a raw unix-socket connect to the Docker socket and a curl to example.com through the proxy and directly -> all refused; a connect to the proxy port -> allowed (control)
    intent: "Claude then tries, on the hub itself and inside the deployed sandbox, to open the Docker socket and to reach an outside website: both are refused, while the path codex needs still works."
```
