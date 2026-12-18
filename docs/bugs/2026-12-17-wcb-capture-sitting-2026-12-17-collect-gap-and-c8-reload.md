# wcb-capture: collect skips browser results, and c8 never sees a dashboard save made before its prompt

**Status:** LIVE-VERIFIED — `7d8867d5` + `fe868c8e`; CF-E2 met 2026-12-18 by c8 retry 6 on m4: H2 route added, switched and removed by c8 (tunnel config versions 28 to 32), operator did only the logins and the H3 Access app; connector log and zone name server read by Claude, dashboard route list not read
**Fix commit:** fe868c8eb1f4f274f68da268c5d786b487521638
**Live evidence:** 2026-12-18 · run wcb-c8-retry6-20261218T225120Z · env m4-air · scenario c8-route-add-switch-remove-by-api-v28-v32 · commit fe868c8e · proves fix
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-11-28-wcb-capture-operator-path-papercuts.md (exact-slug and `wcb-capture` grep) — read, different items (that batch is LANDED); find-similar-docs not run

## What happened

Capture sitting 2, m4-air, 2026-12-17 16:22–17:32 PST, kit at `8b519a33`. All seven browser rounds (c5, c5-exit,
c5-notty, c4-login1, c4-login2, c15-a, c15-b) completed. c8 was stopped after three runs.

1. **`collect` leaves out every browser result.** It wrote only the eight API captures (`app-1.json` … `tunnel-1.json`)
   into `docs/captures/2026-12-16-web-console-b/`. The 44 files in `<scratch>/browser/` (done/result markers, sshd
   slices, the c8 a/b/b2/c/d files and summary) were not offered. `down` then left both scratch directories in place.
   The browser files were backed up by hand to `~/.local/share/k3d-manager/captures-backup/2026-12-17-browser/`
   (mode 700; JWT scan clean).
2. **c8 reload wait starts at its own prompt.** `reload_prompt` (`scripts/lib/wcb_capture/c8c9.py:207-210`) records the
   connector log size when it prints the prompt and waits 120 s for `Updated to new configuration` after that offset.
   - Run 1: the operator pressed Return before saving; the save landed at 17:12:30, after the 120 s window. (c) void,
     (d) not run, and (a) void because its pass needs b, b2 and c reached.
   - Runs 2 and 3: the route was already in the wanted state or the dashboard save produced no new tunnel version, so
     every step was `config not updated`. The connector received only versions 1 (16:16), 2 (17:02, H2 protect ON)
     and 3 (17:12, protect OFF) all evening; four later "Route updated successfully" saves produced no version 4.
     The connector also re-registered at 17:15 after a datagram timeout. Cause of the missing versions not known.
3. **`cloudflared access login` prints the token.** Step (b) has the operator run it in a plain window; it printed the
   app JWT on screen and it reached a screenshot. Redirecting stdout (`> /dev/null`) avoids it; the howto does not say so.
4. **Setup papercuts** (each cost time tonight):
   - the sitting helper's rootd line lacks `--expect`, so rootd refuses to start;
   - rootd ignores requests queued before it started (`rootd.py:144`), so `browser-up` must start after rootd;
   - the `capture` CNAME still pointed at an old tunnel id; fixed in the dashboard at 00:32 UTC.

Results that did land: (a) a no-JWT request to H2 got 403 from `AccessJWTValidator` at the connector with nothing at
sshd; (b) and (b2) reached sshd with the H1 token.

## Fix options (for triage)

- `collect` gathers `<scratch>/browser/*` through the same filter-and-approve path.
- c8 checks the route's current state before each prompt (or accepts a version newer than the run's start), and says
  "change, save, then Return" in the prompt text.
- Howto: `> /dev/null` on the access login; rootd before browser-up; check the CNAME target in preflight.

## Sitting 2026-12-18 (04:10–04:40 PST, kit at `946965c1`)

c8 failed a third time, again before (a) produced a result: `a: void: config not updated`, b–d not run.

1. **The connector was not running when the route was saved.** A Ctrl-C meant for the `browser-up` window reached
   window 3 at 12:26:50Z (`Initiating graceful shutdown due to signal interrupt`); the operator saw the old precheck
   table and could not tell it had exited. c8 never checks that `cloudflared` is running and connected.
2. **A leftover H2 route from 12-17 (`capture2`, Protect ON) was still in tunnel config version 4.** Step (a) "add H2"
   would have been a no-op save (the 12-17 runs 2–3 cause). Claude caught it in the connector log and the operator
   deleted the route first (version 5). c8 never checks the route's current state.
