# Neon review: adversary-checks slice 3, rev 1

**Reviewer:** Neon (gemini-4-neon-medium), blind, read-only. **Date:** 2026-12-13. **Verdict:** READY WITH FIXES. As received, without file links.

### Review Findings — `adversary-checks` Slice 3 (`outside-in`) Spec

#### BLOCKING

1. **False safety: `outside` canary is not address-family-scoped (blackholed IPv6 on a hotspot passes)**
   - **Where:** Spec Change §3 bullet 5 (lines 94–96).
   - **Failing case:** A server lists both IPv4 and IPv6 addresses. On a phone hotspot with working IPv4 and silently blackholed IPv6 (packets dropped, no `ENETUNREACH`), `control = ("one.one.one.one", 443)` connects over IPv4 and passes. Every port on `ipv6-1` times out as `silent` with zero `local-error`s, so `ipv6-1` finishes as `pass` without a single packet reaching the server over IPv6.
   - **Smallest fix:** Require the `outside` control canary to connect using the same address family as the address being swept (`AF_INET` for IPv4 items, `AF_INET6` for IPv6 items), so a missing or blackholed family fails its canary and marks that item `unknown`.

2. **False safety: `outside` accepts a `findings` home result even if one address was `unknown` (unproven)**
   - **Where:** Spec Change §3 bullets 6, 7 & 9 (lines 97–105).
   - **Failing case:** A dual-stack server has a typo in `ipv6-1`. During the `home` run, `ipv4-1` finds an unexpected open port (`status="fail"`) while `ipv6-1` fails its initial canary (`status="unknown"`). Because bullet 9 gives `findings` precedence over `error`, the `home` result is saved with `outcome="findings"`. Within 24 hours, the `outside` run accepts that `findings` result, sweeps the wrong `ipv6-1`, sees all ports `silent`, and reports `ipv6-1` as `pass`.
   - **Smallest fix:** Require the qualifying `home` result to have `check == "outside-in"`, `vantage == "home"`, items matching all current address IDs of the server (`ipv4-1..`, `ipv6-1..`), and **no** item with `status == "unknown"`.

3. **Address leak: Refused `outside-in` run can leak an IP passed to `--server`**
   - **Where:** Spec Change §4 (lines 106–111); cli.py, cli.py, cli.py, cli.py.
   - **Failing case:** The operator accidentally runs `run outside-in --server 203.0.113.10 --vantage home`. `scope.require_server()` raises `ScopeRefused`. If `cli.py` follows `_one()` instead of `_host_posture()`, the raw `--server` value is written into the refused result filename, JSON body, and stdout, leaking the IP address (violating N3).
   - **Smallest fix:** On `ScopeRefused`, follow `_host_posture()` and write `null` / `"refused"` in the result JSON, filename, and stdout—never echo an unvalidated `--server` string. Also require `scope.py` `ValueError` messages to stay static (never interpolate raw address values).

