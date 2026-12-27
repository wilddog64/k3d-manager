import json
import importlib.util
import math
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
LIB = REPO_ROOT / "scripts" / "lib"
sys.path.insert(0, str(LIB))

from hermes import prior_art  # noqa: E402
from hermes.prior_art import doc_embed_text, iter_corpus  # noqa: E402
from hermes.retrieval_eval import LIVE_RECALL_FLOOR, _evaluate, _pairs  # noqa: E402

CLI = REPO_ROOT / "scripts/find-similar-docs.py"
TOKEN = re.compile(r"[a-z0-9]+")
# Measured 2026-10-01 on 27 positives: bugs 12/16, issues 5/6, plans 5/5, retro 5/5. Each floor
# allows one more miss than measured, so the gate fails on a real regression, not on noise.
RECALL_FLOOR = {"bugs": 0.60, "issues": 0.60, "plans": 0.80, "retro": 0.80}
# Live embeddings, measured 2026-10-01: bugs 14/16, issues 5/6, plans 5/5, retro 5/5.


@pytest.fixture(autouse=True)
def _offline_doc_meta(monkeypatch):
    def offline(_paths):
        raise prior_art.RetrievalUnavailable("vector store is never reached from tests")
    def offline_indexed_at():
        raise prior_art.RetrievalUnavailable("vector store is never reached from tests")
    def offline_sql(*_args, **_kwargs):
        raise prior_art.RetrievalUnavailable("vector store is never reached from tests")
    monkeypatch.setattr(prior_art, "fetch_doc_meta", offline)
    monkeypatch.setattr(prior_art, "corpus_indexed_at", offline_indexed_at, raising=False)
    monkeypatch.setattr(prior_art, "run_sql", offline_sql)


@pytest.fixture
def cli_module():
    spec = importlib.util.spec_from_file_location("find_similar_docs", CLI)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.lookup = lambda *_a, **_k: ("unavailable", "stubbed")
    return module


def _stub_results(module, monkeypatch, results):
    monkeypatch.setattr(module, "search", lambda query, k: results)


def test_human_output_contains_branch_pinned_url(cli_module, monkeypatch, capsys):
    _stub_results(cli_module, monkeypatch, [(0.873, "docs/bugs/example.md", "Example title")])
    monkeypatch.setattr(cli_module, "_checkout_branch", lambda: "k3d-manager-v1.41.0")

    assert cli_module.main(["example query"]) == 0

    assert "https://github.com/wilddog64/k3d-manager/blob/k3d-manager-v1.41.0/docs/bugs/example.md" in capsys.readouterr().out


def test_json_output_adds_url_and_preserves_fields(cli_module, monkeypatch, capsys):
    _stub_results(cli_module, monkeypatch, [(0.873, "docs/bugs/example.md", "Example")])
    monkeypatch.setenv("K3DM_DOCS_BRANCH", "k3d-manager-v1.41.0")

    assert cli_module.main(["--json", "example query"]) == 0

    result = json.loads(capsys.readouterr().out)[0]
    assert result == {
        "score": 0.873,
        "path": "docs/bugs/example.md",
        "title": "Example",
        "url": "https://github.com/wilddog64/k3d-manager/blob/k3d-manager-v1.41.0/docs/bugs/example.md",
    }


def test_docs_branch_override_wins_over_checkout(cli_module, monkeypatch):
    monkeypatch.setenv("K3DM_DOCS_BRANCH", "k3d-manager-v1.40.0")
    monkeypatch.setattr(cli_module, "_checkout_branch", lambda: "k3d-manager-v1.41.0")

    assert cli_module.resolve_branch() == "k3d-manager-v1.40.0"


def test_non_release_checkout_falls_back_to_main(cli_module, monkeypatch):
    monkeypatch.delenv("K3DM_DOCS_BRANCH", raising=False)
    monkeypatch.setattr(cli_module, "_checkout_branch", lambda: "feature/docs-links")

    assert cli_module.resolve_branch() == "main"


