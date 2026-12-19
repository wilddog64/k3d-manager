# Neon's blind review of t-rex page child B3 (rev 1), 2026-12-19

**Run:** `review-trex-page-b3-neon` (`gemini-4-neon-medium`, read only). Claude's decision: all eight findings accepted, folded into rev 2.

**Verdict:** READY WITH FIXES

### Findings

1. **[Blocking]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:45`, `:74` (`scripts/lib/chat_questions.py:25-39`) — Running `clean(…, 60)` before the model regex strips `\u202e` and truncates 5,000 chars to 60, leaking the canary instead of returning `"other"`.
   - `chat_questions.clean(text, 60)` strips Unicode `Cf` characters (including RLM `\u202e`) and slices `value[:60]`. On a model name such as `"canary\u202e" + "a" * 5000`, `clean()` produces a 60-char `[A-Za-z0-9._\[\]-]+` string that passes the regex and leaks the canary into output (failing Test 4 and N1).
   - **Fix:** Validate the raw string directly (`isinstance(raw, str) and 1 <= len(raw) <= 60 and re.fullmatch(r"[A-Za-z0-9._\[\]-]+", raw) and clean(raw, 60) == raw`); anything else becomes `"other"`.

2. **[Blocking]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:52` (`bin/k3dm-codex-dispatch:1280-1282`, `:1978-1980`) — `resume` events do not write top-level `model`, and both `start` and `resume` write `"unknown"` in `worker_identity.model` when no model was passed.
   - `start` writes `.model` (string or `null`) and `.worker_identity.model` (`"unknown"` when omitted). `resume` (`:1980`) writes only `.worker_identity.model` (never top-level `.model`), setting it to `"unknown"` when empty (`:1978`). Reading only `event.get("model")` misses every `resume --model ...`; reading `worker_identity.model` without filtering `"unknown"` overwrites a valid `start`/`codex_usage` model with `"unknown"`.
   - **Fix:** Specify reading `event.get("model")` or `(event.get("worker_identity") or {}).get("model")` on `start`/`resume`, ignoring `None`, `""`, and `"unknown"`, before falling back to `codex_usage.model` and then `null`. Add a `resume` model-change and `"unknown"`-fallback case to Test 6 or 8.

3. **[Blocking]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:54` (`bin/k3dm-codex-dispatch:366-369`, `:463-466`, `:910-934`, `:1900-1901`) — The worker `state` rule misclassifies exited-without-usage rounds as `running` (or `ok` with partial counts) and breaks on out-of-order `usage-backfill`.
   - `_dispatch_worker` writes `codex_exit`/`agent_exit` before `codex_usage`/`agent_usage`, and usage is optional (skipped on `_dispatch_codex_usage` failure or empty agy usage). If round 1 had usage and round 2 ended (`codex_exit`/`agent_exit`) without usage, `resume` is later in the file than round 1's usage, so the current rule reports `running` forever; gating `running` on not-exited alone falls through to `ok` with round 1's partial totals (violating N2). Also, `_dispatch_usage_backfill` (`:923`) appends `codex_usage` at the end of `ledger.jsonl`, which can land after a live `resume` and turn a running dispatch into `ok`.
   - **Fix:** Determine `running` from the newest lifecycle event (`start`/`resume` vs `codex_exit`/`agent_exit`/`land`/`abandon`/`close`, matching `bin/k3dm-codex-dispatch:1900` and `scripts/lib/trex_projects.py:310`). If the latest round ended (`codex_exit`/`agent_exit`) without a usage event for that round (Codex: no `codex_usage` after the latest `start`/`resume`; agy: no `agent_usage` with matching `run`), emit `state: "no_data"` with `null` counts instead of partial totals as `ok`. Add a round-2-ended-without-usage case to Test 8.

4. **[Blocking]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:71`, `:75`, `:87` — Mutants `B3-f` and the Claude half of `B3-i` can pass their named tests as written.
   - `B3-f` (`old` before `reset`, Test 5): Test 5 does not require a case that is *both* `age > 600` and `resets_ts <= now`; if `reset` is tested with a fresh file and `old` with a future `resets_ts`, swapping `old` before `reset` passes Test 5.
   - `B3-i` (cached input counted, Tests 1 and 6): Test 1 does not mention `cache_read_input_tokens` or `cache_creation_input_tokens`, so counting `cache_read_input_tokens` (or omitting `cache_creation_input_tokens`) for the coordinator can pass Test 1.
   - **Fix:** Require Test 5 to include a case with `age > 600` AND `resets_ts <= now` (expecting `state: "reset"`, `used: null`). Require Test 1 to include non-zero `cache_creation_input_tokens` (counted) and `cache_read_input_tokens` (not counted).

