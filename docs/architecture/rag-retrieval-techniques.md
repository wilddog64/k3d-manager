# Reference: RAG retrieval techniques, and when we would use them

**Status:** reference, not a plan (2026-12-18). Nothing here is scheduled. The ideas row "Measure prior-art
retrieval, then hybrid search and rerank if it misses" in [`docs/ideas.md`](../ideas.md) is the backlog entry; a
technique becomes work only through a spec, chosen at release grooming.

**Why this exists:** the operator asked (2026-12-18) whether our RAG uses the techniques in a talk on RAG variants
(the "RAG 是什麼" deck, sections 06 and 07), and asked to keep them on file in case we need them. Our store is
baseline RAG today; this page records each technique, what it would cost us, and **which of our own measurements would
tell us to adopt it**.

## Our baseline

The docs vector store ([architecture](vector-store.md), [guide](../guides/vector-store.md)) indexes `docs/bugs/`,
`docs/issues/`, `docs/plans/` and retros:

- **One vector per document, no chunking.** `doc_embed_text` (`scripts/lib/hermes/prior_art.py`) embeds the title,
  the first 600 characters of prose and the `##` headings. Bodies are skipped on purpose: they are mostly shell
  transcripts.
- `gemini-embedding-2`, 768 dimensions, in pgvector. One query: cosine top-k (`search`, `ORDER BY embedding <=> …
  LIMIT k`).
- **Advisory only:** `make find-similar-docs` and the dispatch prior-art lookup never block. The dedup rule's first
  pass is an exact filename/slug check.
- **Already measured:** a labelled set (`scripts/tests/fixtures/doc-dedup/pairs.jsonl`, 32 duplicate pairs and 26
  hard negatives), a daily Hermes probe publishing **recall@5** and **intrusion@5** per directory, Grafana panels
  and alerts. Baseline 2026-10-01 (bugs): embeddings recall 14/16 and intrusion 4/14; the TF-IDF control recall 12/16
  and intrusion 1/14. Keyword scoring is cleaner and embeddings find more: the classic case for hybrid search.

## Failure modes the techniques answer

The talk lists seven ways retrieval goes wrong, using Taiwan's Criminal Code as the example. With our equivalents:

| # | Failure (from the talk) | Our equivalent |
|---|---|---|
| ① | The answer cites another article that was never retrieved (art. 280 cites art. 277) | a bug doc whose `Introduced by:` or `Prior art:` points at a doc the search did not return |
| ② | A term is defined in a different article (serious injury, art. 10) | a symptom doc whose root cause is described in another doc |
| ③ | Different code books (civil vs criminal) | different repos or components sharing words (k3d-manager vs lib-foundation, hub vs sandbox) |
| ④ | Old and new versions conflict | superseded specs, LANDED vs OPEN docs; **already handled**: stale and deleted rows are excluded and counted |
| ⑤ | Different wording, not found | "ESO 403" vs "ExternalSecret forbidden"; an error string only in a body |
| ⑥ | Found, but not relevant | hard-negative **intrusion@5**: same component, different defect |
| ⑦ | Tables and images are hard | screenshots and Grafana panels; not indexed (our corpus is text) |

## The techniques

### 1. Rerank (answers ⑥)

**How:** vector search is fast but coarse: it never looks at the query and a document *together*. Fetch a wider set
(20–30), then score each `(query, document)` pair with a slower, more accurate model (a cross-encoder reranker, or
an LLM asked "how relevant is this, 0–10?"), and keep the top 5.

**For us:** cheap. Queries are a few a day, so even an LLM call per candidate costs little. It could read the full
body, not just the embedded summary, which also helps ⑤. **Adopt when** intrusion@5 stays high after hybrid search,
or if retrieval ever gates anything (today it does not).

### 2. Hybrid search: keyword + vector (answers ⑤ and part of ⑥)

**How:** run a keyword search (BM25 or full-text) and the vector search side by side, then merge the two ranked lists,
commonly with Reciprocal Rank Fusion: each document scores `Σ 1 / (60 + rank)` over the lists it appears in. Exact
identifiers (article numbers, error codes) match by keyword; paraphrases match by vector.