def test_docs_repo_url_changes_only_repository_base(cli_module, monkeypatch):
    monkeypatch.setenv("K3DM_DOCS_REPO_URL", "https://example.test/team/k3d-manager/")
    monkeypatch.setenv("K3DM_DOCS_BRANCH", "k3d-manager-v1.41.0")

    assert cli_module.result_url("docs/bugs/example.md") == (
        "https://example.test/team/k3d-manager/blob/k3d-manager-v1.41.0/docs/bugs/example.md"
    )


def test_path_title_and_query_text_cannot_inject_into_url(cli_module, monkeypatch, capsys):
    _stub_results(cli_module, monkeypatch, [(0.5, "docs/bugs/a b/<script>.md", "query\nINJECT")])
    monkeypatch.setenv("K3DM_DOCS_BRANCH", "k3d-manager-v1.41.0")

    assert cli_module.main(["query", "https://evil.test/?x=1"]) == 0

    output = capsys.readouterr().out
    assert "https://github.com/wilddog64/k3d-manager/blob/k3d-manager-v1.41.0/docs/bugs/a%20b/%3Cscript%3E.md" in output
    url_line = next(line.strip() for line in output.splitlines() if "/blob/" in line)
    assert "evil.test" not in url_line
    assert "INJECT" not in url_line


def test_unavailable_and_empty_index_remain_advisory(cli_module, monkeypatch, capsys):
    monkeypatch.setattr(cli_module, "search", lambda query, k: [])
    assert cli_module.main(["query"]) == 0
    assert "no indexed documents" in capsys.readouterr().out

    monkeypatch.setattr(cli_module, "search",
                        lambda query, k: (_ for _ in ()).throw(cli_module.RetrievalUnavailable("offline")))
    assert cli_module.main(["query"]) == 0
    assert "retrieval unavailable" in capsys.readouterr().err


def test_both_ways_failing_still_names_the_exact_slug_glob(cli_module, monkeypatch, capsys):
    monkeypatch.setattr(cli_module, "search",
                        lambda query, k: (_ for _ in ()).throw(cli_module.RetrievalUnavailable("offline")))
    monkeypatch.setattr(cli_module, "lookup", lambda query, k: ("unavailable", "hub offline"))
    assert cli_module.main(["query"]) == 0
    err = capsys.readouterr().err
    assert "local: offline; hub: hub offline" in err
    assert "exact-slug glob is still correct" in err


def test_hub_fallback_preserves_json_fields_and_does_not_read_keychain(cli_module, monkeypatch, capsys):
    monkeypatch.setattr(cli_module, "search", lambda query, k: (_ for _ in ()).throw(
        cli_module.RetrievalUnavailable("store unavailable")))
    calls = []
    def hub(query, k):
        calls.append((query, k))
        return "ok", [{"score": 0.92, "path": "docs/bugs/a.md", "title": "A",
                       "priority": "P2", "state": "open", "corpus_indexed_at": "2026-12-01T00:00:00Z"}]
    monkeypatch.setattr(cli_module, "lookup", hub)
    monkeypatch.setenv("K3DM_DOCS_BRANCH", "main")
    assert cli_module.main(["--json", "example query", "--k", "3"]) == 0
    result = json.loads(capsys.readouterr().out)[0]
    assert result["score"] == 0.92 and result["title"] == "A"
    assert result["url"].endswith("/docs/bugs/a.md")
    assert result["priority"] == "P2" and result["state"] == "open"
    assert result["corpus_indexed_at"] == "2026-12-01T00:00:00Z"
    assert calls == [("example query", 3)]


def test_hub_fallback_table_omits_missing_title_and_partial_priority(cli_module, monkeypatch, capsys):
    monkeypatch.setattr(cli_module, "search", lambda query, k: (_ for _ in ()).throw(
        cli_module.RetrievalUnavailable("store unavailable")))
    monkeypatch.setattr(cli_module, "lookup", lambda query, k: ("ok", [
        {"score": 0.81, "path": "docs/a.md", "url": "https://example.test/a", "priority": "P2"},
        {"score": 0.70, "path": "docs/b.md", "title": "B", "state": "open"},
    ]))
    assert cli_module.main(["query"]) == 0
    output = capsys.readouterr().out
    assert "0.810  docs/a.md" in output and "https://example.test/a" in output
    assert "         B" in output
    assert "priority=" not in output


