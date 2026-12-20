# Review brief — remote promote 3a rev 3 (re-review): cloud promote request, `evaluate` op and Slack card (blind, read-only)

**Status:** READY — 2026-12-15 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`) only (Fable paused for quota), blind. Do not read another review's output, `docs/assets/`,
`docs/reviews/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15; this review only — the specs' own intents are asked separately)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks, before anything is built, that a cloud session asking for a hub promote can never
move the hub, approve its own request, lock the operator out, or read the secret parts of an approval.

## What to review

This is rev 3. Q3a (one limit for all cloud sessions), Q3b (1800 s) and Q6r (private `STATE_DIR/promote-watch.json`) are now ANSWERED. Check first that every rev 2 finding listed in each spec's "## Reviews (2026-12-15)" section is really fixed in the text, then answer the questions below against rev 3.

The parent `docs/plans/v1.51.0-remote-promote-3a-cloud-request-card.md` and its two children
`docs/plans/v1.51.0-remote-promote-3a-child-a-evaluate-op.md` and `docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md`,
against the code on `k3d-manager-v1.51.0`. Answer:

1. **Can a cloud session move `deploy/hub`?** Trace every path from a file a cloud session can write on the `cloud-requests`
   branch to `Mover.move`, `git push` or `bin/k3dm-hub-deploy`. Can `evaluate` (child a) write a ref, a tag, a record or push?
   Does the `_policy` extraction change any refusal of `move`?
2. **Can a cloud session approve, deny or cancel without the operator?** Is any of `approve`, `deny`, `promote`, `cancel` or
   `status` reachable from bridge code? Can a cloud request choose the branch, channel, requester or client op?
3. **Can a cloud session read the nonce or the check value?** Check every place the bridge writes: responses, `.pending.json`,
   the outbox, the claim file, `STATE_DIR/promote-watch.json`, logs, exceptions, the commit messages. Is R3a-5 (the nonce in
   `_spawn_capture_text`'s temporary file) stated honestly?
4. **Can cloud sessions starve the operator?** With the engine's single pending slot (`scripts/lib/hub_approval.py:346-349`)
   and the bridge limit of child b section 3, how much of the time can cloud requests hold the slot for each interval offered in
   parent Q3b? Is "one limit across all cloud sessions" (Q3a) the only sound reading given the request format
   (`bin/k3dm-cloud-bridge:46-48`, `bin/k3dm-cloud-request:121-127`)? Is the limit counted before `evaluate`, and does it
   fail closed?
5. **Can `evaluate` stall the root daemon or the bridge?** The daemon is serial (`scripts/libexec/k3dm-promote-daemon.py:309-350`).
   Is a 10 s deadline enough for the mirror fetch and the check-run walk, and what does an operator's `approve` that arrives
   during an `evaluate` see? Is the bridge's 25 s + 20 s worst case acceptable under Q7?
6. **Untrusted text.** Commit subjects reach the daemon reply, the client, the bridge and Slack. Are the checks in child a
   section 3 and the escaping in child b section 5 enough (control characters, `<!channel>`, links, length)?
7. **Restart and failure paths.** A bridge restart between `request` and the card, between the card and the pending notice,
   and during a final: can any leave a double card, a second record, a false `promoted`, or an orphan the operator cannot see?
8. **Buildable from the specs alone?** Name anything a worker must guess (the private file format, the poll order, where the
   handler sits in `process_tick`, the client reply checks). Do the cited line numbers match the code?
9. **Tests.** Which `must_not` (child a A-N1..A-N5, child b B-N1..B-N6) has no named test that goes red on today's code or a
   named mutant? Do the two existing tests listed as changing in child b, and the one in child a, really need to change, and is
   any other existing test broken (grep `ACTION_ALLOWLIST`, `OPS`, `KEYS`, `_pending_approval`, `APPROVAL_ID_RE`)?
10. **Intents.** Are A-E1, A-E2, B-E1 and E-P1 honest about what each piece of evidence shows? Comment on parent Q6r (a private
    watch file instead of the public ledger).

Report only findings that make a spec wrong, unsafe or not buildable, each with file:line and a way to show it.

## Files

- `docs/plans/v1.51.0-remote-promote-3a-cloud-request-card.md`
- `docs/plans/v1.51.0-remote-promote-3a-child-a-evaluate-op.md`
- `docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md`
- Code: `scripts/lib/promote_mover.py`, `scripts/libexec/k3dm-promote-daemon.py`, `bin/k3dm-promote-client`,
  `scripts/lib/hub_approval.py`, `bin/k3dm-cloud-bridge`, `bin/k3dm-cloud-request`, `scripts/lib/webhook/cloud_actions.py`,
  `scripts/lib/webhook/cloud_approval.py`, `scripts/lib/hermes/slack.py`, `workers/slack-relay/index.js`,
  `docs/howto/promote-authority.md`, and the tests under `scripts/tests/bin/` that these name.

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters, the hub, or the real socket
`/var/run/k3dm-promote/sock`. Never print an environment. One test command at a time, started with `nice -n 15`.

## Output

A verdict: READY / READY WITH FIXES / NOT READY. Findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete
fix. Say what you checked and found fine.
