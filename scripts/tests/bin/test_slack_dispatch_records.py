"""Offline contract tests for the Slack dispatch record store."""

import concurrent.futures
import stat
from datetime import datetime, timedelta, timezone
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from slack_dispatch import records


@pytest.fixture
def store(tmp_path, monkeypatch):
    root = tmp_path / "jobs" / "slack-dispatch"
    assert root.is_relative_to(tmp_path)
    monkeypatch.setattr(records, "ROOT", root)
    monkeypatch.setattr(records, "RECORDS", root / "records")
    monkeypatch.setattr(records, "EVENTS", root / "events")
    fields = {"requester": "U1", "channel": "C1", "thread_ts": "1.2", "event_id": "ev",
              "kind": "dispatch", "agent": "codex", "model": "", "path": "/repo",
              "rel": "", "commit_sha": "", "spec_blob_sha": "", "slug": "", "parent": "", "role": "build"}
    return root, fields


def test_create_claim_view_and_strict_id(store):
    root, fields = store
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)
    item = records.create(fields, now)
    assert records.S_ID_RE.fullmatch(item["id"])
    assert item["id"].startswith("s1-") and len(item["nonce"]) == 16
    path = root / "records" / f"{item['id']}.json"
    assert stat.S_IMODE(path.stat().st_mode) == 0o600
    assert stat.S_IMODE((root / "records").stat().st_mode) == 0o700
    assert records.claim_view(item) == {key: item[key] for key in
        ("id", "path", "agent", "model", "rel", "commit_sha", "spec_blob_sha", "slug", "parent", "role")}
    before = path.read_bytes()
    with pytest.raises(ValueError):
        records.get(item["id"] + "\n")
    with pytest.raises(ValueError):
        records.get("../s1-12345678")
    assert path.read_bytes() == before


def test_state_graph_and_claim_is_once(store):
    _, fields = store
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)
    item = records.create(fields, now)
    with pytest.raises(records.TransitionError):
        records.transition(item["id"], "taken", now)
    records.transition(item["id"], "approved", now)
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        results = list(pool.map(lambda _: records.claim(now), range(2)))
    assert sum(result is not None for result in results) == 1
    claimed = next(result for result in results if result)
    assert claimed["state"] == "taken"
    assert records._time(claimed["lease_until"]) == now + timedelta(minutes=10)
    record_file = records._record_path(item["id"])
    before = record_file.read_bytes()
    for terminal in ("denied", "exited"):
        with pytest.raises(records.TransitionError):
            records.transition(item["id"], terminal, now)
        assert record_file.read_bytes() == before
    for terminal, prior in (("denied", "pending"), ("refused", "taken"),
                            ("exited", "started"), ("expired", "approved")):
        other = records.create({**fields, "event_id": terminal}, now + timedelta(days=1))
        if prior != "pending":
            records.transition(other["id"], "approved", now + timedelta(days=1))
        if prior in {"taken", "started"}:
            records.transition(other["id"], "taken", now + timedelta(days=1))
        if prior == "started":
            records.transition(other["id"], "started", now + timedelta(days=1))
        records.transition(other["id"], terminal, now + timedelta(days=1))
        with pytest.raises(records.TransitionError):
            records.transition(other["id"], "approved", now + timedelta(days=1))


def test_expiry_rules_terminal_retention_and_event_dedupe(store):
    _, fields = store
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)
    pending = records.create(fields, now - timedelta(hours=1))
    approved = records.create({**fields, "event_id": "2"}, now - timedelta(hours=25))
    records.transition(approved["id"], "approved", now - timedelta(hours=25))
    taken = records.create({**fields, "event_id": "3"}, now - timedelta(minutes=20))
    records.transition(taken["id"], "approved", now - timedelta(minutes=20))
    records.transition(taken["id"], "taken", now - timedelta(minutes=20))
    started = records.create({**fields, "event_id": "4"}, now - timedelta(hours=25))
    records.transition(started["id"], "approved", now - timedelta(hours=25))
    records.transition(started["id"], "taken", now - timedelta(hours=25))
    records.transition(started["id"], "started", now - timedelta(hours=25))
    changed = records.expire(now)
    assert {row["id"]: previous for row, previous in changed} == {
        pending["id"]: "pending", approved["id"]: "approved",
        taken["id"]: "taken", started["id"]: "started"}
    assert not records.seen_event("evt")
    records.mark_event("evt", now - timedelta(days=2))
    assert records.seen_event("evt")
    records.expire(now)
    assert not records.seen_event("evt")
    terminal = records.get(pending["id"])
    terminal["updated_at"] = (now - timedelta(days=8)).isoformat()
    records._write(terminal)
    records.expire(now)
    assert records.get(pending["id"]) is None


