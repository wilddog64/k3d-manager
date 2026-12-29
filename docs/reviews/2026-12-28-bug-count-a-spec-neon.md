# Neon on the spec "Bug-count questions, part A", rev 1

2026-12-28, blind, `gemini-4-neon-medium`, `fb9f55e1`. Links taken out. All nine points are worked into rev 2.

Files changed: none (read-only review).

Callers check: `git grep` confirms no production caller of `bug_count.match()` (`scripts/lib/webhook/ask_docs.py:249`, `scripts/lib/webhook/agent.py:960`) or `ask_docs.answer()` (`bin/k3dm-webhook:2713`) is missing from Contract readers.

1. **BLOCKER** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:33-35,47,67` vs `scripts/tests/bin/test_bug_count.py:18`: Spec contradicts itself on open+fixed existing test.
   - **What goes wrong:** Change 3 (`:47`) sets `state = None` when both an open word and a fixed word appear, which changes `test_bug_count.py:18` (`"how many bugs are open and how many are fixed in the v1.42.0"`) from `("v1.42.0", None, "open")` to `("v1.42.0", None, None)`. Yet Facts (`:33-34`) and Tests item 3 (`:67`) state that only two existing test strings change and both become `None`. An implementer cannot satisfy both Change 3 and Tests item 3.
   - **Smallest repair:** List `test_bug_count.py:18` in Facts (`:33-34`) and Tests item 3 (`:67`) as changing from `state="open"` to `state=None`.

2. **BLOCKER** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:51-55,82`, `scripts/tests/bin/test_ask_docs.py:134-143`: Fixed line fires on questions that ask for no number (and on non-bug priority counts), violating `must_not` #3.
   - **What goes wrong:** Change 5 triggers the fixed line whenever `match()` is `None` and the question contains any count word (`how many`, `count`, `number of`, `tally`, etc.) plus `bug(s)` or `P0`-`P3` (with no word boundaries specified). Non-number questions about the repo's own bug-count/tally code — e.g. `"why did the bug count mismatch in v1.51.0?"`, `"how does bug-tally.py work for P1 bugs?"`, `"what is the retry count for this bug?"` — get the fixed line. Non-bug counts with a priority — including existing test `"how many P1 open pods for v1.43.5"` (`test_ask_docs.py:138`) — also get it. Without word boundaries, substrings like `account` or `debug` also trigger.
   - **Smallest repair:** Require ASCII-alphanumeric boundaries on English trigger terms; only treat `count`/`tally` as count-intent when used as a count request (not as noun phrases like `bug count`/`bug-tally` inside `why`/`how does`/`what is` questions), and require `bug(s)` (not `P0`-`P3` paired with another noun like `pods`) for the fallback notice.

3. **BLOCKER** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:51-55`, `scripts/lib/webhook/ask_docs.py:217-241,263-328`: Fixed-line wiring across the 7 post-`match()` returns of `ask_docs.answer()` is unspecified.
   - **What goes wrong:** After `bug_count.match()` returns `None`, `ask_docs.answer()` returns in 7 places: retrieval exception (`:263`), no excerpts (`:275`), `summarise=False` (`:280`), model exception (`:298`), empty model (`:311`), `"AI analysis unavailable"` (`:321`), and normal summary (`:328`). Prepending the fixed line *after* `_reply()` converts `AskDocsResult` into a plain `str` (dropping `.status` and `.metadata` used by `bin/k3dm-webhook:2715-2725`) and can exceed `MAX_REPLY_CHARS` (3000). Prepending only at `:328` misses `summarise=False`, `not excerpts`, retrieval errors, and all 3 model-failure paths.
   - **Smallest repair:** Specify that the fixed line is passed into `_reply()` (prepended to `prose` before `_reply()`'s `MAX_REPLY_CHARS` truncation) on every post-`match()` return path — or explicitly name which of the 7 returns include it (at least `:280`, `:298`, `:311`, `:321`, `:328`, and whether `:263`/`:275` do).

4. **MAJOR** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:42-43,109`: Fixed word set includes topic/grouping words (`codex`, `claude`, `gemini`, `per`, `docs`, `doc`, `branch`) that change what is counted.
   - **What goes wrong:** Violates "What NOT to do" (`:109`). Exact questions and wrong results:
     - `"how many codex bugs in v1.51.0"` -> `CountQuery('v1.51.0', None, None)` (all bugs in v1.51.0, not codex bugs; same for `claude`, `gemini`, `docs`).
     - `"how many bugs per priority in v1.51.0"` -> `CountQuery('v1.51.0', None, None)` (total/open/fixed only, no per-priority breakdown).
   - **Smallest repair:** Remove `codex`, `claude`, `gemini` from the general fixed set and strip them only as a leading agent prefix (preserving `test_bug_count.py:19`); remove `per` (and `docs`/`doc` unless paired as `bug docs`).

