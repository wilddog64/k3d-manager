# Neon review: node-tunnel fault drill, children A and B

**Reviewer:** Neon (gemini-4-neon-medium), blind, read-only. **Date:** 2026-12-12. **Verdict:** READY WITH FIXES. File links flattened to text, host name shortened; otherwise as received.

# Blind Review — Node-Tunnel Fault Drill (Parent + Children A, B)

**Host verified:** `m4` (`hostname && uname -n`)
**Files changed:** none (read-only review; `git status --short` is empty)

---

## Verdicts

- **Child A** (v1.50.0-node-tunnel-fault-drill-child-a-script.md): **READY WITH FIXES** (4 BLOCKING, 5 SHOULD)
- **Child B** (v1.50.0-node-tunnel-fault-drill-child-b-docs.md): **READY WITH FIXES** (0 BLOCKING, 1 SHOULD, 1 NIT)
- **Parent** (v1.50.0-node-tunnel-fault-drill.md): consistent with both children; open questions 1–9 are properly framed for the operator.

---

## Child A Findings

### BLOCKING

1. **B1 — Phase 6 never terminates on `restart failed`, breaking Test 30 and making Mutant M-z unreachable.**
   - **Evidence:** child-a:121, child-a:173, child-a:180, child-a:229, child-a:271, child-a:513-518, and bin/k3dm-node-health-watch:72.
   - **Issue:** Phase 6 polls until `${drill_agent} recovered`, `${drill_agent} did not recover`, or budget exhaustion (`:173`). When `docker-guard` exits 97 in Test 30 (`STUB_ID_CHANGE=inject`, `:271`) or on a live run, the watchdog logs `restart failed` and returns 1 with no recovery line (`bin/k3dm-node-health-watch:72`, stub `:229`). Phase 6 then loops until `elapsed >= timeout_s`, at which point `_drill_sleep` (`:121`) immediately ends the run with `DRILL FAIL: timed out waiting for recovery`, never reaching phase 7 Assertion 1 (`DRILL FAIL: watchdog restart failed`) or exercising Mutant M-z (`:513-518`). Also, `:121` (exiting inside `_drill_sleep`) contradicts the parenthetical in `:180` ("otherwise the terminal condition was the budget").
   - **Fix:** Add `restart failed` as a terminal condition in phase 6 (`:173`), and align `:121` and `:180` so `_drill_sleep` handles budget exhaustion in phase 6 (`timed out waiting for recovery`) while Assertion 6 (`:180`) simply verifies `${drill_agent} recovered` appears after the restart line.

2. **B2 — Test 3 contradicts `_cleanup` / `_owns_cluster` on foreign-label deletion.**
   - **Evidence:** child-a:93, child-a:152, child-a:244.
   - **Issue:** `_cleanup` (`:152`) requires `_owns_cluster` (label `k3d.cluster=k3dm-drill-tunnel` and matching `agent_id` when known) before running `k3d cluster delete`, skipping delete and setting `cleanup_failed` if ownership fails. Test 3 (`:244`, `STUB_LABEL=k3d-cluster`) asserts `cluster deleted`, which directly contradicts `_owns_cluster` (and deleting a container whose label is `k3d-cluster` is the unsafe choice).
   - **Fix:** Update Test 3 (`:244`) to assert `no k3d cluster delete` and `[drill] CLEANUP FAILED:` on stderr, matching Test 4 (`:245`).

3. **B3 — Mutant M-ae (`k3d cluster delete ... || true`) survives Test 33.**
   - **Evidence:** child-a:152, child-a:226, child-a:274, child-a:547-552.
   - **Issue:** Under `STUB_DELETE_RC=1`, the `k3d` stub (`:226`) only removes the cluster from `cluster list` after a successful delete. When M-ae drops the `|| cleanup_failed="delete rc $?"` check, `_cleanup`'s post-delete `k3d cluster list` check (`:152`) still sees the cluster present and sets `cleanup_failed`. Because Test 33 (`:274`) only asserts the prefix `DRILL INCONCLUSIVE: cleanup failed (`, it remains green under M-ae.
   - **Fix:** Have Test 33 assert the exact detail `DRILL INCONCLUSIVE: cleanup failed (delete rc 1)` for the `STUB_DELETE_RC=1` case (and a distinct detail for `STUB_DELETE_NOOP=1`).

4. **B4 — Mutant M-ad (`created != 1` removed) survives Test 7.**
   - **Evidence:** child-a:92-93, child-a:248, child-a:541-546.
   - **Issue:** M-ad lists `red_on: [5, 6, 7, 11, 35, 39]`. In Test 7 (`:248`, `docker` symlink removed), calling `_delete_cluster` invokes `_owns_cluster` (`:93`), which fails on missing `docker` before `k3d cluster delete` is ever called. Test 7 only asserts `exit 2`, `DRILL REFUSED: docker not found`, and `no k3d call`, so it stays green under M-ad. (Tests 5, 6, 11, 35, 39 do catch M-ad.)
   - **Fix:** Remove `7` from M-ad's `red_on` list (leaving `[5, 6, 11, 35, 39]`), or have Test 7 also assert stderr contains no `CLEANUP FAILED`.

### SHOULD

1. **S1 — Lock parent directory is not created before atomic `mkdir "$lockdir"`.**
   - **Evidence:** child-a:98, child-a:119, child-a:218.
   - **Fix:** Explicitly add `mkdir -p "$(dirname "$lockdir")"` immediately before `mkdir "$lockdir"`, otherwise every test using a fresh `HOME="$BATS_TEST_TMPDIR/home"` fails with `ENOENT` and reports `another drill run holds`.

