# Review brief — tw-stock-demo v0.0.21 post-close page fix spec (blind, read-only)

**Status:** READY — 2026-12-15 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`) and Fable, each blind. Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "yes. next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the fix takes the TAIEX close only from the exchange's real closing page, never from the 13:30 page that still shows the value from before the closing auction, before anything is built.

## What to review

`docs/bugs/2026-12-14-tw-stock-live-writer-refuses-the-exchange-page-after-close.md` against the code of
`wilddog64/tw-stock-demo` at the head of `v0.0.21` (`stockdemo/index_live.py`, `tests/test_index_live.py`). Answer:

1. Can one worker build it from the spec alone? Name anything that must be guessed (the `until` rule, which call sites
   count as `page` and which as `collector`, where each source's memory is cleared, the fixture format).
2. Can any sequence still store a wrong close: the 13:30:00 page, a page from the day before (the 13:33:00 page is
   still served at 08:59 next morning?), a page read before 09:00, a page whose `z` is `-`, the collector delivering
   ticks after a page fill, midnight?
3. Is `until = seconds - 60` for 13:30:00 correct with the fill rule at `:338-358` and `row_values` at `:392-427`, so
   the row stays `incomplete` and is completed by the 13:33:00 page (test 4)?
4. Do the call-site line numbers in "Separate refusal memory" and "Contract readers" match the code? Is any caller of
   `parse_page`, `log_refusal` or `self.refusal` missing?
5. Does an existing test break that the Files table does not list (grep for `CLOSE`, `13, 30`, `page_body` and
   `refused` in `tests/`)?
6. Which `must_not` (PC-N1..N3) has no named test that goes red on today's code?
7. Are the intents of PC-E1 and PC-E2 honest about what each piece of evidence shows? Comment on the open point (no
   upper bound on the after-close time).

Report only findings that make the spec wrong, unsafe or not buildable, each with file:line and a way to show it.

## Files

- `docs/bugs/2026-12-14-tw-stock-live-writer-refuses-the-exchange-page-after-close.md`

The code is in the sibling checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21` (read with `git -C`).

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Never print an environment. One
test command at a time, started with `nice -n 15`.

## Output

A verdict: READY / READY WITH FIXES / NOT READY. Findings as BLOCKING / SHOULD / NIT with file:line evidence and a
concrete fix. Say what you checked and found fine.
