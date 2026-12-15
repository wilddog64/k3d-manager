# Neon's blind review of incident children B and C (rev 1) and the capture fix

2026-12-14, `gemini-4-neon-medium`, reviewed commit `544ee696`. Findings as returned; links shortened. All were folded into rev 2 by Claude.

### Verdicts

| Spec | Verdict |
|---|---|
| `docs/bugs/2026-12-14-hermes-incident-capture-never-sees-an-outage-end.md` | **READY** |
| `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md` | **READY WITH FIXES** |
| `docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md` | **NOT READY** |

---

### 1. Capture-never-closes fix — **READY**

No blocking or should-fix findings.

**Checked and found fine:**
- **Code & readers:** `scripts/lib/hermes/sensors.py:570-572` returns empty `data` on `verdict == "ok"`, causing `scripts/lib/hermes/incident_capture.py:331` to classify it as `unknown`. All readers (`bin/k3dm-hermes:62-69`, `bin/k3dm-hermes:1329-1330`, `scripts/lib/hermes/repairs.py:152-171`, `scripts/lib/hermes/incident_capture.py:169`) handle `{"verdict": "ok"}`.
- **Tests & pre-fix red:** Only `scripts/tests/hermes/test_hermes.py:1301-1302` asserts `data == {}`, and the `# agent-audit: allow assert-removed <reason>` marker format matches `_agent_audit`. Both new tests in `test_incident_capture.py` go red on pre-fix `sensors.py`.
- **Intent:** `E1` accurately states it uses made-up outages and does not prove a live outage on the hub.

---

### 2. Child B (origin facts and classification) — **READY WITH FIXES**

#### SHOULD

1. **`local_origins` return shape is implicit (`list` vs `{"hosts": [...]}`)**
   - **Evidence:** `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md:52-55` says `One row each, in record order: {"host", "code", "exit_status", "transport_result"}` without naming the wrapping dict, while `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md:70` (`for local_origins at most 20 hosts rows`) and `scripts/lib/hermes/incident_capture.py:63-65` (`_schema` rejects non-`dict` values as `InvalidData`) require `{"hosts": [...]}`. Also specify `code="000"` on `TimeoutExpired` and on non-zero `curl` exit.
   - **Fix:** State explicitly in Change 1 that `local_origins` returns `{"hosts": [...]}` (or `None` when no failing host has an address), and that `TimeoutExpired` sets `code` to `"000"`.

2. **How `F` (set of failing hosts) is constructed is unspecified, which matters for Child C**
   - **Evidence:** `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md:81` says only `F is the set of failing hosts`. A worker could read `reachability.data["failed_hosts"]` instead of `reachability.data["hosts"]` (where `healthy is False`). Child C (`docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:64`) later filters loop hosts out of `F`, which requires reading `data["hosts"]` because `failed_hosts` has no `answer` field.
   - **Fix:** Specify in Change 4 that `F` is `{row["host"] for row in reach_data.get("hosts", []) if row.get("healthy") is False}` (and that `scope(bundle)` reads `verdict` from the `reachability` source when its `collection_result == "ok"`, returning `"unknown"` for invalid bundles or unknown `schema_version`).

3. **Test 4 does not mention asserting `app_workloads` argv/timeout, leaving Mutant B-b and N2 uncovered**
   - **Evidence:** `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md:108` (`test_app_workloads_counts_not_ready`) only mentions `readyReplicas`, zero wanted, default replicas, and bad JSON, yet `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md:126` (`--raw` replaced by `get deployments`) and `N2` rely on Test 4.
   - **Fix:** Add to Test 4: assert exact `argv` (`["kubectl", "--context", context, "get", "--raw", f"/apis/apps/v1/namespaces/{namespace}/deployments?limit=100", "--request-timeout=5s"]`), `timeout == 8`, and that empty context runs nothing.

4. **Existing `test_hermes.py:1323` slice `sources[3:]` will break when 3 sources are appended**
   - **Evidence:** `scripts/tests/hermes/test_hermes.py:1323-1324` iterates `for _name, source in sources[3:]: assert source()["matches"]["connection_refused"] == 1`. Appending `local_origins`, `app_api`, `app_workloads` puts them inside `sources[3:]`, where `local_origins()` returns `None` and `app_api()` runs `kubectl` if `K3DM_HERMES_APP_CONTEXT` is set.
   - **Fix:** Note in Test 8 that `sources[3:]` becomes `sources[3:6]` (with `# agent-audit: allow assert-removed` if the assertion line is edited).

#### NIT