def test_successful_store_skips_hub_and_double_failure_is_not_empty(cli_module, monkeypatch, capsys):
    monkeypatch.setattr(cli_module, "search", lambda query, k: [])
    monkeypatch.setattr(cli_module, "lookup", lambda *_a, **_k: (_ for _ in ()).throw(AssertionError("called")))
    assert cli_module.main(["query"]) == 0
    assert "no indexed documents" in capsys.readouterr().out
    monkeypatch.setattr(cli_module, "search", lambda query, k: (_ for _ in ()).throw(
        cli_module.RetrievalUnavailable("store offline")))
    monkeypatch.setattr(cli_module, "lookup", lambda *_a, **_k: ("unavailable", "hub offline"))
    assert cli_module.main(["query"]) == 0
    output = capsys.readouterr()
    assert "store offline" in output.err and "hub offline" in output.err
    assert "no indexed documents" not in output.out


class TfidfControl:
    """Small stdlib-only control over the same ``doc_embed_text`` strings as the indexer."""

    def __init__(self, documents):
        self.documents = documents
        self.term_counts = [Counter(TOKEN.findall(text.lower())) for _path, _title, text, _hash in documents]
        document_frequency = Counter()
        for counts in self.term_counts:
            document_frequency.update(counts)
        total = len(documents)
        self.vectors = []
        for counts in self.term_counts:
            vector = {term: (1 + math.log(count)) * math.log((total + 1) / (document_frequency[term] + 1))
                      for term, count in counts.items()}
            norm = math.sqrt(sum(value * value for value in vector.values())) or 1
            self.vectors.append({term: value / norm for term, value in vector.items()})

    def rank(self, query, k=5, exclude=None):
        counts = Counter(TOKEN.findall(query.lower()))
        document_frequency = Counter()
        for term in counts:
            document_frequency[term] = sum(term in vector for vector in self.vectors)
        total = len(self.documents)
        query_vector = {term: (1 + math.log(count)) * math.log((total + 1) / (document_frequency[term] + 1))
                        for term, count in counts.items()}
        norm = math.sqrt(sum(value * value for value in query_vector.values())) or 1
        query_vector = {term: value / norm for term, value in query_vector.items()}
        ranked = []
        for index, (path, title, _text, _hash) in enumerate(self.documents):
            if path == exclude:
                continue
            score = sum(value * self.vectors[index].get(term, 0) for term, value in query_vector.items())
            ranked.append((score, path, title))
        return sorted(ranked, key=lambda item: (-item[0], item[1]))[:k]


def test_pairs_have_at_least_25_positive_and_hard_negative_pairs_and_all_paths_exist():
    pairs = _pairs()
    assert sum(item["kind"] == "positive" for item in pairs) >= 25
    assert sum(item["kind"] == "hard-negative" for item in pairs) >= 25
    for item in pairs:
        assert (REPO_ROOT / item["query"]).is_file(), item["query"]
        assert (REPO_ROOT / item["expected"]).is_file(), item["expected"]


def test_tfidf_control_reports_recall_at_5_per_directory(capsys):
    documents = iter_corpus(REPO_ROOT)
    by_path = {path: (title, text) for path, title, text, _hash in documents}
    scorer = TfidfControl(documents)
    positive = [item for item in _pairs() if item["kind"] == "positive"]
    totals = defaultdict(int)
    hits = defaultdict(int)
    for item in positive:
        directory = item["directory"]
        totals[directory] += 1
        title, query = by_path[item["query"]]
        assert title
        results = scorer.rank(query, exclude=item["query"])
        if item["expected"] in {path for _score, path, _result_title in results}:
            hits[directory] += 1
    report = {directory: round(hits[directory] / total, 3) for directory, total in totals.items()}
    print(f"TF-IDF control recall@5: {json.dumps(report, sort_keys=True)}")
    for directory, total in totals.items():
        assert hits[directory] / total >= RECALL_FLOOR[directory], report
    assert set(report) == set(RECALL_FLOOR)


