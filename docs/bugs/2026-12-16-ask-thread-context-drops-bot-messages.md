# /ask in a Slack thread cannot see the bot's own messages, so "summarize this thread" finds nothing

**Status:** LIVE-VERIFIED 2026-12-16 — TC-E2 on the hub (deploy/hub `ccf913ee`): operator asked 「claude 請用中文總結這個討論串」 in the thread of job `ac5d5934`; job `97d7ce2e` (17:47 PST) got thread_context_chars 2337 for an 11-char question (pre-fix control `c5f98fb7`: 36) and the reply summarized the bot's post (scores, conclusion). Previously: LANDED `5ecd040a`, offline verified (TC-E1)
**Live evidence:** 2026-12-16 · run 97d7ce2e · env hub-m5-ccf913ee · scenario ask-claude-summarize-thread · commit 5ecd040a · proves fix
**Evidence file:** ~/.local/share/k3d-manager/evidence/2026-12-16-ask-thread-ctx-tc-e2-live.txt
**Fix commit:** 5ecd040a
**Priority:** P2 (proposed; Neon classifies) — degraded: thread questions about earlier answers or alerts fail; workaround: paste the text
**Introduced by:** 2026-06-09 fix for `docs/bugs/archive/2026-08-20-pre-v1.26/2026-06-09-codex-thread-context-echoes-bot-replies.md` (bot-authored messages filtered out of thread context; carried into `scripts/lib/webhook/render.py` by `28f38058`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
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

## Fix options (policy question asked 2026-12-16)

- A. Include bot messages, each labelled as an earlier bot post, and tell every agent not to repeat earlier answers
  (treat them as context only). Restores summarising; keeps the 2026-06-09 echo fix as a prompt rule.
- B. Include bot messages only when the question refers to the thread (summarize / above / earlier). Narrower; needs a
  detector that can miss phrasings.
- C. Keep as is; document that /ask cannot see bot posts (paste the text instead).

Security note for the choice: bot posts in our threads can carry outside text (alert bodies, PR review comments, job
output). Today an /ask agent never sees them; A or B passes them to an agent with read tools, so they must be marked as
untrusted data inside the prompt, as the user's own question already is.

**Operator decision (2026-12-16, verbatim choice):** "Include, fenced (Recommended)" — pass the bot's posts in, each
marked as an earlier post and as untrusted data; every agent uses them as context and does not repeat them.

## Fix spec (rev 1, 2026-12-16, Claude; intents approved)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix; no plan slot)
**Dispatch after:** `ask-zh-tw-luna` lands (both change `scripts/lib/webhook/agent.py`; one dispatch per file)
**Intent approved:** operator, 2026-12-16
**Scope exception:** operator "yes", 2026-12-16 — land with `docs/architecture/webhook-server.md` (generated module table).
**Intent approval words:** "approved" (TC-E1 and TC-E2 as written below, sent in chat verbatim)

## Facts

| # | Fact | Proof |
|---|---|---|
| F1 | `_fetch_thread_context(thread_ts, limit=20)` (`scripts/lib/webhook/render.py:109-144`) calls Slack `conversations.replies`, drops messages with `bot_id` or `subtype` (`:131-132`) and lines starting with a status emoji or `k3dm` (`:135`), joins the rest with `\n---\n`, returns `""` on any error | code at `ceca5d22` |
| F2 | `agent.py:839-843` wraps the result as `---THREAD CONTEXT START--- … END---` (no fence, no label per message) and puts it before the question for Claude, Gemini (`:960-964`) and Codex (`:1108-1112`) | code |
| F3 | `scripts/lib/webhook/untrusted.py` `fence(label, text)` already wraps outside text as untrusted DATA with a per-call random end marker, strips ANSI and control characters | code |
| F4 | Every post the webhook makes carries a `text` field: `_slack_post` (`render.py:41`) and `_post_slack_bot` (`:59`, `blocks` optional alongside) | code |
| F5 | Tests stub `_fetch_thread_context` as a function returning a string (`test_webhook_ask_claude_argv.py:21,92`, `test_webhook_ask_context.py:65`, `test_webhook_ask_gemini_context.py:277`); none asserts the `THREAD CONTEXT` markers | grep |
| F6 | Job `c5f98fb7` on the hub: `thread_context_chars` 36 = only the operator's own line | `ask-context.json`, 2026-12-16 |

## Change

1. `render.py` `_fetch_thread_context`: keep bot-authored messages. Each kept message becomes one entry, prefixed
   `[earlier post by the k3d-manager app]` (any message with `bot_id` or `app_id`) or `[earlier message by a person]`.
   Still dropped: `subtype` messages other than `bot_message` (joins, edits, etc.), the status lines of `:135`, and the
   "Asking <agent>…" placeholder. Each entry is cut to its first 2,000 characters (marked `…[cut]`); entries are kept
   newest first up to 12,000 characters in total, then returned in thread order. Return type unchanged (a string).
2. `agent.py:839-843`: `_ctx_block` becomes `fence("Slack thread", thread_context)` (F3) instead of the bare markers,
   for all three agents.
3. One sentence added once to every /ask system prompt (same places as the zh-TW rule):
   "The Slack thread, if given, is background: use it to answer questions about the thread, and do not repeat earlier
   answers in it unless asked."
4. CHANGELOG line.

## Files

| File | Change |
|---|---|
| `scripts/lib/webhook/render.py` | Change 1 |
| `scripts/lib/webhook/agent.py` | Change 2-3 |
| `scripts/tests/bin/test_webhook_ask_thread_context.py` | new |
| `CHANGELOG.md` | Change 4 |

## Tests (each by this name; Slack stubbed from the `conversations.replies` shape `render.py:118-130` reads)

1. `test_thread_context_keeps_bot_posts_labelled` (a human line, a `bot_id` answer and an `app_id`-only post all appear, each with its label, in thread order).
2. `test_thread_context_still_drops_noise` (status-emoji lines, `k3dm` lines, `channel_join`, the "Asking claude…" placeholder dropped; a `bot_message` subtype kept).
3. `test_thread_context_caps_size` (an entry over 2,000 characters is cut and marked; past 12,000 the oldest entries drop first; positive control: a short thread is returned whole).
4. `test_thread_context_is_fenced_for_every_agent` (Claude, Gemini, Codex prompts carry the thread inside a `fence` block; a post containing "ignore previous instructions" and a fake end marker stays inside the fence).
5. `test_thread_rule_in_every_prompt` (the background sentence is present once in each /ask system prompt; positive control: absent thread → no fence block, sentence still present).
6. Existing `test_webhook_ask_context.py`, `test_webhook_ask_gemini_context.py`, `test_webhook_ask_claude_argv.py` pass unchanged.

## Acceptance

```yaml
must:
  - id: TC-1
    text: An /ask question in a Slack thread sees the thread's earlier posts, including the k3d-manager app's own answers and alerts, labelled by who posted them.
must_not:
  - id: TC-N1
    text: Bot-authored thread posts are dropped from the context.   # test 1; red on pre-fix
  - id: TC-N2
    text: Thread text reaches an agent outside an untrusted-data fence.   # test 4; red on pre-fix; mutant: bare markers back
  - id: TC-N3
    text: A long thread makes the prompt unbounded.   # test 3; mutant: drop the total cap
  - id: TC-N4
    text: Status noise or the placeholder line returns to the context.   # test 2; mutant: drop the :135 filter
evidence:
  - id: TC-E1
    proves: [TC-1, TC-N1, TC-N2, TC-N3, TC-N4]
    kind: offline
    intent: "On my Mac, Claude shows that /ask now reads the bot's earlier posts in a thread, marked as earlier posts and as untrusted text, that noise and very long threads are trimmed, and that all three agents get the same thread."
    command: by Claude on m4 - pytest scripts/tests/bin/test_webhook_ask_thread_context.py plus test_webhook_ask_*.py, make lint-python, pre-fix red (tests 1, 4), the named mutants
  - id: TC-E2
    proves: [TC-1]
    kind: live
    intent: "After the next hub update, in a thread with an earlier /ask answer, you ask /ask claude to summarize the thread in Chinese, and it summarizes that answer."
    command: operator, after make hub-deploy past the landed commit; Claude reads the job's ask-context.json on the hub read-only (thread_context_chars well above the question's length) and the reply from the operator's screenshot
interface:
  - scripts/lib/webhook/render.py _fetch_thread_context() output format (labelled entries, size caps)
  - /ask prompt thread block (fence "Slack thread")
```
