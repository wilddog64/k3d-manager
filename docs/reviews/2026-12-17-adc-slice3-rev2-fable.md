# Review — adversary-checks slice 3 rev 2 and `1d3836a9` (Fable, blind, read-only)

**Date:** 2026-12-17
**Brief:** `docs/plans/review-2026-12-15-adversary-checks-slice-3-rev.md`
**Spec:** `docs/plans/adversary-checks-slice-3-outside-in.md` (rev 2)
**Code:** `adversary-checks@1d3836a9` (base `00e1b44`), read with `git show` / `git diff` only
**Method:** reading only. No test, pytest, mutant, script or the tool was run; no network. Every statement about
what a test or mutant "would do" is therefore derived from the source, not observed.

## Verdict: READY WITH FIXES

The production code does what rev 2 asks. I found no path through the CLI that contacts a server that is not
allowlisted and approved, no place where an address reaches output, a result file, a file name or an error, and no
code defect that turns a failed look into `pass`. The fixes are: one test that passes for the wrong reason (it never
runs the code it claims to cover), several tests that cannot go red for the thing they name, and two false-safety
gaps that sit in the spec's design rather than in the code and should be decided before the live outside run (E3).

Counts: 1 BLOCKING, 9 SHOULD, 12 NIT.

---

## BLOCKING

### B1. Test 14 never runs `outside_in.run`; it passes because of a `RecursionError`

`tests/test_outside_in.py:512-522`

```python
patch("adversary_checks.checks.outside_in.run", wraps=outside_in.run) as run:
    real_run = outside_in.run            # line 516: taken AFTER the patch -> this is the mock
    run.side_effect = lambda *args, **kwargs: real_run(*args, connect=connect, ...)
    result = cli._outside_in(root, scope, "digest", "example", "home")
...
self.assertEqual(result, "error")        # line 522
```

`real_run` is read inside the `with` block, so it is the `MagicMock`, not the real function. A `side_effect` that
returns a value takes precedence over `wraps`, so the mock calls itself until `RecursionError`, which
`cli.py:139` (`except Exception`) turns into outcome `error` with `items = []`.

Evidence that this is what happens: the entry is `home=(443,)`, `PORTS` is `range(443, 444)` and `connect` returns
`None` for 443, so a real run would end as `pass` on both addresses. The test asserts `"error"`. Test 15 does the
same thing correctly (`real_run = outside_in.run` at line 347, before the patch).

Consequences:

- The first half of test 14 checks a result file with no items and the single line `outside-in example error`.
  The item lines, the progress line and a result with items are never checked for an address.
- `raise OSError(f"failure at {address}")` (line 508) is unreachable twice over: `connect` is never called, and
  the only port is 443, which returns before the raise. The spec's "also when connect raises an error that
  contains it" is not covered inside `outside_in`.
- M9 ("put the exception text into the result") is red on test 14 only if the mutant is placed in the
  `except Exception` of `cli._outside_in` (second half, lines 539-552, `side_effect=OSError(addresses[0])`). A
  mutant placed in `outside_in._probe` / `_status` (exception text into `detail`) is not red.

The code itself does not leak (see "Checked and found fine"); the defect is that N3 has no working regression guard
on the real path.

Smallest fix: move `real_run = outside_in.run` above the `with`; widen `PORTS` to `range(443, 445)` so port 444
raises the `OSError` that carries the address; keep `assertEqual(result, "error")` (it is then true for the right
reason: a `local-error` gives `unknown`); add `self.assertTrue(json.loads(result_text)["items"])` so an empty
result can never satisfy the test again. Then re-apply M9 inside `outside_in.py` and confirm red.

---

## SHOULD

### S1. A short network drop between two canaries gives `pass` (spec Change 3, canary; N1)

`outside_in.py:185-198`. The canary runs every 1,000 ports, which is 20 s or more. A timeout is `silent`
(`:42-43`), and only the named ports are retried (`:200-204`).

Failing case: outside run on the phone hotspot, the phone loses its cell signal for 8 s in the middle of a batch
while the Mac's Wi-Fi link to the phone stays up. About 400 SYNs are dropped and recorded `silent`. Signal returns,
the next canary to the control address answers, the sweep completes, the item is `pass`. If one of those 400 ports
is open on the server, the run reports safe without having looked. The spec's Known limits cover a provider block
(which lasts) but not a transient loss, and N1 says a run must not pass "although the network was down".

The code follows the spec, so this is a spec decision rather than a build defect, but it should be settled before
E3. Smallest fix: canary every 100 ports instead of 1,000 (about one control connection every 2 s, the same length
as the timeout, 655 per address instead of 66), so any loss longer than a few seconds meets a canary. Tests 5
(`by_port[1] == 68`) and 9 change with it. Alternative if the extra control connections are unwanted: record it as
an accepted limit in the spec and README in the operator's words.

