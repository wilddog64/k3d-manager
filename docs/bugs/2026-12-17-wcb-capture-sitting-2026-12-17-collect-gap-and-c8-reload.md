# wcb-capture: collect skips browser results, and c8 never sees a dashboard save made before its prompt

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** spec — since 2026-12-18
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

## Fix spec (rev 1, 2026-12-18, Claude)

**Policy (operator, 2026-12-18, verbatim: "(b)"):** c8 makes the route changes itself through the API. The capture
token gains **Cloudflare Tunnel Write** and **DNS Write** for the one zone, and nothing else (no Zone Read). The
operator edits the token in the dashboard; the kit never creates or widens a token.
**Intent approved:** pending
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium (writes to a throwaway tunnel's config and one CNAME on the real zone)

### Proof of external behaviour

- **Config schema as the dashboard writes it** — `connector.log`, cloudflared 2026.12.1 (built 2026-12-16), m4-air,
  2026-12-18 12:18:29Z, version 4: `{"ingress":[{"hostname":"capture.3ai-talk.org","service":"ssh://127.0.0.1:42723"},
  {"hostname":"capture2.3ai-talk.org","originRequest":{"access":{"audTag":["<64 hex>"],"required":true,
  "teamName":"raspy-water-f8c4"}},"service":"ssh://127.0.0.1:42723"},{"service":"http_status:404"}],
  "warp-routing":{"enabled":false}}`. Each dashboard save logs `Updated to new configuration` with `"version":N+1`
  (versions 4 → 5 seen the same morning after one route delete).
- **API reference, read 2026-12-18** (developers.cloudflare.com):
  - `PUT /accounts/{account_id}/cfd_tunnel/{tunnel_id}/configurations`: "Replaces the configuration for a remotely
    managed Cloudflare Tunnel, including its ingress rules and origin request settings." (full replacement); permission
    `Cloudflare Tunnel Write`; body `{"config":{"ingress":[...],"originRequest":{...}}}`; ingress rule `hostname`,
    `service` (may be `http_status:404`), optional `originRequest.access` {`audTag`: string array, `teamName`: string,
    `required`: boolean}; response `result` has `config`, `source`, `tunnel_id`, `version` (integer), `created_at`.
  - `GET` same path: `Cloudflare Tunnel Read` suffices; same `result` shape.
  - Catch-all: the API page says only "At least one ingress rule needs to be defined"; the configuration-file page says
    ingress "must always include a catch-all rule that concludes the file". The kit keeps the existing catch-all last.
  - `POST /zones/{zone_id}/dns_records` and `DELETE /zones/{zone_id}/dns_records/{id}`: `DNS Write`; CNAME body
    `type`, `name`, `content`, `proxied`, `ttl` (1 = automatic). `GET /zones/{zone_id}/dns_records?name.exact=`:
    `DNS Read` or `DNS Write`.
  - `GET /zones?name=` needs `Zone Zone Read`, which the token will not have: the zone id is asked for once.
- **Not yet proven (capture before dispatch, operator + Claude, read-only):** after the operator widens the token, one
  `GET …/configurations` through the kit's token path returns the version the connector last logged (shows the read
  works with the widened token and that API `version` equals the connector's).

### Change

**§1 `scripts/lib/wcb_capture/tunnelapi.py` (new).** A small client on the kit's existing token path (`api.Api._token`,
Keychain item `k3dm-cloudflare-access-capture-token`, token sent to curl only on stdin as in `api.py:175-182`):
`get_config()`, `put_config(config, expect_version)`, `app_aud()` (`GET /access/apps/{app}` → `aud`),
`find_cname(name)`, `create_cname(name, tunnel)`, `delete_cname(record_id)`. Account, app and tunnel come from the
existing `terms` file (read with `api.Api._read_terms`, format unchanged). The zone id comes from a new file
`<operator scratch>/zone` (one line, 32 hex, mode 0600, same checks as `terms`), written after one prompt
"Zone id of <H1's domain> (Overview page, right column):". `put_config` first GETs, refuses if the version differs from
`expect_version` (someone else changed it), and returns the new version from the PUT response.

**§2 c8 drives the routes (`scripts/lib/wcb_capture/c8c9.py`).**
- Before (a): pre-checks, each refusing with a plain message and no step run: `cloudflared` for this scratch is running
  (a process whose argv holds `--token-file <scratch>/tunnel-token`) and `connector.log` shows a registered connection
  newer than its last shutdown line; the current config has H1 and a catch-all last; **no rule for H2 exists** and no
  CNAME for H2 exists (else: "H2 already exists from an earlier run; c8 can remove it: y/N").
- (a): c8 adds the H2 rule (service `ssh://127.0.0.1:42723`, access `{audTag:[H1 aud], teamName, required:true}`)
  before the catch-all, PUTs, creates the H2 CNAME (`proxied: true`, `ttl: 1`) and waits for the connector to log
  **exactly the version the PUT returned** (replaces the 120 s "any reload" wait for API-made changes).
- (c) and the turn-on: the same, changing only H2's `access.required`.
- Cleanup (also in `finally`, also on Ctrl-C): remove the H2 rule (PUT) and delete the H2 CNAME; if either fails,
  print exactly what is left. The (d) H3 app stays a hand step (Access app creation is outside the approved rights).
