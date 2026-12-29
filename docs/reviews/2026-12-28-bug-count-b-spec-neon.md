# Neon on the spec "Bug-count questions, part B" (rev 1)

2026-12-28, blind, `gemini-4-neon-medium`, `a9744443`. Links taken out. Nine of ten points are worked into rev 2. Point 3 (the language rule breaks the answer) was tried on m4 with `zh-TW`: 12 of 12 right, so nothing changes. Point 4 was settled by leaving `/ask <agent>` as it is.

Reviewed [v1.52.0-bug-count-query-translation-b-model-and-sources.md] against [bug_count.py], [ask_docs.py], [agent.py], [test_bug_count.py], and [test_ask_docs.py].

### Findings

1. **BLOCKER (Q1, Q2)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [bug_count.py]
   - **What goes wrong:** Item 4 does not specify token boundaries or normalization for extracting versions and `P0`–`P3`. In Python `re`, CJK characters (`有`, `個`, `的`) are `\w`, so `\b` (used in `_VERSION_TOKEN_RE` at `bug_count.py:12`) extracts **zero** versions and priorities from `"v1.51.0有多少個bug?"` and `"v1.51.0有多少個P2的bug?"`. That causes both a **lost number** (the model's right `"v1.51.0"` is rejected as "not in the question" on the headline example) and a **wrong number** (on `"v1.51.0有多少個P2的bug?"`, a model answer dropping `P2` to `null` is accepted). Unnormalized `"1.51.0"`, `"V1.51.0"`, or `"p2"` also fails raw comparison against `"v1.51.0"` / `"P2"`, while `"v1.51.0-rc1"` or `"v1.51.0.1"` would falsely match `"v1.51.0"` unless `.` and `-` are excluded at boundaries.
   - **Smallest repair:** Specify ASCII boundaries in item 4: `(?<![A-Za-z0-9.-])v?\d+\.\d+\.\d+(?![A-Za-z0-9.-])` (normalized to lowercase `vX.Y.Z`) and `(?<![A-Za-z0-9])P[0-3]` (case-insensitive, normalized to uppercase), and reject questions containing a version token with a `-...` or `.\d` suffix.

2. **BLOCKER (Q1)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [agent.py]
   - **What goes wrong:** Item 4 forbids an invented `version`, but does not forbid an invented `P0`–`P3` priority or `P1` → `P0-P1` widening. For `"v1.51.0有多少個bug?"`, a model answer `{"releases":"v1.51.0","priority":"P1","state":null}` passes `parse_query` and item 4 and returns only P1 bugs; for `"how many P1 bugs are not fixed in v1.51.0?"`, `{"releases":"v1.51.0","priority":"P0-P1","state":"open"}` passes if membership is checked loosely. Additionally, `_sanitize_question` (`agent.py:813`) preserves `\n`, so a question containing `\n===\n` breaks out of the `===` delimiter in item 1.
   - **Smallest repair:** In item 4, require that (a) if `query.priority` is `P0`..`P3`, that exact priority appears in the question, and (b) if any `P0`..`P3` appears in the question, `query.priority` equals it (`"P0-P1"` allowed only when both `P0` and `P1` appear, or neither appears). In `translate()`, collapse newlines to spaces (or reject `===`) before substituting `%s`.

3. **BLOCKER (Q5)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [agent.py], [agent.py]
   - **What goes wrong:** `_call_gemini()` unconditionally prepends `_language_rule(prompt)` (`"Answer in Traditional Chinese ..."` when `config.HERMES_LANGUAGE` is `zh-TW`/`zh-CN`) and `"Answer ONLY from the text below; if it is insufficient, say so briefly."` whenever `_reply_script_rule()` is not in `prompt`. This directly contradicts `translate()`'s `"Reply with the object only, or with null"` and will push the model to reply with Chinese prose instead of JSON/`null`.
   - **Smallest repair:** Add an opt-out parameter on `_call_gemini` (e.g., `structured=True` or skipping `_language_rule` and the prose wrapper for `translate()`), and test with `config.HERMES_LANGUAGE = "zh-TW"`.

4. **BLOCKER (Q5)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [agent.py], [k3dm-webhook]
   - **What goes wrong:** Putting `bug_count.resolve(question, model=_call_gemini)` at `agent.py:960` changes four things in `/ask <agent>`:
     1. **Concurrency limit bypassed:** `agent.py:960` runs **before** `_ask_semaphore.acquire(blocking=False)` (`agent.py:1006`) and before `commands.set_status(job_dir, "running", ...)` (`agent.py:1015`), so unlimited concurrent `/ask` calls can spawn `gemini`/`agy` processes, and a 3rd `/ask` waits up to 180s before seeing `"Two agent asks are already running"`.
     2. **Latency and double-failure:** `_call_gemini` uses `K3DM_AI_TOTAL_BUDGET_S` = 180s (`agent.py:678`). Any `/ask` that triggers `asks_for_number` blocks 6–13s (or 180s on outage) before starting the agent; for `/ask gemini`, a model outage waits 180s in `resolve()` and another 180s at `agent.py:1094` (360s total).
     3. **Job-wrapped `question`:** When `bin/k3dm-webhook:1311-1321` prepends up to 6,000 chars of job output to `question`, `resolve(question)` scans and sends the job log instead of `user_question` (compare `agent.py:1027`).
     4. **Thread follow-ups:** `thread_context` is fetched at `agent.py:937` but not passed to `resolve()`, so a thread follow-up like `"how many high pri bugs are open?"` is intercepted and answered as `"*"` (all releases) instead of reaching the agent with thread context.
   - **Smallest repair:** Keep `match()` as the fast path before `_ask_semaphore`; run `translate()` inside `_ask_semaphore` on `user_question if user_question is not None else question`, only when `not thread_context`, with a short timeout (e.g., 20–30s), and skip the second `_call_gemini` call if the first returned `"AI analysis unavailable"`.

5. **MAJOR (Q2)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [ask_docs.py], [test_bug_count.py]
   - **What goes wrong:** Moving `_unreadable_bug_count_line` unchanged to `asks_for_number()` keeps the `^\s*` anchor at `ask_docs.py:345`. Ordinary questions like `"can you count the urgent bugs in v1.51.0?"`, `"what's the number of high priority bugs in v1.51.0?"`, or `"claude: how many high pri bugs in v1.51.0?"` return `False` and never reach `translate()`, even though `match()` accepts those same prefixes for non-urgent questions (`test_bug_count.py:163-168`).
   - **Smallest repair:** Allow optional leading agent/polite prefixes (`claude:/codex:/gemini:`, `can/could you (please) (tell me)?`, `what(?:'s| is) the`) before `how many|number of|count|tally` in `asks_for_number()`, keeping `"why did the bug count mismatch..."` and `"what is the retry count for this bug?"` `False`.

6. **MAJOR (Q3)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [bug_count.py]
   - **What goes wrong:** `reply()` compares or prints `query.priority` at six sites: `counts_of` (`:281`), `noun` for `query.release == "*"` (`:292`), `noun` per release (`:305`), `open_items` filter (`:312`, which also feeds `deferred_count` at `:314-316`), `unknown_items` filter (`:313`), and `closed_items` filter (`:330`). Item 6 and Test 5 do not cover the duplicated `noun` at `:292` (`release == "*"`) or `unknown` counts / `unknown_paths` (`:313`), so either can stay broken (`"All releases: 3 P0-P1 bug docs."` or dropped `Unknown:` links) with Test 5 green.
   - **Smallest repair:** Add `_priorities(query)` (`("P0", "P1")` for `"P0-P1"`) and `_priority_noun(query)` used at both `:292` and `:305`; sum `total`, `closed`, `open`, and `unknown` in `counts_of`; filter `open_items`, `unknown_items`, and `closed_items` with `in priorities`; add `release == "*"` and `unknown_paths` to Test 5.

7. **MAJOR (Q4)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [bug_count.py], [ask_docs.py]
   - **What goes wrong:**
     1. `_reply()` computes `source_lines` at `ask_docs.py:202` **before** truncating `prose` at `:213-233`. If `answer()` decides `"Sources: the bug docs linked above"` before `_reply()` cuts `prose` and cutting drops the last link, the source line is false.
     2. `bug_count.reply()` only reserves `len("\n\nSources: none")` (`bug_count.py:343`). Even if updated to 36 chars (`\n\nSources: the bug docs linked above`), it does not reserve room for the ~130-char `Counted:` line (item 7), so a long `"model"` reply overflows `available` in `_reply()`, which then chops off the `_Counted from docs/bugs/..._` footer and exact `…and N more fixed.` notices.
     3. Total length stays `<= MAX_REPLY_CHARS` in `_reply()` (`ask_docs.py:210-236`), provided the post-cut check only shortens the source line (from 34 chars to 13 chars) and checks for actual doc links in the final text (not `total > 0`, since `release == "*"` with only fixed bugs emits 0 links at `bug_count.py:327`).
   - **Smallest repair:** Reserve `len("\n\nSources: the bug docs linked above")` plus the `Counted:` line length in `bug_count.reply()`'s budget; in `_reply()`, choose `"Sources: the bug docs linked above"` vs `"Sources: none"` **after** truncation by checking whether a doc link remains in `prose`.

8. **MAJOR (Q5)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [ask_docs.py], [test_ask_docs.py], [test_ask_docs.py]
   - **What goes wrong:** Calling `bug_count.resolve(question, model=model)` in `ask_docs.answer()` before checking `summarise` causes `ask-docs --sources` (`summarise=False`) to invoke the model, violating the `--sources` no-model contract (and shifting `prompts[0]` in `test_ask_docs.py:581-606`).
   - **Smallest repair:** When `not summarise`, run only `bug_count.match(question)` (no model call), or explicitly update the `--sources` contract and tests.

9. **MAJOR (Q6)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md]
   - **What goes wrong:** All three `must_not` requirements can stay green with real faults still present:
     - `must_not` #1: Test 3 omits (a) model inventing a version when the question has none, (b) model dropping `P2` to `null` or `last 2` to `*`, (c) model inventing a priority or widening `P1` to `P0-P1`, and (d) version/priority mismatches on Chinese text (`v1.51.0有多少個P2的bug?`).
     - `must_not` #2: Test 8 (`_run_cluster_ask`) never asserts that stub text/numbers are absent from the reply.
     - `must_not` #3: Test 9 does not require `caplog.at_level(logging.DEBUG)` or test the exception path (`model` raising `RuntimeError("secret stub text")`) and prose-rejection path, so a `LOGGER.debug(...)` or `LOGGER.warning("... %s", exc)` leak stays green.
   - **Smallest repair:** Add those missing cases to Tests 3, 8, and 9, and capture at `logging.DEBUG` in Test 9.

10. **MINOR (Q5)** — [v1.52.0-bug-count-query-translation-b-model-and-sources.md], [v1.52.0-bug-count-query-translation-b-model-and-sources.md]
    - **What goes wrong:** Item 7 defines two different first lines (`Counted: <releases>, <priority>, <state>. ...` and `📊 Counted (the question was read by a model, the numbers come from the bug docs):`) without stating whether `/ask <agent>` includes the `Counted: ...` summary on line 2. Omitting it breaks Acceptance `must` #1 ("and the reply says what was counted") for `/ask <agent>`.
    - **Smallest repair:** State in item 7 that `/ask <agent>` puts `📊 Counted (...)` on line 1 and `Counted: <releases>, <priority>, <state>. ...` on line 2, and assert both in Test 8.

Files changed: none (read-only review).

VERDICT: NOT READY
