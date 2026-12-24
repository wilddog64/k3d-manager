# wcb-capture: root driver refuses c8 on OpenSSH 10.6, and c8 runs on with no root driver

**Status:** OPEN — 2026-12-18: items 1, 2 LANDED `d799732e`; items 3, 4a, 6, 7 LANDED `3beb2a3e` and LIVE-VERIFIED in retry 4 (12:38–12:57 PST); items 8 and 9 (`b304861d`) and items 10 and 11 (`636959a9`) LANDED and LIVE-VERIFIED in retry 6 (14:34–14:51 PST: d pass, origin JWT validation shown); only items 4b and 5 stay open (P3)
**Priority:** P3 (lowered from P1 on 2026-12-20, operator "yes": the urgent items are fixed and proven live, only items 4b and 5 are open; before: item 1 P1, item 2 P2, items 3 and 4 P3)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "All blocking c8 issues are fixed and live-verified; only minor error-reporting hygiene remains."
**Introduced by:** item 1: macOS 27.3 update (OpenSSH_10.6p1), 2026-12-17; items 2 to 4: pre-existing
**Should have been caught by:** item 1: none (an OS change after the capture the tests stub from); item 2: offline test (fixtures start with an empty root log and an unset root counter)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-18
**Prior art:** docs/bugs/2026-12-17-wcb-capture-sitting-2026-12-17-collect-gap-and-c8-reload.md (exact `wcb-capture` slug glob) — different items (that fix is LANDED, its CF-E2 is this sitting); find-similar-docs unavailable (no embeddings credential in this shell)
**Approval:** operator 2026-12-18 ~09:45 PST, to "Do you want me to make the fix myself now (step 1), as a one-off exception to the rule that Luna makes fixes, so we can try again today?": "yes, please". Reason: the capture token expires 2026-12-23 and Codex quota is 1% until 2026-12-24.

## What happened

c8 sitting, m4-air, 2026-12-18 09:07–09:35 PST, kit at `68b39c03` (the CF-E2 live check of the c8 API-routes fix).

1. **Readback refuses on OpenSSH 10.6.** The root driver wrote the c8 `sshd_config`, ran `sshd -T`, and stopped with
   `driver refused: readback mismatch` (`rootd.py:290-291`), logged `exit error` at 09:28:47. On this Mac
   (macOS 27.3, `OpenSSH_10.6p1`) `sshd -T` omits `AuthorizedKeysFile` when it is `none`; `_readback` expected the line
   `authorizedkeysfile none` (`rootd.py:209`). Read-only proof on m4, 2026-12-18, a copy of the config with a scratch host key:
   line removed (default) → `AuthorizedKeysFile .ssh/authorized_keys .ssh/authorized_keys2`; explicit path → printed;
   `none` → no line. So on 10.6 a missing line can only mean `none`. Sitting 2 (12-17, before the update) passed.
2. **c8 ran two void runs with no root driver.** c8 waits for `up c8` in `root-steps.log` (`c8c9.py:258`), but
   `_wait_line` searched the whole file (`c8c9.py:437`), which held three `up c8` lines from 12-17. And `requests.submit`
   numbered from the highest file in `req/` (`requests.py:29`): the reboot cleared `/private/tmp` (`req/` restarted at
   0001) but the root counter in `/private/var/db/.../seq` stayed at 29, so the root driver skipped requests 0001–0005
   (`rootd.py:349`). Run 1 (09:16) had no root driver at all; every result was `void` ("connection refused" on
   127.0.0.1:42723). Workaround used live: a placeholder `req/0029-down`.
3. **Cleanup reporting (P3).** "Cleanup complete." is printed (`c8c9.py:397`) before the `finally` cleanup runs; the
   route cleanup's error is swallowed (`except BaseException`, `c8c9.py:419`), so run 1 printed `Cleanup complete.` then
   `H2 route` with no reason. The H2 route stayed at v11 (Access required; DNS record removed). The next run's
   leftover removal (`put_config`, same path) worked (v12). Cause of the cleanup failure unknown.