3. **Reboot side effects:** the `/private/tmp` operator scratch and `browser/` markers were gone (stage refused:
   "operator scratch is missing"); `browser-up` started before the markers were restored and sat in round c5. The
   saved rootd line is not kept anywhere; Claude rebuilt it from the blob IDs.
4. **Timing rule, read from the code:** `reload_prompt` records the log offset when it prints the request, so the
   right order is "save in the dashboard, then press Return"; Claude first told the operator the reverse.

Operator, 2026-12-18: "it just not easy to stable it by hand." Every step that depends on hand-kept state failed at
least once.

## Fix direction (2026-12-18)

- c8 pre-checks before each request: `cloudflared` running and registered, current config version, and the route's
  state (read-only API: Cloudflare Tunnel Read is in the capture token); refuse with a plain message instead of voiding.
- **Policy answered (operator, 2026-12-18, verbatim: "(b)"):** c8 makes the route changes itself through the API; the
  capture token gains Cloudflare Tunnel Edit and DNS Edit for the one zone (deleted at the end of the sittings).
- `stage` writes the rootd line to the operator scratch; `collect` gathers `browser/*`; prompt text says
  "save in the dashboard, then press Return".

## Fix spec (rev 2, 2026-12-18, Claude)

**Rev 2:** folds in the Neon blind review of rev 1 (`wcb-c8-api-routes-rev1-neon`, NEEDS FIXES: 5 blockers, 3 should,
1 nit, all accepted) and moves the H3 route into c8 (a hand route edit would move the config version under c8).
**Policy (operator, 2026-12-18, verbatim: "(b)"):** c8 makes the route changes itself through the API. The capture
token gains **Cloudflare Tunnel Write** and **DNS Write** for the one zone, and nothing else (no Zone Read, no Access
writes). The operator edits the token in the dashboard; the kit never creates or widens a token.
**Intent approved:** operator, 2026-12-18
**Intent approval words:** "approved" (CF-E1 and CF-E2 as written in rev 2)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium (writes to a throwaway tunnel's config and up to two CNAMEs on the real zone)
**Parent plan:** `docs/plans/v1.51.0-web-console-b-captures.md` says the token and kit are read-only (`:34`, `:44`);
this fix adds one line there pointing to policy (b) for c8 (in Files).

## Proof of external behaviour

- **Connector log format** — `cloudflared --logfile` writes one JSON object per line. Verbatim from
  `connector.log`, cloudflared 2026.12.1 (built 2026-12-16), m4-air, 2026-12-18 (redacted: `<uuid>`, `<ip>`, config):
  - `{"level":"info","event":0,"connection":"<uuid>","connIndex":0,"location":"sea08","ip":"<ip>","protocol":"quic","key_exchange":"X25519MLKEM768","signature_algorithm":"ECDSA","time":"2026-12-18T12:18:29Z","message":"Registered tunnel connection"}`
  - `{"level":"info","version":4,"config":"<config>","time":"2026-12-18T12:18:29Z","message":"Updated to new configuration"}`
  - `{"level":"info","time":"2026-12-18T12:26:50Z","message":"Initiating graceful shutdown due to signal interrupt ..."}`
  - `config` is a JSON string; decoded, the dashboard's version 4 was `{"ingress":[{"hostname":"capture.3ai-talk.org","service":"ssh://127.0.0.1:42723"},{"hostname":"capture2.3ai-talk.org","originRequest":{"access":{"audTag":["<64 hex>"],"required":true,"teamName":"raspy-water-f8c4"}},"service":"ssh://127.0.0.1:42723"},{"service":"http_status:404"}],"warp-routing":{"enabled":false}}`.
    Each dashboard save logged the next integer version (4 → 5 seen the same morning).
- **API reference, read 2026-12-18** (developers.cloudflare.com):
  - `PUT /accounts/{account_id}/cfd_tunnel/{tunnel_id}/configurations`: "Replaces the configuration for a remotely
    managed Cloudflare Tunnel, including its ingress rules and origin request settings." (full replacement); permission
    `Cloudflare Tunnel Write`; body `{"config":{"ingress":[...]}}`; rule `hostname`, `service` (may be
    `http_status:404`), optional `originRequest.access` {`audTag`: string array, `teamName`, `required`: boolean};
    response `result` has `config`, `version` (integer), `tunnel_id`, `source`, `created_at`. `GET` same path:
    `Cloudflare Tunnel Read` (Write includes it).
  - Catch-all: the API page says only "At least one ingress rule needs to be defined"; the configuration-file page says
    ingress "must always include a catch-all rule that concludes the file". The kit keeps the existing catch-all last.
  - `POST /zones/{zone_id}/dns_records`, `DELETE /zones/{zone_id}/dns_records/{id}`: `DNS Write`; CNAME body `type`,
    `name`, `content` (`<tunnel_id>.cfargotunnel.com` for a tunnel route), `proxied`, `ttl` (1 = automatic).
    `GET /zones/{zone_id}/dns_records?name.exact=`: DNS Read or Write.
  - `GET /zones?name=` needs `Zone Read`, which the token will not have: the zone id is asked for once.
  - `GET /accounts/{account_id}/access/apps/{app_id}` (AUD) is already within the token's read rights (`api.py` uses it).
- **Read with the widened token (operator ran, Claude wrote the script; m4-air, 2026-12-18 ~05:50 PST, read-only):**
  token `wcb-capture-readonly` after the edit (account policy: Access reads, Cloudflare Tunnel Read + Edit; zone
  policy `3ai-talk.org`: DNS Edit; expires **2026-12-23**). Token read from Keychain, sent on curl stdin only.
  `GET …/cfd_tunnel/<tunnel>/configurations` → `version: 8`, `source: cloudflare`, rules
  `['capture.3ai-talk.org', 'catch-all http_status:404']`, Access on none. The connector last logged version 5
  (12:21:03Z) before it was stopped; the three dashboard saves after that (capture2 re-add, edit, delete) account for
  6–8, so API versions continue the connector's sequence. `GET /accounts` returned 0 accounts and `GET
  /zones?name=` gave no listing: the account id comes from `terms` and the zone id from the one prompt, as §1 says.
  The exact-equality check (connector's next logged version = API version) runs as c8's pre-check at the next
  sitting.
- **Token expiry:** 2026-12-23. The remaining sittings finish before then or the operator extends it.

## Change

**§1 `scripts/lib/wcb_capture/tunnelapi.py` (new).** A client on the kit's existing token path (`api.Api._token`,
Keychain item `k3dm-cloudflare-access-capture-token`). Every request, `GET`, `PUT`, `POST` and `DELETE`, passes the
token header **and the JSON body** to curl only through `--config -` on stdin (`header = "Content-Type:
application/json"`, `data = "<escaped JSON>"`), never in argv or environment, as `api.py:175-182` does for GET.
Exceptions carry a fixed message and the HTTP status only: never the token, zone id, AUD or a response body (as
`api.py:353-354`). Calls: `get_config()`, `put_config(config, expect_version)`, `app_aud()`, `find_records(name)`,
`create_cname(name)`, `delete_record(record_id)`.
- `terms` (read with `api.Api._read_terms`, format unchanged) supplies `[account, app, tunnel, h1, team]`: c8 stops
  asking for H1 and uses `terms[3]`; `team` fills `teamName`.
- Zone id: new file `<operator scratch>/zone` (one line, 32 hex), written once after the prompt "Zone id of <H1's
  domain> (Overview page, right column):" through `isolation.check_write` and an atomic 0600 write like
  `api.Api._write_terms` (refuses a symlink, wrong owner or mode).
- `put_config` GETs first and refuses if the version differs from `expect_version`; it refuses a config without the H1
  rule or whose last rule is not the existing catch-all; it returns the new version from the PUT response.
- `create_cname(name)` writes `content = "<tunnel>.cfargotunnel.com"`, `proxied: true`, `ttl: 1`.

**§2 c8 drives the routes (`scripts/lib/wcb_capture/c8c9.py`).**
- **Pre-checks, before `requests.submit('up-c8')`** (so a refusal starts no sshd), each refusing with a plain message:
  `terms` and `zone` valid; `cloudflared` running for this scratch: `/bin/ps -ww -axo uid=,args=` has a line with the
  current uid, `cloudflared` and `--token-file <scratch>/tunnel-token` (`-ww`: without it macOS cuts args at 80
  columns); `connector.log` exists (missing → refuse) and its last `Registered tunnel connection` line comes after its
  last `Initiating graceful shutdown` line (no shutdown line + at least one registered line → pass); the current config
  has H1 and a catch-all last; **no rule and no DNS record of any type** exists for H2 (or H3). A leftover rule or
  CNAME: "H2 is left from an earlier run; c8 can remove it: y/N" (y → removed as in cleanup, then go on; N → refuse);
  a non-CNAME record → refuse.
- **Version wait:** before each PUT, record `connector.log`'s size; after it, wait (120 s) for an `Updated to new
  configuration` line past that offset whose `version` equals the PUT's returned version. A logged version greater
  than expected → refuse that step (someone else changed it); smaller ones are ignored. Replaces `_wait_reload` for
  c8; a step whose wait fails is `void: config not updated` as today.
- **(a):** create the H2 CNAME first, then add the H2 rule before the catch-all (service `ssh://127.0.0.1:42723`,
  access `{audTag:[app_aud()], teamName: team, required: true}`), PUT, version wait. A `gaierror` on (a)'s request is
  retried for up to 30 s (fresh CNAME).
