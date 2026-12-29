# Review: Gemini embedding usage, build page rev 1 (Neon, 2026-12-28)

All ten points are worked in as rev 2. Point 1 with a correction: `or` needs `ignoring(result)` too, else both values show.

### Findings (10 of max 12, most serious first)

1. **`BLOCKER` — "limit not set" via `noValue` lies when metrics are missing (Q3, Q5)**
   - **Location:** `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
   - **What goes wrong:** Change 4 omits `k3dm_embedding_daily_limit` when unset, and Change 5 queries `100 * k3dm_embedding_requests_today{result="sent"} / on() k3dm_embedding_daily_limit` with "without a limit the text is 'limit not set'". When `k3dm_embedding_daily_limit` is absent, that PromQL expression returns an empty vector ("No data"). Implementing `"limit not set"` via Grafana `fieldConfig.defaults.noValue` cannot distinguish "limit unset" from "Pushgateway restarted / Hermes stopped / `today()` returned `None` / Prometheus has no data" — so a broken exporter or empty Pushgateway falsely displays `"limit not set"` even when `K3DM_EMBEDDINGS_DAILY_LIMIT` is configured. In addition, `on()` fails with many-to-many matching if Pushgateway ever has more than one scrape target.
   - **Smallest repair:** Use `ignoring(result)` and a PromQL sentinel that only fires when `k3dm_embedding_requests_today{result="sent"}` exists: `(100 * k3dm_embedding_requests_today{result="sent"} / ignoring(result) k3dm_embedding_daily_limit) or (k3dm_embedding_requests_today{result="sent"} * 0 - 1)`, with a Grafana value mapping `-1 -> "limit not set"` (leaving `noValue` unset / `"No data"`).

2. **`BLOCKER` — After midnight Pacific, hub sleep or a stopped Hermes shows yesterday's counts with a green age tile (Q3)**
   - **Location:** `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
   - **What goes wrong:** `_push_embedding_usage` pushes `k3dm_embedding_day_start_timestamp_seconds` (midnight Pacific), but no dashboard panel reads it. If the hub sleeps at 23:55 Pacific (or `today()` returns `None` after 23:55), Pushgateway retains yesterday's `k3dm_embedding_requests_today` and `k3dm_embedding_cache_hits_today`. At 00:30 Pacific the next day, "Gemini requests today (this Mac)" still displays yesterday's total, "Day limit used" still shows yesterday's percentage, and "Age of these numbers" (`time() - k3dm_embedding_usage_read_timestamp_seconds`) is 35 minutes — **green** (yellow starts at 1 hour).
   - **Smallest repair:** Gate the "today" stat queries on the pushed day start — e.g. `k3dm_embedding_requests_today{result="sent"} and ignoring(result) ((time() - k3dm_embedding_day_start_timestamp_seconds) < 90000)` (25 h to cover fall-back DST; or `< 86400` if exact-day suppression is preferred) — or explicitly title the panels `(last published)` and show the date from `k3dm_embedding_day_start_timestamp_seconds`.

3. **`BLOCKER` — Existing `vectordb_rules.bats:124` hardcodes Ingestion panel IDs and requires `instant: true` on stat panels (Q4, Q5)**
   - **Location:** `vectordb_rules.bats`, `grafana-dashboard-vectordb.yaml`, `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
   - **What goes wrong:** `vectordb_rules.bats:124` asserts `assert {p["id"] for p in below} == {11, 12, 16, 13, 15}` for all panels below row `"Ingestion"`. Adding 5 new panels from `y = 48` breaks that test immediately, contradicting Contract readers (`:48`, "its rules must still hold"). Furthermore, `vectordb_rules.bats:126-127` requires `target.get("instant") is True` for every stat panel below `"Ingestion"` (needed because the dashboard default range is `now-30d` at `grafana-dashboard-vectordb.yaml:21`), which Change 5 omits.
   - **Smallest repair:** Require `"instant": true, "range": false` on all 4 new stat panels in Change 5, specify their panel IDs, and state that `vectordb_rules.bats:124` (and its test name) must be updated to include the 5 new IDs while keeping the existing-panel hash test (`:259-269`) unchanged.

4. **`MAJOR` — Uncaught exceptions in `_embed_one` count `sent` without any result (Q1)**
   - **Location:** `prior_art.py`, `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
   - **What goes wrong:** `_embed_one` only catches `urllib.error.HTTPError` (`:670`) and `(urllib.error.URLError, TimeoutError, json.JSONDecodeError)` (`:683`). Mid-read disconnects or corrupt responses can raise `http.client.IncompleteRead`, `http.client.HTTPException`, `ConnectionResetError`/`OSError`, or `UnicodeDecodeError` (at `:669`). None of those enter the two `except` blocks, so the function exits with `sent` incremented and no `no_answer` recorded. Also, calling `record("sent")` before `_embed_request(...)` would count a request that failed JSON encoding before being sent.
   - **Smallest repair:** Build `req = _embed_request(...)` before `record("sent")`; catch `Exception` around `urlopen`/read/decode/parse to call `record("no_answer")` and re-raise exceptions not in the existing retryable tuple (preserving existing exception/retry behaviour and still letting `SystemExit`/`KeyboardInterrupt` leave `sent` without a result for Test 2).