4. **Inputs (P3).** A zone id equal to the account id (`terms[0]`) is accepted (the operator pasted the account id still
   on the clipboard; every DNS call then 403 / 10000); `tunnelapi._request` drops the HTTP status from its error
   (`tunnelapi.py:78-79`) although CF-N3 allows it.
5. **Unexplained (P3).** Item 3's end-of-run route removal failure.

Retry 3 (09:39–09:42 PST, kit `d799732e`): the root driver answered `up c8` and sshd listened, but the run was void:

6. **A false `a: fail` (P1: it reports a security bypass that did not happen).** Request (a)'s probe never left the Mac
   (`gaierror`, item 7), yet `a: fail` and "origin JWT validation bypassed" were printed. The sshd slice for (a) held
   `Connection from UNKNOWN port 65535`, made by Claude's own `nc -z 127.0.0.1 42723` port check during the window.
   `classify_c8_v2` called any `Connection from ` line a connection (`c8c9.py:13`) and never looked at whether the
   probe was sent (`c8c9.py:34-41`).
7. **H2 not found (P1: blocks every c8 run).** H2 is created seconds before the probe, but the Mac's resolver had
   cached "no such name" for it from an earlier lookup; Cloudflare's negative TTL is the zone SOA minimum, 1800 s.
   The 30 s gaierror retry (`c8c9.py:337-343`) cannot outlast that. Read-only proof 2026-12-18 09:50 PST on m4:
   `dig +short @braelyn.ns.cloudflare.com` answers H1 with its two proxied addresses at once and H2 with nothing
   (it had been deleted), so the zone's own name server is not behind the cache. Whether it serves a freshly created
   record within the wait is unproven: the fix waits up to 60 s and calls the run void, not failed, if it does not.

## Fix (items 1 and 2)

- `rootd._readback`: when the expected `authorizedkeysfile` is `none` and `sshd -T` printed no such line, treat it as
  `none`. Any printed value still has to match; a profile that expects a path (c7) still fails on a missing line.
- `c8c9`: record `root-steps.log`'s size before `requests.submit('up-c8')`; `_wait_line(path, needle, start, timeout)`
  searches only bytes after `start`.
- `requests.submit`: number above both the highest `req/` file and the root driver's counter (`<root>/seq`, read with
  `O_NOFOLLOW`; missing → 0; anything but 1–4 digits → refuse).

Tests (all named; the first six fail on `68b39c03`):
`test_rootd_readback_accepts_openssh_10_6_omitting_authorizedkeysfile_none` (real 10.6 capture
`scripts/tests/fixtures/sshd-T-openssh-10.6p1-c8.txt`), `test_rootd_readback_still_rejects_an_authorizedkeysfile_that_is_not_none`,
`test_requests_continue_after_the_root_drivers_sequence`, `test_requests_refuse_an_unreadable_root_sequence`,
`test_wait_line_ignores_a_matching_line_written_before_its_start`,
`test_c8_waits_for_up_c8_only_after_the_size_before_its_request`; controls green before and after:
`test_rootd_readback_missing_authorizedkeysfile_fails_when_a_path_is_expected`, `test_requests_without_a_root_sequence_start_at_one`.
Mutants, each caught by one test: offset taken after submit; absence accepted for every profile; a bad counter read as 0.

8. **Request (d) asks for the H3 login before H3 exists in DNS (P2: blocks "validation shown").** c8 prints the H3
   login step and waits (`c8c9.py`, the `answer == 'y'` branch), and only after Return adds H3's route and CNAME.
   Proof, m4 12:55 PST, cloudflared on the operator's Terminal:
   `failed to get app info: Head "https://capture3.3ai-talk.org": dial tcp: lookup capture3.3ai-talk.org: no such host`.
   `cloudflared access login` resolves the app hostname with the system resolver before anything else, so the H3 route
   and DNS must exist first, and the failed lookup also caches "no such host" on the Mac for up to the SOA minimum
   (1800 s): a sitting should use an H3 name never looked up before. (d) ended `not run: no token`.
