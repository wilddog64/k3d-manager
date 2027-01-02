#!/usr/bin/env python3
"""Offline tests for the docs vector store: extraction, hashing, escaping, failure modes.

Everything here runs without a cluster, a credential or a network call. The embeddings HTTP
call is the only stubbed seam; the extraction, hashing and SQL-building code under test is
the real code, because that is where this feature's defects live.
"""
import io
import json
import subprocess
import sys
import urllib.error
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "lib"))

from hermes import prior_art as pa  # noqa: E402


BUG_DOC = """# Bugfix: the widget refused to start

**Branch:** `k3d-manager-v1.0.0`
**Scope:** one thing, and the sentence
wraps onto a second line.

---

## Problem

The widget returns 403 where a 404 was expected, so the operator reads it as
a missing path.

```bash
kubectl get widget   # this transcript must not be embedded
## Not a real heading, it is inside a fence
```

## Fix

Grant the prefix.
"""


class TestExtraction:
    def test_title_is_the_h1(self):
        title, _ = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert title == "Bugfix: the widget refused to start"

    def test_lead_is_the_problem_prose_not_the_metadata(self):
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert "The widget returns 403" in text
        assert "**Branch:**" not in text
        assert "k3d-manager-v1.0.0" not in text

    def test_metadata_continuation_line_is_not_lead_prose(self):
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert "wraps onto a second line" not in text

    def test_horizontal_rule_is_not_lead_prose(self):
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert "---" not in text

    def test_fenced_transcript_is_excluded(self):
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert "kubectl get widget" not in text

    def test_a_heading_inside_a_fence_is_not_a_heading(self):
        """Fence tracking is load-bearing: a ## line in a transcript must not be embedded."""
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert "Not a real heading" not in text

    def test_h2_headings_are_embedded(self):
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert "Problem" in text and "Fix" in text

    def test_title_falls_back_to_the_filename(self):
        title, text = pa.doc_embed_text("docs/bugs/no-heading-here.md", "just prose\n")
        assert title == "no heading here"
        assert text.startswith("no heading here")

    def test_extraction_is_a_small_fraction_of_the_file(self):
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert len(text) < len(BUG_DOC)

    def test_lead_is_capped(self):
        raw = "# t\n\n" + ("word " * 500) + "\n"
        _, text = pa.doc_embed_text("docs/bugs/x.md", raw)
        assert len(text) <= len("t\n") + pa.LEAD_MAX_CHARS + 1


class TestHashing:
    def test_hash_is_stable(self):
        _, text = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        assert pa.content_hash(text) == pa.content_hash(text)

    def test_hash_changes_when_the_embedded_text_changes(self):
        _, a = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        _, b = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC.replace("403", "401"))
        assert pa.content_hash(a) != pa.content_hash(b)

    def test_body_only_edit_does_not_change_the_hash(self):
        """A transcript edit cannot change the vector, so it must not trigger a re-embed."""
        edited = BUG_DOC.replace("kubectl get widget", "kubectl get widget -o yaml")
        _, a = pa.doc_embed_text("docs/bugs/x.md", BUG_DOC)
        _, b = pa.doc_embed_text("docs/bugs/x.md", edited)
        assert pa.content_hash(a) == pa.content_hash(b)


def _git_repo(tmp_path):
    root = tmp_path / "repo"
    root.mkdir()
    subprocess.run(["git", "init", "-q", "-b", "main"], cwd=root, check=True)
    subprocess.run(["git", "config", "user.email", "test@example.invalid"], cwd=root, check=True)
    subprocess.run(["git", "config", "user.name", "Test"], cwd=root, check=True)
    for tree in ("bugs", "issues", "plans", "retro"):
        path = root / "docs" / tree / "archive" / "seed.md"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"# {tree}\n\nseed prose\n")
    (root / "README.md").write_text("not corpus\n")
    subprocess.run(["git", "add", "."], cwd=root, check=True)
    subprocess.run(["git", "commit", "-qm", "seed"], cwd=root, check=True)
    return root


def test_ref_reads_committed_branch_not_worktree(tmp_path):
    root = _git_repo(tmp_path)
    subprocess.run(["git", "switch", "-qc", "feature"], cwd=root, check=True)
    extra = root / "docs/bugs/feature.md"
    extra.write_text("# feature\n\ncommitted feature\n")
    subprocess.run(["git", "add", "."], cwd=root, check=True)
    subprocess.run(["git", "commit", "-qm", "feature"], cwd=root, check=True)
    subprocess.run(["git", "switch", "-q", "main"], cwd=root, check=True)
    (root / "docs/bugs/working.md").write_text("# working\n\nnot committed\n")
    names = {row[0] for row in pa.iter_corpus(root, ref="feature")}
    assert "docs/bugs/feature.md" in names
    assert "docs/bugs/working.md" not in names
    assert "docs/bugs/archive/seed.md" in names


def test_ref_cat_file_starts_once(tmp_path, monkeypatch):
    root = _git_repo(tmp_path)
    calls = []
    original = pa.subprocess.Popen

    def counted(*args, **kwargs):
        calls.append(args[0])
        return original(*args, **kwargs)

    monkeypatch.setattr(pa.subprocess, "Popen", counted)
    pa.iter_corpus(root, ref="HEAD")
    assert [command[:3] for command in calls if command[1] == "cat-file"] == [
        ["git", "cat-file", "--batch"]
    ]


