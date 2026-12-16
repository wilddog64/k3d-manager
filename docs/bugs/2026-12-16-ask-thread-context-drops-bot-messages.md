# /ask in a Slack thread cannot see the bot's own messages, so "summarize this thread" finds nothing

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies) — degraded: thread questions about earlier answers or alerts fail; workaround: paste the text
**Introduced by:** 2026-06-09 fix for `docs/bugs/archive/2026-08-20-pre-v1.26/2026-06-09-codex-thread-context-echoes-bot-replies.md` (bot-authored messages filtered out of thread context; carried into `scripts/lib/webhook/render.py` by `28f38058`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-16
**Prior art:** `docs/bugs/archive/2026-08-20-pre-v1.26/2026-06-09-codex-thread-context-echoes-bot-replies.md` (exact-cause match) — read; that fix is the cause of this bug. `make find-similar-docs` not run (m4).

## What happened

2026-12-16 ~11:40 PST, hub `ceca5d22`, Slack: in a thread, the operator wrote "claude can you sumearized in chinese".
/ask claude replied that the thread held only that request and nothing to summarize.

Evidence (hub m5, read-only, `~/.local/share/k3d-manager/webhook-jobs/c5f98fb7/ask-context.json`):
`{"question_chars": 29, "thread_context_chars": 36, "thread_ts_given": true, ...}`. The 36 characters are exactly the
operator's own message ("claude can you sumearized in chinese"). The thread was found and read; everything else in it was
dropped.

Cause (code at `ceca5d22`): `scripts/lib/webhook/render.py:109-144` `_fetch_thread_context` skips every message with a
`bot_id` or `subtype` (`:131-132`) and every line starting with a status emoji or `k3dm` (`:135`). In our threads almost
all content is the k3d-manager app's own posts (earlier /ask answers, job output, alerts), so a question about the thread
sees only the human lines. The filter was added on 2026-06-09 because Codex repeated earlier bot answers when they were
fed back verbatim.

## Fix options (for triage; one policy question for the operator)

- A. Include bot messages, each labelled as an earlier bot post, and tell every agent not to repeat earlier answers
  (treat them as context only). Restores summarising; keeps the 2026-06-09 echo fix as a prompt rule.
- B. Include bot messages only when the question refers to the thread (summarize / above / earlier). Narrower; needs a
  detector that can miss phrasings.
- C. Keep as is; document that /ask cannot see bot posts (paste the text instead).

Security note for the choice: bot posts in our threads can carry outside text (alert bodies, PR review comments, job
output). Today an /ask agent never sees them; A or B passes them to an agent with read tools, so they must be marked as
untrusted data inside the prompt, as the user's own question already is.