9. **Login prompt invites typing (P3).** "Complete cloudflared access login for H1, then press Return:" sits under a
   command with a `<cfhome>` placeholder; the operator typed the login email into the c8 window (taken as Return). Print
   the runnable command with the real path and say "press Return only".

10. **Without (d), the cleanup never removes H2's route (P2).** When H3 was never named, `h3` is `None`, and the cleanup
    filter `r.get('hostname') in (h2, h3)` also matches the catch-all rule, which has no hostname. The real
    `put_config` guard refused the result: `H2 route left: ValueError: tunnel config must keep H1 and the catch-all`
    (m4, 14:26 PST). Nothing was sent. Missed offline because the fake `put_config` accepted what the real one refuses.
11. **`yes` at the (d) question means no (P3).** Only exactly `y` ran (d); any other answer skipped it silently.

## Retry 6 (live, 2026-12-18 14:34-14:51 PST, m4, kit `636959a9`): origin JWT validation shown

Evidence: `~/.local/share/k3d-manager/evidence/2026-12-18-c8-sitting-retry6/` (no tokens or AUD values).
- `a: pass`, `b`, `b2`, `c`: reached, `d: pass`, summary **`origin JWT validation shown`**.
- (a), no token: 403, `cf-ray` present, connector `AccessJWTValidator` refusal "no access token in request", 0 sshd
  connections. (d), a valid token of another Access app (H3): 403, refusal "Invalid token in jwt: [<redacted:aud>]",
  0 sshd connections. The controls (b2: H1's token on H2; c: check off) both returned 101 and reached sshd.
- RB-E6 met: fresh H3 `capture4.3ai-talk.org`, set up before the login; its name resolved on the first try. The first
  login command said `failed to find Access application` only because the operator had not created the app yet; it
  worked once the app existed.
- RB-E8 met: c8 found the H2 route left by retry 5 and removed it on `y` (version 27, 14:34:01). Final version 32
  (14:51:20) has only H1 and the catch-all; braelyn has no record for capture2 or capture4.
- Left for the operator (dashboard): delete Access app `capture4` and policy `wcb-capture-h4-allow`.

## Retry 5 (live, 2026-12-18 ~14:20-14:26 PST, m4, kit `b304861d`)

Evidence: `~/.local/share/k3d-manager/evidence/2026-12-18-c8-sitting-retry5/` (no tokens or AUD values).
- `a: pass` (403 at the origin), `b`, `b2`, `c`: reached, `d: not run` (operator answered `yes`, item 11), summary
  `origin JWT validation not shown`. Fix rev 3 was not exercised; RB-E6 still owed.
- Cleanup: H2 DNS record removed (no record at braelyn 14:26:32); H2 route left (item 10), connector still on version 26
  at 14:27:59 with H2 `access.required=True`. No DNS name points to it. The next c8 run offers to remove it
  (that path compares with the H2 name only, so it is not affected by item 10).

## Fix rev 4 (items 10, 11)

**Approval:** the same operator exception ("you can build c8 yourself first", 2026-12-18). **Intent approved:** operator 2026-12-18, RB-E7 and RB-E8, to "Do you approve intents RB-E7 and RB-E8, so I can commit and push the c8 rev 4 fix to k3d-manager-v1.51.0?": "approved".

- The cleanup filter removes only `cleanup_route_hosts`, the real H2/H3 names found in the config.
- `_ask_yes_no`: `y`/`yes` runs (d), `n`/`no` skips it, anything else asks again. The leftover-H2 question also takes
  `yes`; its default stays No.
- Test fake `put_config` now enforces the real guard (H1 kept, catch-all last), and the fixture fails after 5 repeats of
  one question, so an endless prompt loop fails instead of hanging.

Files: `scripts/lib/wcb_capture/c8c9.py`, `scripts/tests/bin/test_wcb_capture_c8probe.py`. On `b304861d` 8 tests are red:
new `test_cleanup_keeps_h1_and_the_catch_all_with_and_without_h3[n]`, `test_d_runs_on_y_or_yes[yes]` and `[ YES ]`,
`test_yes_no_question_asks_again_on_anything_else`, `test_leftover_question_takes_yes_and_defaults_to_no[yes-True]`, and
three existing cleanup tests exposed by the stricter fake. 49 green after. Mutants caught: M13 old filter, M14 (d) takes
only `y`, M15 leftover takes only `y`, M16 anything else means no. 258 kit tests pass; lint clean.

## Retry 4 (live, 2026-12-18 12:38–12:57 PST, m4, kit `3beb2a3e`)

Operator ran c8 (logins as cliang@3ai-talk.org); Claude read files and DNS only, nothing touched port 42723. Evidence
(copied from the scratch, no tokens or AUD values): `~/.local/share/k3d-manager/evidence/2026-12-18-c8-sitting-retry4/`.
- Results: `a: pass`, `b: reached`, `b2: reached`, `c: reached`, `d: not run: no token` (item 8); summary
  `origin JWT validation not shown` (needs a and d). (a)'s client record: `status=403`, `cf_ray_present=True`, no error,
  so the request was sent and refused at the origin (the classifier also requires the connector's
  "no access token in request" line).
- Cleanup printed `Cleanup: delete the H3 Access app.`, which rev 2 prints only after route and DNS cleanup succeeded.
  Read back: the connector's last loaded configuration (version 23) holds only H1; `dig +norecurse
  @braelyn.ns.cloudflare.com` 12:58 PST: H1 two proxied addresses, H2 and H3 no record.
- RB-E2: met (the root driver answered c8's request; sshd served b, b2, c). RB-E4: met except "every result pass or
  reached" (d not run, item 8). CF-E2 of `docs/bugs/2026-12-17-wcb-capture-sitting-2026-12-17-collect-gap-and-c8-reload.md`
  (route add, switch and normal-end removal by API) is shown by this run.
- Left for the operator (dashboard, not the token's scope): delete Access app `capture3` (capture3.3ai-talk.org) and
  policy `wcb-capture-h3-allow`; at End cleanup also the unused duplicate policy `wcb-capture-allow` (`be13bd4f…`).

## Fix rev 3 (items 8, 9)

**Approval:** the same operator exception ("you can build c8 yourself first", 2026-12-18). **Intent approved:** operator 2026-12-18 ~13:25 PST, RB-E5 and RB-E6, to "Do you approve intents RB-E5 and RB-E6, so I can commit and push the c8 rev 3 fix to k3d-manager-v1.51.0?": "approved".

- Request (d), after the H3 hostname: c8 adds H3's route and CNAME first and waits for the connector; then
  `_authoritative_address(h3)` (the zone's own name server, so no cache is touched) and only then
  `_system_resolves(h3)` (this Mac's resolver, which `cloudflared access login` uses: up to 15 tries, 2 s apart). No
  name-server answer → `void: H3 not at its zone name server`; the Mac cannot resolve it → `void: H3 not resolvable on
  this Mac (use an H3 name never looked up before)`. Either way no login is asked and the cleanup removes H3.
  Only then: "Create the H3 Access app for <h3> …, then in a second Terminal run:" and the login command.
- Item 9: both login lines print the real `HOME=<scratch>/cfhome` path, and both prompts say "press Return only
  (type nothing)".
- Card: use an H3 name never looked up on this Mac (e.g. `capture4.3ai-talk.org`; `capture3` is cached as "no such
  host" on m4 since 12:55 for up to 1800 s).

Files: `scripts/lib/wcb_capture/c8c9.py`, `scripts/tests/bin/test_wcb_capture_c8probe.py` (fixture: `_system_resolves`
stub with `h3_resolves`, inputs recorded in the event list). Tests, red on `3beb2a3e`:
`test_d_adds_h3_to_tunnel_and_dns_before_asking_for_the_login`, `test_d_is_void_when_this_mac_cannot_resolve_h3`,
`test_d_never_asks_this_mac_before_the_name_server_has_h3`, `test_system_resolves_retries_then_gives_up`,
`test_login_lines_give_the_real_cfhome_and_say_return_only` (5 red, 34 green on `3beb2a3e`; 39 green after). Mutants,
each caught: M9 skip the Mac check, M10 ask the Mac before the name server, M11 placeholder path for H3, M12 old H1
prompt. 248 kit tests pass; lint clean.

## Fix rev 2 (items 3, 4a, 6, 7)

**Approval:** operator 2026-12-18 ~11:20 PST: "you can build c8 yourself first" (same exception as items 1-2: the
capture token expires 2026-12-23 and Luna has no quota). **Intent approved:** operator 2026-12-18 ~12:40 PST, RB-E3 and RB-E4, to "Do you approve intents RB-E3 and RB-E4, so I can commit and push the c8 fix to k3d-manager-v1.51.0?": "go ahead".

- Item 6: `_connection` ignores `Connection from UNKNOWN ` lines (a port check that closes before sshd reads the peer);
  a real client through cloudflared is `Connection from 127.0.0.1 port N`. `classify_c8_v2` makes (a) and (d)
  `void: request never sent (<error>)` when the probe's status is None and its error is `gaierror` or `no address`,
  before looking at sshd. Any other client error with a connection seen stays `fail` (a security check does not
  hide a possible bypass). Card rule for sittings: nothing touches port 42723 during a capture window.
- Item 7: `_authoritative_address(h2)`: `dig +short NS <zone>` (validated name), then up to 30 tries 2 s apart of
  `dig +short +norecurse @<ns> h2 A`, first public IPv4 wins. `c8probe.probe(..., address=)` connects to that address
  with H2 as TLS server name and certificate name (verification unchanged). No address → (a), (b2), (c), (d) are
  `void: request never sent (no address)`. The system-resolver retry loop is removed.
- Item 3: "Cleanup complete." (or the H3 line) is printed after the route and DNS cleanup, and only if both
  succeeded; a failure prints `H2 route left: <type>: <message>` or `H2 DNS record left: ...`.
- Item 4a: a typed zone id equal to the account id (`terms[0]`) is refused before anything starts.

Files: `scripts/lib/wcb_capture/c8c9.py`, `scripts/lib/wcb_capture/c8probe.py`,
`scripts/tests/bin/test_wcb_capture_c8probe.py` (fixture: outputs recorded in the event list, a `dig` stub,
`zone_answer`; `test_c8_a_retries_gaierror` removed with the loop it tested; `test_c8_cleanup_failure_names_what_is_left`
now asserts the reason and that "Cleanup complete." is absent).

Tests, all red on `d799732e` except where noted: `test_connection_ignores_a_port_probe_line_but_not_a_real_client`,
`test_a_request_that_never_left_the_mac_is_void_not_fail`, `test_a_sent_request_with_a_connection_still_fails`
(first two asserts are controls), `test_authoritative_address_asks_the_zone_name_server_until_the_record_appears`,
`test_authoritative_address_gives_up_and_refuses_bad_name_servers`, `test_flow_probes_h2_at_the_name_server_address`,
`test_flow_without_an_address_voids_h2_requests`, `test_cleanup_complete_is_printed_only_after_the_cleanup`,
`test_a_zone_id_equal_to_the_account_id_is_refused_before_anything_starts`,
`test_pinned_probe_connects_to_the_address_with_the_hostname_as_tls_name`, and the changed
`test_c8_cleanup_failure_names_what_is_left`. Mutants, each caught: M1 count port-check lines, M2 drop the never-sent
guard, M3 ask the local resolver, M4 accept private answers, M5 probe without the address, M6 TLS name = address,
M7 "complete" despite a failure, M8 accept the account id. Result 2026-12-18: 34 passed; 243 across the kit; lint clean.

## Acceptance

```yaml
must:
  - id: RB-1
    text: On OpenSSH 10.6 the root driver accepts a c8 config whose sshd -T output omits AuthorizedKeysFile because it is none, and starts sshd.
  - id: RB-2
    text: c8 counts only an up c8 line written after its own request, and its request is numbered above the root driver's counter.
  - id: RB-3
    text: c8 reaches a just-created H2 through the zone's own name server, and reports "Cleanup complete." only after a cleanup that worked.
  - id: RB-4
    text: Request (d) asks for the H3 login only after H3's route and DNS exist and this Mac can resolve H3, and every login line is runnable as printed.
  - id: RB-5
    text: The cleanup removes H2 and H3 routes whether or not (d) ran, and y or yes runs (d).
must_not:
  - id: RB-N6
    text: The cleanup builds a config without H1 or the catch-all, or an unclear answer silently skips (d).
  - id: RB-N5
    text: c8 asks this Mac's resolver about H3 before H3 is at its zone name server (that caches "no such host"), or asks for a login that cannot work.
  - id: RB-N3
    text: c8 reports a failure (a security bypass) for a request that never left the Mac, or counts a port check as a client connection.
  - id: RB-N4
    text: c8 accepts the account id as the zone id, or prints "Cleanup complete." when a route or DNS record was left.
  - id: RB-N1
    text: The readback accepts an AuthorizedKeysFile other than none, or a missing line for a profile that expects a path.
  - id: RB-N2
    text: c8 goes on after an up-c8 request the root driver skipped or never answered.
evidence:
  - id: RB-E1
    kind: offline
    proves: [RB-1, RB-2, RB-N1, RB-N2]
    intent: "Tests built from today's real OpenSSH 10.6 output show the root driver accepts the c8 setup again but still refuses any real key file, and that c8 only trusts an answer written after its own request."
    command: python3 -m pytest -q scripts/tests/bin/test_wcb_capture_root.py scripts/tests/bin/test_wcb_capture_c8probe.py
  - id: RB-E2
    kind: live
    proves: [RB-1, RB-2]
    intent: "In the retried sitting the root driver logs 'up c8' for c8's own request and port 42723 is listening before the first login."
    command: operator re-stages and runs c8; Claude reads root-steps.log after the request offset and lsof on 42723
  - id: RB-E3
    kind: offline
    proves: [RB-3, RB-N3, RB-N4]
    intent: "On my Mac, tests show c8 no longer reports a bypass when its request never went out or when something only knocked on the port, finds H2 by asking Cloudflare's own name server instead of the Mac's cache, refuses the account id as a zone id, and says 'Cleanup complete.' only after the cleanup worked."
    command: python3 -m pytest -q scripts/tests/bin/test_wcb_capture_c8probe.py, plus the eight mutants above
  - id: RB-E5
    kind: offline
    proves: [RB-4, RB-N5]
    intent: "On my Mac, tests show c8 now sets up H3 before asking me to log in to it, never asks this Mac about H3 too early, says plainly when this Mac cannot see H3 yet instead of failing, and prints login commands I can paste as they are."
    command: python3 -m pytest -q scripts/tests/bin/test_wcb_capture_c8probe.py, plus mutants M9-M12
  - id: RB-E7
    kind: offline
    proves: [RB-5, RB-N6]
    intent: "On my Mac, tests show c8 removes its temporary route even when I skip request (d), never drops my real hostname or the catch-all rule, and accepts y or yes, asking again if my answer is unclear."
    command: python3 -m pytest -q scripts/tests/bin/test_wcb_capture_c8probe.py, plus mutants M13-M16
  - id: RB-E8
    kind: live
    proves: [RB-5]
    intent: "In the next c8 run, c8 finds the route left from today, removes it when I say yes, and after the run no capture2 or capture4 route or DNS record remains."
    command: operator runs c8; Claude reads the connector's last config and the name server read-only
  - id: RB-E6
    kind: live
    proves: [RB-4]
    intent: "In a short rerun before 2026-12-23 with a fresh H3 name, the H3 login works the first time, (d) passes, and c8 prints 'origin JWT validation shown', then cleans up."
    command: operator runs c8 (logins only, new H3 name); Claude reads c8-summary.txt and checks the routes and DNS read-only
  - id: RB-E4
    kind: live
    proves: [RB-3]
    intent: "In the next sitting, request (a) reaches H2 within a minute of c8 creating it, every result is pass or reached, and the run ends with 'Cleanup complete.' with H2's route and DNS record gone."
    command: operator runs c8 (logins only); Claude reads c8-summary.txt and, read-only via the API, the tunnel config and H2's DNS records
```