@pytest.mark.parametrize("status", ["FIXED", "CLOSED", "RESOLVED", "DONE", "WONTFIX",
                                     "WON'T FIX", "SUPERSEDED", "DUPLICATE", "WITHDRAWN", "OBSOLETE", "COMPLETE", "COMPLETED", "✅ RESOLVED 2026-08-28", "**WITHDRAWN (2026-06-12).**", "VERIFIED live 2026-10-09",
                                     "LIVE-VERIFIED now", "Fixed on 2026-10-09", "Fixed in v1.0.0"])
def test_doc_meta_closed_status_prefixes(status):
    assert pa.doc_meta(f"**Status:** {status}\n") == ("unset", "closed")


def test_doc_meta_open_and_unknown_states():
    assert pa.doc_meta("**Status:** OPEN — no release\n") == ("unset", "open")
    assert pa.doc_meta("**Status:** OPEN — fix landed\n") == ("unset", "open")
    assert pa.doc_meta("**Status:** REVERTED — not on the closed list\n") == ("unset", "open")
    assert pa.doc_meta("**Status:** IMPLEMENTED — no release\n") == ("unset", "closed")  # agent-audit: allow assert-removed IMPLEMENTED now classifies as closed by design
    assert pa.doc_meta("# bug\nno status\n") == ("unset", "unknown")
    assert pa.doc_meta("Status: FIXED\n") == ("unset", "closed")
    assert pa.doc_meta("## Status\n\nFixed on 2026-10-09\n") == ("unset", "closed")


@pytest.mark.parametrize(("status", "expected", "verified"), [
    ("OPEN", "open", False),
    ("OPEN — spec ready", "open", False),
    ("IMPLEMENTED — landed abc", "fixed", False),
    ("LANDED `744847f6` 2026-10-23 — E1 green", "fixed", False),
    ("VERIFIED — live", "fixed", True),
    ("LIVE-VERIFIED", "fixed", True),
    ("FIXED", "fixed", False),
    ("DEFERRED to v1.48.1", "deferred", False),
])
def test_doc_status_classifies_without_changing_doc_meta(status, expected, verified):
    text = f"**Priority:** P2\n**Status:** {status}\n"
    assert pa.doc_status(text) == ("P2", expected, verified)
    old_state = "closed" if status.startswith(("FIXED", "VERIFIED", "LIVE-VERIFIED", "IMPLEMENTED", "LANDED")) else "open"
    assert pa.doc_meta(text) == ("P2", old_state)


def test_investigation_evidence_shared_parser_validates_shape_and_calendar_date():
    text = ("**Verification type:** investigation\n"
            "**Live investigation evidence:** 2026-10-28 · source operator · "
            "reference docs/issues/proof.md · env local · scenario health · proves m1,m3\n")
    parsed = pa.doc_investigation_evidence(text)
    assert parsed["date"] == "2026-10-28" and parsed["reference"] == "docs/issues/proof.md"
    assert pa.doc_investigation_evidence(text.replace("2026-10-28", "2026-02-30")) is None
    assert pa.doc_investigation_evidence(text.replace("Verification type:** investigation", "Verification type:** implementation")) is None
    assert pa.doc_investigation_evidence(text + "**Fix commit:** `abcdef1234567`\n") is None


def test_doc_status_classifies_missing_status_as_unknown():
    assert pa.doc_status("**Priority:** P1\nno status\n") == ("P1", "unknown", False)


@pytest.mark.parametrize(("status", "expected"), [
    ("LIVE-VERIFIED — hub proof", "live"),
    ("VERIFIED — offline checks", "verified"),
    ("IMPLEMENTED — landed", ""),
    ("OPEN — spec ready", ""),
])
def test_doc_verification_classifies_the_verification_ladder(status, expected):
    assert pa.doc_verification(f"**Status:** {status}\n") == expected


def test_doc_meta_priority_wins_and_only_first_line_counts():
    assert pa.doc_meta("**Priority:** P1 — urgent\n**Severity:** P2\n") == ("P1", "unknown")
    assert pa.doc_meta("**Priority:** P3\n**Priority:** P0\n") == ("P3", "unknown")
    assert pa.doc_meta("**Severity:** high\n") == ("unset", "unknown")


def test_corpus_indexed_at_sql(monkeypatch):
    calls = []

    def capture(sql, timeout=600):
        calls.append((sql, timeout))
        return "2026-12-06T21:00:00Z\n"

    monkeypatch.setattr(pa, "run_sql", capture)
    assert pa.corpus_indexed_at() == "2026-12-06T21:00:00Z"
    assert len(calls) == 1
    sql, timeout = calls[0]
    assert "max(indexed_at)" in sql
    assert "AT TIME ZONE 'UTC'" in sql
    assert "to_char" in sql
    assert f"FROM {pa.TABLE}" in sql
    assert timeout == 10

    for output in ("", "\n"):
        monkeypatch.setattr(pa, "run_sql", lambda _sql, timeout=600, out=output: out)
        assert pa.corpus_indexed_at() is None


@pytest.mark.parametrize("value", ["dispatch", "fix running", "live check", "scheduled run", "investigation", "operator decision"])
def test_doc_waiting_on_accepts_six_words_and_optional_real_date(value):
    assert pa.doc_waiting_on(f"**Waiting on:** {value.upper()}\n") == (value, "-")
    assert pa.doc_waiting_on(f"**Waiting on:** {value} — since 2026-11-06\n") == (value, "2026-11-06")


def test_doc_waiting_on_limits_header_and_sanitizes_labels():
    below = "# bug\n## Problem\n**Waiting on:** live check\n"
    assert pa.doc_waiting_on(below) == ("not stated", "-")
    assert pa.doc_waiting_on("# bug\n**Waiting on:** dispatch\n## Problem\n**Waiting on:** investigation\n") == ("dispatch", "-")
    assert pa.doc_waiting_on('**Waiting on:** live check\", evil=\"1\n') == ("invalid", "-")
    assert pa.doc_waiting_on("**Waiting on:** live check — since 2026-13-40\n") == ("live check", "-")