**For us:** the best fit. Our docs are full of exact identifiers (`c8`, `ESO 403`, Keychain item names, error
strings) that embeddings handle worst, and our own baseline shows keyword scoring has fewer intrusions. **No new
service:** Postgres full-text search (`tsvector` with a GIN index, ranked by `ts_rank`) runs in the same database as
pgvector, and it can index the **full body**, recovering the transcripts the embeddings skip. **Adopt when** recall@5
for bugs falls below its floor, or a duplicate is filed that full-text would have found.

### 3. Query rewrite and decomposition; HyDE (answers ⑤)

**How:** rewrite a plain question into the corpus's vocabulary ("my son hurt his dad" → "injury" + "lineal
ascendant", art. 277 + art. 280), or split it into sub-queries. **HyDE** (Hypothetical Document Embeddings) has a model
first write a *hypothetical answer* and embeds that instead of the question, because an answer looks more like the
stored documents than a question does.

**For us:** low value. Our queries are written by an agent already in the docs' own vocabulary, so in effect they
are already rewritten. **Adopt when** people (not agents) start querying in plain language, e.g. through Slack `/ask`.

### 4. Multi-step, agentic RAG (answers ①)

**How:** the model retrieves, reads, notices a reference ("…commits the offence in Article 277…"), and searches again
for it, looping until it has what it needs.

**For us:** **already the main path**, done by the agent rather than the store: grep, read a doc, follow its links,
query again. The talk's section 07 quotes the Claude Code team (2025-02, internal testing) that for code, agentic
search outperformed RAG. **Nothing to build.**

### 5. GraphRAG (answers ①②③)

**How:** Microsoft Research (blog, 2024-02-13): an LLM builds a knowledge graph of entities and relations from the
corpus, used alongside vector search at query time. It targets questions where baseline RAG "struggles to connect the
dots", and questions about whole collections.

**For us:** **not as GraphRAG.** Our docs already carry explicit edges: `Prior art:`, `Introduced by:`, parent
plans, `Depends on`, links between bugs and specs. A graph built from those links needs no LLM and has no
hallucinated edges. **Adopt (the link-graph form) when** ① or ② misses show up in the probe: expand each hit with
the docs it links to.

### 6. Multimodal RAG (answers ⑦)

**How:** index tables and images (charts, PDF figures) with a model that reads images, or convert them to text first.

**For us:** **not needed.** The corpus is Markdown; screenshots live in `docs/assets/` and in chat, not in the index.
**Adopt when** image evidence (Grafana screenshots) becomes something we search.

## Two more points from the talk

- **Contextual Retrieval (Anthropic, 2024-09-19):** before embedding a chunk, prepend a short model-written context
  that places the chunk in its document ("Contextual Embeddings"), and do the same for the keyword index
  ("Contextual BM25"). Anthropic reports 49% fewer failed retrievals, 67% combined with reranking. We do not chunk,
  and our summary-only embedding already gives each vector document-level context. The idea becomes relevant if we
  ever **chunk the bodies**: give each chunk its document's title and lead.
- **Skip RAG when the corpus fits in the prompt** (same Anthropic post): under about 200,000 tokens (about 500 pages)
  the whole knowledge base can go into the prompt, made cheaper by prompt caching. Our whole corpus (about 3,100
  docs) is far over that; one release's docs are not, which is why reading files directly works day to day. The talk's
  rule of thumb: RAG pays off when the data is large, keeps changing, and cost or speed matter.

## Order, if we ever act

1. **Hybrid search** (Postgres full-text over full bodies, fused with the vector rank by RRF): the largest expected
   gain, no new service, and the existing probe measures it before and after.
2. **Rerank** the fused top 20–30, if intrusion@5 stays high.
3. **Link-graph expansion** (`Prior art:` / `Introduced by:` / parent edges), if misses of kinds ① and ② appear.

Every step is judged by the existing recall@5 and intrusion@5 probe, against the 2026-10-01 baseline above. The
labelled set is small (58 pairs), so a one-pair change is noise: grow the set first if a decision hinges on it.

## Sources

- The "RAG 是什麼" talk, sections 06 (RAG variants) and 07 (is RAG obsolete?), as screenshots shared by the operator,
  2026-12-18.
- Anthropic, "Contextual Retrieval", anthropic.com/news/contextual-retrieval, 2024-09-19 (as quoted in the talk).
- Microsoft Research blog, "GraphRAG", 2024-02-13 (as quoted in the talk).
- Our measurements: [`docs/guides/vector-store.md` → Measuring retrieval quality](../guides/vector-store.md#measuring-retrieval-quality).