4. **Contract gap: `outside_in.run()` signature lacks `results_dir` and `targets_sha256` for the home-result lookup**
   - **Where:** Spec Change §3 bullets 1 & 6 (lines 86, 97–99), Contract readers (lines 136–137); cli.py; test_cli.py.
   - **Failing case:** `run(entry, vantage, connect=None, clock=None, sleep=None, control=CONTROL)` cannot find a test `results/` directory (Test 12) or compare `targets_sha256` without either re-reading `targets.toml` (breaking `cli.py`'s single-read guarantee) or inventing undocumented parameters.
   - **Smallest fix:** Add `results_dir: Path | None = None` and `targets_sha256: str | None = None` to `outside_in.run(...)`, passed by `cli.py` from `load_default_scope_and_digest()`, and fail closed (`error`) for `vantage == "outside"` if either is missing.

5. **Test guard bypass: patching only `socket.socket.connect` misses `socket.socket.connect_ex`**
   - **Where:** Spec Tests (lines 142–145); test_cli.py; test_host_posture.py.
   - **Failing case:** A stdlib non-blocking scanner (`selectors`) typically connects via `sock.connect_ex((addr, port))`. An autouse fixture that patches only `socket.socket.connect` and `socket.getaddrinfo` allows `connect_ex` (and `gethostbyname*`) to reach external hosts undetected.
   - **Smallest fix:** Also patch `socket.socket.connect_ex` (and `socket.gethostbyname` / `gethostbyname_ex`), or use `sys.addaudithook` (matching existing tests in `test_cli.py` and `test_host_posture.py`), which intercepts `socket.connect` for both `connect()` and `connect_ex()`.

---

#### SHOULD

6. **Scope parsing edge cases in `[[server]]` (`scope.py`)**
   - **Where:** Spec Change §2 (lines 80–84) and §3 bullet 2 (lines 87–88); scope.py.
   - **Failing cases:**
     - `ipaddress.IPv6Address("2606:4700:4700::1111%en0").is_global` is `True` in Python 3.9+, letting an IPv6 zone ID slip through.
     - Equivalent IPv6 strings (`"2606:4700:4700::1111"` vs `"2606:4700:4700:0::1111"`) pass raw-string uniqueness checks.
     - `datetime.strptime("2026-1-5", "%Y-%m-%d")` accepts non-zero-padded dates unless matched against `^\d{4}-\d{2}-\d{2}$`.
     - Duplicate `[[server]]` names are not explicitly rejected (unlike `[[host]]` at `scope.py:60`).
     - "ports are unique ints" is ambiguous across `expected_home`, `expected_outside`, and `first_ports`: a port like `443` can legitimately be expected from both `home` and `outside`, so uniqueness must be per-list and the sweep order in §3 bullet 2 must deduplicate while preserving order.
   - **Smallest fix:** Specify in §2: reject `%` in `addresses`, check uniqueness on parsed `ipaddress.ip_address` objects, validate `scan_approved` with `^\d{4}-\d{2}-\d{2}$` + `date.fromisoformat`, reject duplicate server names, enforce port uniqueness per list, and deduplicate the combined named-port order in §3.

7. **Contradiction between Change §2 and Acceptance E1**
   - **Where:** Spec Change §2 (lines 81–82) vs Acceptance E1 (line 208).
   - **Failing case:** E1 calls for "a real run against a small server on the same Mac through a test-only allowlist", but `scope.py` rejects loopback and private IP literals, so a `targets.toml` allowlist cannot point to a local server on the same Mac.
   - **Smallest fix:** Update E1 to state that the local-listener verification invokes `outside_in.run()` directly with a loopback `ServerEntry` (as in Test 8), rather than via `targets.toml`.

8. **Ctrl-C (`KeyboardInterrupt`) handling and outcome precedence**
   - **Where:** Spec Change §3 bullet 7 (line 103), §4 (lines 110–111); cli.py, cli.py.
   - **Failing case:** `cli.py` only catches `Exception`, not `KeyboardInterrupt` (`BaseException`), so Ctrl-C prints a traceback and skips writing the result. Also, if an unexpected open port was already found before Ctrl-C, §3 bullets 7 & 9 (`fail` → `findings`) conflict with §4 ("Ctrl-C ends the run as `error`").
   - **Smallest fix:** Catch `KeyboardInterrupt` in both `outside_in.run()` (closing all open sockets in `finally`, marking unswept addresses `unknown`) and `cli.py` (no traceback, always write result), and state explicitly that Ctrl-C forces `outcome="error"` (exit 2) while keeping already-found open ports in `items`.

9. **Result JSON schema key and safe `results/` reading**
   - **Where:** Spec Change §3 bullet 6 (lines 97–99), §4 (lines 108–109), Contract readers (lines 136–137); cli.py, cli.py.
   - **Failing case:** §4 says "server name" in prose whereas existing result files use `"target"`; a key mismatch breaks the home-result lookup. Also, §3 bullet 6 doesn't pin whether the 24-hour window checks `start` or `end`, or require `O_NOFOLLOW | O_DIRECTORY` on `results/` and `O_NOFOLLOW` + `S_ISREG` + size cap on each JSON file (preventing symlinked `results/` or FIFO/OOM hangs).
   - **Smallest fix:** Pin the exact JSON key (`"server"` or `"target"`), require `start <= end <= now` and `now - end <= 24h`, and require `O_NOFOLLOW` + `S_ISREG` + a size cap when scanning `results/`.

10. **Test 5 & Test 9 precision (retry interaction and Mutant M2)**
    - **Where:** Spec Tests #5 (line 149), #9 (line 153), and Mutants M2 (line 170).
    - **Failing cases:**
      - In Test 5, if fake `connect` returns `silent` for any port in `expected_home`/`expected_outside`/`first_ports`, the retry rule tries those ports twice, failing "tried exactly once".
      - In Test 9, if the canary only fails before port 1, Mutant M2 ("skip the canary after the first one") will stay green.
    - **Smallest fix:** Clarify Test 5 uses `refused` (so no retries fire, or asserts once per port in the initial sweep), and clarify Test 9 fails a mid-sweep canary (after 1,000 ports) so M2 is guaranteed red.

---

#### NIT

11. **Limits math & FD exhaustion (`EMFILE`)**
    - **Where:** Spec Change §3 bullets 3–4 (lines 89–92) and Test 7 (line 151).
    - **Assessment:** The rate/concurrency math is sound: by Little's Law, $50\text{ conn/s} \times 2\text{ s timeout} = 100$ concurrent connections, and $65{,}535 / 50 = 1{,}310.7\text{ s} \approx 21.8\text{ min}$ (~22 min per address). Make sure `socket.socket()` creation itself (not just `connect`) is wrapped in `OSError` → `local-error` so low macOS soft `RLIMIT_NOFILE` (often 256) never escapes unhandled. Also note that testing 100 concurrent connections with a fake `clock`/`sleep` across two addresses (Test 7) requires thread-safe clock/sleep synchronization if using a thread pool.

12. **`pytest` autouse fixture vs existing `unittest` style & `README.md` test**
    - **Where:** Spec Tests (line 142), Change §5 (line 112), Rules (line 226); test_entry_point.py.
    - **Detail:** All existing tests use stdlib `unittest.TestCase`, whereas `tests/test_outside_in.py` asks for a pytest `autouse` fixture (clarify "Python standard library only" applies to `adversary_checks/`, not test runner fixtures). When editing README.md, preserve `python3 -I bin/adversary-checks run secret-exposure --all` and avoid `-m adversary_checks` so `test_readme_documents_launcher` stays green.
    - **Files table check:** No files are missing from the Files table; `model.py`, `scope.py`, and `cli.py` otherwise fit the proposed design cleanly.

---

### Verdict

**READY WITH FIXES** — The overall design, scope model, limits math, and mutant/test coverage are strong, and the Files table is complete, but the 5 BLOCKING items (per-family `outside` canary, non-`unknown` check on `findings` home results, refusal IP-leak prevention, `run()` signature for `results_dir`/`targets_sha256`, and `connect_ex` in the test network guard) should be fixed in the spec before dispatching to Luna.

---

### Files Changed

None (read-only review; 0 files modified).
