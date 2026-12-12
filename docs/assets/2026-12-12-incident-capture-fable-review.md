# Blind review: plan 5 incident investigation, design + child A rev 1

Reviewer: Fable, read-only. No files edited, no network, Keychain, ssh or live system touched. Experiments were local Python with made-up inputs, run from the session scratchpad.

## Verdicts

- **Child A** (`docs/plans/v1.50.0-autonomous-incident-investigation-child-a-evidence-capture.md`): **NOT READY at rev 1.** Four blocking items, all fixable in a rev 2 without redesign. One of them adds a file to the Files table and to Contract readers.
- **Design / plan** (`docs/plans/v1.50.0-autonomous-incident-investigation.md`): **READY WITH FIXES.** It is not dispatched; the child split is sound apart from the B/C file-overlap claim (S9).
- **Children B and C**: not written yet, so no verdict.

## BLOCKING

**B1. The new `data["hosts"]` breaks approval of repairs R2 and R3 through a reader the spec missed.**
- `scripts/lib/hermes/repairs.py:67-78` (`_records_digest`) hashes the whole `data` of every sensor in a repair's `reads`.
- R2 and R3 read `reachability` (`repairs.py:268`, `:273`).
- `approve` re-samples (`bin/k3dm-hermes:1189`) and refuses with "sensor records changed since proposal" when the digest differs (`repairs.py:420-421`).
- Today `data` is `verdict` plus `failed_hosts`, which is stable. Per-sample `codes` will differ between proposal and approval (for example `502,000,502` against `502,502,502`), so approvals will be refused during the incidents they exist for.
- `VOLATILE_DATA_FIELDS` (`repairs.py:64`) only exempts `kine`.
- The spec says the change is additive and that grep "finds no other reader of `data`" (child A :319-321). That is wrong, and `test_repairs.py` stays green because its fixtures have no `hosts`.
- Fix:
  - Add `"reachability": frozenset(("hosts",))` to `VOLATILE_DATA_FIELDS`.
  - Add `scripts/lib/hermes/repairs.py` and `scripts/tests/hermes/test_repairs.py` to Files.
  - Add a test that two reachability records differing only in `hosts[].codes` give the same digest, with a control that a different `verdict` changes it.
  - List `repairs.py:67-78` and `:420` under Contract readers.

**B2. The manual subcommand's `threshold=1` does not do what the spec says.**
- Child A :184-185 says "threshold 1 so a failing host shows as degraded".
- `_debounced` returns `counts > threshold` (`scripts/lib/hermes/sensors.py:395-398`). With a fresh `{}` state the count is 1, and `1 > 1` is false.
- Experiment with an `edge-down` payload and empty state: threshold 2 gives `healthy`, threshold 1 gives `healthy`, threshold 0 gives `degraded`.
- So a manual capture during a full outage would record `trigger.status: healthy`.
- Test 21 would not catch it; it only asserts `trigger.sensor == "manual"`.
- Fix: use `threshold=0`, and make test 21 assert `trigger.status == "degraded"` for a failing stub payload, with a control of `healthy` for an `ok` payload.

**B3. N5 mutant M-m (read the whole file) is not red on test 3.**
- Test 3 (child A :220-222) checks only the output: last 200 of 1000 numbered lines, bytes within `MAX_LOG_BYTES`, first line whole.
- An implementation that reads the whole file and slices gives identical output.
- 1000 short numbered lines are about 10 KB, so the 16 KB byte cap is never exercised either.
- Fix:
  - Use a file well over `MAX_LOG_BYTES` (for example 2000 lines of about 200 bytes). Assert that fewer than 200 lines come back, that they fit the cap, and that the first is whole.
  - Wrap the opened file object to count bytes read and assert the count is at most `max_bytes`.
  - Keep the 5-line control.

