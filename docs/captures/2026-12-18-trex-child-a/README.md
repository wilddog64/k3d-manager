artifact: dd17c4c106177378d0a5160f83e523ec0d7b14b5 (bin/k3dm-question, bin/k3dm-trex-source)
environment: m4, operator account, 2026-12-18 17:53 PST
command: bin/k3dm-question add (twice), bin/k3dm-trex-source, close, bin/k3dm-trex-source, close, bin/k3dm-trex-source
rc: 0
---

# t-rex child A (dd17c4c1): verification by Claude on m4, 2026-12-18

## TA-E1, offline: full run, pre-fix, mutants M-a..M-i, control

```
== full
...................................                                      [100%]
35 passed in 14.73s
== pre-fix
_______________________ test_one_failed_half_still_emits _______________________
tmp_path = PosixPath('/private/tmp/pytest-of-cliang/pytest-280/test_one_failed_half_still_emi0')
    def test_one_failed_half_still_emits(tmp_path):
E        +  where False = any(<generator object test_one_failed_half_still_emits.<locals>.<genexpr> at 0x1064cf2a0>)
FAILED scripts/tests/bin/test_chat_questions.py::test_add_list_close_round_trip
FAILED scripts/tests/bin/test_chat_questions.py::test_same_question_keeps_id_and_since
FAILED scripts/tests/bin/test_chat_questions.py::test_text_is_cleaned_and_scrubbed
FAILED scripts/tests/bin/test_chat_questions.py::test_rejects_bad_input - Fil...
FAILED scripts/tests/bin/test_chat_questions.py::test_damaged_store_is_never_overwritten
FAILED scripts/tests/bin/test_chat_questions.py::test_modes_and_lock - Module...
FAILED scripts/tests/bin/test_waiting_queue.py::test_questions_rows_and_offline
FAILED scripts/tests/bin/test_waiting_queue.py::test_cli_modes_write_only_ci_red_state_and_red_success_is_positive_control
FAILED scripts/tests/bin/test_waiting_queue.py::test_cli_n6_escapes_error_titles_checks_and_slack_message
FAILED scripts/tests/bin/test_trex_source.py::test_one_failed_half_still_emits
FAILED scripts/tests/bin/test_trex_source.py::test_trex_source_validates_and_isolates
FAILED scripts/tests/bin/test_trex_source.py::test_waiting_ids_do_not_move - ...
FAILED scripts/tests/bin/test_trex_source.py::test_projects_filled - KeyError...
FAILED scripts/tests/bin/test_trex_source.py::test_finished_build_shows_once
FAILED scripts/tests/bin/test_trex_source.py::test_ci_run_states - StopIteration
FAILED scripts/tests/bin/test_trex_source.py::test_question_item_shape - Stop...
FAILED scripts/tests/bin/test_trex_source.py::test_duplicate_ids_and_cap - As...
17 failed, 18 passed in 1.12s
M-a test_text_is_cleaned: 1 failed, 34 deselected in 0.25s
M-b test_damaged_store: 1 failed, 34 deselected in 0.12s
M-c test_modes_and_lock: 1 failed, 34 deselected in 1.16s
M-d test_waiting_ids_do_not_move: 1 failed, 34 deselected in 0.16s
M-e test_duplicate_ids_and_cap: 1 failed, 34 deselected in 0.11s
M-f test_duplicate_ids_and_cap: 1 failed, 34 deselected in 0.11s
M-g test_finished_build_shows_once: 1 failed, 34 deselected in 0.21s
M-h test_ci_run_states: 1 failed, 34 deselected in 0.22s
M-i test_collect_render_has_three: 1 failed, 34 deselected in 0.07s
== control
35 passed in 14.64s
 M bin/k3dm-trex-source
 M docs/howto/operator-waiting-queue.md
 M scripts/lib/waiting_queue.py
 M scripts/tests/bin/test_trex_source.py
 M scripts/tests/bin/test_waiting_queue.py
?? bin/k3dm-question
?? scripts/lib/chat_questions.py
?? scripts/tests/bin/test_chat_questions.py
```

## TA-E2, live: PASS

Two real open questions added, then closed in turn. Not exercised live: a finished build that waits to land (none was open); that case is in TA-E1 only.

```
A=a2f0eb28c3e3 B=1e321b5b1082
== 1 both open
11 items, unique: True
   ci/k3d-manager-v1.51.0 | working | k3d-manager | CI on k3d-manager-v1.51.0
   waiting/question/a2f0eb28c3e3 | blocked | t-rex | How should t-rex alert you?
   waiting/question/1e321b5b1082 | blocked | t-rex | Is it fine that the page is gone while m4 is asleep?
   papercut/0089f65af68c | blocked | None | Paper cut repeated: git commit other-failure
   papercut/70df89891944 | blocked | None | Paper cut repeated: git commit pre-commit-refusal
   papercut/152410003ecc | blocked | None | Paper cut repeated: git commit refused-by-tool
   papercut/99d27efa6870 | blocked | None | Paper cut repeated: k3dm-codex-dispatch start refused-by-tool
   papercut/bd22744d17c1 | blocked | None | Paper cut repeated: k3dm-codex-dispatch start refused-by-tool
   papercut/weekly | idle | None | Paper cuts this week: 140, phone notes: 0
== 2 B closed
10 items, unique: True
   ci/k3d-manager-v1.51.0 | working | k3d-manager | CI on k3d-manager-v1.51.0
   waiting/question/a2f0eb28c3e3 | blocked | t-rex | How should t-rex alert you?
   papercut/0089f65af68c | blocked | None | Paper cut repeated: git commit other-failure
   papercut/70df89891944 | blocked | None | Paper cut repeated: git commit pre-commit-refusal
   papercut/152410003ecc | blocked | None | Paper cut repeated: git commit refused-by-tool
   papercut/99d27efa6870 | blocked | None | Paper cut repeated: k3dm-codex-dispatch start refused-by-tool
   papercut/bd22744d17c1 | blocked | None | Paper cut repeated: k3dm-codex-dispatch start refused-by-tool
   papercut/weekly | idle | None | Paper cuts this week: 140, phone notes: 0
== 3 A closed
9 items, unique: True
   ci/k3d-manager-v1.51.0 | working | k3d-manager | CI on k3d-manager-v1.51.0
   papercut/0089f65af68c | blocked | None | Paper cut repeated: git commit other-failure
   papercut/70df89891944 | blocked | None | Paper cut repeated: git commit pre-commit-refusal
   papercut/152410003ecc | blocked | None | Paper cut repeated: git commit refused-by-tool
   papercut/99d27efa6870 | blocked | None | Paper cut repeated: k3dm-codex-dispatch start refused-by-tool
   papercut/bd22744d17c1 | blocked | None | Paper cut repeated: k3dm-codex-dispatch start refused-by-tool
   papercut/weekly | idle | None | Paper cuts this week: 140, phone notes: 0
total 8
-rw------- 1 cliang staff 55 Dec  3 16:52 ci-red.json
-rw------- 1 cliang staff 26 Dec 18 17:53 questions.json
-rw------- 1 cliang staff  0 Dec 18 17:53 questions.lock
      1 "offline_tested"

```
