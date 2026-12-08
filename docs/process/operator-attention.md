# Where operator attention goes

No one person can review k3d-manager line by line, let alone every project on the same pipeline. This page says
which part of the review is the operator's, and which parts the pipeline does. The stages themselves are in
[`verification-and-review.md`](verification-and-review.md); the binding rules are in [`rules.md`](rules.md).

## The principle

Machines check **correctness**: is each line right, does each test fail on the old code, does the diff match the
spec. The operator checks **adequacy**: are we solving the right problem, did we ask the right questions, and does
the result do what is needed on the real system. Only someone who knows what the system is for can do the second.

## Why: what the escape data says

Each bug doc records `**Should have been caught by:**`. On 2026-12-08, about 370 docs carried it:

| Layer | Bugs |
|---|---|
| review | 101 |
| offline test | 91 |
| spec | 89 |
| live check | 40 |
| none or unknown | 41 |
| deploy step | 5 |

About half should have been caught at spec or review, the judgment stages. The typical miss is a question nobody
asked, not a wrong line. Example: the `/ask` sandbox reached the Docker daemon through a unix socket
(`docs/bugs/2026-12-08-ask-sandbox-reaches-docker-daemon-via-unix-socket.md`). It passed tests, two reviewers and
live checks, because no one had asked what a sandboxed process can reach besides files. Reading every line would not
have found it: each line did what it said.

## Where to look, in order

1. **Trust boundaries and irreversible actions.** Security fixes, live cluster changes, anything that places orders
   or moves money, anything published. Read these specs' intents in full and ask "what else could this reach?"
2. **Intents, not diffs.** Each evidence intent says, in one sentence, what you may believe if it passes. Check that
   it is what you want and that nothing in it surprises you. A surprising intent is the cheapest place to catch a
   wrong fix. Approving intents is the operator's call (`**Intent approval words:**`).
3. **Use the thing.** Live checks on the real system (a Slack `/ask`, a dashboard, a promote) show outcomes no
   reading does. On 2026-12-08 a live run disproved a quoting assumption that review had accepted.
4. **Let breadth go.** P3 batches, docs and test-only changes go through the gates without operator review. Sample
   one now and then to see whether the gates are still honest.

## Keeping it reviewable as it grows

- **One pipeline everywhere.** Every project uses dispatch, intents, marks and the same Acceptance block, so there
  is one way to judge all of them.
- **Delete what is not needed.** A frozen or retired component (shopping-cart after v1.49.0, the deprecated Jenkins
  code, the descoped k3s-oci provider) is review never done again.
- **Schedule the adversarial questions.** The OWASP walk and the agent red-team rows in `docs/ideas.md` target the
  "nobody asked" class directly; rank them accordingly at grooming.
- **Read the escape table at each groom.** Put effort into whichever layer misses most. Regenerate it with:
  `grep -h '^\*\*Should have been caught by:\*\*' docs/bugs/*.md | sed -E 's/\*\*Should have been caught by:\*\* *//; s/[ (—,.].*//' | tr 'A-Z' 'a-z' | sort | uniq -c | sort -rn`

## What the pipeline cannot replace

Claude and the blind reviewers are language models; they miss things and can share blind spots. Two steps stay with
a person for that reason: approving intents, and live checks. They are not formalities.