2. **S2 — Ambiguous dual writers to `watch.starts`.**
   - **Evidence:** child-a:151, child-a:185, child-a:227, child-a:257, child-a:279.
   - **Fix:** Clarify that `$BATS_TEST_TMPDIR/watch.starts` is written by the stub watchdog for test assertions/teardown and is distinct from `$tmp/watch.starts` (or remove `$tmp/watch.starts` from the drill script since only one `$watch_pid` is active at a time).

3. **S3 — Stub watchdog `DOCKER_BIN` fallback and `STUB_ID_CHANGE=create` flip point.**
   - **Evidence:** child-a:225, child-a:229, child-a:402-406.
   - **Fix:** Have the stub watchdog invoke `"${DOCKER_BIN:-docker}"` (matching bin/k3dm-node-health-watch:72) so Mutant M-h genuinely bypasses the guard in Test 30 rather than failing on an empty/unbound variable; clarify `STUB_ID_CHANGE=create` flips the id *after* the first `docker inspect -f '{{.Id}}'` (initial `agent_id` capture).

4. **S4 — Private `PATH_DIR` tool gaps (`stat`, `timeout`), `umask` control in Test 10, and unquoted expansion in `_valid_ipv4`.**
   - **Evidence:** child-a:68, child-a:220, child-a:251, child-a:267, child-a:318, child-a:322.
   - **Fix:**
     - Add `stat` (or note using a saved path in test assertions) for Test 10's mode 700/600 checks, and set `umask 022` in Test 10 before invoking the drill so Mutant M-as stays red even if the caller's shell has `umask 077`.
     - Guard `timeout` in Test 26 (`command -v timeout`, as in node_health_watch.bats:187) since stock macOS lacks `timeout` and `:220` omits it.
     - Replace `for o in ${ip//./ };` (`:68`) with `IFS=. read -ra octets <<<"$ip"` so `_valid_ipv4` complies with shellcheck (SC2086/SC2206) and `:322` (quote every `${var}` expansion) while staying bash 3.2 compatible.

5. **S5 — P7 does not yet prove `--no-lb` combined with `--api-port 127.0.0.1:6559`.**
   - **Evidence:** 2026-12-12-node-tunnel-drill-proof.txt:84, child-a:36, child-a:158.
   - **Fix:** Note under P7/E2 that `--api-port` help says "exposed on the LoadBalancer" while `:158` passes `--no-lb`, so E2 should confirm k3d accepts both flags together and binds `127.0.0.1:6559` only.

---

## Child B Findings

### BLOCKING

None.

### SHOULD

1. **S1 — `grep -c 'sleep time'` check for N4/M-h is missing from `## Tests`.**
   - **Evidence:** child-b:49-55, child-b:122.
   - **Fix:** Add `sleep time` to Check 2 (`:50`) so the worker and verifier run it as part of checks 1–7 rather than only discovering it in `## Acceptance`.

### NIT

1. **N1 — Minor line-number and wording drift.**
   - docs/howto/launchd-daemons.md:184 has `## PATH under launchd` (`child-b:15` says `:185`).
   - CHANGELOG.md:10-13 now has two bullets under `### Added` (`child-b:44` says "after the existing line").
   - `child-b:48` defines `NEW` as the three changed files, but checks 1–7 never reference `NEW`.

---

## Checked and Found Fine

- **Watchdog contract & line references:** Verified bin/k3dm-node-health-watch (`_log` `:28`, regex `:35`, `docker inspect` `:63`, `DOCKER_BIN` `:72`, log strings `:71,:75,:83,:99,:107,:113,:117`, loop `:125-130`) and node_health_watch.bats:38; `docker restart` stdout appended to `watch.log` at `:72` appears after the restart line and does not break Assertions 1–6.
- **Contract readers & Makefile:** Verified `Makefile:35` (`KEEP_LOCAL`, no `KEEP` collisions), `Makefile:50` (`.PHONY`), `Makefile:284-288` (`dr-drill` / `dr-drill-publish`), `scripts/etc/cluster.yaml.tmpl:7,9` (`rancher/k3s:v1.32.0-k3s1`, `hostIP: "127.0.0.1"`), `scripts/lib/providers/k3d.sh:132`, and `scripts/etc/launchd/com.k3d-manager.node-health-watch.plist.tmpl`. No collisions on `k3dm-drill-tunnel`, `6559`, `DRILL_GUARD`, or `drill-node-tunnel.lock`.
- **Child B tooling checks:** Verified `cmp -n "$(... | wc -c)"` works on macOS BSD `cmp`/`wc`; verified scripts/check-doc-links.py accepts explicit file arguments; verified scripts/check-bug-status.py:52-54 skips refusal when the `Status` line is unchanged (`IMPLEMENTED` at bug doc:5); verified Child B check 7 regex does not false-positive on `Proving the tunnel restart` or `DRILL PASS` and catches M-a/M-b.
- **Proofs & intents:** P1–P3 and P5–P7 are honestly scoped in 2026-12-12-node-tunnel-drill-proof.txt; P7 (runner host) and P8 are properly marked dispatch-blocking; E1/E2/E3 intents accurately state what offline stubs and one live run prove without overclaiming.
- **Security & secrets:** `umask 077`, isolated `TMPDIR`/`KUBECONFIG`, `--kubeconfig-update-default=false --kubeconfig-switch-context=false`, fail-closed `k3d cluster list`, unset `list_json` with canary test 40, allowlisted `watch.env`, and `docker-guard` wrapping `DOCKER_BIN` are sound. All remaining mutants (M-a through M-ax other than B1/B3/B4 above) are caught by their named tests.
