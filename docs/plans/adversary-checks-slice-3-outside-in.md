# adversary-checks slice 3: what a stranger can reach on our server (rev 2)

**Status:** LANDED — adversary-checks@1d3836a9 (auto: land 2026-12-13; verify pending); rev 2, 2026-12-13 (Claude); Neon's review of rev 1 (READY WITH FIXES, `docs/assets/2026-12-13-adversary-checks-slice-3-neon-review.md`) is folded in; 2026-12-15: rechecked, all 12 rev 1 findings closed in rev 2 and in `1d3836a`; blind Neon + Fable review of rev 2 and the landed code next (`docs/plans/review-2026-12-15-adversary-checks-slice-3-rev.md`)
**Intent approval words:** "yes" (2026-12-13, to: "Do you approve the three checks for the Hostinger tool, so Luna can build it now without contacting Hostinger?"; E2 and E3 only after the provider's support has said yes, started by the operator)
**Intent approved:** operator, 2026-12-13
**Parent:** `docs/plans/adversary-checks-harness-bootstrap.md` (later slices: outside-in of our server and public hostnames)
**Project:** OOB, private repo `wilddog64/adversary-checks`, branch `slice-3` from `main` 00e1b44
**Approval:** operator 2026-12-13: "adversary-checks: can we sart what hostinger exposes internet so we can continue next target"; then "yes to all", to "is it OK to plan for a slow scan of every TCP port on your own server from your phone's hotspot, once Hostinger support confirms it's allowed?"
**Security:** standing security track; defensive, own server only
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks`
**Risk:** low for the build (it never leaves the Mac). The live runs open many short connections to our own server.

## Goal

A check `outside-in` that tries every TCP port of one server we own, from the network the Mac is on, and fails when a
port is open that the private allowlist does not expect from there. It starts from nothing but the address, like a
stranger. `bin/k3dm-exposure-check` in k3d-manager answers another question: it asks the cluster which ports exist and
tests those, so it cannot find a port the cluster does not know. Both stay.

## Facts

- The provider firewall accepts two ports from the operator's home address only
  (`docs/plans/v1.50.0-security-public-exposure.md`, Step 1). So the home network is a privileged view. Only a run from
  another network, such as a phone hotspot, shows what a stranger sees.
- A mistake about the network is safe in one direction: an "outside" run made at home finds the home-only ports open and
  **fails**. It can never pass by mistake for that reason, so the tool does not try to detect the network.
- Three policy pages of the provider, read 2026-12-13 (hosting agreement, universal terms, abuse policy), forbid hacking and do not mention
  port scanning of one's own server. Other providers do forbid it. The operator therefore asks their support first, and
  the code refuses to connect until the date of the answer is in the allowlist.
- Existing code: `scope.py` (allowlist, strict parsing), `cli.py` (result files with mode 0600, exit codes 0 pass,
  1 findings, 2 error, 3 refused), `model.py` (shared interface).

## Change (in `wilddog64/adversary-checks`)

1. **`adversary_checks/model.py`** (spec-gated): add frozen
   `ServerEntry(name: str, addresses: tuple[str, ...], expected_home: tuple[int, ...], expected_outside: tuple[int, ...], first_ports: tuple[int, ...], scan_approved: str)`.
   Nothing else changes.
2. **`adversary_checks/scope.py`**: an optional `[[server]]` array with exactly those six keys. `name` matches `HOST_RE`;
   server names are unique; `addresses` is a non-empty list of global unicast IP literals, unique after parsing (no names,
   so no DNS; reject a zone id (`%`), private, loopback, link-local, multicast, documentation, reserved and IPv4-mapped IPv6
   addresses); ports are ints 1 to 65535, not booleans, unique within each list (one port may be in two lists);
   `expected_home` is not empty; `scan_approved` is `""` or matches `^[0-9]{4}-[0-9]{2}-[0-9]{2}$` and is a real date.
   Anything else raises `ValueError` with a fixed text that never contains the value. `require_server(name)` raises
   `ScopeRefused` for an unknown name and for an empty `scan_approved`.
3. **`adversary_checks/checks/outside_in.py`** (new), standard library only:
   - `run(entry, vantage, results_dir=None, targets_sha256=None, connect=None, clock=None, sleep=None, control=CONTROL) -> CheckResult`.
     `cli.py` passes the results folder and the digest it already read; an `outside` run without either ends as `error`.
   - Port order: `expected_home`, `expected_outside`, `first_ports`, then all remaining ports in random order; a port in several lists is tried once, at its first place. The
     important ports are tried before a provider can notice and block the Mac.
   - At most 100 connections open at once and at most 50 new ones a second over all addresses; 2 s timeout. One address
     takes about 22 minutes. Each connection is closed at once: nothing is sent and nothing is read.
   - One port result is `open`, `refused`, `silent` (timeout) or `local-error` (no route, network down, address not
     available, no free descriptors, or any other `OSError`, also from creating the socket). Every `silent` port of the three named lists is tried a
     second time after the sweep; `open` in either try counts as open.
   - Canary: before the sweep, after every 1,000 ports and at the end. From `home`, one port of `expected_home` must be
     open on that address. From `outside`, `control` must answer **over the same address family**: one ordinary connection
     to port 443 of Cloudflare's public resolver (`1.1.1.1` for IPv4, `2606:4700:4700::1111` for IPv6), which proves that the
     Mac has internet on that family. Many hotspots have no working IPv6 and drop it silently; that address must then be
     `unknown`. A failed canary stops the sweep of that address only.
   - From `outside`, no port may be expected to answer, so a wrong address would look perfectly safe. Therefore an
     `outside` run needs a result file in `results/` with `check` `outside-in`, `vantage` `home`, the same `target` and
     `targets_sha256`, `start <= end <= now`, `end` at most 24 hours old, items for exactly the same addresses, and **no
     `unknown` item** (a `findings` outcome alone is not enough: another address may be unproven). Otherwise it ends as
     `error` before the first connection to the server. The folder is opened with `O_DIRECTORY | O_NOFOLLOW`, each file with
     `O_NOFOLLOW | O_NONBLOCK`, must be a regular file of at most 1 MiB, and is skipped when anything about it is wrong.
   - Items (`HostItem`), one per address and named by family and position (`ipv4-1`, `ipv6-1`), severity `high`:
     `fail` when a port is open that is not expected from that vantage, with `detail` `{"port": n}` for each;
     `unknown` when the canary failed, any `local-error` remains, or the address was not swept completely; else `pass`.
     An open port already found stays a `fail` even if the sweep stops later.
   - A port that is expected and not open is listed as `{"expected_closed": n}` and does not fail.
   - Outcome: `findings` if any item is `fail`; else `error` if any is `unknown`; else `pass`.
4. **`adversary_checks/cli.py`**: `run outside-in --server <name> --vantage home|outside`; both are required, `--target` and
   `--all` are refused for it, and `--server` and `--vantage` are refused for the other checks. Scope is checked before the
   module is imported. The result file has `check`, `target` (the server name, as in the other checks), `vantage`, `start`, `end`,
   `targets_sha256`, `repo_commit`, `outcome` and `items`. Standard output: one line per item with its open ports, a progress line every 5,000 ports, one
   summary line. **No address appears in any output, result file, error text or file name.** A refused
   run writes `null` as target and `refused` in the file name and output, like `host-posture`: the text after `--server` is
   never echoed, because someone may type the address there. Ctrl-C (`KeyboardInterrupt`, not an `Exception`) closes all
   sockets, marks unfinished addresses `unknown`, keeps ports already found, writes the result with outcome `error`, prints
   no traceback and exits 2; this wins over `findings`.
5. **`README.md`** (keep the launcher lines that `tests/test_entry_point.py` checks): how to run it (home first, then the hotspot), what each exit code means, the limits below.
   **`CHARTER.md`**: one dated line under Scope with the operator's words above.

Claude adds the `[[server]]` row later, with the operator; the worker only adds a commented example without an address.

## Files

| File | Change |
|---|---|
| `adversary_checks/model.py` | `ServerEntry` |
| `adversary_checks/scope.py` | `[[server]]` parsing, `require_server` |
| `adversary_checks/checks/outside_in.py` | new |
| `adversary_checks/cli.py` | the new check |
| `targets.toml` | commented example only |
| `tests/test_outside_in.py` | new |
| `tests/test_scope.py` | new cases |
| `tests/test_cli.py` | new cases |
| `README.md` | usage and limits |
| `CHARTER.md` | one line |

## Contract readers

- `targets.toml`: read only by `adversary_checks/scope.py` (`_read_targets`). A new array is optional, so older rows parse
  as before. Writer: the operator and Claude by commit.
- `results/*.json`: written by `cli.py`; after this change `outside_in` also reads them (home run lookup). A damaged,
  unreadable or symlinked file is skipped, never trusted.
- Exit codes: unchanged meaning.

## Tests (names exact)

`tests/test_outside_in.py`, in the `unittest` style of the existing tests. No test opens a connection outside loopback: a
`sys.addaudithook` guard, as in `tests/test_cli.py`, rejects `socket.connect` (it covers `connect` and `connect_ex`) to any
other address and every name lookup. Server entries for loopback are built directly, never through `targets.toml`.

1. `test_guard_blocks_every_address_except_loopback` (`connect`, `connect_ex`, `getaddrinfo`, `gethostbyname`)
2. `test_an_unexpected_open_port_fails_and_is_named`
3. `test_only_expected_ports_open_passes`
4. `test_home_only_ports_open_from_outside_fail`
5. `test_every_port_is_tried_exactly_once_per_address` (all 65,535; every port answers `refused`, so no retry; overlapping lists)
6. `test_named_ports_come_first_and_silent_ones_are_retried`
7. `test_rate_and_concurrency_limits_hold` (fake clock; 50 a second, 100 at once, two addresses together)
8. `test_nothing_is_sent_or_read_and_the_connection_is_closed` (real loopback listener)
9. `test_lost_canary_stops_the_sweep_and_is_never_a_pass` (fails first after 1,000 ports, and at the end)
10. `test_a_local_network_error_is_unknown_not_closed` (each kind, and an unknown `OSError`)
11. `test_an_open_port_stays_a_finding_when_the_run_stops_later`
12. `test_outside_needs_a_recent_home_result_of_the_same_allowlist` (missing, 25 hours old, other digest, other server, future time, other address list, `findings` with one `unknown` item, damaged or huge file, symlink, FIFO, no `results_dir`; positive control)
13. `test_one_unswept_address_prevents_a_pass`
14. `test_no_address_in_output_result_or_error` (both families, also when connect raises an error that contains it)
15. `test_interrupt_writes_an_error_result_and_keeps_found_ports`
22. `test_outside_canary_uses_the_family_of_the_address` (IPv4 works, IPv6 silent: the IPv6 item is `unknown`)

`tests/test_scope.py`: 16. `test_server_rows_reject_names_and_non_global_addresses`; 17. `test_server_rows_reject_malformed_fields`;
18. `test_server_without_provider_approval_is_refused_before_any_connection`.
`tests/test_cli.py`: 19. `test_outside_in_arguments`; 20. `test_outside_in_exit_codes`; 21. `test_unknown_server_is_refused_before_import`; 23. `test_a_refused_server_argument_is_never_echoed` (an address typed as the name).

## Mutants (each red on the named test)

| Id | Change | Red |
|---|---|---|
| M1 | treat `local-error` as `silent` | 10 |
| M2 | skip the canary after the first one | 9 |
| M3 | accept `expected_home` from `outside` | 4 |
| M4 | stop at port 10,000 | 5 |
| M5 | drop the retry of silent named ports | 6 |
| M6 | accept a home result of any age | 12 |
| M7 | ignore an empty `scan_approved` | 18 |
| M8 | an `unknown` item still gives `pass` | 9, 13 |
| M9 | put the exception text into the result | 14 |
| M10 | no rate limit | 7 |
| M11 | the outside canary always uses IPv4 | 22 |
| M12 | accept a `findings` home result with an `unknown` item | 12 |
| M13 | write the refused `--server` text | 23 |

## Known limits (write them in README)

- TCP only. UDP needs other privileges and gives unclear answers.
- A phone carrier or home provider may block some outgoing ports (often 25, 135, 139 and 445). Such a port looks silent.
- If the provider blocks the Mac in the middle of an outside run, the remaining ports look silent. That is why the named
  ports are tried first.
- It says which ports answer, not what is behind them or whether that is safe.
- Public website names behind Cloudflare are a later slice.

## Acceptance

```yaml
must:
  - id: M1
    text: A port that is open and not expected from the chosen vantage makes the run fail and is named.
  - id: M2
    text: Every TCP port of every listed address is tried, slowly, with nothing sent.
must_not:
  - id: N1
    text: The run passes although the network was down, the sweep stopped early, or the address was never proven right.
  - id: N2
    text: A server is contacted that is not in the allowlist or has no recorded provider approval.
  - id: N3
    text: The server's address appears in any output, result file or error.
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude on m4 - the full test suite in a fresh clone with a clean environment, the thirteen mutants, and a real run of `outside_in.run()` against small listeners on the same Mac with a server entry built in the test script
    intent: "On my Mac, Claude runs the new check against a small fake server on the same Mac: an unexpected open door is reported, a clean server passes, and a lost network, an early stop or a missing home run never counts as a pass. It also shows that the check refuses any server that is not on my private list or has no date of the provider's OK, and never prints the address. Nothing leaves the Mac."
  - id: E2
    kind: live
    proves: [M1, M2]
    command: by the operator with Claude, after the provider's answer is recorded - outside-in --vantage home on m4
    intent: "After the hosting provider's support says it is allowed, I run the check once from home. It takes about 22 minutes per address and only opens and closes connections. It should find just the two doors that my firewall opens for my home."
  - id: E3
    kind: live
    proves: [M1, N1]
    command: by the operator with Claude, within 24 hours of E2 - outside-in --vantage outside on m4 through the phone hotspot
    intent: "The same day I connect the Mac to my phone's hotspot and run it again, as a stranger would see my server. Any door that answers is a finding that we fix or explain."
interface:
  - run outside-in --server NAME --vantage home|outside; exit 0 pass, 1 findings, 2 could not tell, 3 refused
```

## Rules

Python standard library only in `adversary_checks/`. `python3 -m pytest -q` from the repository root, all green. LF only, no inline comments that repeat
the code. Every test stays on loopback. One test run at a time, started with `nice -n 15`.

## What NOT to do

- Do not connect to any real server, resolve any name, or add an address anywhere.
- Do not add banner reading, TLS probes, service detection, UDP or any login attempt.
- Do not change `host_posture.py`, `secret_exposure.py` or existing tests' assertions.
- Do not commit, push, open a PR, skip hooks or edit `memory-bank/`.

## Definition of Done

- [ ] All 23 tests exist under these names and pass; the existing suite stays green
- [ ] Each mutant was applied, was red on its test, and was restored
- [ ] Report the files changed and the real test summary to Claude, who commits after verification

## Review findings (Neon, rev 1) and where each is closed

| Finding | Closed by |
|---|---|
| 1 outside canary ignored the address family | Change 3, test 22, M11 |
| 2 a `findings` home result could hide an unproven address | Change 3, test 12, M12 |
| 3 a refused `--server` text was echoed | Change 4, test 23, M13 |
| 4 `run()` could not find the home result | signature in Change 3 |
| 5 the test guard missed `connect_ex` | audit hook, test 1 |
| 6 allowlist edge cases | Change 2, tests 16 and 17 |
| 7 E1 contradicted the allowlist rule | E1 |
| 8 Ctrl-C | Change 4, test 15 |
| 9 result key, time window, safe reading | Changes 3 and 4, test 12 |
| 10 tests 5 and 9 imprecise | tests 5 and 9 |
| 11, 12 descriptor errors, test style, README test | Change 3, Tests, Change 5 |

## Reviews

- **2026-12-15 (Claude, recheck).** The finished dispatch `review-adc-slice3-neon` (run 2026-12-13 07:28, base
  `00e1b44`, brief `docs/plans/review-2026-12-13-adversary-checks-slice-3-spec.md`) reviewed **rev 1**; its output is the
  same text as `docs/assets/2026-12-13-adversary-checks-slice-3-neon-review.md`. Each finding was checked again against
  this rev 2 and the landed code at `adversary-checks@1d3836a9`: all 12 confirmed, all 12 closed, none rejected (table
  above). Code spot checks: per-family control `outside_in.py:17,28`; home result needs same ids and no `unknown` item
  `:92-97`; `O_DIRECTORY|O_NOFOLLOW` and `O_NOFOLLOW|O_NONBLOCK` `:61,71`; `KeyboardInterrupt` `:206,236` and
  `cli.py:136`; refused run writes `refused`, never the `--server` text, `cli.py:102,120,146`; audit hook covers
  `connect_ex` and `gethostbyname*` `tests/test_outside_in.py:24-33`; zone id `%`, duplicate addresses and the strict date
  `scope.py:87,101,111-115`. No spec change was needed, so the intents (approved 2026-12-13) are unchanged.
- **Next:** blind Neon + Fable review of rev 2 together with `1d3836a` (spec conformance and false safety), then
  Claude's verification of the build, then the slice-3 PR. No run against the provider until its support agrees and
  the operator says go.