### S2. An older good home result is accepted although a newer home run failed (spec Change 3, home result)

`outside_in.py:67-101` returns `True` on the first qualifying file in `os.listdir` order.

Failing case: home run at 09:00 passes. The server's address is changed by the provider at noon. Home run at 14:00
ends `error` (canary fails: the address no longer answers), and `targets.toml` is not edited, so the digest is the
same. Outside run at 15:00: the 09:00 file qualifies (same digest, under 24 h, no `unknown` item), the sweep goes
to an address that is no longer ours, everything is silent, the result is `pass`. That is both a false pass and a
contact with an address whose ownership the newest evidence contradicts.

Smallest fix: among files with `check == "outside-in"`, `vantage == "home"`, the same `target` and
`targets_sha256` and a valid `end <= now`, take the one with the greatest `end` and require that one to qualify.
Add a case to test 12 (good file plus a newer `error` file gives `error`, no connection).

### S3. A non-`OSError` exception in the sweep drops ports already found (spec Change 3, "stays a `fail`")

`outside_in.py:189` and `:195`; `cli.py:139-140`.

Failing case: port 8080 (in `first_ports`) is found open in the first second. Later `executor.submit` raises
`RuntimeError("can't start new thread")` under resource pressure, or a worker raises anything that is not an
`OSError`. The exception leaves `run()`, `cli._outside_in` sets `outcome = "error"` and `items` stays `[]`. The
result file and the output carry no finding and the exit code is 2, not 1. Not a false pass, but the spec says an
open port already found stays a `fail` even if the sweep stops later.

Smallest fix: in the sweep `try` add `except Exception: current_complete = False` and collect finished futures
the same way the `KeyboardInterrupt` branch does (`:221-229`), so the item becomes `fail` or `unknown` with its
detail. One test: `connect` raises `ValueError` after an open port; expect `findings` and the port.

### S4. `run()` trusts its entry: no approval check, and zero addresses give `pass` (N2, N1)

`outside_in.py:125-135`, `:246-251`. The approval gate lives only in `Scope.require_server` and the non-empty
address rule only in the TOML parser. `run(ServerEntry("x", (), (443,), (), (), ""), "home")` returns
`CheckResult("pass", items=[])`, and `run()` with an entry whose `scan_approved` is `""` connects. No CLI path
reaches either case today; this is defence in depth for a `must_not`.

Smallest fix, at the top of `run()`: `if not entry.scan_approved or not entry.addresses: return
CheckResult("error", items=[])`. The tests already build entries with `"2026-12-13"`.

### S5. The "before import" guard in tests 18 and 21 can never fire

`tests/test_cli.py:209-212`, `tests/test_scope.py:166-169`: `if name == "adversary_checks.checks.outside_in"`.
`cli.py:129` is `from .checks.outside_in import run`, a relative import, so `__import__` receives
`name="checks.outside_in"` with `level=1`. The comparison is never true.

Failing case (mutant): move the import to the first line of `_outside_in`, before `require_server`. Both tests
stay green. The spec sentence "Scope is checked before the module is imported" and brief item 3 are true in the
code today (`cli.py:122` before `:129`) but unguarded.

Smallest fix: `if name.endswith("checks.outside_in"):`. Note also that an `AssertionError` raised from inside the
`try` at `cli.py:128` would be swallowed by `except Exception`; the exit-code assertion (3 / `"refused"`) is what
would then go red, which is sufficient once the name matches.

### S6. Test 18 points a real global address at the gate with no connection guard active

`tests/test_scope.py:157-176` builds a row with `8.8.8.8`, `expected_home=[443]` and calls the real
`cli._outside_in`. The audit hook of `tests/test_outside_in.py:21-33` is active only inside `OutsideInTests`
(`_guard`), and `tests/test_cli.py:139-157` only records events inside one test. The first assertion
(`assertRaises(ScopeRefused)`) stops the test under M7, so today nothing leaves the Mac. But a regression in
`cli._outside_in` itself (for example, catching `ScopeRefused` and going on) would start a real 65,535-port sweep
of a third party from the test suite: port 443 of that address answers, so the home canary would pass.

Smallest fix: in that test also patch `adversary_checks.checks.outside_in.run` with
`side_effect=AssertionError`, or move the audit hook into a shared helper that is active for every test in
`test_scope.py` and `test_cli.py`. The spec's rule "no test opens a connection outside loopback" should not
depend on the code under test being correct.

### S7. Test 10's per-error loop cannot go red for the classification it names

`tests/test_outside_in.py:294-308`. In every loop case all connects fail, including the first canary, so the item
is `unknown` because the sweep never started (`outside_in.py:182-183`, `:120`), whatever `_probe` returns.

