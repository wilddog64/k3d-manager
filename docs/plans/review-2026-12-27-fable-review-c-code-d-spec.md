# Brief: review part C (code) and part D (spec) of the review service

**Status:** review brief, 2026-12-27
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file, start no program of the service, make no network request, read no Keychain item

The service sends private code to an API with a key that costs money. Read `docs/plans/v1.52.0-fable-review-on-api-credit.md` (Change 1 to 10) first.

**Part C is code** (`call.py`, `stream.py`, `wall.py` and their tests; spec `docs/plans/v1.52.0-fable-review-on-api-credit-c-call.md`). One agent wrote both the code and the tests, so look for what they both miss:

1. Can `judge` say `passed` although the wall is open? Can `Stream` let a review go on after a wrong `init`?
2. Can `run_child` wait for ever, lose output, end a foreign process, or leave a child or grandchild?
3. Can the key reach the `Outcome`, an exception text or a file?
4. Does a real stream exist that a rule stops by mistake, so that no review ever works? Compare with `scripts/tests/fixtures/claude-print/`.

**Part D is a spec,** not built yet: `docs/plans/v1.52.0-fable-review-on-api-credit-d-service.md`.

5. Walk through a hard kill between each two steps of points 3 and 4. Is an order lost, run twice, counted twice or free? Can the child still run and nobody ends it?
6. Can a pause, a full day or a check that fails make the service pay again and again, or stop it for ever without a word in `status`?
7. Do the functions of parts A, B and C (`record.py`, `state.py`, `orders.py`, `tree_copy.py`) do what part D expects of them? Name the line.
8. Is a rule of the parent missing in part D, or a file in its table? Which test could stay green with the fault in the code?

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, `C` or `D`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

| File | Change |
|---|---|
| `scripts/lib/fable_review/`, `scripts/tests/bin/test_fable_review_call.py`, `docs/plans/v1.52.0-fable-review-on-api-credit-d-service.md` | read only |
