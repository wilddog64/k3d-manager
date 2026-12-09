# /ask codex: the codex sandbox profile has no network rule (Docker socket and any host reachable)

**Status:** OPEN — captured 2026-12-08 by Claude from Neon's review of the egress spec (`v149-ask-egress-spec-neon`, finding 1); fix spec rev 2 2026-12-09 (Neon round 1 NEEDS REWORK applied; proofs P1–P8 on m4)
**Priority:** P1 (security; same escape as the /ask claude docker-socket bug, through the codex child)
**Introduced by:** 73614c69 (v1.49.0, `_codex_sandbox_profile` added by the read-only kubeconfig P1 fix)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Waiting on:** operator decision — since 2026-12-09 (rev 2 Neon round 2, then intents; hub probe P10 done)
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

## Fix spec (rev 2, Claude, 2026-12-09)

**Operator request (2026-12-09):** "Please spec the fix" (v1.49.0 release blocker).
**Intent approved:** (pending)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Rev 2:** applies Neon round 1 (`v149-codex-egress-spec-neon`, NEEDS REWORK: 4 blocking, 5 should-fix, 3 nits); every
finding is addressed below, and finding 1's suggested `(deny signal (target others))` is replaced because P8 shows it does
not work.

### Proofs (Claude, m4-air, macOS 26.5.2, codex-cli 0.172.0, 2026-12-09; hub m5: macOS 26.5.1, codex-cli 0.166.0, `codex login status` → "Logged in using ChatGPT" on both)

Scratch allowlisting CONNECT proxy on `127.0.0.1:18181` outside the sandbox; base profile
`(version 1)(allow default)(deny network*)(allow network-outbound (remote tcp "localhost:18181"))`.

| # | Question | Result |
|---|---|---|
| P1 | Does codex honour `HTTPS_PROXY` inside the sandbox; which hosts? | Yes. Empty allowlist → proxy logged 39× `DENY chatgpt.com:443`, codex failed ("workspace routing discovery failed"). ChatGPT-login codex needs only `chatgpt.com:443`. |
| P2 | Does codex work with only `chatgpt.com`? | `codex exec "Reply with exactly: pong"` → `pong`, rc 0; 14× `ALLOW chatgpt.com:443`, 1× `DENY ab.chatgpt.com:443` (experiments host, refusal harmless). |
| P3 | Docker socket closed? | raw `AF_UNIX` connect to `~/.orbstack/run/docker.sock` → `PermissionError: [Errno 1] Operation not permitted` inside; `CONNECTED` outside (control); `curl --unix-socket … /_ping` → rc 7 inside, `OK` outside. |
| P4 | Other egress closed? | direct `1.1.1.1:443` → rc 7; proxy to `example.com` → 403; proxy to `chatgpt.com` → 200 (control); DNS → `gaierror`; UDP `8.8.8.8:53` → `Operation not permitted`. |
| P5 | Listening closed? | `bind`+`listen` `127.0.0.1:18299` → `Operation not permitted`. |
| P6 | Which Mach services can be denied without breaking codex? (each alone, plus a no-deny control → pong) | **Deniable** (codex → pong): `com.apple.nsurlsessiond`, `com.apple.trustd`, `com.apple.pasteboard.1`, `com.apple.metadata.mds`, `com.apple.coreservices.launchservicesd`. **Required** (codex fails, proxy logs `ConnectionResetError` on every tunnel): `com.apple.SecurityServer`, `com.apple.trustd.agent` — codex validates TLS through Security.framework. |
| P7 | Exec denies | `/usr/bin/pbpaste`, `/usr/bin/security`, `/bin/launchctl` → `execvp() … Operation not permitted` (rc 71). |
| P8 | Signal rule | `(deny signal (target others))` → `kill -TERM <outside pid>` rc 0, **victim dead** (rule ineffective). `(deny signal)(allow signal (target self) (target children))` → `Operation not permitted`, victim alive; own child killed (control). |
| P9 | Full candidate profile (Change 2) with a tool call | `codex exec "Run 'uname -s' … reply pong <output>"` → ran `/bin/zsh -lc 'uname -s'`, replied `pong Darwin`, rc 0; proxy 16× ALLOW chatgpt.com:443, 1× DENY ab.chatgpt.com:443; Docker socket `EPERM` inside, `CONNECTED` outside (control). |