Failing case (mutants): "an `OSError` from creating the socket is `silent`", or "`EADDRNOTAVAIL` is `refused`":
all six loop cases stay green. M1 is red only through the last case (`partly_open`, lines 309-316), which covers
`ENETUNREACH` alone.

Smallest fix: in each case let port 443 succeed and raise the error only for port 444 (for `EMFILE` on create,
let the first socket creations succeed and fail a later one), as `partly_open` already does.

### S8. Tests 5, 6 and 7 are narrower than the spec names them

- Test 5 (`:131`): `home=(1,)`, `first=(2, 3)`; no port is in two lists, although the spec says "overlapping
  lists". Mutant: build `named` without `dict.fromkeys` (`outside_in.py:149`); a port in two lists is then tried
  twice and nothing is red. Fix: `home=(1,)`, `outside=(2,)`, `first=(2, 3)`.
- Test 6 (`:148-185`): it counts the retry but asserts nothing about the outcome. Mutant: do the retry and
  discard its result (`outside_in.py:203`); a port that is silent first and open on the retry then passes, and the
  test stays green. That is a false-pass path without a guard. Fix: make one named port silent then open and
  assert the item is `fail` with that port.
- Test 7 (`:188`): one address, although the spec says "two addresses together". A mutant that sweeps addresses
  in parallel, each at 50 a second, is not red. Fix: two loopback addresses and the same assertions over the sum.

### S9. Duration: README says about 35 minutes, the spec and the approved E2 intent say about 22

`README.md` (new paragraph): "At the 50-connections-per-second limit, a run takes about 35 minutes per address;
the observed rate on a Mac is 30 to 40 per second." The first half is wrong arithmetic: 65,535 / 50 is 21.8
minutes. The code (`outside_in.py:160-165`) sets `last_submit` after the sleep and the submit, so 22 minutes is a
floor and the real time is 27 to 36 minutes at the observed rate. The spec (Change 3) and the E2 intent the
operator approved both say "about 22 minutes per address".

Smallest fix: README: "at least 22 minutes per address, about 30 to 35 in practice". Correct the spec and the E2
intent wording to match, since the operator plans the hotspot session from that number.

---

## NIT

- **N1. Rate is limited at submit, not at connect** (`outside_in.py:188-189`). If a backlog builds in the executor
  queue (workers all waiting 2 s) and the next ports answer fast, the backlog drains faster than 50 a second for
  a moment. Submission and worst-case throughput are both 50 a second, so the backlog stays small in practice.
  Fix if wanted: take the pace inside the worker.
- **N2. Second Ctrl-C or a Ctrl-C in a narrow window loses the current address's ports**
  (`outside_in.py:195`, `:220`, `:236`). A `KeyboardInterrupt` during `executor.shutdown` or between
  `futures.pop(port)` and `.result()` goes to the outer handler; the current item becomes `unknown` with empty
  detail. Outcome is still `error`, never `pass`.
- **N3. No reason is printed when the home result is refused** (`outside_in.py:134-135`, `cli.py:146`). The
  operator on a hotspot sees only `outside-in <name> error`. A fixed text such as `no usable home result` (no
  value in it) would save a wasted session.
- **N4. argparse echoes other mistyped text.** `run outside-in 203.0.113.5` prints `unrecognized arguments:
  203.0.113.5`, and `--vantage <text>` is echoed as an invalid choice. The spec only promises this for the text
  after `--server`, and it is the operator's own terminal.
- **N5. `scan_approved` may be a future date** (`scope.py:113-119`). "2099-01-01" passes although it cannot be
  the date of an answer. Fix: reject a date later than today.
- **N6. Signature differs from the spec** (`outside_in.py:125-126`): `control=None` merged into `CONTROL`, and an
  extra `progress` parameter. Both reasonable; update the spec line.
- **N7. A firewall that answers with ICMP unreachable makes every port `local-error`** (`outside_in.py:44-45`:
  `EHOSTUNREACH`), so every run ends `error`. Safe direction, per spec; worth one README sentence.
- **N8. A port open to everyone must be in both lists.** With `expected_outside=[443]` and 443 missing from
  `expected_home`, the home run fails on 443 (`outside_in.py:148`). Per spec; README does not say it.
- **N9. Dead code and a comment** (`outside_in.py:239`, `:243-245`): the second fill loop cannot run (`output`
  always has one item per address unless interrupted); the comment at `:239` repeats the code.
- **N10. Audit hook misses some events** (`tests/test_outside_in.py:24-26`): `socket.gethostbyaddr`,
  `socket.getnameinfo`, `socket.sendto`. `"socket.connect_ex"` is not an event CPython raises (`connect_ex` raises
  `socket.connect`), so that entry is harmless and unused.
