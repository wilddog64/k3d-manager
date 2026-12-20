# Retro docs embed almost no topic text: title, one "process rules" sentence and the same six headings

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Search-quality hygiene for retrospective embeddings; does not break core operations."
**Introduced by:** unknown (the lead-paragraph rule in `doc_embed_text` meets the retro template, which has no lead prose)
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-15
**Prior art:** docs/bugs/2026-12-15-retro-recall-below-floor-after-reconstructed-retros.md — read, the symptom that found this; same day

## What happened

Found while diagnosing the retro recall alert (doc above). `prior_art.doc_embed_text` (`scripts/lib/hermes/prior_art.py:451`)
embeds the title, the first prose paragraph (bullets, tables and `**Key:**` lines skipped, `:105`, `:108`) and the `##`
headings. Retros start with metadata and then `## What Went Well` bullets, so their "lead" is whichever prose sentence
comes first, usually the one under `## Process Rules Added`. Embedded text on m4, 2026-12-15 (branch `k3d-manager-v1.51.0`):

- v1.4.6: `Retrospective — v1.4.6 / None added this milestone. / What Went Well · What Went Wrong · Process Rules Added · Decisions Made · Theme` (129 chars)
- v1.5.2: `... / None new this milestone. / ...` (127 chars)
- v1.4.11: `... / No new rules added to CLAUDE.md this milestone. Existing rules held. / ...` (172 chars)

So the 107 retros differ mainly by version number and one boilerplate sentence; the `retro` recall pairs measure little more
than that, and any new retro can displace a neighbour by accident (it did on 2026-12-15).

## Fix options (for triage)

1. Retro template: a one-paragraph summary under the metadata (as done for v1.47.0-v1.49.0 on 2026-12-15); backfill or not.
2. `doc_embed_text`: for docs with no lead prose, use the `## Theme` (or first section) text; re-embeds every retro and
   needs the recall floors re-measured.