def test_tfidf_control_uses_real_indexer_text_and_scores_hard_negatives(capsys):
    documents = iter_corpus(REPO_ROOT)
    by_path = {path: (title, text) for path, title, text, _hash in documents}
    scorer = TfidfControl(documents)
    for item in _pairs():
        assert doc_embed_text(item["query"], (REPO_ROOT / item["query"]).read_text())[1] == by_path[item["query"]][1]
    recall, intrusion = _evaluate(
        lambda text, path: {result for _score, result, _title in scorer.rank(text, exclude=path)},
        _pairs(), by_path)
    print(f"TF-IDF control hard-negative intrusion@5: {json.dumps(intrusion, sort_keys=True)}")
    assert set(intrusion) == set(RECALL_FLOOR)
    assert set(recall) == set(RECALL_FLOOR)


def test_cli_unavailable_is_distinguishable_from_zero_results(tmp_path):
    fake_path = tmp_path / "bin"
    fake_path.mkdir()
    for name in ("security", "kubectl"):
        tool = fake_path / name
        tool.write_text("#!/bin/sh\nexit 1\n")
        tool.chmod(0o755)
    unavailable_env = {**os.environ, "PATH": str(fake_path), "PYTHONPATH": str(LIB),
                       "K3DM_EMBEDDINGS_API_KEY": ""}
    unavailable_code = (
        "import runpy,sys; import hermes.prior_art as p; p.search=lambda *a,**k: "
        "(_ for _ in ()).throw(p.RetrievalUnavailable('offline')); "
        "import prior_art_client as c; c.lookup=lambda *a,**k: ('unavailable','stubbed'); "
        f"sys.argv=['find-similar-docs.py','--json','a query']; runpy.run_path({str(CLI)!r}, run_name='__main__')"
    )
    unavailable = subprocess.run([sys.executable, "-c", unavailable_code],
                                 cwd=REPO_ROOT, env=unavailable_env,
                                 capture_output=True, text=True, check=False)
    assert unavailable.returncode == 0
    assert "retrieval unavailable" in unavailable.stderr
    zero_code = (
        "import runpy,sys; import hermes.prior_art as p; p.search=lambda *a,**k: []; "
        f"sys.argv=['find-similar-docs.py','--json','a query']; runpy.run_path({str(CLI)!r}, run_name='__main__')"
    )
    zero = subprocess.run([sys.executable, "-c", zero_code], cwd=REPO_ROOT,
                          env={**os.environ, "PYTHONPATH": str(LIB)},
                          capture_output=True, text=True, check=False)
    assert zero.returncode == 0
    assert zero.stdout == "[]\n"
    assert "retrieval unavailable" not in zero.stderr


def test_bug_results_include_priority_and_state(cli_module, monkeypatch, capsys):
    monkeypatch.setattr(cli_module, "search", lambda *_a, **_k: [(0.873, "docs/bugs/example.md", "Example")])
    monkeypatch.setattr(cli_module.prior_art, "fetch_doc_meta", lambda _paths: {"docs/bugs/example.md": ("P1", "open")})
    assert cli_module.main(["example query"]) == 0
    assert "priority=P1 state=open" in capsys.readouterr().out


def test_json_metadata_unavailable_adds_nothing(cli_module, monkeypatch, capsys):
    monkeypatch.setattr(cli_module, "search", lambda *_a, **_k: [(0.873, "docs/plans/example.md", "Example")])
    monkeypatch.setattr(cli_module.prior_art, "fetch_doc_meta", lambda _paths: (_ for _ in ()).throw(cli_module.RetrievalUnavailable("offline")))
    assert cli_module.main(["--json", "example query"]) == 0
    assert "priority" not in capsys.readouterr().out