**B4. N6 mutant M-q (drop the conftest default) is red on neither named test.**
- `test_slack_sensors.py:786-838` stubs `_run_cycle` to return only a `slack_app_config` record (:802). With capture enabled, `capture_advisory` finds no reachability record, returns `"idle"`, and calls no source and no subprocess. The test stays green.
- Test 23 sets `ENABLED=1` itself, so it cannot depend on the conftest default.
- Fix: add a named test, for example `test_conftest_disables_incident_capture_by_default`. It asserts that under the autouse fixture `incident_capture.enabled(os.environ)` is false and `K3DM_HERMES_INCIDENT_DIR` resolves under `tmp_path`. Point M-q at it.

## SHOULD

**S1. Per-line scrubbing defeats the multi-line PEM pattern.**
- `tail_lines` returns a list of lines and `scrub` runs per string. `_PEM_PRIVATE_KEY_RE` (`scripts/lib/webhook/redact.py:28`) needs BEGIN and END in one string.
- Experiment with a fake key: the whole block redacts, but line by line every line passes through unchanged, base64 body included. A tail window that starts inside a block has no BEGIN line at all.
- Fix: scrub the joined tail text before splitting into lines, and blank lines between a BEGIN and END marker (or from the window start to an END marker). Extend test 2 or 7 with a multi-line fake block.
- Other shapes that passed `redact` unchanged in the same experiment:
  - `cookie: NAME=value` and `Set-Cookie:` lines, although "What NOT to do" (:360) bans storing a cookie;
  - a URL query signature;
  - `sshpass -p <value>`;
  - an IP embedded in a hostname with dashes (`ec2-203-0-113-7...`), which the IPv4 regex does not match.
- Either add handling for these or narrow N1's wording and the E1/E2 intent ("no secrets or IP addresses") to what is actually matched.

**S2. `tail_lines` has a check-then-open race on world-writable `/tmp`.**
- The spec says `lstat` first, then open (:90-91). Two of the three default paths are in `/tmp` (:168-169).
- Another local account that owns the file can swap it for a symlink between the two calls. Hermes would then read the tail of any file its user can read into a bundle.
- Fix: `os.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)`, then `fstat` the descriptor and require a regular file with `st_uid == os.getuid()`. Otherwise return `unavailable`. Test 4 keeps its symlink case and gains a FIFO case.

**S3. A healthy probe is recorded as `unavailable`.**
- The `reachability` source returns `None` when the record has no data (:159-160), and the `ok` record keeps empty data (:152).
- So a manual capture on a healthy system, which is the likely E2 case, reports the probe source as missing even though it ran and passed. That conflates healthy with unknown and makes the E2 intent misleading.
- Fix: status `healthy` returns `{"verdict": "ok", "sampled_at": ...}`; only status `unknown` returns `None`.

**S4. A launchd probe failure is recorded as `ok`.**
- `_launchd` never raises or returns `None`. On timeout or error it returns `{"launchd_status": "unavailable", ...}` (`scripts/lib/host_status/probes.py:42-47`), which `collect_sources` marks `ok`.
- With the real sources, `timeout` is unreachable as a collection result, because the probes swallow `TimeoutExpired`.
- Fix: in `_capture_sources`, map `launchd_status == "unavailable"` to `None`. `not_loaded` stays a real fact.
- The spec also says `_launchd` returns three fields (:50); it returns four, including `pid`.

**S5. Capture runs too late in the poll.**
- The spec puts the call after the docs drift block (`bin/k3dm-hermes:1060-1061`). That is after Slack posts, the approval drain, the token-expiry GitHub call (:1041), the monthly audit (:1050, which can run BATS) and docs drift git calls.
- During an uplink incident those calls can be slow (HTTP timeout defaults to 90 s, :85) or raise, and then nothing is captured.
- Fix: call it directly after `_run_cycle` and the rotation save (:1022-1025). It needs `relay`, so move the `relay` lookup up, or post later.

**S6. Trigger latency is not stated, and it limits the theme-level M1.**
- `reachability` only reports `degraded` on the third consecutive failing poll (`sensors.py:535`, `:549`), and the poll interval is 300 s (`scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl:32-33`).
- First capture is therefore about 10 to 15 minutes after onset. Shorter incidents capture nothing, and a 200-line tail may no longer include the onset.
- One `ok` sample clears the incident and starts a 60-minute cooldown, so a flapping incident gets one bundle and never uses its follow-ups.
- Fix: either trigger on the first raw non-ok `data.verdict` (the record already carries it during debounce), or keep the design and say so in M1, the E1/E3 intents and the howto. Consider resuming the same incident inside the cooldown while `captures < MAX_CAPTURES`.