5. **[Should]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:31`, `:36-42`, `:73` — Coordinator partial-read, optional field, and dedup ambiguities.
   - (a) An `OSError` reading a project subfolder or a today-modified `.jsonl` file inside a readable `sessions` folder must return `state: "no_data"`, not silently skip the file and emit a partial count as `ok` (N2).
   - (b) Clarify whether `cache_creation_input_tokens` defaults to `0` when absent (invalid only if present and not a non-bool int `>= 0`), while `input_tokens` and `output_tokens` are required.
   - (c) Clarify "highest of each" (`max(input_tokens) + max(cache_creation_input_tokens)` vs `max(new_input)`), how differing `model` values for the same `message.id` are resolved (dedup key must be `message.id` alone so it is never counted twice), sort order (`new_input + output` descending with deterministic tie-break), and whether `since_ts` is `null` or local midnight on `state: "no_data"`.
   - (d) Require checking `<sessions>/<project>` with `follow_symlinks=False` and opening `.jsonl` files with `O_NOFOLLOW | O_NONBLOCK` + `S_ISREG` so a symlinked project directory or a FIFO `.jsonl` cannot be followed or hang.

6. **[Should]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:47`, `:52-55` — Worker 14-day window and numeric validation ambiguities.
   - (a) State that the 14-day window filters *dispatches* by their newest `start`/`resume` timestamp after grouping by `(version, slug)` and resetting on a new `start`, not individual ledger lines (so a dispatch started 15 days ago and resumed today keeps round 1's usage).
   - (b) Explicitly require non-bool int `>= 0` validation on `codex_usage` (`input`, `cached_input`, `output`, with `cached_input <= input` and non-empty string `session`) and `agent_usage` (`run` int `>= 1`, `usage.input_tokens`, `usage.output_tokens`), skipping invalid events as damaged lines.

7. **[Should]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:56-58`, `:66` (`bin/k3dm-trex-source:55`, `:81`, `:115`, `:204`; `scripts/tests/bin/test_trex_source.py:51-53`, `:305`) — Change 5 leaves missing-binary output, concurrency, `cap_id` matching, and exact test impact underspecified.
   - Existing tests that break: `scripts/tests/bin/test_trex_source.py:52` (`test_document_shape`) and `:305` (`test_question_item_shape`), both of which assert exact `BASE_KEYS` on `dispatch/<version>/<slug>` items. `test_trex_source.py` is covered in `## Files`; the copied file lists in `test_trex_source.py:355-366` and `test_trex_projects.py:713` do **not** break because `k3dm-trex-projects` does not import `trex_usage.py`.
   - **Fix:** State in Change 5 that: (a) when `bin/k3dm-trex-usage` does not exist, `usage` is `{"limits": null, "coordinator": []}` and `dispatch/<version>/<slug>` items still receive `tokens: null` (non-dispatch items, including `waiting/dispatch/...`, never get `tokens`); (b) `--offline` is not forwarded to `bin/k3dm-trex-usage`; (c) `max_workers` at `bin/k3dm-trex-source:81` increases by `+ int(usage_path.exists())`; (d) worker tokens match on raw `(version, slug)` before `cap_id()` (`:55`) and ignore `version: null`/`slug: null` error objects.

8. **[Should]** `docs/plans/t-rex-waiting-page-child-b3-usage.md:27-30`, `:71-79` — Untested fault classes and `stderr`/limits-`read_ts` details.
   - State that `read_ts` is `null` when the limits file is missing or rejected (symlink, FIFO, wrong owner, > 256 KB, future mtime > 60 s), and that `bin/k3dm-trex-usage` must catch errors and never print raw paths, file contents, or Python tracebacks to `stderr`.
   - Faults that currently pass all 9 tests: (a) omitting wrong-owner or future-mtime (> 60 s) checks on limits (Test 5); (b) omitting the top-5 cap or descending sort on coordinator models (Test 1 has only 2 models); (c) wrong `since_ts` value (no test asserts `since_ts` equals local midnight); (d) silently skipping an unreadable `.jsonl` file in a readable `sessions` folder (Test 3); (e) adding `tokens: null` to non-dispatch items (Test 9).

### Files changed

None (read-only review).

