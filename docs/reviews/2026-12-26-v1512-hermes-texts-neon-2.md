# Neon review: v1.51.2 batch 6b, Hermes texts, rev 2

**Status:** answered in rev 3 of [the plan](../plans/v1.51.2-batch-6b-hermes-texts.md), 2026-12-26

1. **should fix** — [v1.51.2-batch-6b-hermes-texts.md] / [pager.py]: Combined security-alert text has no specified place for `repo`.
   - Problem: Change 2 defines `state["texts"][key]` with only `text`, `up`, `open`, `texted`, `reminded`, and stores one record per alert (`security:<id>`). Change 3 requires sending all untexted security alerts "all in one text with the words of today" (`Hermes security: <n> new critical/high alert(s) in <repo>: <id>, ...`). At 07:00 (or on a retry poll within the same UTC hour, or if GitHub fails at 07:00), `security_events` does not run and `_page(state, texts, relay)` does not receive `repo`. A worker must either invent an undocumented field, hardcode `REPOSITORY` (breaking unit tests that pass `repo="o/r"`), or store a single-alert sentence in `text` and fail to combine multiple untexted alerts.
   - Fix: Specify how `security:<id>` records carry `repo` (for example, `text` holds `repo` or add an optional `repo` field) and state the alert-id order in the combined text (e.g. sorted).

2. **should fix** — [v1.51.2-batch-6b-hermes-texts.md]: `fail_notified` reset and mixed success-then-failure poll are underspecified.
   - Problem: Change 5 does not say that `fail_notified` resets to `False` when `Hermes can send texts again.` is posted; without resetting it, a second 3-poll failure outage later will never post the failure line. In addition, if `fail_notified` is `True` and a poll sends text 1 (succeeds) then text 2 (fails), "a poll where a text was sent and none failed makes it 0" leaves `fail_streak` elevated, while "when a text works again" could be read as posting recovery on text 1 and then immediately re-posting the failure line.
   - Fix: State explicitly that `Hermes can send texts again.` posts and sets `fail_notified = False` only when a poll resets `fail_streak` to `0` (at least one text sent and none failed) while `fail_notified` is `True`.

3. **minor** — [v1.51.2-batch-6b-hermes-texts.md] / [k3dm-hermes]: `now` propagation to stored timestamps and UTC budget day is implicit.
   - Problem: Change 4 specifies passing an aware `now` for the night check, while `bin/k3dm-hermes:487` currently passes `timestamp()[:10]` (wall clock) for the UTC budget day. If a worker records `texted` or `pager_budget["day"]` / `limit_day` from `timestamp()` instead of `now`, clock-injected tests for the 4-hour reminder and next-day budget reset will read wall time.
   - Fix: State in Change 4 that `texted`, the 4-hour reminder age, `pager_budget["day"]`, and `text_health["limit_day"]` all derive from `now` (converted to UTC where a UTC day/timestamp is used).

4. **minor** — [v1.51.2-batch-6b-hermes-texts.md]: Daytime-texted page that closes, reopens, and closes again all at night drops its morning recovery text.
   - Problem: If a page is texted at 22:00, closes at 23:30 (`open=False`), reopens at 02:00 (overwrites the record with `open=True, texted=None`), and closes again at 04:00 (untexted record is deleted), then at 07:00 no recovery text is sent even though the last text on the operator's phone was the 22:00 DOWN text.
   - Fix: Either state that this double-flap overnight case is accepted, or keep a flag from the overwritten pending recovery so closing an untexted reopen before 07:00 still queues the recovery text.

Changed files: none (read-only review).

VERDICT: READY WITH FIXES