def test_json_rows_carry_corpus_indexed_at_when_known(cli_module, monkeypatch, capsys):
    calls = []
    value = "2026-12-06T21:00:00Z"
    monkeypatch.setattr(cli_module.prior_art, "corpus_indexed_at",
                        lambda: calls.append(True) or value)
    monkeypatch.setattr(cli_module.prior_art, "fetch_doc_meta",
                        lambda _paths: {"docs/bugs/b.md": ("P2", "OPEN")})
    _stub_results(cli_module, monkeypatch, [
        (0.9, "docs/plans/a.md", "Plan A"),
        (0.8, "docs/bugs/b.md", "Bug B"),
    ])

    assert cli_module.main(["--json", "query"]) == 0

    rows = json.loads(capsys.readouterr().out)
    assert rows == [
        {"score": 0.9, "path": "docs/plans/a.md", "title": "Plan A",
         "url": cli_module.result_url("docs/plans/a.md"), "corpus_indexed_at": value},
        {"score": 0.8, "path": "docs/bugs/b.md", "title": "Bug B",
         "url": cli_module.result_url("docs/bugs/b.md"), "priority": "P2", "state": "OPEN",
         "corpus_indexed_at": value},
    ]
    assert list(rows[0]) == ["score", "path", "title", "url", "corpus_indexed_at"]
    assert list(rows[1]) == ["score", "path", "title", "url", "priority", "state", "corpus_indexed_at"]
    assert calls == [True]


@pytest.mark.parametrize("value", [
    None, RuntimeError("offline"), "2026-12-06 21:00:00", "2026-12-06T21:00:00Z\n",
    "٢٠٢٦-١٢-٠٦T٢١:٠٠:٠٠Z",
])
def test_json_rows_omit_corpus_indexed_at_when_unknown(cli_module, monkeypatch, capsys, value):
    def indexed_at():
        if isinstance(value, Exception):
            raise value
        return value
    monkeypatch.setattr(cli_module.prior_art, "corpus_indexed_at", indexed_at, raising=False)
    _stub_results(cli_module, monkeypatch, [(0.5, "docs/plans/a.md", "Plan A")])

    assert cli_module.main(["--json", "query"]) == 0

    row = json.loads(capsys.readouterr().out)[0]
    assert "corpus_indexed_at" not in row


def test_corpus_indexed_at_not_called_without_json_or_results(cli_module, monkeypatch, capsys):
    calls = []
    monkeypatch.setattr(cli_module.prior_art, "corpus_indexed_at",
                        lambda: calls.append(True) or "2026-12-06T21:00:00Z", raising=False)
    _stub_results(cli_module, monkeypatch, [(0.5, "docs/plans/a.md", "Plan A")])
    assert cli_module.main(["query"]) == 0
    assert "Prior art for" in capsys.readouterr().out
    assert calls == []
    _stub_results(cli_module, monkeypatch, [])
    assert cli_module.main(["--json", "query"]) == 0
    assert capsys.readouterr().out == "[]\n"
    assert calls == []


@pytest.mark.skipif(os.environ.get("K3DM_RETRIEVAL_EVAL_LIVE") != "1",
                    reason="live pgvector/Gemini retrieval eval is operator-gated")
def test_live_embedding_recall_at_5_per_directory(capsys):
    """Run by the operator or Claude with K3DM_RETRIEVAL_EVAL_LIVE=1; gated by LIVE_RECALL_FLOOR.

    The query document is indexed too, so it is fetched with k=6 and removed — the same exclusion
    the TF-IDF control applies. Without it the embedding scorer spends a top-5 slot on itself.
    """
    documents = iter_corpus(REPO_ROOT)
    by_path = {path: (title, text) for path, title, text, _hash in documents}
    returned = []

    from hermes.retrieval_eval import rank

    credential = prior_art.api_key()

    def live_rank(text, path):
        results = rank(text, path, credential=credential)
        returned.append(len(results))
        return set(results)

    recall, intrusion = _evaluate(live_rank, _pairs(), by_path)
    print(f"embedding recall@5: {json.dumps(recall, sort_keys=True)}")
    print(f"embedding hard-negative intrusion@5: {json.dumps(intrusion, sort_keys=True)}")
    assert returned and all(count == 5 for count in returned), "search returned fewer than 5 results"
    for directory, floor in LIVE_RECALL_FLOOR.items():
        assert recall[directory] >= floor, recall
