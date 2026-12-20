# Neon: blind review of the fix plan for the failed DNS read and unchecked place names

**Date:** 2026-12-20 · brief `docs/plans/review-2026-12-20-hub-dns-read-and-place-names.md`, at `162d1155`. Links to local files removed, else verbatim.

**Verdict: READY WITH FIXES**

### Findings

1. **BLOCKING — `test_place_names_are_checked` `"host\r"` subcase is vacuous and does not test `re.fullmatch` vs `re.match` with `$`** (`2026-12-20-hub-dns-repair-after-a-failed-read-and-unchecked-place-names.md`)
   - **Concrete failing case:** Writing `"demo|host\r|demo-host\n"` to `project-places.list` and calling `_places` splits the file with `Path(path).read_text(encoding="utf-8").splitlines()` (`trex_projects.py`). Python's `str.splitlines()` splits on both `\r` and `\n`, producing ``'demo|host', '|demo-host'``. That already raises `ValueError` at `len(fields) != 3` (`trex_projects.py`) on the **pre-fix code** and even if the name check is removed or weakened.
   - In addition, `"host\r"` is CR, not LF (`\n`): `re.match(r"^`A-Za-z0-9``A-Za-z0-9._-`*$", "host\r")` is already `False`, whereas `re.match(..., "host\n")` is `True`.
   - **Fix:** To test a control character through `_places` that fails pre-fix, use one `splitlines()` does not split on (e.g., `"host\t"`, `"host\x1b"`, or `"host\x00"`). Note that `a b`, `a;b`, and `user@host` already catch deliberate break #4 (`fullmatch` replaced by `match` without an end); if you also want to catch `re.match(r"...$")` accepting trailing `\n`, test the compiled pattern/helper directly on `"host\n"`, because `splitlines()` prevents `\n` from ever reaching `fields`1`` via `_places`.

2. **SHOULD — `must_not` ("A place name starting with a hyphen reaches ssh") is only unit-tested via `_places`, not end-to-end via `collect()`** (`2026-12-20-hub-dns-repair-after-a-failed-read-and-unchecked-place-names.md`, `#L67-L71`)
   - **Concrete case:** Test 4 only calls `_places(...)` directly. Adding one `run(w)` check with `places="demo|-oProxyCommand=x|demo-host\n"` asserting `w`"runner"`.count("ssh") == 0` and `by_name(rows)`"demo"``"promote"``"state"` == "unknown"` directly exercises the `must_not` contract and fails red on pre-fix code (where `ssh` is called once with `"-oProxyCommand=x"`).

3. **NON-BLOCKING / FOLLOW-UP — Three other `NodeHosts` writers have the same swallowed-read bug**
   - Out of scope for this PR #174 fix, but answering Question 1:
     - `bin/cluster-refresh` (`kubectl get ... | grep -v "host\.k3d\.internal" || true` then patches `NodeHosts`)
     - `bin/cluster-up` (`_acg_repair_hub_host_alias`: `kubectl get ... 2>/dev/null || true` then patches `NodeHosts`)
     - `bin/cluster-up` (`kubectl get ... --context ubuntu-k3s ... 2>/dev/null || true` then patches `NodeHosts`)

4. **NIT — Existing BATS test title slightly shortened** (`2026-12-20-hub-dns-repair-after-a-failed-read-and-unchecked-place-names.md`)
   - Actual title at `hub_host_ip.bats` is `"host NodeHosts warns but succeeds without address or after patch failure"`.

---

### Answers to Review Questions

1. **Facts & line numbers; other `NodeHosts` writers or `project-places.list` readers:**
   - All spec line numbers match the code: `hub_host_ip.sh` (`2>/dev/null || true`) and `#L27` (`new_nodes="${host_ip} host.k3d.internal"`), `k3s-hostinger.sh` (sole caller of `_hub_ensure_host_k3d_internal`), `trex_projects.py` (`_places`), `#L364` (`ssh ... place ...`), and `#L517` (sole reader of `project-places.list`).
   - Other `NodeHosts` writers: yes, three (`bin/cluster-refresh`, `bin/cluster-up`, `bin/cluster-up`).
   - Other `project-places.list` readers: none.

2. **`set -e`, bash 3.2, and empty-but-read `NodeHosts`:**
   - Because `existing` is already declared `local` on line 13, `if ! existing="$(kubectl get ...)"; then _warn ...; return 0; fi` works under `set -e` in both bash 5 and `/bin/bash` 3.2 (verified on `m4-air.local` with `/bin/bash -c 'set -e; ...'`).
   - When `kubectl get` exits 0 with empty stdout, `existing` is `""`, `grep -Fx` returns 1, `new_nodes` becomes `"${host_ip} host.k3d.internal"`, and CoreDNS is still patched as before.

3. **Name pattern:**
   - `re.fullmatch(r"`A-Za-z0-9``A-Za-z0-9._-`*", fields`1`)` accepts both rows in `project-places.list` (`hub`, `kgi-vm`) and `m4.local`.
   - It rejects every `-`-prefixed option, empty strings, whitespace, `user@host`, shell metacharacters, non-ASCII characters, and every control character (`\x00`–`\x1f`, `\x7f`).

4. **Test red-on-pre-fix / break coverage and affected existing tests:**
   - **Test 1:** fails red on pre-fix code and on deliberate break #1 (read failure ignored).
   - **Test 2:** regression guard (green on pre-fix, fails red on deliberate break #2: empty value treated as failed read).
   - **Test 3:** correctly identifies the **only** existing test in the repo that breaks under this change (`hub_host_ip.bats`). All other tests in `hub_host_ip.bats`, `k3s_hostinger_tunnel_path.bats`, `provider_contract.bats`, `test_trex_projects.py`, `test_trex_steps.py`, and `test_trex_bugs.py` either mock `_hub_ensure_host_k3d_internal` or use valid place names (`hub`, `kgi-vm`, `x`, `a`, `b`).
   - **Test 4:** `-oProxyCommand=x`, `-v`, `""`, `a b`, `a;b`, `user@host` fail red on pre-fix and on deliberate break #3; `a b`, `a;b`, `user@host` fail red on deliberate break #4 (`fullmatch` -> `match` without end). Only the `"host\r"` subcase is vacuous (Finding #1 above).

---

### Files Changed

None (blind, read-only review; `git status --short` clean, no credentials/secrets touched, no tests modified).