**S7. Contract readers miss the generic consumers of whole records.**
- `_publish_status` writes all records, `data` included, into the hub `hermes-status` ConfigMap, which a Grafana dashboard reads (`bin/k3dm-hermes:588-594`, `:1086`).
- The poll's stdout line does the same (:1099).
- Both will now carry up to 20 host entries with codes. This is harmless (public hostnames), but list them, along with B1.

**S8. Tests 22 and the rule against real probes disagree.**
- Test 22 (:283-286) does not say `_capture_sources` is stubbed. If it is not, the test runs real `launchctl print` and `lsof` and reads the real `/tmp` logs.
- The conftest guard blocks only `ssh`, `security` and `curl` (`scripts/tests/hermes/conftest.py:36`), and `probes._run` binds `subprocess.run` as a default argument at import (`probes.py:29`), so a later monkeypatch does not reach it.
- Fix: say test 22 stubs `_capture_sources`, and have conftest also point the three `K3DM_HERMES_CAPTURE_*_LOG` variables into the scratch HOME.

**S9. State machine gaps.**
- "Post after the first successful capture only" needs a `posted` flag, but the state keys listed (:125-127) have none. Capture 1 failing and capture 2 succeeding is ambiguous, as is whether a failed post is retried.
- A missing `last_incident_end` on first run is unspecified.
- Test 16 covers a malformed record list but not malformed persisted state (`state["incident_capture"]` as a list, `captures` as a string). "Never raises" should cover it.

**S10. Mutants are not caught by exactly the named tests.**
- M-f (drop the follow-up wait) is also red on test 12.
- M-g (budget off by one) is also red on test 17.
- M-j (capture every degraded cycle) overlaps M-f and is also red on 13 and 17.
- Fix: list every red test per mutant, or make the mutants narrower.

**S11. The IPv6 mask is described but not specified.**
- The spec gives examples and two negative controls (:85-87) and leaves the regex to the worker.
- Suggested fix: match candidate runs of hex, colon and dot, and mask only those that `ipaddress.IPv6Address` accepts.
- In my experiment that masked `2001:db8::1`, `fe80::1%en0`, `[::1]:20241`, `::1`, an eight-group address and `::ffff:203.0.113.7`. It left `03:40:11`, the ISO timestamp, `a:b`, `std::string`, a MAC address and `12:30` unchanged.
- Add the MAC, `std::string`, bracketed-with-port and zone cases to test 2.

**S12. Two open operator questions are treated as settled.**
- Plan :116-117 asks whether Hermes may post a Slack line per capture and whether retention is acceptable. Child A builds both in.
- Settle them before intents are sent and record the answer in the child.

**S13. Plan: B and C are not file-independent.**
- Plan :93-94 says there is no file overlap after A.
- B adds sources, so it will edit `bin/k3dm-hermes` (`_capture_sources`), `incident_capture.py` and the tests. C's "bundle carries the new fields" and report lines touch the same files.
- The rule of one dispatch per file means they must run in sequence, or the plan should name disjoint files.
- Plan M4 (exit status apart from transport) has no field in A's schema. Reserve one now, or say B bumps `SCHEMA_VERSION`.

## NIT

- **Line references off** (the worker is told to read by them):
  - plan :30 cites `bin/public-endpoint-probe:149` for the 401/403 case; it is :144;
  - child A :29 cites the JSON shape at :180-190; it is :184-196;
  - child A :22 cites `_run_cycle(...)` at :1021; it is :1022;
  - child A :35-36 cites conftest :95-106 and :20-40; they are :100-106 and :27-43.
