# Review brief: release v1.52.0, part 1 of 2 (webhook, counts, paid reviews)

**Status:** READY for review, 2026-12-29
**Intent approved:** standing approval, 2026-12-29
**Intent approval words:** the four points hold: a review only reads; no live system; no choice about access or loss; a repository document. GitHub took no Copilot request for pull request 179
**Role:** blind, read-only review of a code change. Change no file. Run no whole test suite, no Docker command, no kubectl and no ssh. Small runs of `jq`, `sh`, `python3 -I` or one test in a temporary folder are fine.

The change is `git diff origin/main...HEAD` for the paths below. Several authors wrote it, and the same people wrote the tests. Trust neither.
Part 2 of the review reads the rest; do not spend time there.

Look in this order. Each finding has file and line, what goes wrong, a concrete example that you followed in the code, and blocking or not:

1. **Webhook.** `bin/k3dm-webhook`, `scripts/lib/webhook/`, `bin/k3dm-hermes`: can text from Slack or an alert reach a command, a file outside its place or a query that it should not? Does a command that runs out of time leave a child, a lock or a file behind, or report success? Can a second start or `--help` disturb the running service?
2. **Bug counts.** `scripts/lib/webhook/bug_count.py`, `scripts/lib/webhook/ask_docs.py`: a wrong number shown as a sure one, a filter that is dropped without a word, an answer of the model that passes the check but means something else.
3. **Reviews on the API credit.** `bin/k3dm-fable-review`, `scripts/lib/fable_review/`, its LaunchAgent template: can the limit for a review or a day be passed (restart, midnight, clock change, two orders, a crash after the call and before the record)? Can the reviewed code get tools, network, the key or files outside its copy? Can an order be lost or paid twice?
4. **Digest and embedding count.** `scripts/decision-digest.py`, `scripts/lib/decision_digest.py`, `scripts/lib/hermes/embed_usage.py`, `scripts/lib/hermes/prior_art.py`, `scripts/index-docs.py`, `bin/k3dm-vectordb-metrics`: can counting break or slow the work that it counts?

A finding without an example that you followed is a question; put it under "Questions". Do not repeat a secret value in your answer.
End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `CHANGELOG.md` (read only)