def test_doc_release_uses_branch_or_added_release():
    assert pa.doc_release("**Branch:** k3d-manager-v1.42.0\n") == ("v1.42.0", "branch_line")
    assert pa.doc_release("**Branch:** target **v1.44.0**\n") == ("v1.44.0", "branch_line")
    assert pa.doc_release("no branch", "v1.41.0") == ("v1.41.0", "added_tag")
    assert pa.doc_release("no branch") == ("unknown", "unknown")


def test_corpus_fingerprint_changes_with_blob(tmp_path):
    root = _git_repo(tmp_path)
    first = pa.corpus_fingerprint(root, "HEAD")
    path = root / "docs/bugs/new.md"
    path.write_text("# new\n\nnew prose\n")
    subprocess.run(["git", "add", "."], cwd=root, check=True)
    subprocess.run(["git", "commit", "-qm", "new"], cwd=root, check=True)
    assert pa.corpus_fingerprint(root, "HEAD") != first


def _large_repo(tmp_path, per_tree=500):
    root = tmp_path / "large"
    root.mkdir()
    subprocess.run(["git", "init", "-q", "-b", "main"], cwd=root, check=True)
    subprocess.run(["git", "config", "user.email", "test@example.invalid"], cwd=root, check=True)
    subprocess.run(["git", "config", "user.name", "Test"], cwd=root, check=True)
    body = "\n".join(f"## Section {n}\n\n" + "prose " * 200 for n in range(6))
    for tree in ("bugs", "issues", "plans", "retro"):
        for n in range(per_tree):
            sub = "archive/" if n % 10 == 0 else ""
            path = root / "docs" / tree / f"{sub}doc-{n:04d}.md"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f"# {tree} {n}\n\nLead paragraph {n}.\n\n{body}\n")
    (root / "docs" / "guides").mkdir(parents=True)
    (root / "docs" / "guides" / "not-corpus.md").write_text("# guide\n")
    (root / "README.md").write_text("not corpus\n")
    subprocess.run(["git", "add", "."], cwd=root, check=True)
    subprocess.run(["git", "commit", "-qm", "seed"], cwd=root, check=True)
    return root


def test_ref_matches_worktree_on_a_realistic_corpus(tmp_path):
    """2,000 docs: more object IDs than a pipe buffer holds, and contents far larger than one."""
    import threading
    root = _large_repo(tmp_path)
    result = {}
    worker = threading.Thread(target=lambda: result.update(docs=pa.iter_corpus(root, ref="HEAD")), daemon=True)
    worker.start()
    worker.join(timeout=60)
    assert not worker.is_alive(), "iter_corpus(ref=...) hung reading a realistic corpus"
    assert len(result["docs"]) == 2000
    assert result["docs"] == pa.iter_corpus(root)
    assert "docs/guides/not-corpus.md" not in {row[0] for row in result["docs"]}


class TestEscaping:
    @pytest.mark.parametrize(
        "raw,expected",
        [
            ("a\tb", "a\\tb"),
            ("a\nb", "a\\nb"),
            ("a\rb", "a\\rb"),
            ("a\\b", "a\\\\b"),
        ],
    )
    def test_copy_escape(self, raw, expected):
        assert pa.copy_escape(raw) == expected

    def test_backslash_is_escaped_before_the_others(self):
        """Escaping \\ last would turn a literal \\t into a tab on load."""
        assert pa.copy_escape("a\\tb") == "a\\\\tb"

    def test_vector_literal_is_bracketed_floats(self):
        assert pa.vector_literal([1, 0.5]) == "[1.0,0.5]"


class TestPsqlInvocation:
    def test_password_is_never_in_argv(self):
        argv = pa._psql_argv()
        joined = " ".join(argv)
        assert "$POSTGRES_USER" in joined
        assert "PGPASSWORD" not in joined
        assert "--password" not in joined

    def test_reads_sql_from_stdin(self):
        argv = pa._psql_argv()
        assert "-i" in argv
        assert argv[-1].endswith("-f -")

    def test_on_error_stop_is_set(self):
        assert "ON_ERROR_STOP=1" in pa._psql_argv()[-1]


