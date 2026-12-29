# Brief: review part D (code) of the review service

**Status:** review brief, 2026-12-27
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file, start no program of the service, make no network request, read no Keychain item

**Where the code is:** it is not on the branch yet. Read every file named here below
`~/.local/share/k3d-manager/worktrees/v1.52.0/fable-review-d-service-luna/`, not in your own folder; only this brief and the plan are in both.
If you cannot read that folder, say so and stop.

The service sends private code to an API with a key that costs money, without a person beside it. Read
`docs/plans/v1.52.0-fable-review-on-api-credit-d-service.md` (rev 3) first, then `scripts/lib/fable_review/service.py`,
`bin/k3dm-fable-review` and `scripts/tests/bin/test_fable_review_service.py`. One agent wrote the code and the tests,
so look for what they both miss:

1. Take each write, rename and process start in `service.py` and end the service hard just before and just after it. Is an order lost, run twice, counted twice or free? Does a child live on, or a copy of the code stay?
2. Can the service pay again and again (check or review), or stop for ever without a word in `status`?
3. Can a review start in a pause, above the limit of the day, with an open wall, or beside another review?
4. Can the key, the text of a private file or the name of a repository reach the log, an outcome file or a result it does not belong to?
5. Can the service end a process that is not its own, or delete something outside `copies/<number>/`?
6. Does the LaunchAgent with `QueueDirectories` start again and again in any state of the folders?
7. Which rule of the plan has no test that would turn red?

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

| File | Change |
|---|---|
| `scripts/lib/fable_review/`, `bin/k3dm-fable-review`, `scripts/tests/bin/test_fable_review_service.py` | read only |