5. **`MAJOR` — Requests straddling midnight Pacific split `sent` and result across two days (Q1)**
   - **Location:** `prior_art.py`, `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
   - **What goes wrong:** `_embed_one` uses `timeout=120`. If `record("sent")` runs at 23:59:59 Pacific and the response arrives at 00:00:01 Pacific, calling `record("ok")` with `now=None` writes `sent=1, ok=0` on Day 1 and `sent=0, ok=1` (`ok > sent`) on Day 2.
   - **Smallest repair:** Capture `sent_at = time.time()` once per attempt in `_embed_one` and pass `now=sent_at` to both `record("sent", now=sent_at)` and the outcome `record(..., now=sent_at)`.

6. **`MAJOR` — "No more tries in this process" permanently disables counting in the long-lived webhook server and poisons subsequent pytest tests (Q2, Q4)**
   - **Location:** `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`, `ask_docs.py`
   - **What goes wrong:** `bin/k3dm-webhook` is a long-lived process whose `ask_docs.answer` calls `prior_art.search` -> `embed_batch` -> `_embed_one` (`ask_docs.py:244`). A single transient >2s SQLite lock contention with `index-docs.py` trips "no more tries in this process" and permanently stops counting webhook embedding requests until restart. Likewise, in a single `pytest` process, Test 5 tripping a module-level disabled flag silently disables `record()` for every subsequent test.
   - **Smallest repair:** Key the disabled state by resolved path (or add a retry cooldown such as 5 minutes for long-lived processes) and expose a reset hook called automatically by the `conftest.py` fixture.

7. **`MAJOR` — SQLite lock budget (>2s total), `today()` default 5s timeout, and WAL mode in read-only folders (Q2)**
   - **Location:** `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`, `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
   - **What goes wrong:** (a) Python's `sqlite3.connect(path, timeout=2.0)` sets a 2s `busy_timeout` **per SQL statement**. If `record()` runs `CREATE TABLE IF NOT EXISTS` (or `PRAGMA journal_mode=WAL`) before `INSERT ... ON CONFLICT`, a locked DB can wait 4s+, violating `must_not: "slows by more than 2 seconds in all"`. (b) Change 1 sets no timeout or read-only mode on `today()`: default `sqlite3.connect` waits up to 5s on a locked DB and creates a file if missing; if WAL mode is used, opening in a read-only folder fails when SQLite cannot create `-shm`.
   - **Smallest repair:** Specify rollback journal mode (`DELETE`, not `WAL`), a single short `busy_timeout` (e.g. `1.0`s) with a per-process cumulative wait cap of 2s, and open `today()` only if `path.is_file()` via `uri=True` (`?mode=ro`, `timeout=1.0`).

8. **`MAJOR` — Tests 1–9 leave four `must_not` clauses unverified or weak against planted faults (Q6)**
   - **Location:** `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`, `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
   - **What goes wrong:**
     - `must_not: "a text, a key, a path or an error message is stored or pushed"` has **no test** in Tests 1–9 checking SQLite file contents/bytes or stderr for planted sentinel text, key, path, quota name, or error body.
     - `must_not: "slows by more than 2 seconds in all"` — Test 5 (`:72`) does not assert elapsed time across multiple `embed_batch` calls on a locked DB, so a 5s timeout or per-call 2s stall stays green.
     - `must_not: "a zero is shown for numbers that could not be read"` — Test 8 (`:75`) does not check that dashboard panels omit `or vector(0)` and `noValue: "0"`.
     - `must_not: "a test writes to the real file of the Mac"` — Test 9 (`:76`) only checks the path seen, not that `record("sent")` writes to the temp file rather than a module-import-cached `~/.cache/k3dm/embedding-usage.sqlite`.
   - **Smallest repair:** Add a sentinel-leak test scanning SQLite bytes, stderr, and Pushgateway body; assert elapsed time and 1 stderr line across a multi-text `embed_batch` in Test 5; forbid `vector(0)` / `noValue == "0"` in Test 8; have Test 9 call `record("sent")` and assert the temp file exists while the real default path is untouched.

9. **`MINOR` — Put the `K3DM_EMBED_USAGE` fixture in root `scripts/tests/conftest.py` instead of two subfolders (Q4)**
   - **Location:** `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`, `conftest.py`
   - **What goes wrong:** Adding `K3DM_EMBED_USAGE` only to `scripts/tests/bin/conftest.py` and `scripts/tests/hermes/conftest.py` leaves `scripts/tests/lib/` (and any future test folder) unprotected, even though `scripts/tests/conftest.py` already holds repo-wide autouse isolation fixtures (`_k3dm_isolated_audit_dir`).
   - **Smallest repair:** Place the autouse `K3DM_EMBED_USAGE` fixture in `scripts/tests/conftest.py` and remove the duplicate `scripts/tests/bin/conftest.py` entry from the Files table.

10. **`MINOR` — `cache_hit` recorded before Postgres upsert succeeds, and `prior_art.py` is in `_dispatch_instruction_files` (Q1, Q4)**
    - **Location:** `index-docs.py`, `k3dm-codex-dispatch`, `v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
    - **What goes wrong:** (a) Placing `record("cache_hit", len(cached))` at `from_cache += len(cached)` (`index-docs.py:209`) runs before `run_sql(_upsert_script(rows))` (`:216`); if Postgres upsert fails, the next run re-reads and double-counts those cache hits. (b) `scripts/lib/hermes/prior_art.py` is guarded by `_dispatch_instruction_files` (`k3dm-codex-dispatch:1029`), which is not listed in Contract readers and will require `--allow-instruction-files` at land time.
    - **Smallest repair:** Record `cache_hit` after `run_sql(_upsert_script(rows))` succeeds (`index-docs.py:216`), and note `bin/k3dm-codex-dispatch:1029` under Contract readers.

Files changed: none (read-only review).

VERDICT: READY WITH FIXES
