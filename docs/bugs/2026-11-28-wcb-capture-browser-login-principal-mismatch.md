# wcb-capture: browser logins refused (certificate principal is the email prefix, not the login); sshd.log empty

**Status:** LIVE-VERIFIED 2026-11-28 — fix B `caadee91` (Flash); P-E3 live: operator sitting 2 c5 15:48 PST via One-time PIN cliang@3ai-talk.org, sshd.log 2 'Accepted certificate' lines (Claude counted, principal not read); c4-login1 showed the Cloudflare cert carries 5 principals, one equal to the login
**Fix commit:** caadee91
**Live evidence:** 2026-11-28 · run sitting2-c5-1548PST · env m4-air+iPad-Safari · scenario browser-ssh-otp-login · commit de37f116 · proves fix
**Priority:** P1 (sitting 2 cannot proceed; no workaround: rootd's read-back refuses any hand edit of the sshd config)
**Introduced by:** `7d51ca09` (capture kit a1, root side) via the parent plan's §4 profile table
**Should have been caught by:** spec (the plan assumed the certificate principal equals the login; Cloudflare documents the email prefix)
**Introducing change reviewed:** yes (both)
**Prior art:** `make find-similar-docs` (n/a: vector store unavailable, exact-slug glob none) — none above threshold
**Approval:** operator 2026-11-28: "go ahead to file a P1 then have Fable and Neon review it. after dispatch between Flash and Terra if that works; otherwise, just deploy to flash"

## What happened (operator, m4-air + iPad, 2026-11-28 12:48 PST)

Windows 1–3 up (rootd `install-ca ok`, `up c5`; connector 4 registered connections, 0 errors). iPad Safari →
`https://capture.3ai-talk.org` → GitHub → Cloudflare's browser terminal asked for a **private key**. The connector log
shows `origin connection established` to `ssh://localhost:42723` at 20:48:00Z; the unified log shows `sshd-auth`
`Retrieve User by Name` at 12:48:01; `(2)/sshd.log` is 0 bytes.

## Correction — 2026-11-28 (Fable blind review, verified by Claude)

**Cause 1 below is wrong; fix A and child `docs/plans/wcb-principals-fix-a-rootd.md` are withdrawn.** m4-air unified
log (`log show --info --debug`, 12:47:30–12:50:30 PST, OpenSSH_10.2p1; usernames reduced by Claude): connection 1
`Invalid user <U> from 127.0.0.1 port 52965` where `<U>` is 9 characters and not the login (the email prefix), then
`Received disconnect … [preauth]` and `srclimit_penalise … connections without attempting authentication`; connection
2 `Connection closed by authenticating user <login> … [preauth]` (the operator's manual key prompt). No certificate
was ever offered. Cloudflare's browser terminal logs in **as the email prefix**, matching the doc sentence quoted
below ("the user's email address prefix needs to matches their Unix username"); a principals command cannot change
the username. Fix B (`-e`) stands (Fable: approve unchanged). The replacement is an operator decision: an Access
identity whose prefix equals the login, re-scoping, or a scratch local account.

**Operator decision 2026-11-28:** "cliang@3ai-talk.org (Recommended)" — Cloudflare Email Routing forwards
`cliang@3ai-talk.org` to the operator's mailbox (domain had no MX records, `dig +short MX` empty 2026-11-28), One-time
PIN login method added, that address added to `wcb-capture-allow`; the iPad logs in with it, so the SSH username is
`cliang`. No kit code change for the login. Dispatch: Flash for B only (Terra child withdrawn; operator: "otherwise,
just deploy to flash"). Rerun procedure (Fable finding 3): no `down`; `stop` in the supervisor, Ctrl-C window 1,
`git pull`, `stage` (reuses the token), window 1 with the new line, `browser-up`.

## Causes (original; 1 superseded)

1. **Principal mismatch.** Every browser profile except `c4-login1` runs with no `AuthorizedPrincipalsCommand`
   (`scripts/lib/wcb_capture/rootd.py:167-179`, read-back `:200-205`), so sshd accepts a certificate only if a principal
   equals the login (`cliang`). Cloudflare's certificate carries the email prefix, which differs, so sshd refuses and
   the browser terminal falls back to a key prompt.
2. **sshd.log empty.** The plist runs `/usr/sbin/sshd -D -f …` without `-e`
   (`scripts/lib/wcb_capture/templates/capture-sshd.plist:5`), so sshd logs to the system log, not stderr; the
   supervisor's per-profile `sshd.log` slices would be empty, losing every auth line the captures need.

## External behaviour proof

- Cloudflare docs, read 2026-11-28 (page dated 2026-08-24),
  `https://developers.cloudflare.com/cloudflare-one/access-controls/applications/non-http/short-lived-certificates-legacy/`:
  "Cloudflare Access will always set the principal to the user's email address prefix."; "If you would like to use
  short-lived certificates with the browser-based terminal, the user's email address prefix needs to matches their
  Unix username."; documented option for any principal: `AuthorizedPrincipalsCommand /bin/bash -c "echo '%t %k' |
  ssh-keygen -L -f - | grep -A1 Principals"` (our `principals-any` is the same idea, gated to the one login).
- Live, m4-air 2026-11-28: the refusal above (OpenSSH_10.2p1, LibreSSL 3.3.6, macOS sshd).
- `-e`: `man sshd` on m4-air (OpenSSH_10.2p1): "-e Write debug logs to standard error instead of the system log."
  The 2026-11-19 capture ran `/usr/sbin/sshd -D -e -f …` (`docs/captures/2026-11-19-web-console/c17a-before.txt:11`) and
  its log has `Connection from` and `Accepted certificate ID` lines (`sshd-enabled.log:1-3`).

## Fix

- **A (rootd, Terra):** every browser-reached profile — `c5`, `c5-exit`, `c5-notty`, `c15-a`, `c15-b`, `c8`,
  `c9-hold` — gets `AuthorizedPrincipalsCommand <(2)>/principals-any <login> %u %t %k` and
  `AuthorizedPrincipalsCommandUser <login>` (the `c4-login1` lines, without `ExposeAuthInfo`); the read-back table
  requires them for those profiles. Unchanged: `c4-login1` (keeps `ExposeAuthInfo yes` too), `c4-login2` (still no
  principals command and `AuthorizedPrincipalsFile none`; its purpose is to record what happens without a mapping —
  with a real certificate the operator records `result refused`), `c7`, `c13-ca1`, `c13-ca2` (local clients, own keys
  or scratch CA). `principals-any` itself is unchanged (prints principals only when `%u` equals the login), and
  `AllowUsers <login>` stays, so only the operator's account is reachable, as in `c4-login1` today.
- **B (plist, Flash):** `ProgramArguments` becomes `/usr/sbin/sshd -D -e -f {root}/sshd_config`.
- **Operator rerun after landing:** both files are staged by hash, so the operator runs `down`, then `stage` again
  (the connector token file is reused), restarts window 1 with the new line, then sitting 2 from `c5`.

## Contract readers

- `scripts/lib/wcb_capture/rootd.py:167-207` — writer (config + read-back table); changes.
- `scripts/lib/wcb_capture/templates/capture-sshd.plist:5` — writer; changes. Reader: `rootd.py:282-286` (renders
  `{root}`, bootstraps); unchanged.
- `scripts/lib/wcb_capture/templates/principals-any` — reader of `%u %t %k`; unchanged.
- `scripts/lib/wcb_capture/supervisor.py:55-66,110` (`result refused` handling, `c4-login1` refused → void) — unchanged.
- `scripts/lib/wcb_capture/stage.py:23-28` (hashes the templates) — unchanged; operator reruns `stage`.
- `docs/plans/web-console-b-capture-kit.md` §4 table — amended by this doc (rows `c5`…`c9-hold` gain the principals
  lines); the parent is edited by Claude after landing.

## What NOT to do

- Do not add `ExposeAuthInfo` beyond `c4-login1`, a principals command to `c4-login2`, `c7` or `c13-*`, or widen
  `AllowUsers`; do not change `principals-any`.
- Do not use `-E <file>` or change `StandardErrorPath`; only add `-e`.
- Do not store or require the operator's email prefix anywhere (that is why the mapping is `principals-any`, not a
  fixed `echo <prefix>`).

## Acceptance

```yaml
must:
  - id: P-M1
    text: "rootd._config(p) for each of c5, c5-exit, c5-notty, c15-a, c15-b, c8, c9-hold contains 'AuthorizedPrincipalsCommand <root>/principals-any <login> %u %t %k' and 'AuthorizedPrincipalsCommandUser <login>' and no ExposeAuthInfo"
  - id: P-M2
    text: "rootd._readback(p, …) for those seven profiles passes with the two principals lines and fails when either is missing or the command differs"
  - id: P-M3
    text: "c4-login1 output and read-back unchanged (principals lines plus ExposeAuthInfo yes)"
  - id: P-M4
    text: "the plist template's ProgramArguments are exactly /usr/sbin/sshd, -D, -e, -f, {root}/sshd_config, and StandardErrorPath stays {root}/sshd.log"
must_not:
  - id: P-N1
    text: "c4-login2, c7, c13-ca1, c13-ca2 gain any AuthorizedPrincipalsCommand or ExposeAuthInfo line, and their read-back still rejects 'authorizedprincipalscommand <anything but none>'"
  - id: P-N2
    text: "AllowUsers, principals-any, or any baseline line changes"
  - id: P-N3
    text: "the plist gains -E, a log path argument, or any other argument"
evidence:
  - id: P-E1
    proves: [P-M1, P-M2, P-M3, P-N1, P-N2]
    kind: offline
    intent: "Shows every iPad-reached login round now maps your GitHub certificate to your Mac account, while the rounds meant to test 'no mapping' stay unmapped."
    how: "pytest scripts/tests/bin/test_wcb_capture_root.py (new parametrized config + read-back tests for the seven profiles; existing c4-login2/c7/c13 table tests extended to assert no principals line); red on pre-fix code"
  - id: P-E2
    proves: [P-M4, P-N3]
    kind: offline
    intent: "Shows the capture sshd writes its login log to the file the kit reads, so the captures keep their auth lines."
    how: "pytest scripts/tests/bin/test_wcb_capture_plist.py (parses the template with plistlib after rendering {root}); red on pre-fix code"
  - id: P-E3
    proves: [P-M1, P-M4]
    kind: live
    intent: "You log in from the iPad and get the kit's terminal instead of a private-key prompt, and sshd.log shows the accepted certificate."
    how: "operator sitting 2 round c5 after down + stage rerun; Claude reads (2)/sshd.log for 'Accepted certificate' (principal redacted)"
interface:
  - "rootd._config(profile) -> str and rootd._readback(profile, data) -> bool signatures unchanged"
  - "templates/capture-sshd.plist rendered by rootd with {root} only"
```

**Intent approved:** pending (sent to operator after review)