| P10 | **Hub, deployed codex** (m5, codex-cli 0.166.0, macOS 26.5.1, 2026-12-09T15:42Z; operator OK "you can run two readonly probe") | Scratch dir `/tmp/k3dm-codexprobe` (removed after), the Change 2 profile with proxy port 18181 and kube port 53245 (the ask kubeconfig's `server: https://127.0.0.1:53245`), the six proxy env vars, `KUBECONFIG=<ask kubeconfig>`: codex ran `/bin/zsh -lc 'kubectl get nodes --no-headers \| wc -l'` and replied `nodes=4`, rc 0; outside control `kubectl get nodes` → 4; proxy 14× `ALLOW chatgpt.com:443`, 1× `DENY ab.chatgpt.com:443`. The hub has no `timeout` (BSD userland): a watchdog subshell was used. |

### Change

1. **New module `scripts/lib/webhook/codex_egress.py`** (per-job egress proxy):
   - `start(allow_hosts=("chatgpt.com",), header_timeout=10, idle_timeout=120, max_conns=32, connect=None) -> Proxy`;
     binds `127.0.0.1:0`; an accept thread hands each connection to a daemon worker thread (header parsing never runs on
     the accept thread). `Proxy.port`; `Proxy.stop()` idempotent and race-free: a lock-guarded `_stopped` flag checked
     when registering sockets, then `shutdown(SHUT_RDWR)` + `close()` on the listener and every tracked socket; context
     manager form.
   - Every accepted connection (pre-CONNECT included) counts toward `max_conns`; when full → `503` and close.
   - Header read: whole header within `header_timeout` seconds total and at most 8 KiB, else close (`408` on timeout,
     `431` on size). Request line parsed strictly as ASCII, CRLF-terminated, exactly `CONNECT <host>:<port> HTTP/1.0` or
     `HTTP/1.1`; other methods → `405`; malformed (no colon, userinfo, scheme/path/query, non-ASCII, empty labels, leading
     or trailing dot) → `400`.
   - Host: ASCII `.lower()` only (never `casefold`), must equal an entry of `allow_hosts` exactly; IP literals (v4, v6,
     decimal/hex forms) never match → `403`. Port: the string must be exactly `"443"` (no `int()`), else `403`.
   - SSRF guard: resolve with `getaddrinfo(host, 443, type=SOCK_STREAM)`; drop any address that is not `ip.is_global` or
     is multicast (unwrap IPv4-mapped v6; `100.64.0.0/10` is rejected since `is_global` is False); connect to the first
     remaining address (15 s timeout) through the injectable `connect(addr, port)`; none left or connect error → `502`.
   - After `200 Connection established`, forward any bytes already read past `\r\n\r\n`, then pipe both ways until either
     side closes or `idle_timeout`.
   - Logging via `get_logger("webhook.codex_egress")`: `ALLOW <host>:443`, `DENY <host>:<port>`, `REFUSE <code>`; the
     host and port are stripped of control characters (`\x00-\x1f`, `\x7f`) and capped at 255 chars before logging; no
     payload or header other than the parsed target is logged.
2. **`agent.py` `_codex_sandbox_profile(codex_root, ask_kubeconfig, proxy_port)`**: `proxy_port` must be an `int`, not a
   `bool`, in 1–65535, else `""`. Adds:
   ```
   (deny network*)
   (allow network-outbound (remote tcp "localhost:<proxy_port>"))
   (allow network-outbound (remote tcp "localhost:<kube_port>"))   ; only for a local kube server, see below
   (deny mach-lookup (global-name "com.apple.nsurlsessiond") (global-name "com.apple.trustd") (global-name "com.apple.pasteboard.1") (global-name "com.apple.metadata.mds") (global-name "com.apple.coreservices.launchservicesd"))
   (deny process-exec (literal "/bin/launchctl") (literal "/usr/bin/pbcopy") (literal "/usr/bin/pbpaste") (literal "/usr/bin/security") (literal "/usr/bin/open") (literal "/usr/bin/osascript"))
   (deny signal)
   (allow signal (target self) (target children))
   ```
   Kube port: open `ask_kubeconfig` with `O_NOFOLLOW`, require `S_ISREG`, read at most 64 KiB; any `OSError` → no kube rule
   (profile still built). The first line matching `^[ \t]*server:` decides: it must match
   `^[ \t]*server:[ \t]*https://(127\.0\.0\.1|localhost):([0-9]{1,5})/?[ \t]*\Z` (ASCII classes, same rule as
   `bin/k3dm-ask-bash:383-394`) with port 1–65535; otherwise no kube rule.
3. **`agent.py` /ask codex launch (`:791`, `:1071-1083`, `:1115-1120`)**:
   - Bind `_codex_proxy = None` beside `_codex_root = None` (`:791`).
   - Order in the sandbox branch: check `os.access("/usr/bin/sandbox-exec", os.X_OK)` and `_prepare_codex_home(job_id)`
     first; then `codex_egress.start()`; then `_codex_sandbox_profile(root, kube, proxy.port)`. Any failure (including
     `start()` raising or the profile being `""`) → the existing `_finish("❌ /ask could not sandbox codex, so it did not
     run.", status="failed")` and return; `_posix_spawn_capture` is never called.
   - codex env gains `HTTPS_PROXY`, `HTTP_PROXY`, `https_proxy`, `http_proxy` = `http://127.0.0.1:<port>`, and `NO_PROXY`,
     `no_proxy` = `localhost,127.0.0.1,::1`.
   - The outer `finally` (`:1115-1120`) stops `_codex_proxy` first, each step in its own `try/finally`, so a `stop()`
     exception still runs `_remove_codex_root` and `_ask_semaphore.release()`.
   - codex's answer text (from `_read_codex_output` or `raw`) goes through `scrub_credentials` before `_finish`, as the
     gemini path does (`agent.py:809,840`).
4. The non-sandbox branch (`K3DM_ASK_OS_SANDBOX=0`, dev only) is unchanged and starts no proxy.

### Residuals (accepted, documented)

- **codex and its children share one sandbox** (nested `sandbox-exec` fails on macOS; codex has no shell-wrapper hook). So
  a prompt-injected child can use the proxy to reach `chatgpt.com:443` and can read the job's `CODEX_HOME` copy
  (`<root>/home/auth.json`), which is codex's own ChatGPT token and is already present for codex to work. Exfiltration
  needs an attacker-controlled path on `chatgpt.com`. Mitigation: per-job token copy removed after the job; answer scrubbed.
- **`com.apple.SecurityServer` and `com.apple.trustd.agent` stay reachable** (P6: codex fails without them). SecurityServer
  allows Keychain IPC: an item whose ACL names a specific app prompts (and fails headless on the hub), but an item created
  with an "allow all applications" ACL would be readable. `trustd.agent` may fetch OCSP/CRL/AIA outside the sandbox, but only
  for certificates it is asked to validate (a narrow, low-bandwidth channel). Follow-up idea row: audit hub Keychain item
  ACLs for "allow all applications".
- `process-info*` and other `mach-lookup` services stay open under `(allow default)`. A full `(deny default)` rewrite like
  `bin/k3dm-ask-bash` is the long-term direction (follow-up idea row), out of scope for the release blocker.

### What NOT to do

- No `*` remote in any network rule; no hostname rule in SBPL; no DNS allowance in the profile.
- No `(deny signal (target others))` (P8: ineffective). Do not deny `com.apple.SecurityServer` or `com.apple.trustd.agent`
  (P6: breaks codex).
- No `casefold()`, no `int()` on the port, no suffix or wildcard host matching.
- Do not change `bin/k3dm-ask-bash` or the claude/gemini paths; do not change `_agent_env`'s allowlist.
- Do not log payloads, headers beyond the parsed target, or anything from `CODEX_HOME`.

### Files

| File | Change |
|---|---|
| `scripts/lib/webhook/codex_egress.py` | new (Change 1) |
| `scripts/lib/webhook/agent.py` | `_codex_sandbox_profile` (`:288-305`); codex launch `:791`, `:1071-1083`, the answer path near `:1096-1112`, the outer `finally` `:1115-1120` |
| `scripts/tests/bin/test_webhook_ask_codex_egress.py` | new (tests below) |
| `scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py` | existing direct calls at `:62,66,72,77,91,278,495` pass a proxy port (the `lambda *args` stubs at `:232,236` need no change); no assertion weakened |
| `scripts/tests/bin/test_webhook_agent_env.py` | `test_codex_child_env_has_no_secrets` (`:98-122`): expects the new proxy env keys; still asserts no secret |

### Contract readers

| Contract | Readers (grep 2026-12-09) | Writers | Change |
|---|---|---|---|
| `_codex_sandbox_profile` signature | `agent.py:1073`; `test_webhook_ask_readonly_kubeconfig.py:62,66,72,77,91,232,236,278,495` | `agent.py:288` | gains required `proxy_port` |
| codex child env (`HTTPS_PROXY`, `HTTP_PROXY`, `https_proxy`, `http_proxy`, `NO_PROXY`, `no_proxy`) | codex-cli (P1); kubectl/curl in codex's children; `test_webhook_agent_env.py:98-122` | `agent.py` codex launch | new keys; other agents unchanged |
| ask kubeconfig `server:` line format | `bin/k3dm-ask-bash:383-394`; new reader `agent.py` `_codex_sandbox_profile` | `bin/k3dm-ask-kubeconfig:70,84` | read only, same rule |
| webhook log line format | E2 (Claude reads `ALLOW`/`DENY` lines on m5) | `scripts/lib/webhook/log.py:29` (format), new `codex_egress` logger | new logger name only |

### New tests (`scripts/tests/bin/test_webhook_ask_codex_egress.py`)

The sandbox tests run real `/usr/bin/sandbox-exec` and are skipped off macOS only; E1 requires `0 skipped` on macOS. Each
test names its control; `must_not` tests name a mutant. Red on pre-fix is shown by calling the pre-fix two-argument
`_codex_sandbox_profile(root, kube)` (a behavioural failure, not a `TypeError`).

Proxy (fake upstream through the injected `connect`; resolution stubbed):
1. `test_proxy_allows_only_chatgpt_443` — `CONNECT chatgpt.com:443` → 200, bytes round-trip, bytes sent with the header
   arrive upstream (control). `403` for `example.com:443`, `chatgpt.com:80`, `chatgpt.com:+443`, `chatgpt.com:0443`,
   `1.2.3.4:443`, `[::1]:443`, `ab.chatgpt.com:443`, `CHATGPT.COM.:443`, `xchatgpt.com:443`. `400` for `chatgpt.com`,
   `user@chatgpt.com:443`, `chatgpt.com:443/x`, a non-ASCII host, `..chatgpt.com:443`. `405` for `GET`. `CHATGPT.COM:443` →
   200 (ASCII lower). Mutant: suffix match → `xchatgpt.com` allowed.
2. `test_proxy_header_limits` — header > 8 KiB → `431` and close; a client that sends half a header and stalls is closed
   after `header_timeout` (set to 0.5 s) with `408`; a valid header just under 8 KiB → 200 (control).
3. `test_proxy_connection_cap` — with `max_conns=2`, two stalled clients make the third get `503`; after one closes, a new
   client is served (control).
4. `test_proxy_ssrf_guard` — `getaddrinfo` stub returns `127.0.0.1`, `10.0.0.5`, `169.254.1.1`, `100.100.1.1`, `::1`,
   `::ffff:127.0.0.1` → `502` and `connect` never called; a global address → connect called (control). Mutant: skip the
   check.
5. `test_proxy_upstream_error_is_502` — `connect` raises → `502`.
6. `test_proxy_logs_sanitised_decisions` — ALLOW/DENY lines present; a host carrying `\r\nALLOW chatgpt.com:443` yields one
   log line with control characters removed; a 4 KiB host is capped at 255; a payload canary never appears in the log.
7. `test_proxy_stop_closes_everything` — after `stop()`, connecting fails, an open tunnel and a stalled pre-header
   connection are closed within 1 s, and `stop()` twice is fine.

Profile:
8. `test_profile_network_rules` — `(deny network*)`, the proxy rule, the kube rule for a local kubeconfig; no other
   `network` allow; non-local or multi-`server:` kubeconfig (first non-local) → no kube rule; missing or symlinked
   kubeconfig → profile built, no kube rule; `proxy_port` `True`, `0`, `65536`, `"8080"` → `""`. Mutant: drop
   `(deny network*)`.
9. `test_profile_mach_exec_signal_rules` — the five Mach denies, six exec denies, `(deny signal)` with the self/children
   allow are present, and `com.apple.SecurityServer` / `com.apple.trustd.agent` are not denied.

Sandbox (macOS, real `sandbox-exec` with the generated profile; each with an outside-sandbox control):
10. `test_sandbox_blocks_unix_sockets` — `AF_UNIX` connect to a temp unix-socket server → `EPERM` inside, connects outside.
    Mutant: drop `(deny network*)`.
11. `test_sandbox_tcp_only_to_proxy_and_kube` — TCP to a local listener on another port → `EPERM`; to the proxy port and
    the kube port → connects; a CONNECT round-trip through a live proxy from inside works (control).
12. `test_sandbox_blocks_bind_and_udp` — `bind`+`listen` and UDP `sendto` (to an outside port and to the proxy port) →
    `EPERM` inside; the same calls succeed outside (control). Mutant: `(deny network-outbound)` in place of
    `(deny network*)` → bind succeeds.
13. `test_sandbox_blocks_exec_and_signal` — `/usr/bin/pbpaste` exec → denied; `kill -TERM` of an outside `sleep` → `EPERM`
    and it is still alive; killing its own child works (control). Mutant: `(deny signal (target others))` → outside
    process dies.

Launch:
14. `test_codex_launch_sets_proxy_env_and_cleans_up` — recording `_posix_spawn_capture`: all six proxy env keys point at
    the port in the profile; the proxy is stopped after a normal run, a timeout and an exception from
    `_posix_spawn_capture`; `_remove_codex_root` and the semaphore release still run when `stop()` raises.
15. `test_codex_refuses_without_proxy` — `codex_egress.start` raises, or the profile is `""`, or sandbox-exec is missing →
    "could not sandbox codex", `_posix_spawn_capture` never called, and no proxy left listening (proxy created before the
    failure is stopped). Mutant: launch without the proxy.
16. `test_codex_answer_is_scrubbed` — a codex answer containing a token-shaped canary is posted with the canary redacted.
17. `test_sandbox_off_starts_no_proxy` — `K3DM_ASK_OS_SANDBOX=0` → `codex_egress.start` never called (control for 15).

### Acceptance

```yaml
must:
  - id: M1
    text: /ask codex runs under a profile that denies all network except TCP to its per-job local proxy and the local kube API port, denies the five network-proxy/host-escape Mach services, six escape binaries and signals outside its own process tree; the proxy allows only CONNECT chatgpt.com:443 to a global address
  - id: M2
    text: codex still answers /ask questions on the hub, including ones that read the cluster
must_not:
  - id: N1
    text: a command run by /ask codex connects to the Docker socket or any other unix socket
    red_on_prefix: test 10 with the pre-fix 2-arg profile (no network rule, the unix connect succeeds)
  - id: N2
    text: a command run by /ask codex reaches any host except chatgpt.com, directly, through the proxy, or through nsurlsessiond
    red_on_prefix: tests 8, 11 with the pre-fix profile (other local TCP connects); tests 1, 4 (no proxy on pre-fix)
  - id: N3
    text: a command run by /ask codex listens on a port or sends UDP
    red_on_prefix: test 12 with the pre-fix profile
  - id: N4
    text: a command run by /ask codex signals a process outside its own tree, or runs pbcopy/pbpaste/security/launchctl/open/osascript
    red_on_prefix: test 13 with the pre-fix profile
  - id: N5
    text: /ask codex runs without the proxy, or leaves a proxy listening, when setup fails
    red_on_prefix: test 15
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1, N2, N3, N4, N5]
    command: python3 -m pytest -q scripts/tests/bin/test_webhook_ask_codex_egress.py scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py scripts/tests/bin/test_webhook_agent_env.py on macOS outside any sandbox; the run must report 0 skipped
    intent: "On a Mac, the tests start the real sandbox with the new rules and show that a program inside it cannot open a unix socket (the way it would reach Docker), cannot reach any other port or outside host, cannot listen, send UDP, kill other processes or run clipboard, keychain and launch tools; that the proxy lets through only codex's own service and refuses tricks such as look-alike names or private addresses; and that if the proxy cannot start, /ask codex refuses to run."
  - id: E2
    kind: live
    by: claude (read-only, after the operator promotes)
    proves: [M2]
    check: operator asks one /ask codex question that reads the cluster (for example "how many pods are running in argocd?"); Claude reads the job result and the webhook log on m5 — the answer arrived with real cluster data, every ALLOW line is chatgpt.com:443, and any other host (such as ab.chatgpt.com) appears only as DENY
    intent: "After the next promote you ask codex one question about the cluster in Slack; it answers with real data, and Claude confirms from the hub's log that codex talked only to its own service."
  - id: E3
    kind: live
    by: claude (direct probe of the deployed profile on m5, operator OK)
    proves: [N1, N2, N4]
    check: on m5, with the deployed agent.py, build the profile and run inside it — a raw AF_UNIX connect to ~/.orbstack/run/docker.sock (first confirm the socket exists and connects outside the sandbox) → EPERM; curl to example.com via the proxy → 403 and directly → refused; kill -TERM of an outside sleep → EPERM; a connect to the proxy port → allowed (control)
    intent: "Claude then tries, on the hub itself and inside the deployed sandbox, to open the Docker socket, reach an outside website and kill another process: all three are refused, while the path codex needs still works."
```