def test_atomic_caps_and_note_limit(store):
    _, fields = store
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        results = list(pool.map(lambda i: _create_or_cap(fields, now, str(i)), range(8)))
    assert results.count("created") == 5
    assert results.count("active") == 3
    root, fields = store
    for path in (root / "records").glob("*.json"):
        path.unlink()
    rows = []
    for i in range(10):
        row = records.create({**fields, "event_id": str(i)}, now + timedelta(hours=2))
        records.transition(row["id"], "denied", now + timedelta(hours=2))
        rows.append(row)
    with pytest.raises(records.CapError, match="hourly"):
        records.create(fields, now + timedelta(hours=2))
    # Seed the note counter to the boundary, then verify the seventh note is refused.
    active = records.create({**fields, "event_id": "later"}, now + timedelta(hours=4))
    record = records.get(active["id"])
    record["notes"] = 6
    records._write(record)
    with pytest.raises(records.NoteCapError):
        records.add_note(active["id"], "exited", now + timedelta(hours=3))


def _create_or_cap(fields, now, suffix):
    try:
        records.create({**fields, "event_id": suffix}, now)
        return "created"
    except records.CapError as exc:
        return str(exc)


@pytest.mark.parametrize(("source", "expected"), [
    ("a\r\nb\rc\x01`&<>", "a\nb\nc&amp;&lt;&gt;"),
    ("<!channel> <@U1> <http://x|y>", "&lt;!channel&gt; &lt;@U1&gt; &lt;http://x|y&gt;"),
])
def test_sanitize_note(source, expected):
    assert records.sanitize_note(source) == expected
    assert len(records.sanitize_note("é" * 2000).encode()) <= 2500
    assert records.sanitize_note("x" * 2498 + "&") == "x" * 2498


def test_claim_returns_oldest_approved_first(store):
    _, fields = store
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)
    newer = records.create({**fields, "event_id": "newer"}, now + timedelta(minutes=5))
    older = records.create({**fields, "event_id": "older"}, now)
    records.transition(newer["id"], "approved", now + timedelta(minutes=6))
    records.transition(older["id"], "approved", now + timedelta(minutes=6))
    assert records.claim(now + timedelta(minutes=7))["id"] == older["id"]
    assert records.claim(now + timedelta(minutes=7))["id"] == newer["id"]
    assert records.claim(now + timedelta(minutes=7)) is None


STATES = ("pending", "approved", "taken", "started", "denied", "refused", "exited", "expired")
ALLOWED = {("pending", "approved"), ("pending", "denied"), ("pending", "expired"),
           ("approved", "taken"), ("approved", "expired"),
           ("taken", "started"), ("taken", "refused"), ("taken", "expired"),
           ("started", "exited"), ("started", "expired")}
PATH_TO = {"pending": [], "approved": ["approved"], "taken": ["approved", "taken"],
           "started": ["approved", "taken", "started"], "denied": ["denied"],
           "refused": ["approved", "taken", "refused"], "exited": ["approved", "taken", "started", "exited"],
           "expired": ["expired"]}


@pytest.mark.parametrize("source", STATES)
@pytest.mark.parametrize("target", STATES)
def test_every_state_pair_matches_the_table(store, source, target):
    _, fields = store
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)
    row = records.create({**fields, "event_id": f"{source}-{target}"}, now)
    for step in PATH_TO[source]:
        records.transition(row["id"], step, now)
    path = records._record_path(row["id"])
    before = path.read_bytes()
    if (source, target) in ALLOWED:
        assert records.transition(row["id"], target, now)["state"] == target
    else:
        with pytest.raises(records.TransitionError):
            records.transition(row["id"], target, now)
        assert path.read_bytes() == before