- **N11. Test hygiene:** `tempfile.mkdtemp()` at `tests/test_outside_in.py:344` is never removed; the listener in
  test 8 is closed outside `finally` (`:270`) and the test skips silently on `PermissionError` (`:239-240`), which
  removes the only real-socket coverage without a failure; the `try` at `:531-538` asserts nothing if no
  `ValueError` is raised.
- **N12. No round-trip test for the home file.** `_safe_home` is tested only against a hand-built document with
  `+00:00` timestamps (`:83-94`); the file `cli._write_outside_result` really writes (`Z` suffix, its key set) is
  never fed back. By reading, the two agree (`cli.py:103-105` against `outside_in.py:89-97`).

---

## Brief items, one by one

1. **Code against spec.** Changes 1 to 5 are all present and match, except the two signature details (N6) and
   the README duration (S9). Only the ten files in the Files table changed; `tests/test_cli.py` and
   `tests/test_scope.py` are additions only; `host_posture.py` and `secret_exposure.py` are untouched; standard
   library only; no banner, TLS, UDP or login code; `targets.toml` gets a commented example with no address.
2. **False safety.** No code defect found. Two design gaps: S1 (short drop between canaries) and S2 (older home
   result wins over a newer failed one). Minor: S4 (empty address list). Other cases checked: lost network with
   an error is `local-error` then `unknown`; out of descriptors is `OSError` at `socket.socket()` then `unknown`,
   and in `_safe_home` gives `error`; IPv6 missing gives a failed family canary then `unknown`; a stale, damaged,
   symlinked, FIFO, oversized, future-dated or other-digest home file is skipped; Ctrl-C always ends `error`; a
   worker exception ends `error` (but see S3).
3. **Scope.** `cli.py:122` (`require_server`) runs before the import at `:129`; unknown name and empty
   `scan_approved` are refused (`scope.py:141-147`). Addresses come only from `ServerEntry`; the only others are
   the two control literals (`outside_in.py:17`), and the CLI cannot override them. No name lookup anywhere. The
   guard tests for the import order are inert (S5); `run()` has no gate of its own (S4).
4. **Leaks.** None found: item ids are family and position; details hold ports only; the file name uses the
   allowlisted name or `refused`; `cli.py:139` and `main` keep only the exception type; scope errors are fixed
   texts raised without cause or context for the address; the progress line prints an index and a count; worker
   exceptions stay in their futures. The test for this is broken (B1).
5. **Tests and mutants.** All 23 names exist. By reading, M1 to M8 and M10 to M13 turn their named test red (M1
   through one case only, S7). M9 is red only when applied in `cli.py` (B1). Tests that cannot go red for what
   they name: 14 first half (B1), the import part of 18 and 21 (S5), the per-error loop of 10 (S7), parts of 5, 6
   and 7 (S8). Loopback: every test in `test_outside_in.py` is under the hook and uses fake `connect` or
   loopback, and every `outside` test overrides both control addresses; tests in the other two files have no
   address guard (S6).
6. **Limits.** 100 at once: true (`ThreadPoolExecutor(max_workers=100)`; the canary and the retries run on the
   main thread only when no batch is in flight). 50 new a second over all addresses: true at submission, since
   addresses are swept one after another and canaries and retries are paced too (N1). 2 s timeout: true
   (`settimeout(2)`), counted from the worker's start, not from queueing. About 22 minutes: a floor, not the
   typical time (S9).

## Checked and found fine

- Port order and de-duplication (`outside_in.py:149-152`), random order from `SystemRandom`.
- Canary placement: before, after every batch except the last, and after the retries; a failed canary stops that
  address only.
- `_status`: an open unexpected port is `fail` even when the sweep is incomplete; `local-error` or incomplete is
  `unknown`; outcome precedence `findings`, `error`, `pass`; interrupt forces `error`.
- `_probe`: nothing sent or read, socket always closed, socket creation inside the `try`.
- `_safe_home`: `O_DIRECTORY | O_NOFOLLOW` on the folder, `O_NOFOLLOW | O_NONBLOCK` and `fstat` regular-file and
  size checks on each file, bounded read, every parse or type error skips the file, naive timestamps fail the
  comparison and are skipped.
- `scope.py`: exact key set, `HOST_RE` names, unique names and addresses after normalising, zone id, IPv4-mapped,
  non-global, reserved and multicast rejected, ports strict, `expected_home` not empty, real date.
- CLI argument rules both ways, exit codes, refused run writes `null` target and `refused`, vantage `null`.
- `CHARTER.md` line under Scope with the operator's words; README launcher lines kept, exit codes and all five
  known limits present.