5. **MAJOR** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:47`, `scripts/lib/webhook/bug_count.py:21-22,57-63,124`: `"last N releases"` beside `"this release"`, two different `"last N releases"`, and `"last 0 releases"` still return wrong counts.
   - **What goes wrong:** Change 3 only forbids two different versions or a version beside `last N`/`this release`.
     - `"how many bugs in this release and last 2 releases"` -> both phrases are stripped, `and` is in the fixed set -> `CountQuery('last:2', None, None)`.
     - `"how many bugs in last 2 releases and past 3 releases"` -> both stripped -> `CountQuery('last:2', None, None)`.
     - `"how many bugs in last 0 releases"` -> `_LAST_N_RE` matches `0` (`last:0`), and `_select()` (`bug_count.py:124`) clamps `max(1, 0)` to 1 release.
   - **Smallest repair:** In Change 3, require at most one distinct release specifier across versions, `last N`, and `this/current/latest release`, and reject `N == 0` in `_LAST_N_RE`.

6. **MAJOR** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:40-41,44-45,48`, `scripts/lib/webhook/bug_count.py:24,72-96`: Punctuation stripping lets negated/operator queries and suffixed versions return wrong counts in both count and list ways.
   - **What goes wrong:**
     - **List way (`_match_list_query`, Change 4):** `_LIST_WORD_RE` (`:24`) drops all ASCII punctuation, and Change 4 only rejects non-ASCII characters. `"list bugs in v1.51.0 !fixed"` and `"list bugs in v1.51.0 != fixed"` return `CountQuery('v1.51.0', None, 'closed')`; `"list bugs > P1 in v1.51.0"` returns `CountQuery('v1.51.0', 'P1', None)`; `"list bugs in v1.51.0-open"` returns `CountQuery('v1.51.0', None, 'open')`.
     - **Count way (Changes 1–2):** `-` is a split character and boundaries only forbid ASCII letters/digits, so `"how many -fixed bugs in v1.51.0"` strips `fixed` and splits away `-` -> `CountQuery('v1.51.0', None, 'closed')`. Likewise, `"how many bugs in v1.51.0-release"`, `"how many bugs in v1.51.0-p1"`, and `"how many bugs in 1.51.0.open"` strip `v1.51.0` and accept the suffix as a valid token instead of `None`.
   - **Smallest repair:** Forbid `.` and `-` adjacent to version matches (`(?<!`A-Za-z0-9.-`)v?(\d+\.\d+\.\d+)(?!`A-Za-z0-9.-`)`); forbid `-` immediately before state/priority tokens; in `_match_list_query`, reject any character outside ``A-Za-z0-9``, whitespace, and Change 1's allowed punctuation (not only non-ASCII).

7. **MAJOR** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:40-43`, `scripts/lib/webhook/bug_count.py:26`: Ordinary count questions that work today are lost, including `"what's"` despite `whats` being in the fixed set.
   - **What goes wrong:** Splitting at `'` turns `"what's the number of bugs in v1.51.0?"` into `what` + `s`, and `s` is not in the fixed set -> `None`. Ordinary phrasing that works today (and in `_LIST_WORDS` at `bug_count.py:26`) also becomes `None`: `"can you count the bugs in v1.51.0?"`, `"could you tell me how many P1 bugs in v1.51.0?"`, `"how many bugs are still open in v1.51.0?"`, `"how many bugs in version v1.51.0?"`.
   - **Smallest repair:** Strip/normalize `'s` in `what's`/`there's` before splitting on `'`, and add `can`, `could`, `you`, `us`, `give`, `still`, `version` to the fixed set (or explicitly document them as excluded).

8. **MAJOR** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:65-72,79-89`: Several `must_not` cases can stay green with the fault still in the code.
   - **What goes wrong:**
     - **Version + `last N`/`this release`:** The only tested case (`"how many bugs in v1.40.0, not the last two releases"`) already returns `None` because of `"not"`, so missing the Change 3 conflict check stays green.
     - **Four-part/suffixed versions:** `v1.51.0.1` is in Change 2 but has no test; `v1.51.0-rc1` already returns `None` because `rc1` is not in the fixed set, so a version regex without suffix/dot rejection stays green.
     - **`must_not` #3 (fixed line on non-count questions):** Test 4's only non-count control is `"what is the oldest vault bug"` (no count word, no `P0`-`P3`), which cannot catch false positives like `"why did the bug count mismatch?"` or `"how many P1 open pods for v1.43.5"`. It is also already green pre-fix, contradicting `BQ-E1` (`:87`: `"each must_not red on the code before"`).
     - **Failing-model & length-limit checks in Test 4:** Test 4 does not require these checks to run on a failed count question (or cover `summarise=False` / `not excerpts` / retrieval failure), so a broken post-`_reply()` wrapper can stay green.
   - **Smallest repair:** Add tests for `"how many bugs in v1.51.0 and last 2 releases"`, `"how many bugs in v1.51.0 in this release"`, `"how many bugs in v1.51.0.1"`, `"how many bugs in v1.51.0-release"`, and Test 4 controls `"why did the bug count mismatch in v1.51.0?"` and `"how many P1 open pods for v1.43.5"`; require Test 4's failing-model, length-limit, and `summarise=False` cases to use a failed count question; note in `BQ-E1` that `must_not` #3 is verified post-fix (the fixed line does not exist pre-fix).

9. **MINOR** — `docs/plans/v1.52.0-bug-count-query-translation-a-every-word.md:38-47`, `scripts/lib/webhook/bug_count.py:15,29-34,99-111`: `_is_omitted_noun_bug_count()` diverges from Changes 1–3.
   - **What goes wrong:** `_is_omitted_noun_bug_count()` keeps its own `_OMITTED_NOUN_WORDS` (missing fixed-set words like `were`, `total`, `at`, `branch`, `please`, `now`), requires `_COUNT_PREFIX_RE` at string start, rejects repeated identical states (`len(states) != 1`, vs Change 3's "The same one twice is one"), uses `\b` in `_VERSION_TOKEN_RE`, and allows arbitrary `token.isdigit()` (accepting `.1` in `1.51.0.1` internally and relying solely on Change 1's post-check to reject it).
   - **Smallest repair:** State explicitly in Change 1/2 that `_is_omitted_noun_bug_count()` remains a stricter gate before Change 1's post-check, and reuse the new version regex/boundary in `_VERSION_TOKEN_RE` so the two paths do not drift.

VERDICT: NOT READY
