# Neon's blind review: Mac check on macOS 27

**Date:** 2026-12-20, `gemini-4-neon-medium`, dispatch `review-adc-hp-macos27-neon`
**Outcome:** all seven findings folded in

**Verdict:** READY WITH FIXES

### Findings

#### Blocking

1. **Unconstrained `local` and `remote` in the `nettop` connection grammar can swallow an exposed `Listen` line as non-`Listen` (`pass`)** — `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md#L57`, `host_posture.py#L37`
   - Fix #2 specifies `tcp4`/`tcp6`/`tcp46`, one space, `local`, `<->`, `remote`, `,`, state, `,` without constraining the characters allowed in `local` and `remote`. If implemented with `.+` or by copying `[!-~]+` from `_NETSTAT_ROW` (`host_posture.py:37`), both match `,` and `<->`. A joined or garbled line such as `tcp4 *:8080<->*:*,Listen,tcp4 192.0.2.1:50000<->198.51.100.1:443,Established,` matches as a single `Established` row; because Fix #3 inspects only `Listen` rows, port 8080 is silently dropped and the check returns `pass` if any loopback listener exists.
   - **Smallest fix:** Constrain `local` and `remote` in Fix #2 to non-empty ASCII address/port characters excluding whitespace, `,`, `<`, and `>` (e.g. `[A-Za-z0-9.:*%_-]+`), and add a test case with a `Listen` line concatenated with an `Established` line on one line asserting `unknown`.

2. **Two listed mutants (`the error output ignored`, `the code ignored`) are not caught by any moved or new test** — `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md#L84-L95`, `test_host_posture.py#L226-L243`
   - Neither the landed `netstat` tests (`test_listen_row_with_unexpected_shape_is_unknown`, `test_listen_ports_parsing`, `_listen_rows`) nor any of the six new tests invoke `nettop` with a non-zero exit code or non-empty `stderr` alongside a valid reply. Both mutants in `## Mutants` will remain green.
   - **Smallest fix:** Add two subcases to Test 2 (with a valid loopback-only `nettop` reply): `(rc=1, err=b"")` and `(rc=0, err=b"diagnostic\n")`, both asserting `unknown`, paired with the existing `(rc=0, err=b"")` `pass` control.

3. **Test 6 asserts seven arguments, contradicting Fix #1's eight arguments** — `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md#L53` and `line 89#L89`
   - `-m tcp -L 1 -n -x -J state` is 8 arguments (`["-m", "tcp", "-L", "1", "-n", "-x", "-J", "state"]`), not 7.
   - **Smallest fix:** Change "seven" to "eight" in Test 6 and state the exact argument list.

#### Should Fix

4. **Unbound/empty-state TCP lines (`,,`) in `nettop` could cause persistent `unknown` on a harmless Mac** — `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md#L57-L58`
   - On macOS, `nettop -m tcp -L 1 -n -x -J state` can emit TCP rows with an empty state column (`,,`) for unbound or closing sockets (e.g. `tcp4 *:*<->*:*,,`, `tcp6 *.*<->*.*,,`). Under Fix #2, those rows fail the connection rule (non-empty alphanumeric state) and are excluded from the program rule (`tcp4 `/`tcp6 `/`tcp46 ` prefix), causing `unknown` on any Mac that happens to hold such a socket. (Note: `/usr/bin/nettop` could not be executed in this read-only sandbox because `NStatManagerCreate` failed with exit code 70, so verify against full live captures on m4/m2/m5.)
   - **Smallest fix:** Check full `nettop` output on m4, m2, and m5 for empty-state TCP rows; if unbound `*:*<->*:*,,` / `*.*<->*.*,,` rows appear, explicitly allow that exact non-listening shape (never an empty state on a concrete local port), or note in `Facts` that no empty-state rows occurred.

5. **Three edge-case mismatches in the moved tests** — `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md#L56-L65`, `lines 79-81#L79-L81`, `test_host_posture.py#L235-L239` and `line 714#L714`
   - **Trailing spaces (`test_host_posture.py:239`):** Landed `test_listen_row_with_unexpected_shape_is_unknown` asserts `fail` on `LISTEN   \n` (because `netstat` pads columns). Under Fix #2, trailing spaces after `,Listen,` are malformed (`unknown`), so this case cannot keep both trailing spaces and `fail`. Clarify that trailing spaces move to the `unknown` cases while keeping a plain exposed-port `fail` control.
   - **Duplicate header with exposed port (`test_host_posture.py:235`):** `header + header + row` uses exposed port `9999` and expects `unknown`. Under Fix #4, this only returns `unknown` if `lines[0] != b",state," or lines.count(b",state,") != 1` returns `unknown` immediately before scanning rows (matching `host_posture.py:246`). State that early-return rule explicitly in Fix #2/#4, or test duplicate header with a loopback listener as well so the mutant returns `pass`.
   - **No-separator case (`test_host_posture.py:714`):** `test_listen_ports_unparseable_address_is_unknown_never_pass` passes `"address23401"` (no separator) to `_listen_rows`. If `_listen_rows` is changed to take `(address, port)` pairs, specify how a separator-less local token is passed (e.g. `port=None` or a raw string) so that case is not dropped or altered.

6. **Empty lines in the middle and trailing `\n\n` are untested and slightly ambiguous in Fix #2** — `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md#L59`, `host_posture.py#L249`
   - Landed `host_posture.py:249` has `if not line: continue`. No moved or new test supplies an empty line in the middle or a trailing `\n\n`, so keeping `if not line: continue` passes all tests.
   - **Smallest fix:** State in Fix #2 that after splitting on `\n`, `lines[-1]` must be empty (trailing `\n`) and every line in `lines[1:-1]` must match a connection or program line (no empty lines anywhere), and add both an interior blank line and trailing `\n\n` to `test_listen_row_with_unexpected_shape_is_unknown`.

7. **Specify bytes-level parsing for `nettop` stdout** — `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md#L58`
   - Program names on macOS can contain non-ASCII UTF-8 bytes; decoding the whole stdout as `ascii` would turn a harmless Mac into `unknown`.
   - **Smallest fix:** Note in Fix #2 that `nettop` stdout is matched as `bytes`, decoding only `Listen` local tokens as ASCII (matching existing `host_posture.py` style).

### Answers to Remaining Review Questions

- **Question 3 (other items that could be silently wrong on macOS 27 without saying `unknown`):**
  - `auto-update-os` / `auto-update-security` (`host_posture.py#L275-L277`): `defaults read /Library/Preferences/com.apple.SoftwareUpdate ...` returns `pass` on `1\n`. On Macs upgraded from macOS 26 to 27, stale `1` values can persist in that plist even if macOS 27 moved or deprecated a key (e.g. background security updates), or if `AutomaticCheckEnabled` is disabled.
  - `auto-login` (`host_posture.py#L278-L279`): only the absent-key reply was captured on macOS 27.3; the enabled-key reply (`rc == 0` with username on stdout) and that `com.apple.loginwindow` `autoLoginUser` remains the sole auto-login mechanism are assumed unchanged from macOS 26.
  - `sw_vers -productVersion` (`host_posture.py#L267`): an unexpected format silently records `os_version = None` rather than `unknown`.
  - All other command-based items (`filevault`, `firewall`, `firewall-stealth`, `sip`, `gatekeeper`) use exact byte-match tables and fail closed to `unknown`.

- **Question 5 (operator choices):**
  - None left unasked in the spec. Dropping `netstat` is grounded in all three operator Macs running macOS 27; `HP-E1` and `HP-E2` intents go to the operator after this review as noted in the brief.