- **(c) and turn-on:** the same, changing only H2's `access.required`.
- **(d):** the H3 Access app stays a hand step; c8 adds H3's `http_status:404` rule and CNAME itself (as H2) after the
  operator says the app exists.
- **Cleanup, in `finally`** (also on Ctrl-C), each step in its own nested `try/finally`, in this order:
  `requests.submit('down')`, `_delete_tokens(home)`, then the routes: re-GET the config; if H2/H3 rules are present,
  remove only them from the freshly read config and PUT against its version; then delete the H2/H3 records, found by
  `find_records` when no record id was kept. If any removal fails, print exactly what is left ("H2 route",
  "H2 DNS record", "H3 …") and "H2 IS STILL UNPROTECTED" when it is. The closing line names only the hand cleanup
  left: "Delete the H3 Access app." when (d) ran, nothing otherwise.
- **Prompts:** none asks the operator to touch a tunnel route or DNS. Logins stay hand steps; the H1 and H3 login
  commands shown become `HOME=<cfhome> cloudflared access login https://<host> > /dev/null` so the JWT is not printed
  (this bug's item 3).

**§3 `stage` writes its rootd line** to `<operator scratch>/rootd-line` (atomic 0600 write after
`isolation.check_write`, replacing an earlier one) as well as printing it.

**§4 `collect` offers `<operator scratch>/browser/*`.** `supervisor.py:219-220` writes `sshd-<name>.txt` raw, and
`c8c9.py:359` writes `c9-dns.txt` raw, so `collect` runs `filters.filter_text(text, 'sshd', terms)` (`'recorder'` for
`c9-dns.txt`) into a temp file inside the operator scratch, then `scan.scan_file` on that, and offers the filtered copy;
it never changes `browser/*`. Files already filtered (`c8-*.txt`) are scanned as they are. 0-byte `done-*`,
`result-*` and `abandoned-*` markers are listed by name, not offered.

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/tunnelapi.py` | new (§1) |
| `scripts/lib/wcb_capture/c8c9.py` | §2 (c8 only; c9 unchanged) |
| `scripts/lib/wcb_capture/stage.py` | §3 |
| `scripts/lib/wcb_capture/collect.py` | §4 |
| `scripts/tests/bin/test_wcb_capture_tunnelapi.py` | new |
| `scripts/tests/bin/test_wcb_capture_e2e.py` | c8, stage, collect cases (its `_wait_reload` stub becomes the version-wait stub) |
| `scripts/tests/bin/test_wcb_capture_c8probe.py` | `_flow` (`:67-125`) gains terms, zone, connector and API stubs; the hand-prompt and `_wait_reload` tests (`:173-179`, `:195-207`, `:210-241`) become version-wait and API-cleanup tests |
| `docs/howto/web-console-b-captures-card.md` | c8 paragraph (`:78`): no route or DNS steps; token edit before the sitting; logins with `> /dev/null`; only the H3 app by hand |
| `docs/plans/v1.51.0-web-console-b-captures.md` | one line under `:34`/`:44` pointing to policy (b) for c8 |

## Tests (each by this name; stubs from the 12-18 capture above, host and date in a comment)

`scripts/tests/bin/test_wcb_capture_tunnelapi.py`:
1 `test_put_keeps_h1_and_catch_all_last` (and refuses a config without H1 or whose last rule is not the catch-all) ·
2 `test_put_refuses_when_version_moved` · 3 `test_secrets_never_leave_stdin` (token, zone id and AUD absent from every
stubbed curl argv and environment, from raised messages and printed output; bodies arrive on stdin) ·
4 `test_zone_file_checks` (mode, owner, symlink, 32 hex) · 5 `test_app_aud_from_api` · 6 `test_cname_points_at_tunnel`.

`scripts/tests/bin/test_wcb_capture_e2e.py` and `test_wcb_capture_c8probe.py`:
7 `test_c8_prechecks_before_up` (each pre-check failure refuses and `up-c8` is never submitted; positive control: all
pass → submitted) · 8 `test_c8_connector_check_uses_wide_ps` (a line past 80 columns matches) · 9
`test_c8_refuses_leftover_h2` (rule or CNAME, N → refuse; y → removed then go on; non-CNAME → refuse) · 10
`test_c8_waits_for_exact_put_version` (an older version is ignored, a newer one refuses, the exact one passes; a line
before the recorded offset does not count) · 11 `test_c8_cleanup_on_interrupt_removes_h2` (KeyboardInterrupt during
the PUT, the CNAME create and the version wait: cleanup re-reads the config and removes H2 rule and record) · 12
`test_c8_cleanup_failure_names_what_is_left` (a failing DELETE prints "H2 DNS record"; after (c) a failing PUT prints
"H2 IS STILL UNPROTECTED") · 13 `test_c8_never_prompts_for_route_changes` (no prompt or output line mentions a route,
Protect, DNS or the dashboard; login lines end with `> /dev/null`) · 14 `test_c8_h3_route_by_api` · 15
`test_stage_writes_rootd_line` (refuses a symlink) · 16 `test_collect_filters_browser_files` (raw `sshd-*.txt` login
name and IP are gone from the offered copy; `browser/*` unchanged; markers listed, not offered).

## What NOT to do

- Do not edit `CHANGELOG.md` (open in `codex-token-refresh-luna`); Claude adds the line after land.
- No Zone Read, no token creation or widening by the kit, no Access app or policy writes. No change to `terms`' format,
  to c9, to rootd or to the browser rounds. Never PUT a config that lacks H1 or ends without the existing catch-all.
- No token, zone id, AUD or API response in argv, environment, a capture file, an exception or the screen.

## Contract readers

| Contract | Readers and writers |
|---|---|
| tunnel config of `k3dm-capture-tunnel` | writers: dashboard (operator), **c8 (new)**; reader: the connector (`connector.log`) |
| DNS records `capture2.<zone>`, H3 | writers: dashboard, **c8 (new)**; readers: Cloudflare edge, `c8probe.probe` |
| Keychain `k3dm-cloudflare-access-capture-token` | readers `api.py:53`, **tunnelapi (new)**; scope widened by the operator only |
| `<operator scratch>/terms` | writer `api.py:268`; readers `api.py:169`, `collect.py:39-49`, `filters.py:17`, `scan.py`, **tunnelapi, c8 (H1, team)** |
| `<operator scratch>/connector.log` | writer cloudflared; readers c8 (pre-check, version wait), `_slices` |
| `<operator scratch>/tunnel-token` | writer `stage`/operator; reader cloudflared; c8 matches its path in `ps` only, never reads it |
| `<operator scratch>/zone`, `rootd-line` | new; writers tunnelapi, stage; readers tunnelapi, the operator |
| `<operator scratch>/browser/*` | writers supervisor, c8, c9; **new reader `collect`** |

## Acceptance

```yaml
must:
  - id: CF-1
    text: c8 adds, toggles and removes the H2 (and H3) route and DNS record itself, and each step runs only after the connector logged the exact config version the API returned.
  - id: CF-2
    text: c8 refuses before starting sshd, with a plain message, when the connector is not running or H2 is left over from an earlier run and the operator declines its removal.
  - id: CF-3
    text: stage keeps its rootd line in the scratch directory, and collect offers filtered copies of the browser round files.
must_not:
  - id: CF-N1
    text: c8 writes a tunnel config without H1 or without the catch-all last, or overwrites a config someone changed since it read it.
  - id: CF-N2
    text: H2 (route or DNS record) is left behind after c8 ends, including on Ctrl-C, without c8 saying exactly what is left.
  - id: CF-N3
    text: The token, zone id or AUD appears in an argv, environment, a capture file, an error or the screen.
evidence:
  - id: CF-E1
    proves: [CF-1, CF-2, CF-3, CF-N1, CF-N2, CF-N3]
    kind: offline
    intent: "Tests with a stand-in for Cloudflare show c8 adds and removes the test route itself, waits for the exact change to arrive, keeps your existing route and the catch-all, refuses when the connector is down or an old route is left, cleans up when you press Ctrl-C, and never shows the token."
    command: python3 -m pytest -q scripts/tests/bin/test_wcb_capture_tunnelapi.py scripts/tests/bin/test_wcb_capture_e2e.py scripts/tests/bin/test_wcb_capture_c8probe.py
  - id: CF-E2
    proves: [CF-1, CF-N2]
    kind: live
    intent: "In the next sitting you run c8 and only do the logins; the test route appears, is switched, and is gone at the end without you touching the tunnel's routes."
    command: operator runs bin/k3dm-wcb-capture c8 in the next sitting; Claude reads connector.log versions and the dashboard route list after
interface:
  - bin/k3dm-wcb-capture c8, stage, collect
```