5. **Capture latency note in Change 5:** `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md:97` says "up to 13 s more per capture" (3 + 5 + 5 s for curl/kubectl internal timeouts), whereas sequential runner timeouts (`5 + 8 + 8`) can reach 21 s if processes hang. State "about 13 s (up to 21 s on hard timeouts)".
6. **Known `schema_version` in `classify`:** State explicitly that B accepts `schema_version == 2` (matching C's "`classify` accepts 2 and 3") and that `render_report` uses `.get("scope", "unknown")` / `.get("findings", [])` so schema 1 bundles do not `KeyError`.

**Checked and found fine:**
- **Message table vs proofs:** All six captured `kubectl` stderr lines in `docs/assets/2026-12-14-incident-bc-proofs.txt:16-21` plus `forbidden` match the intended rows in order with no shadowing (`context` + `does not exist` does not match `context deadline exceeded`).
- **Rule table exhaustiveness:** Checked all combinations of `reachability` (counting/missing), `F` (empty, single, multi, mixed UP/DOWN, partial `local_origins`), `tunnel_ready` (`ready`, `zero`, missing), `app_api` (all 8 results + missing), and `app_workloads` (`not_ready > 0`, `total > 0 and not_ready == 0`, `total == 0`, failed `kubectl` with no counts, missing). No contradictory pair of causes exists; mixed UP/DOWN yields `possible` for both `tunnel_or_edge` and `service_behind`; DOWN + `tunnel_ready=zero` yields `service_behind: supported` and `tunnel_or_edge: possible`; DOWN + missing `tunnel_ready` yields `tunnel_or_edge: insufficient_evidence` with `missing: ["tunnel_ready"]`.
- **Cloudflared config parsing:** `scripts/etc/cloudflared/config.yml:4-25` uses `127.0.0.1` and `127.0.0.2:18082` (both match `http://127\.0\.0\.\d{1,3}:\d{1,5}`), with 404 `path:` rules first for `grafana` and `keycloak`.
- **LaunchAgent env:** `scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl:21-28` sets `K3DM_HERMES_APP_CONTEXT=ubuntu-hostinger` and `PATH` includes both `curl` and `kubectl`.
- **Intents:** `E1` and `E2` accurately describe offline vs live proof and explicitly note `local_origins` is "not checked" if no site is down during the manual capture.

---

### 3. Child C (redirect loops, answer labels, dashboard) — **NOT READY**

#### BLOCKING

1. **`bin/public-endpoint-probe` `answer` table has an undefined case for a healthy host whose last sample failed**
   - **Evidence:** `docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:28-41` selects `answer` (and whether to run the redirect follow) by `healthy, last code 2xx / 401 or 403 / 3xx`, and `down` only when `the samples already failed`. If a host passes `ok >= min_ok` with e.g. `["200", "200", "200", "502", "502"]` (or `["302", "302", "302", "000", "503"]`), it is healthy (`healthy: true`), yet its literal last code is `502`/`503`, matching **no row** in the table.
   - **Fix:** Base the classification and follow decision on the host's **last ok code** (the last sample matching `2??|3??|401|403`, which is guaranteed to exist whenever `ok >= min_ok >= 1`). Also state explicitly in the follow table that `redirect-page` and `redirect-login` require `curl` exit `0` (so `rc != 0` other than `47` — e.g. `rc=1` for `--proto-redir` or `rc=28` timeout — always yields `redirect-broken` even if curl printed a partial code).

2. **Unlisted existing test breakages and out-of-scope `_poll` test files that will hit Pushgateway**
   - **Evidence:**
     - `scripts/tests/hermes/test_hermes.py:1262` and `scripts/tests/hermes/test_hermes.py:1277-1279` assert exact dict equality on failing `data["hosts"]` rows (`{"host": ..., "healthy": ..., "codes": ...}`), which will fail once `answer` and `redirects` are added. Child C (`docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:97-98`) only lists `test_hermes.py (healthy data)`.
     - `scripts/tests/bin/public_endpoint_probe_parallel.bats:93-102` (`three good answers out of five are healthy and two are not`) gives `h1.test` `302` on rounds 1, 3, 5 (healthy, last ok code `302`), so C will issue a 6th `-L` curl call where the stub prints `503` (without `num_redirects`). Spec must state whether missing `num_redirects` defaults to `0` or update that test's stub.
     - Adding 2 causes (5 → 7) and bumping `SCHEMA_VERSION` (2 → 3) will break Child B's tests in `test_incident_classify.py` (which assert 5 findings) and `test_incident_capture.py` Test 15 (which asserts schema 2); list these updates explicitly (with `# agent-audit: allow assert-removed`).
     - Calling `_push_public_endpoints` in `_poll_cycle` after `_push_kine_metrics` affects every `_poll` test that stubs `_push_kine_metrics`: `scripts/tests/hermes/offer_world.py:82` (used by `test_offer_fuzz.py` across thousands of polls), `scripts/tests/hermes/test_hermes.py:1419`, `scripts/tests/hermes/test_inventory_push.py:220`, and `scripts/tests/hermes/test_slack_sensors.py:812`. Three of those four files are **not in Child C's Files list** (`docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:125-144`), so the worker cannot edit them without triggering an out-of-scope refusal on `land`.
   - **Fix:** Add `offer_world.py`, `test_inventory_push.py`, and `test_slack_sensors.py` to Child C's Files list to stub `_push_public_endpoints`, and list the `test_hermes.py:1262,1277-1279`, `public_endpoint_probe_parallel.bats:93-102`, `test_incident_classify.py`, and `test_incident_capture.py` updates under Existing tests.

#### SHOULD

3. **`_push_public_endpoints` does not filter `answer == "unknown"`, violating N5**
   - **Evidence:** Change 2 (`docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:48`) writes `"unknown"` into `data["hosts"][i]["answer"]` for invalid probe values, while Change 5 (`docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:70`) only says `<unlisted> rows are left out`. Emitting `answer="unknown"` violates `N5` (`no metric label outside the configured hosts and the seven answers`).
   - **Fix:** Require `_push_public_endpoints` to drop rows whose `host` is not in `configured_hosts()` (or is `<unlisted>`) OR whose `answer` is not one of the seven valid answers, and add a test case (and mutant) in Test 8 proving `answer="unknown"` is omitted.

4. **`repairs._facts` does not include the redirect-loop predicate, so an existing R2/R3 offer stays unconfirmed instead of closing when a fault becomes a loop**
   - **Evidence:** `"hosts"` is in `VOLATILE_DATA_FIELDS["reachability"]` (`scripts/lib/hermes/repairs.py:75`). If `prometheus.3ai-talk.org` fails with 502 (R2 offered) and then transitions to a `redirect-loop` on the next poll, `_r2_precondition` returns `False`, but `_records_digest` is unchanged because `_facts("reachability", item)` (`scripts/lib/hermes/repairs.py:98-106`) returns `{}`. `_reading_matches` (`scripts/lib/hermes/repairs.py:544-545`) therefore retains the stale R2 offer as `confirmed=False` instead of expiring it.
   - **Fix:** Add `if sensor == "reachability": return {"redirect_loop": _has_redirect_loop(item)}` to `_facts` in `scripts/lib/hermes/repairs.py:98-106` (matching its docstring: *"What a precondition tests in a counter or in free text that `_stable` drops"*).

5. **Two edge cases in Child C's classifier rules**
   - **Evidence:** `docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:61-64`:
     - *"with only loop hosts left, both are `contradicted`"* — if implemented as `if not F:` instead of `if not F and loop_hosts:`, a healthy manual capture (`verdict == "ok"`, `F` empty, no loop hosts) would wrongly mark `tunnel_or_edge` and `service_behind` as `contradicted` instead of `insufficient_evidence`.
     - *"Rows without `answer` count as no rows"* — a row with `answer == "unknown"` (junk from probe) should also count as no answer, otherwise all-`unknown` rows would mark `redirect_loop` and `login_only` as `contradicted`.
   - **Fix:** State both explicitly: (a) `tunnel_or_edge`/`service_behind` are `contradicted` only when `bool(loop_hosts) and not F`; (b) only rows whose `answer` is in the seven valid answers count for `redirect_loop` and `login_only`.

6. **Wrong Grafana dashboard doc in Change 5 / Files list**
   - **Evidence:** `docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:75` and `docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md:143` list `docs/guides/grafana-dashboards.md` (the 1-row-per-dashboard index), whereas the Hermes Status panel table ("Six panels, all from `hermes_*`") lives in `docs/guides/grafana-dashboards/hermes-status.md:5-15`.
   - **Fix:** Replace (or pair) `docs/guides/grafana-dashboards.md` with `docs/guides/grafana-dashboards/hermes-status.md` in Change 5 and Files.

**Checked and found fine:**
- **Time budget:** 5 rounds × 3 s + 4 × 2 s sleep + 1 parallel follow round × 5 s = 28 s worst case, safely under `_probe_run`'s 60 s timeout (`bin/k3dm-hermes:208`).
- **Downstream effects of counting a loop as down:**
  - `Correlator` (`scripts/lib/hermes/correlator.py:12-88`): opens/escalates normally with the ` (redirect loop)` evidence if another sensor is also degraded; resolves when cleared.
  - `pager` (`scripts/lib/hermes/pager.py:65-83`): pages only on webhook-down or 6+ `unknown` cycles, so a `degraded` redirect loop does not trigger SMS paging.
  - `hermes_sensor_status` exporter (`scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml:523-532`): carries `evidence[:200]` and `failed_hosts`, compatible with no changes.
- **Intents:** `E1` and `E2` match `docs/assets/2026-12-14-incident-bc-proofs.txt:25-27` and honestly state that `E2` does not demonstrate a real redirect loop.

---

### Files changed

None (read-only review; `git status --short` clean).