- No prompt asks the operator to touch a tunnel route any more. Logins (b), (d) stay hand steps; their prompts say
  "Run …, finish the login, then press Return".

**§3 `stage` writes its rootd line** to `<operator scratch>/rootd-line` (0600) as well as printing it.

**§4 `collect` gathers `<operator scratch>/browser/*`** through the same filter, scan and approve path as `filtered/*`
(`collect.py:38-49`), into the same capture directory.

### Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/tunnelapi.py` | new (§1) |
| `scripts/lib/wcb_capture/c8c9.py` | §2 (c8 only; c9 unchanged) |
| `scripts/lib/wcb_capture/stage.py` | §3 |
| `scripts/lib/wcb_capture/collect.py` | §4 |
| `scripts/tests/bin/test_wcb_capture_tunnelapi.py` | new |
| `scripts/tests/bin/test_wcb_capture_e2e.py` | c8 cases only (its `_wait_reload` stub is replaced by the version wait) |
| `docs/howto/web-console-b-captures-card.md` | c8 paragraph: no route steps; token edit (Tunnel Write, DNS Write for the zone) before the sitting |
| `CHANGELOG.md` | one line |

### Tests (each by this name; stubs from the 12-18 capture above, host and date in a comment)

`scripts/tests/bin/test_wcb_capture_tunnelapi.py`:
1 `test_put_keeps_h1_and_catch_all_last` · 2 `test_put_refuses_when_version_moved` · 3 `test_token_only_on_stdin`
(no token in any argv or environment of the stubbed curl) · 4 `test_zone_file_checks` (mode, owner, 32 hex; refuses
otherwise) · 5 `test_app_aud_from_api`.

`scripts/tests/bin/test_wcb_capture_e2e.py`:
6 `test_c8_refuses_when_connector_not_running` · 7 `test_c8_refuses_leftover_h2` (rule or CNAME present, operator
says N) · 8 `test_c8_waits_for_exact_put_version` (a reload with another version does not count) · 9
`test_c8_cleanup_on_interrupt_removes_h2` (KeyboardInterrupt after (a): H2 rule and CNAME removed) · 10
`test_c8_never_prompts_for_route_changes` (no prompt text mentions route, Protect or dashboard) · 11
`test_stage_writes_rootd_line` · 12 `test_collect_gathers_browser_files`.

### What NOT to do

- No Zone Read, no token creation or widening by the kit, no Access app or policy writes. No change to `terms`' format,
  to c9, to rootd or to the browser rounds. Never PUT a config that lacks H1 or ends without the existing catch-all.
- No API response, zone id, AUD or token written to any capture file or printed (the existing `_scrub` and scan apply).

### Contract readers

| Contract | Readers and writers |
|---|---|
| tunnel config of `k3dm-capture-tunnel` | writers: dashboard (operator), **c8 (new)**; reader: the connector (`connector.log`) |
| CNAME `capture2.<zone>` | writers: dashboard, **c8 (new)**; readers: Cloudflare edge, `c8probe.probe` |
| Keychain `k3dm-cloudflare-access-capture-token` | readers `api.py:53`, **tunnelapi (new)**; scope widened by the operator only |
| `<operator scratch>/terms` | writer `api.py:268`; readers `api.py:169`, `collect.py:39-49`, `filters.py:17`, `scan.py`, **tunnelapi (read only)** |
| `<operator scratch>/zone`, `rootd-line` | new; writers tunnelapi, stage; readers tunnelapi, the operator |
| `<operator scratch>/browser/*` | writer supervisor; **new reader `collect`** |

### Acceptance

```yaml
must:
  - id: CF-1
    text: c8 adds, toggles and removes the H2 route and its CNAME itself, and each step runs only after the connector logged the exact config version the API returned.
  - id: CF-2
    text: c8 refuses before step (a), with a plain message, when the connector is not running or H2 is left over from an earlier run.
  - id: CF-3
    text: stage keeps its rootd line in the scratch directory, and collect offers the browser round files.
must_not:
  - id: CF-N1
    text: c8 writes a tunnel config without H1 or without the catch-all last, or overwrites a config someone changed since it read it.
  - id: CF-N2
    text: H2 (route or CNAME) is left behind after c8 ends, including on Ctrl-C, without c8 saying exactly what is left.
  - id: CF-N3
    text: The token, zone id or AUD appears in an argv, a capture file or the screen.
evidence:
  - id: CF-E1
    proves: [CF-1, CF-2, CF-3, CF-N1, CF-N2, CF-N3]
    kind: offline
    intent: "Tests with a stand-in for Cloudflare show c8 adds and removes the test route itself, waits for the exact change to arrive, keeps your existing route and the catch-all, refuses when the connector is down or an old route is left, cleans up when you press Ctrl-C, and never shows the token."
    command: python3 -m pytest -q scripts/tests/bin/test_wcb_capture_tunnelapi.py scripts/tests/bin/test_wcb_capture_e2e.py
  - id: CF-E2
    proves: [CF-1, CF-N2]
    kind: live
    intent: "In the next sitting you run c8 and only do the logins; the test route appears, is switched, and is gone at the end without you touching the tunnel's routes."
    command: operator runs bin/k3dm-wcb-capture c8 in the next sitting; Claude reads connector.log versions and the dashboard route list after
interface:
  - bin/k3dm-wcb-capture c8, stage, collect
```