- **Slack text**: test 12's pattern `inc-... : N/M` has a space before the colon; the format at :142 has none.
- **Retention wording**: `KEEP_BUNDLES = 20` counts incident directories, each up to 3 bundles. Plan :117 and M4 say "newest 20 bundles". Worst case is about 16 MB.
- **M2 wording**: says "with no data", but an `error` source carries `{"error": <class>}`.
- **Id collisions**: two manual runs in the same second share an id, and the second overwrites `bundle-1.json`. Add a suffix or refuse an existing directory for manual runs.
- **Symlink checks**: `write_bundle` checks only `root`. Also `lstat` the incident directory, and have `prune` refuse a symlinked root. Do not `chmod` a pre-existing root supplied through `K3DM_HERMES_INCIDENT_DIR`.
- **Manual error line**: the spec prints a "scrubbed error" (:188). `docs-drift` prints the class name only (`bin/k3dm-hermes:1180`), and so does `collect_sources`. Use the class name.
- **Host cap**: 20 entries in probe order could drop failing hosts if there are ever more than 20. Put failing hosts first.
- **Token fixtures**: build them by concatenation so push protection does not flag the public repo, and reuse the redact fix's Slack fixture so test 2 turns green exactly when that fix lands.
- **README index**: `README.md:316` lists howtos. The new howto probably needs a row, and a `covers:` header if the docs drift convention applies. Neither file is in the Files table.
- **IPv4 mask**: also hits four-part version strings (`8.5.0.1` became `<ip>` in my experiment). Acceptable; note it in the howto.
- **Plan evidence**: items have no `intent`, and E1 claims to prove N2's "no new privileged credential", which tests cannot show. Fine for an undispatched design, but tidy it.

## Checked and found fine

- **Read-only claim.** `_launchd` and `_connector` go through the `_run` allowlist: `launchctl print` and one fixed `lsof` only (`probes.py:29-35`), plus one loopback `GET /ready` with proxies and redirects disabled and a 64 KB read cap (:97-102). Importing `host_status.probes` executes `bin/k3dm-heartbeat` definitions only; it has a `__main__` guard (:394).
- **Poll isolation.** The docs drift pattern the spec copies exists as described (`bin/k3dm-hermes:1055-1061`). `main` reloads state from disk when the poll raises (:1203-1207). `timezone` is imported (:14). `scripts/lib` is on `sys.path` (:19). The `approve` path calls `_run_cycle`, not `_poll_cycle`, so it never captures.
- **Sensor facts.** `reachability` drops per-host codes today (`sensors.py:553-555`). `record` cuts `evidence` at 200 characters and not `data` (`records.py:20-22`). The probe has no `-L` and counts 2xx, 3xx, 401 and 403 as healthy (`bin/public-endpoint-probe:142-145`).
- **Log paths.** `/tmp/k3d-manager-tunnel{,-vault}.err` with UTC timestamps (`scripts/plugins/tunnel.sh:20`, `:129`, `:165`, `:178`, `:207`); the named-tunnel log (`scripts/lib/cloudflare_tunnel.sh:19`); the state dir (`scripts/lib/provider.sh:177-183`, `bin/hub-new:107`). The proof that they exist on the hub is correctly listed as owed.
- **Scrubber chain.** `e2e_triage.redact` wraps `scrub_credentials` (`scripts/lib/hermes/e2e_triage.py:68-71`). The Slack-shape gap is real and declared as a blocker; the bug doc exists and is OPEN.
- **Other cited items exist.** The hermes plist template sets none of the new variables. `test_host_status.py`, `public_endpoint_probe_hosts.bats` and `test_docs_drift.py` exist, as does `test_reachability_healthy_degraded_unknown_and_debounce` (`test_hermes.py:1236`). `docs/guides/hermes.md` has `## Weekly docs drift digest` (:737). The `repairs.py:113-131` citations are right.
- **Bounds.** The size-cap loop terminates, and `MAX_STRING` applies per log line. Prune is restricted to real directories matching the id pattern under the root, and the id pattern blocks path traversal.
- **Rules.** No inline shell comments and no new shell. No model or new remote read in A. The plan's exclusion of allowlist widening is consistent with A.

Scratch file used for the experiments: `/private/tmp/claude-501/s/637390814052/scratchpad/exp.py`.
