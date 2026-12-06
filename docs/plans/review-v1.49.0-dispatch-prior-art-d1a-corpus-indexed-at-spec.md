# Blind review brief — v1.49.0 plan 3 child D1a (corpus_indexed_at in find-similar-docs JSON)

**Status:** REVIEW BRIEF round 1 — 2026-12-06 (spec rev 1) · reviewer: Neon (blind; low risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "go ahead to start plan 2 and plan 3" (covers writing and blind-reviewing the child specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-dispatch-prior-art-d1a-corpus-indexed-at.md` (the spec under review); scripts/lib/hermes/prior_art.py (TABLE :72, indexed_at :81, fetch_doc_meta :773, run_sql :731, search :785); scripts/find-similar-docs.py (whole); scripts/lib/prior_art_client.py (_parse_results :76-107); scripts/tests/bin/test_find_similar_docs.py, test_find_similar_docs_make_target.py, test_prior_art.py; scripts/tests/lib/test_prior_art_client.py; Makefile :1719; scripts/lib/webhook/make_targets.py; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. Is the SQL correct for a timestamptz column (to_char with AT TIME ZONE 'UTC'), and is the pattern check right on both ends?
2. Can any existing test (including test_find_similar_docs_make_target.py, which may run the CLI as a subprocess) now reach run_sql/psql? Is extending the autouse fixture enough?
3. Are T1-T6 enough to kill each named mutant; any vacuous test? Is N3's invariant handled honestly?
4. Contract readers: any other consumer of find-similar-docs --json or the client result shape, by grep?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
