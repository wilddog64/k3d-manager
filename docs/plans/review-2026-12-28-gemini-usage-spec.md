# Brief: review the spec "Gemini embedding usage, the build" before the build

**Status:** review brief, 2026-12-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file; do not run whole test suites

Read `docs/plans/v1.52.0-gemini-embedding-usage-quota-visibility-a.md` and the files below. Another agent wrote it. It counts requests to Gemini beside the call.

Answer these questions, each with file and line:

1. **Wrong numbers:** a case in which a request is counted twice, not at all, or with the wrong result. Follow each way out of `_embed_one`.
2. **Harm:** can the counting stop, slow or change indexing, a search or a Hermes tick? Mind the lock of SQLite, a full disk, a read-only folder, and several processes.
3. **A healthy-looking lie:** can the dashboard show a zero, an old number or a percentage that is not true, for example after midnight, after a restart of the Pushgateway or when the hub sleeps?
4. **Missed places:** another request to Gemini for vectors, another reader of the changed files, a test that would still write to the real file.
5. **The dashboard:** do the queries give what the titles say in this Grafana setup (compare the panels that exist)? Is "limit not set" possible as described?
6. **Tests:** which `must_not` could stay green with the fault still in the code?

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

- `docs/plans/v1.52.0-gemini-embedding-usage-quota-visibility-a.md`
- `scripts/lib/hermes/prior_art.py`
- `scripts/lib/hermes/embed_cache.py`
- `scripts/index-docs.py`
- `bin/k3dm-hermes`
- `scripts/etc/argocd/platform-ops/grafana-dashboard-vectordb.yaml`
- `scripts/tests/plugins/vectordb_rules.bats`
