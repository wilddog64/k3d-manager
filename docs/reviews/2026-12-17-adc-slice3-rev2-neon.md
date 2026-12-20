**Verdict:** READY WITH FIXES

### BLOCKING

1. **Dead leak test in `test_no_address_in_output_result_or_error` (`tests/test_outside_in.py:513-522`, Spec Tests #14 & M9)**
   - **Failing case:** `real_run = outside_in.run` (line 516) is evaluated *inside* `with patch("adversary_checks.checks.outside_in.run", wraps=outside_in.run) as run:`, so `real_run` binds to the mock itself. Calling `cli._outside_in(...)` immediately triggers `RecursionError`, which `cli.py:142` (`except Exception:`) swallows as `outcome = "error"` with `items = []`. Even without the recursion, `PORTS` is patched to `range(443, 444)` (line 513), where `connect` always returns `None`, so `raise OSError(f"failure at {address}")` (line 508) is never reached. Consequently, `outside_in.run()` never runs in this test and a mutant (M9) that leaks `OSError` text from `_probe` into `HostItem.detail` would still pass lines 505–527.
   - **Smallest fix:** Save `real_run = outside_in.run` *before* the `with patch(...)` block, widen `PORTS` to `range(443, 445)`, and assert `len(json.loads(result_text)["items"]) == 2` with `status == "unknown"`.

### SHOULD

2. **Rate limit paces submission, not connection start (`adversary_checks/checks/outside_in.py:163-195`, Spec Change 3 & Limits)**
   - **Failing case:** `pace()` runs in the main thread before `executor.submit()` across 1,000-port batches while `max_workers=100`. If 100 workers stall slightly over 2 s on silent ports, futures accumulate in the unbounded executor queue; when workers reach fast `ConnectionRefusedError` ports, they drain the backlog concurrently without pacing and exceed 50 new connections/s.
   - **Smallest fix:** Protect `pace()` with a `threading.Lock` and invoke it inside `_probe()` immediately before socket creation/connect (or cap in-flight futures to 100 with a semaphore).

3. **Partial `control` dict silently falls back to live Cloudflare (`adversary_checks/checks/outside_in.py:128-135`, Spec Change 3)**
   - **Failing case:** Spec signature is `control=CONTROL`. The code uses `control=None` and `controls = dict(CONTROL); controls.update(control)`. A caller/test passing `control={4: ("127.0.0.1", 443)}` for a dual-stack entry silently probes live `2606:4700:4700::1111:443` for IPv6 instead of failing fast.
   - **Smallest fix:** Default `control=CONTROL` and index `control[family]` directly without merging `CONTROL`.

4. **Two test-spec coverage omissions (`tests/test_outside_in.py:131,188`, Spec Tests #5 & #7)**
   - **Failing case:**
     - `test_every_port_is_tried_exactly_once_per_address` (`:131`) uses disjoint `home=(1,), first=(2, 3)` instead of the spec's "overlapping lists", so duplicate-port bugs across lists are untested.
     - `test_rate_and_concurrency_limits_hold` (`:188`) uses only `"127.0.0.1"` instead of the spec's "two addresses together".
   - **Smallest fix:** Use overlapping lists (e.g. `home=(1, 2), outside=(2,), first=(2, 3)`) in test 5 and `("127.0.0.1", "::1")` in test 7.

### NIT

5. **Resource cleanup on early interrupt / test tempdir (`adversary_checks/checks/outside_in.py:159,182,236`; `tests/test_outside_in.py:344`)**
   - `ThreadPoolExecutor` is created before the initial `canary()` call (`:182`), which sits outside the inner `try/finally` (`:184`), skipping `executor.shutdown()` if `KeyboardInterrupt` fires during initial canary. Move `ThreadPoolExecutor` creation into `if current_complete:`.
   - `test_interrupt_writes_an_error_result_and_keeps_found_ports` uses `tempfile.mkdtemp()` without cleanup; switch to `with tempfile.TemporaryDirectory():`.

### Checked and Found Fine

- **Scope & diff discipline:** Commit `1d3836a9` touches only the 10 spec-listed files, stdlib only, no real addresses, no banner/TLS/UDP/login probes. `ServerEntry` matches Change 1 exactly.
- **Allowlist validation (`adversary_checks/scope.py:72-122,141-147`):** Rejects hostnames, zone IDs (`%`), non-global/reserved/multicast/IPv4-mapped addresses, post-parse duplicates, booleans, bad ports, empty `expected_home`, invalid calendar dates, and unapproved servers (`scan_approved == ""`). Fixed error strings with `from None` outside `except` ensure no address leaks via `__cause__` or `__context__`.
- **Scope gate before import & no-echo refusal (`adversary_checks/cli.py:121-150`):** `scope.require_server()` runs before importing `outside_in`; refused runs record `target: null`, filename `refused`, and never echo `--server`.
- **False safety (`adversary_checks/checks/outside_in.py:27-125,171-252`):** Lost network, `EMFILE`/socket-creation `OSError`, mid-sweep/end canary loss, IPv6-less hotspot (per-family control), Ctrl-C (`KeyboardInterrupt` wins over `findings`), worker exceptions, and stale/future/inverted/wrong-digest/wrong-id/`unknown`-item/symlink/FIFO/>1 MiB home results (`O_DIRECTORY|O_NOFOLLOW`, `O_NOFOLLOW|O_NONBLOCK`) all prevent `pass`.
- **Tests & mutants (by static reading):** All 23 named tests exist and stay on loopback under the `sys.addaudithook` guard (`connect`, `connect_ex`, `getaddrinfo`, `gethostbyname*`). Mutants M1–M8 and M10–M13 each turn their named test red; M9 is covered on the `cli._outside_in` exception path (`:542-552`) but not on `outside_in.run` until Blocking #1 is fixed.
- **Docs (`README.md`, `CHARTER.md`, `targets.toml`):** Launcher lines for `test_entry_point.py` preserved, known limits documented, commented example has no address, `CHARTER.md` carries the dated operator scope line.
