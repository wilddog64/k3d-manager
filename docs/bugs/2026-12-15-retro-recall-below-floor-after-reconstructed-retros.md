# VectorDB retro recall@5 fell from 1.0 to 0.6 after the reconstructed v1.47.0/v1.48.0 retros were indexed

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** 90ffd93f (2026-12-14, "reconstruct missing v1.47.0, v1.48.0, v1.49.0 retrospectives from the ledger")
**Should have been caught by:** live check (the daily retrieval probe did catch it, at its first run after the commit)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-15
**Prior art:** docs/plans/v1.43.9-vectordb-retrieval-quality-probe.md (0.740) — the plan that built this probe, not a bug; docs/bugs/2026-10-09-index-docs-never-prunes-under-limit.md (0.732) — read, different root cause (deleted docs; here `deleted_hits` is 0)

## What happened

Alert `VectorDBRetrievalRecallBelowFloor` (`scripts/etc/prometheus/rules/vectordb.yaml:57`), `directory=retro`, severity
warning, firing on the hub 2026-12-15 (operator's Alertmanager email).

Evidence, all read-only, 2026-12-15:

- Hub Pushgateway (m5, `localhost:19094/metrics`): `k3dm_vectordb_retrieval_recall_at5{directory="retro"} 0.6`, floor
  `0.8` (`scripts/lib/hermes/retrieval_eval.py:12`); `stale_hits 0`, `deleted_hits 0`; index `last_result="noop"`,
  `backlog_docs 0`. Other directories: bugs 0.812 (floor 0.81), issues 0.833 (0.66), plans 1.0 (0.8).
- Hub Prometheus (`localhost:19091`, 14-day `query_range`, 3 h step): retro recall was `1` in every sample from
  2026-12-12, and `0.6` from the first sample after the probe of 2026-12-15 04:27Z, the first probe after 90ffd93f.
- `retro` has only 5 positive pairs (`scripts/tests/fixtures/doc-dedup/pairs.jsonl`), so 0.6 is 3/5; one more miss is 0.4.
- Faithful replay on m5 at `6fbb5f5d` (probe corpus text from `prior_art.iter_corpus`, `search(k=6)`, query dropped, top
  5; 3668 docs, 107 retro): 3/5, matching the probe. The two misses:

  | Query | Expected (missed) | Top 5 returned |
  |---|---|---|
  | v1.4.11 retro | v1.5.2 | v1.6.2, v1.4.6, v1.22.0, **v1.47.0**, **v1.48.0** |
  | v1.4.6 retro | v1.6.2 | v1.5.2, v1.4.11, **v1.47.0**, v0.9.6, v1.22.0 |

  v1.47.0 and v1.48.0 are two of the retros reconstructed from the dispatch ledger in 90ffd93f; the hand-written v1.50.0
  retro (93630cc4, same day) does not appear. The reconstructed docs rank close to unrelated May retros, which looks like
  generic template text embedding near everything (not checked across all 107 retros).

Not a store or freshness fault: the index is current and the probe found no stale or deleted results.

Note for whoever replays this: querying with the raw file text instead of the corpus text gives a different, wrong top 5
(0/5); use `iter_corpus` as `retrieval_eval.probe` does.

## Fix options (for triage)

1. Make the reconstructed retros (v1.47.0, v1.48.0, v1.49.0) more specific: plans, bugs and numbers per release, less
   shared template text; re-index and re-probe.
2. Review the retro pairs: with 107 retros and 5 positive pairs, one miss moves recall by 0.2. Add pairs so the floor is
   less brittle (the v1.43.9 plan froze `pairs.jsonl` and the floors for that plan only).
3. Not recommended: lowering the retro floor, which hides the next real regression.
