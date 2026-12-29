# /ask-docs answers a Chinese bug-count question in English, and names its release rule incompletely

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** `43831c0e` (v1.52.0, part B: Chinese questions are counted)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Neon)
**Waiting on:** operator decision — since 2026-12-29
**Prior art:** `docs/bugs/2026-12-18-ask-docs-count-answer-drops-high-priority-and-says-sources-none.md` — read, same reply, other fault (wrong number); similarity search not run

## What happened

Slack, hub at `dc42406a`, 2026-12-29 (operator): `/ask-docs v1.51.0有多少個bug?` gave the right number, but every line of the answer
was English. "didn't answer in Chinese for the first question".

1. The texts are fixed English strings: `interpretation()` and `reply()` in `scripts/lib/webhook/bug_count.py`. The language rule of `/ask`
   reaches only texts that a model writes. The spec of part B did not name the language of the reply.
2. The last line says "release = Branch: line, else the release the doc was added in". The code (`doc_release`) takes the Triage line first,
   then Release, then Branch, then the release of the first commit. One document of v1.51.0 is counted elsewhere because of that.

## Fix options (for triage)

1. The fixed sentences in Traditional Chinese when the question holds Chinese characters; numbers, priorities and links unchanged; no model.
2. The last line names the true order.