class TestFailureModes:
    def test_missing_credential_raises_embeddings_unavailable(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "")
        monkeypatch.setattr(pa, "KEYCHAIN_ITEMS", ())
        monkeypatch.setattr(pa, "vault_api_key", _vault_raises("no cluster"))
        with pytest.raises(pa.EmbeddingsUnavailable):
            pa.api_key()

    def test_every_failure_is_catchable_as_retrieval_unavailable(self):
        assert issubclass(pa.EmbeddingsUnavailable, pa.RetrievalUnavailable)
        assert issubclass(pa.StoreUnavailable, pa.RetrievalUnavailable)

    def test_search_of_empty_text_makes_no_call(self, monkeypatch):
        def explode(*_a, **_k):
            raise AssertionError("must not embed an empty query")

        monkeypatch.setattr(pa, "embed_batch", explode)
        assert pa.search("   ") == []

    def test_wrong_dimension_is_rejected(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        _stub_urlopen(monkeypatch, {"embedding": {"values": [0.0] * 5}})
        with pytest.raises(pa.EmbeddingsUnavailable, match="dimension 5"):
            pa.embed_batch(["one"])

    def test_a_response_without_an_embedding_is_rejected(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        _stub_urlopen(monkeypatch, {})
        with pytest.raises(pa.EmbeddingsUnavailable, match="dimension 0"):
            pa.embed_batch(["one"])

    def test_oversized_batch_is_refused_before_the_call(self, monkeypatch):
        def explode(*_a, **_k):
            raise AssertionError("must not call the API")

        monkeypatch.setattr(pa.urllib.request, "urlopen", explode)
        with pytest.raises(ValueError):
            pa.embed_batch(["x"] * (pa.EMBED_BATCH + 1))

    def test_http_403_is_not_retried(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        calls = []

        def raise_403(*_a, **_k):
            calls.append(1)
            raise urllib.error.HTTPError("u", 403, "Forbidden", {}, None)

        monkeypatch.setattr(pa.urllib.request, "urlopen", raise_403)
        with pytest.raises(pa.EmbeddingsUnavailable, match="403"):
            pa.embed_batch(["one"])
        assert len(calls) == 1

    def test_the_key_is_sent_as_a_header_not_a_query_parameter(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        request = pa._embed_request("one", "RETRIEVAL_DOCUMENT", "unused-test-value")
        assert "unused-test-value" not in request.full_url
        assert request.get_header("X-goog-api-key") == "unused-test-value"

    def test_the_request_targets_embedcontent_and_pins_the_column_width(self):
        request = pa._embed_request("one", "RETRIEVAL_DOCUMENT", "unused-test-value")
        assert request.full_url.endswith(":embedContent")
        assert "batchEmbedContents" not in request.full_url
        payload = json.loads(request.data.decode("utf-8"))
        assert payload["outputDimensionality"] == pa.EMBED_DIM
        assert payload["content"]["parts"] == [{"text": "one"}]

    def test_every_text_gets_its_own_request_and_order_is_preserved(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        seen = []

        class _Resp:
            def __init__(self, payload):
                self._payload = payload

            def __enter__(self):
                return self

            def __exit__(self, *_a):
                return False

            def read(self):
                return json.dumps(self._payload).encode()

        def capture(request, **_k):
            seen.append(json.loads(request.data.decode("utf-8"))["content"]["parts"][0]["text"])
            index = float(len(seen))
            return _Resp({"embedding": {"values": [index] * pa.EMBED_DIM}})

        monkeypatch.setattr(pa.urllib.request, "urlopen", capture)
        monkeypatch.setattr(pa.time, "sleep", lambda *_a: None)
        vectors = pa.embed_batch(["alpha", "beta", "gamma"])
        assert seen == ["alpha", "beta", "gamma"]
        assert [vector[0] for vector in vectors] == [1.0, 2.0, 3.0]

    def test_a_429_is_retried_for_the_delay_the_server_asks_for(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        slept = []
        monkeypatch.setattr(pa.time, "sleep", lambda seconds: slept.append(seconds))
        attempts = []

        class _Resp:
            def __enter__(self):
                return self

            def __exit__(self, *_a):
                return False

            def read(self):
                return json.dumps({"embedding": {"values": [0.5] * pa.EMBED_DIM}}).encode()

        def throttle_once(_request, **_k):
            attempts.append(1)
            if len(attempts) == 1:
                body = json.dumps(
                    {"error": {"details": [{"@type": "RetryInfo", "retryDelay": "31s"}]}}
                ).encode()
                raise urllib.error.HTTPError(
                    "https://example.invalid", 429, "Too Many Requests",
                    {"Content-Type": "application/json"}, io.BytesIO(body),
                )
            return _Resp()

        monkeypatch.setattr(pa.urllib.request, "urlopen", throttle_once)
        vectors = pa.embed_batch(["one"])
        assert len(vectors) == 1
        assert 31.0 in slept

    def test_an_exhausted_quota_names_the_quota_in_the_error(self, monkeypatch):
        """The message a human reads must say which limit was hit.

        A per-minute throttle and a spent per-day allowance both surface as 429. The
        distinction decides whether the run should be retried now or resumed after a reset,
        and it lives only in the response body -- which the exhausted path did not read.
        """
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        slept = []
        monkeypatch.setattr(pa.time, "sleep", lambda seconds: slept.append(seconds))
        body = json.dumps(
            {
                "error": {
                    "code": 429,
                    "details": [
                        {
                            "@type": "type.googleapis.com/google.rpc.QuotaFailure",
                            "violations": [
                                {"quotaId": "EmbedContentRequestsPerDayPerProjectPerModel-FreeTier"}
                            ],
                        },
                        {"@type": "type.googleapis.com/google.rpc.RetryInfo", "retryDelay": "3600s"},
                    ],
                }
            }
        ).encode()

        def always_throttled(_request, **_k):
            raise urllib.error.HTTPError(
                "https://example.invalid", 429, "Too Many Requests",
                {"Content-Type": "application/json"}, io.BytesIO(body),
            )

        monkeypatch.setattr(pa.urllib.request, "urlopen", always_throttled)
        with pytest.raises(pa.EmbeddingsUnavailable) as caught:
            pa.embed_batch(["one"], attempts=2)
        message = str(caught.value)
        assert "429" in message
        assert "EmbedContentRequestsPerDayPerProjectPerModel-FreeTier" in message
        assert "3600s" in message
        assert "exceeds max backoff 64s" in message
        assert all(seconds <= pa.EMBED_MAX_BACKOFF for seconds in slept)
        assert slept == []

    def test_requests_are_paced_between_texts(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "unused-test-value")
        slept = []
        monkeypatch.setattr(pa.time, "sleep", lambda seconds: slept.append(seconds))
        monkeypatch.setattr(pa, "EMBED_MIN_INTERVAL", 0.6)

        class _Resp:
            def __enter__(self):
                return self

            def __exit__(self, *_a):
                return False

            def read(self):
                return json.dumps({"embedding": {"values": [0.5] * pa.EMBED_DIM}}).encode()

        monkeypatch.setattr(pa.urllib.request, "urlopen", lambda *_a, **_k: _Resp())
        pa.embed_batch(["alpha", "beta", "gamma"])
        assert slept == [0.6, 0.6]


class TestSearchSql:
    def test_limit_is_clamped_and_never_interpolated_raw(self, monkeypatch):
        monkeypatch.setattr(pa, "embed_batch", lambda *_a, **_k: [[0.25] * pa.EMBED_DIM])
        captured = {}

        def fake_run_sql(sql, **_k):
            captured["sql"] = sql
            return "[]"

        monkeypatch.setattr(pa, "run_sql", fake_run_sql)
        pa.search("anything", k=10_000)
        assert "LIMIT 50" in captured["sql"]

    def test_scores_and_paths_are_returned_best_first(self, monkeypatch):
        monkeypatch.setattr(pa, "embed_batch", lambda *_a, **_k: [[0.25] * pa.EMBED_DIM])
        monkeypatch.setattr(
            pa, "run_sql",
            lambda *_a, **_k: json.dumps(
                [{"score": 0.9, "path": "docs/bugs/a.md", "title": "A"},
                 {"score": 0.4, "path": "docs/bugs/b.md", "title": "B"}]
            ),
        )
        assert pa.search("q", k=2) == [
            (0.9, "docs/bugs/a.md", "A"),
            (0.4, "docs/bugs/b.md", "B"),
        ]


def _stub_urlopen(monkeypatch, payload):
    class _Resp:
        def __enter__(self):
            return self

        def __exit__(self, *_a):
            return False

        def read(self):
            return json.dumps(payload).encode()

    monkeypatch.setattr(pa.urllib.request, "urlopen", lambda *_a, **_k: _Resp())


def _vault_raises(message):
    def _raise():
        raise pa.EmbeddingsUnavailable(message)

    return _raise


class TestVaultFallback:
    """The third credential source: one copy in the hub Vault.

    These tests exist because the Vault path handles two secrets at once — the root token and
    the API key — and the whole point of its shape is that neither reaches an argv. An
    assertion on the argv is the only thing that keeps a later "simplify" from piping the token
    through a shell.
    """

    def test_the_root_token_is_not_in_the_exec_argv(self):
        argv = pa.vault_argv()
        assert "VAULT_TOKEN" not in " ".join(argv[:-3])
        assert "read -r VAULT_TOKEN" in argv[-3]

    def test_the_secret_path_is_a_positional_argument_not_interpolated(self):
        argv = pa.vault_argv()
        assert argv[-1] == pa.VAULT_SECRET_PATH
        assert pa.VAULT_SECRET_PATH not in argv[-3]
        assert '"$1"' in argv[-3]

    def test_the_exec_reads_the_token_from_stdin(self, monkeypatch):
        captured = {}

        class Proc:
            returncode = 0
            stdout = "the-key\n"
            stderr = ""

        monkeypatch.setattr(pa, "_vault_root_token", lambda: "root-token-test-value")
        monkeypatch.setattr(
            pa.subprocess, "run",
            lambda argv, **kw: captured.update(argv=argv, input=kw.get("input")) or Proc(),
        )
        assert pa.vault_api_key() == "the-key"
        assert captured["input"] == "root-token-test-value\n"
        assert "root-token-test-value" not in " ".join(captured["argv"])

    def test_a_path_with_shell_syntax_is_refused_before_any_call(self, monkeypatch):
        def explode(*_a, **_k):
            raise AssertionError("must not run kubectl for a rejected path")

        monkeypatch.setattr(pa.subprocess, "run", explode)
        monkeypatch.setattr(pa, "VAULT_SECRET_PATH", "embeddings/gemini; rm -rf /")
        with pytest.raises(pa.EmbeddingsUnavailable, match="not a plain KV path"):
            pa.vault_api_key()

    def test_an_empty_field_is_not_returned_as_a_credential(self, monkeypatch):
        class Proc:
            returncode = 0
            stdout = "\n"
            stderr = ""

        monkeypatch.setattr(pa, "_vault_root_token", lambda: "root-token-test-value")
        monkeypatch.setattr(pa.subprocess, "run", lambda *_a, **_k: Proc())
        with pytest.raises(pa.EmbeddingsUnavailable, match="has no api_key value"):
            pa.vault_api_key()

    def test_the_root_token_is_decoded_in_process(self, monkeypatch):
        class Proc:
            returncode = 0
            stdout = "cm9vdC10b2tlbi10ZXN0LXZhbHVl"
            stderr = ""

        captured = {}
        monkeypatch.setattr(
            pa.subprocess, "run",
            lambda argv, **kw: captured.update(argv=argv) or Proc(),
        )
        assert pa._vault_root_token() == "root-token-test-value"
        assert "base64" not in " ".join(captured["argv"])

    def test_vault_is_tried_only_after_env_and_keychain(self, monkeypatch):
        order = []
        monkeypatch.setenv(pa.KEY_ENV, "")
        monkeypatch.setattr(pa, "KEYCHAIN_ITEMS", ("k3dm-embeddings-api-key",))

        class Missing:
            returncode = 44
            stdout = ""
            stderr = "not found"

        def keychain(*_a, **_k):
            order.append("keychain")
            return Missing()

        def vault():
            order.append("vault")
            return "vault-supplied-value"

        monkeypatch.setattr(pa.subprocess, "run", keychain)
        monkeypatch.setattr(pa, "vault_api_key", vault)
        assert pa.api_key() == "vault-supplied-value"
        assert order == ["keychain", "vault"]

    def test_the_env_var_short_circuits_every_other_source(self, monkeypatch):
        def explode(*_a, **_k):
            raise AssertionError("must not consult the keychain or Vault")

        monkeypatch.setenv(pa.KEY_ENV, "env-supplied-value")
        monkeypatch.setattr(pa.subprocess, "run", explode)
        monkeypatch.setattr(pa, "vault_api_key", explode)
        assert pa.api_key() == "env-supplied-value"

    def test_the_failure_message_names_all_three_sources(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "")
        monkeypatch.setattr(pa, "KEYCHAIN_ITEMS", ("k3dm-embeddings-api-key",))

        class Denied:
            returncode = 36
            stdout = ""
            stderr = ""

        monkeypatch.setattr(pa.subprocess, "run", lambda *_a, **_k: Denied())
        monkeypatch.setattr(pa, "vault_api_key", _vault_raises("cluster unreachable"))
        with pytest.raises(pa.EmbeddingsUnavailable) as caught:
            pa.api_key()
        message = str(caught.value)
        assert pa.KEY_ENV in message
        assert "errSecInteractionNotAllowed" in message
        assert "hub Vault: cluster unreachable" in message

    def test_the_rc36_hint_names_the_fix_not_a_second_item(self, monkeypatch):
        """rc 36 is an access-control problem on one item, not a missing second item.

        The remedy is widening that item's partition list. Telling the operator to create a
        duplicate k3dm-owned item instead puts the same key in two places on one machine,
        which doubles rotation and survives nothing extra, so the hint must not suggest it.
        """
        monkeypatch.setenv(pa.KEY_ENV, "")
        monkeypatch.setattr(pa, "KEYCHAIN_ITEMS", ("gemini-cli-api-key",))

        class Denied:
            returncode = 36
            stdout = ""
            stderr = ""

        def keychain(argv, **_kwargs):
            assert argv[:2] == ["security", "find-generic-password"]
            assert argv[3] == "gemini-cli-api-key"
            return Denied()

        monkeypatch.setattr(pa.subprocess, "run", keychain)
        monkeypatch.setattr(pa, "vault_api_key", _vault_raises("cluster unreachable"))
        with pytest.raises(pa.EmbeddingsUnavailable) as caught:
            pa.api_key()
        message = str(caught.value)
        assert "show-keychain-info" in message
        assert "unlock-keychain" in message
        assert message.index("show-keychain-info") < message.index("set-generic-password-partition-list")
        assert "errSecInteractionNotAllowed" in message
        assert "set-generic-password-partition-list" in message
        assert "gemini-cli-api-key" in message
        assert "add-generic-password" not in message

    def test_the_rc44_hint_does_not_suggest_lock_recovery(self, monkeypatch):
        monkeypatch.setenv(pa.KEY_ENV, "")
        monkeypatch.setattr(pa, "KEYCHAIN_ITEMS", ("gemini-cli-api-key",))

        class Missing:
            returncode = 44
            stdout = ""
            stderr = ""

        def keychain(argv, **_kwargs):
            assert argv[:2] == ["security", "find-generic-password"]
            assert argv[3] == "gemini-cli-api-key"
            return Missing()

        monkeypatch.setattr(pa.subprocess, "run", keychain)
        monkeypatch.setattr(pa, "vault_api_key", _vault_raises("cluster unreachable"))
        with pytest.raises(pa.EmbeddingsUnavailable) as caught:
            pa.api_key()
        message = str(caught.value)
        assert "rc 44" in message
        assert "show-keychain-info" not in message
        assert "unlock-keychain" not in message


class TestExecFailureDetail:
    """``kubectl exec`` appends its own last line, so the last line is never the real error.

    This was a live defect, not a hypothetical: a Vault read of an unwritten path reported
    ``command terminated with exit code 2`` and hid ``No value found at secret/data/...``.
    """

    class _Proc:
        def __init__(self, stderr="", stdout="", returncode=1):
            self.stderr = stderr
            self.stdout = stdout
            self.returncode = returncode

    def test_kubectls_own_trailer_is_not_the_reported_reason(self):
        proc = self._Proc(
            stderr="No value found at secret/data/embeddings/gemini\n"
                   "command terminated with exit code 2\n",
            returncode=2,
        )
        assert pa._exec_detail(proc) == "No value found at secret/data/embeddings/gemini"

    def test_the_most_specific_pod_line_wins_when_several_are_emitted(self):
        proc = self._Proc(
            stderr="psql:<stdin>:3: ERROR:  relation does not exist\n"
                   "psql:<stdin>:4: ERROR:  current transaction is aborted\n"
                   "command terminated with exit code 1\n",
        )
        assert "transaction is aborted" in pa._exec_detail(proc)

    def test_a_silent_failure_falls_back_to_the_exit_code(self):
        assert pa._exec_detail(self._Proc(returncode=7)) == "rc 7"

    def test_a_trailer_only_failure_still_reports_something_useful(self):
        proc = self._Proc(stderr="command terminated with exit code 2\n", returncode=2)
        assert pa._exec_detail(proc) == "rc 2"

    def test_the_store_error_reports_the_pod_message(self, monkeypatch):
        proc = self._Proc(
            stderr="psql:<stdin>:1: ERROR:  syntax error\n"
                   "command terminated with exit code 1\n",
        )
        monkeypatch.setattr(pa.subprocess, "run", lambda *_a, **_k: proc)
        with pytest.raises(pa.StoreUnavailable, match="syntax error"):
            pa.run_sql("SELECT 1;")


@pytest.mark.parametrize("header", ["**Fix commit:** not-a-sha", "**Fix commit:**", "**FIX COMMIT:** broken", "**Fix commit:** `abcdef1234567`"])
def test_investigation_rejects_any_explicit_fix_header(header):
    text = ("**Verification type:** investigation\n"
            "**Live investigation evidence:** 2026-10-28 · source operator · "
            "reference opaque-proof · env local · scenario health · proves m1\n")
    assert pa.doc_investigation_evidence(text + header + "\n") is None
    assert pa.doc_has_fix_commit(text + header + "\n")


@pytest.mark.parametrize("decision,arrow", [("carry", "→"), ("patch", "→"), ("carry", "->"), ("patch", "->")])
def test_doc_release_triage_overrides_added_and_branch(decision, arrow):
    text = f"**Branch:** k3d-manager-v1.44.0\n**Triage:** {decision} {arrow} v1.45.0 — operator\n"
    assert pa.doc_release(text, "v1.44.0") == ("v1.45.0", "triage_line")


def test_doc_release_patch_overrides_branch():
    text = "**Branch:** k3d-manager-v1.44.0\n**Triage:** patch → v1.44.1\n"
    assert pa.doc_release(text) == ("v1.44.1", "triage_line")


def test_doc_release_triage_overrides_release_and_release_overrides_branch():
    text = "**Release:** v1.44.1 — planned\n**Branch:** k3d-manager-v1.44.0\n"
    assert pa.doc_release(text, "v1.43.0") == ("v1.44.1", "release_line")
    assert pa.doc_release(text + "**Triage:** carry → v1.45.0\n") == ("v1.45.0", "triage_line")


@pytest.mark.parametrize("triage", ["passed over", "close", "status corrected"])
@pytest.mark.parametrize("release", ["P3 batch", "deferred to v1.45.0", "TBD", "carried to v1.44.0 unless later"])
def test_doc_release_ignores_free_form_metadata(triage, release):
    text = f"**Triage:** {triage}\n**Release:** {release}\n"
    assert pa.doc_release(text, "v1.43.0") == ("v1.43.0", "added_tag")
    assert pa.doc_release(text + "**Branch:** k3d-manager-v1.44.0\n") == ("v1.44.0", "branch_line")


def test_embedding_request_counts_sent_and_success(monkeypatch):
    class Response:
        def __enter__(self):
            return self

        def __exit__(self, *_args):
            return False

        def read(self):
            return json.dumps({"embedding": {"values": [0.5] * pa.EMBED_DIM}}).encode()

    monkeypatch.setattr(pa.urllib.request, "urlopen", lambda *_a, **_k: Response())
    vector = pa.embed_batch(["marked-private-text"], credential="marked-private-key")[0]
    assert len(vector) == pa.EMBED_DIM
    counts = pa.embed_usage.today()
    assert counts["sent"] == 1 and counts["ok"] == 1
    assert "marked-private-text" not in Path(__import__("os").environ["K3DM_EMBED_USAGE"]).read_bytes().decode("latin1")
    assert "marked-private-key" not in Path(__import__("os").environ["K3DM_EMBED_USAGE"]).read_bytes().decode("latin1")


def test_embedding_request_counts_minute_throttle_then_success(monkeypatch):
    calls = []

    class Response:
        def __enter__(self):
            return self

        def __exit__(self, *_args):
            return False

        def read(self):
            return json.dumps({"embedding": {"values": [0.5] * pa.EMBED_DIM}}).encode()

    def opener(*_args, **_kwargs):
        calls.append(1)
        if len(calls) == 1:
            body = b'{"error":{"details":[{"@type":"type.googleapis.com/google.rpc.QuotaFailure","violations":[{"quotaId":"EmbedContentRequestsPerMinutePerProjectPerModel-FreeTier"}]}]}}'
            raise urllib.error.HTTPError("http://127.0.0.1:9/stub", 429, "throttled", {}, io.BytesIO(body))
        return Response()

    monkeypatch.setattr(pa.urllib.request, "urlopen", opener)
    monkeypatch.setattr(pa.time, "sleep", lambda _seconds: None)
    pa.embed_batch(["safe"], credential="safe", attempts=2)
    counts = pa.embed_usage.today()
    assert (counts["sent"], counts["minute_limit"], counts["ok"]) == (2, 1, 1)


def test_embed_one_preserves_unexpected_answer_exception(monkeypatch):
    error = __import__("http").client.IncompleteRead(b"partial", 9)
    monkeypatch.setattr(pa.urllib.request, "urlopen", lambda *_a, **_k: (_ for _ in ()).throw(error))
    with pytest.raises(__import__("http").client.IncompleteRead) as caught:
        pa._embed_one("safe", "RETRIEVAL_DOCUMENT", "safe", 1)
    assert caught.value is error
    assert pa.embed_usage.today()["no_answer"] == 1


def _gemini(monkeypatch, *answers):
    """Each request gets the next answer: a body, a status with a quota name, or an exception."""
    left = list(answers)

    class Response:
        def __init__(self, body):
            self.body = body

        def __enter__(self):
            return self

        def __exit__(self, *_args):
            return False

        def read(self):
            if isinstance(self.body, BaseException):
                raise self.body
            return self.body

    def opener(*_args, **_kwargs):
        answer = left.pop(0)
        if isinstance(answer, tuple):
            body = json.dumps({"error": {"message": "marked-body", "details": [{"violations": [{"quotaId": answer[1]}] if answer[1] else []}]}})
            raise urllib.error.HTTPError("http://127.0.0.1:9/stub", answer[0], "x", {}, io.BytesIO(body.encode()))
        return Response(answer)

    monkeypatch.setattr(pa.urllib.request, "urlopen", opener)
    monkeypatch.setattr(pa.time, "sleep", lambda _seconds: None)


GOOD_ANSWER = json.dumps({"embedding": {"values": [0.5] * pa.EMBED_DIM}}).encode()
PER_DAY = "EmbedContentRequestsPerDayPerProjectPerModel-FreeTier"


def _counted():
    return {kind: n for kind, n in pa.embed_usage.today().items() if n and kind != "updated"}


@pytest.mark.parametrize("answers, expected", [
    ([(429, PER_DAY), GOOD_ANSWER], {"sent": 2, "day_limit": 1, "ok": 1}),
    ([(429, ""), GOOD_ANSWER], {"sent": 2, "other_limit": 1, "ok": 1}),
    ([(500, PER_DAY), GOOD_ANSWER], {"sent": 2, "error": 1, "ok": 1}),
    ([urllib.error.URLError("marked-host"), GOOD_ANSWER], {"sent": 2, "no_answer": 1, "ok": 1}),
    ([b"no json", GOOD_ANSWER], {"sent": 2, "no_answer": 1, "ok": 1}),
])
def test_each_try_counts_once_with_its_result(monkeypatch, answers, expected):
    _gemini(monkeypatch, *answers)
    assert pa._embed_one("safe", "RETRIEVAL_DOCUMENT", "safe", 2) == json.loads(GOOD_ANSWER)
    assert _counted() == expected


@pytest.mark.parametrize("answer, kind", [(ConnectionResetError("x"), ConnectionResetError), (b"\xff\xfe\xfa", UnicodeDecodeError)])
def test_a_broken_answer_counts_and_stays_the_same_exception(monkeypatch, answer, kind):
    _gemini(monkeypatch, answer)
    with pytest.raises(kind):
        pa._embed_one("safe", "RETRIEVAL_DOCUMENT", "safe", 3)
    assert _counted() == {"sent": 1, "no_answer": 1}


def test_a_process_that_ends_has_sent_and_no_result(monkeypatch):
    _gemini(monkeypatch, SystemExit(3))
    with pytest.raises(SystemExit):
        pa._embed_one("safe", "RETRIEVAL_DOCUMENT", "safe", 3)
    assert _counted() == {"sent": 1}


def test_both_counts_of_a_request_over_midnight_are_on_the_first_day(monkeypatch):
    from datetime import datetime
    from zoneinfo import ZoneInfo
    before = datetime(2026, 12, 28, 23, 59, 59, tzinfo=ZoneInfo("America/Los_Angeles")).timestamp()
    clock = [before]
    _gemini(monkeypatch, GOOD_ANSWER)
    real = pa.urllib.request.urlopen

    def slow(*args, **kwargs):
        clock[0] = before + 2
        return real(*args, **kwargs)

    monkeypatch.setattr(pa.urllib.request, "urlopen", slow)
    monkeypatch.setattr(pa.time, "time", lambda: clock[0])
    pa._embed_one("safe", "RETRIEVAL_DOCUMENT", "safe", 1)
    first, second = pa.embed_usage.today(before), pa.embed_usage.today(before + 2)
    assert (first["sent"], first["ok"], second["sent"], second["ok"]) == (1, 1, 0, 0)


@pytest.mark.parametrize("fault", ["locked", "folder is a file", "no database"])
def test_a_counter_that_cannot_write_changes_nothing(monkeypatch, tmp_path, capsys, fault):
    import sqlite3
    import time
    target = tmp_path / "marked-folder" / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    lock = None
    if fault == "folder is a file":
        target.parent.write_text("x")
    else:
        target.parent.mkdir()
    if fault == "no database":
        target.write_text("this is not a database, and it is long enough to be read as a wrong header" * 20)
    if fault == "locked":
        pa.embed_usage.record("sent")
        lock = sqlite3.connect(target)
        lock.execute("BEGIN EXCLUSIVE")
    _gemini(monkeypatch, GOOD_ANSWER, GOOD_ANSWER, GOOD_ANSWER)
    begun = time.monotonic()
    vectors = pa.embed_batch(["one", "two", "three"], credential="safe")
    assert time.monotonic() - begun < 2
    if lock:
        lock.close()
    assert len(vectors) == 3 and all(len(vector) == pa.EMBED_DIM for vector in vectors)
    err = capsys.readouterr().err
    # agent-audit: allow assert-removed a busy counter keeps its counts and says nothing; a broken one says one line
    assert err.count("\n") == (0 if fault == "locked" else 1) and "marked-folder" not in err
    if lock:
        pa.embed_usage.record("sent")
        assert _counted() == {"sent": 5, "ok": 3}


def test_nothing_of_a_request_is_kept(monkeypatch, capsys):
    import os
    _gemini(monkeypatch, (429, "marked-quota-PerDay"), GOOD_ANSWER)
    pa.embed_batch(["marked-text"], credential="marked-key", attempts=2)
    file = Path(os.environ["K3DM_EMBED_USAGE"])
    assert _counted() == {"sent": 2, "day_limit": 1, "ok": 1}
    assert b"marked" not in file.read_bytes() and "marked" not in capsys.readouterr().err


def test_doc_release_carry_overrides_added_release():
    assert pa.doc_release("**Triage:** carry → v1.45.0\n", "v1.44.0") == ("v1.45.0", "triage_line")
