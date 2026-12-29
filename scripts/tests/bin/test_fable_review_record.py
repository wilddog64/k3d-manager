from __future__ import annotations

import base64
import json
import os
import stat
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from types import SimpleNamespace

import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "scripts/lib"))
from fable_review.record import Record, RecordUnreadable, Refused, new_run
from fable_review.state import State
from fable_review.key import KeyMissing, KeychainLocked, contains_key, read_key


@pytest.fixture
def env(tmp_path, monkeypatch):
    monkeypatch.setenv("HOME", str(tmp_path))
    assert Path.home() == tmp_path
    current = [datetime(2026, 12, 27, 12, tzinfo=timezone(timedelta(hours=-8)))]
    return tmp_path, current, Record(tmp_path / "records.jsonl", lambda: current[0])


def start(record, order="o1", kind="review", limit="3"):
    run = new_run()
    record.start(run, order, kind, "invented-repo", "a" * 40, "model", limit)
    return run


def test_b1_open_and_ended_runs_count_once(env):
    _, _, r = env
    a = start(r, limit="2")
    assert r.spent_today() == 2
    r.end(a, "complete", Decimal("0.7"), [1, 2, 3, 4], 2)
    b = start(r, limit="3")
    assert r.spent_today() == Decimal("3.7")
    r.end(b, "complete", Decimal("0.4"), None, 1)
    assert r.spent_today() == Decimal("1.1")


@pytest.mark.parametrize("bad", [None, -1, float("nan"), "nope", "0.01", True])
def test_b2_invalid_end_cost_uses_full_limit(env, bad):
    _, _, r = env
    run = start(r, limit="2.5")
    r.end(run, "api-error", bad, None, 1)
    assert r.spent_today() == 2.5


def test_b3_review_and_check_same_order_each_count(env):
    _, _, r = env
    review = start(r, "same", "review", "1")
    check = start(r, "same", "check", "0.25")
    r.end(review, "complete", Decimal("0.8"), None, 1)
    assert r.spent_today() == Decimal("1.05")
    assert r.open_runs() == [check]


def test_b4_day_is_start_day(env):
    _, now, r = env
    now[0] = datetime(2026, 12, 27, 23, 59, tzinfo=timezone(timedelta(hours=-8)))
    run = start(r, limit="2")
    now[0] = now[0] + timedelta(minutes=2)
    r.end(run, "complete", 1, None, 2)
    assert r.spent_today() == 0
    assert r.left_today() == 10
    now[0] -= timedelta(days=1)
    assert r.spent_today() == 1


def test_b4_a_new_time_zone_gives_no_second_budget(env):
    _, now, r = env
    now[0] = datetime(2026, 12, 30, 2, 0, tzinfo=timezone.utc)
    run = start(r, limit="2")
    r.end(run, "complete", 2, None, 2)
    now[0] = datetime(2026, 12, 29, 18, 5, tzinfo=timezone(timedelta(hours=-8)))
    assert r.spent_today() == 2
    now[0] = datetime(2026, 12, 31, 12, 0, tzinfo=timezone(timedelta(hours=-8)))
    assert r.spent_today() == 0


def test_b5_allowed_bounds_and_decimal_addition(env):
    _, _, r = env
    for i in range(10):
        run = start(r, str(i), "check", "0.1")
        r.end(run, "complete", Decimal("0.1"), None, 0)
    assert r.spent_today() == 1
    assert r.allowed(1) == 1
    assert r.allowed(5) == 3
    near = Record(env[0] / "near.jsonl", lambda: env[1][0])
    run = start(near, limit="9.51")
    near.end(run, "complete", Decimal("9.51"), None, 0)
    assert near.left_today() == Decimal("0.49")
    with pytest.raises(Refused, match="price limit of the day"):
        near.allowed(3)
    r2 = Record(env[0] / "exact.jsonl", lambda: env[1][0])
    run = start(r2, limit="9.5")
    r2.end(run, "complete", Decimal("9.5"), None, 0)
    assert r2.allowed(3) == 0.5
    run = start(r2, limit="0.01")
    r2.end(run, "complete", Decimal("0.01"), None, 0)
    with pytest.raises(Refused):
        r2.allowed(3)


def test_b6_repair_cutoff_counts_three_and_preserves_full_lines(env):
    root, _, r = env
    run = start(r, limit="0.25")
    before = r.path.read_bytes()
    with r.path.open("ab") as stream:
        stream.write(b'{"type":"start"')
    r.repair_tail()
    after = r.path.read_bytes()
    assert after.startswith(before)
    assert after.endswith(b"\n")
    rows = [json.loads(line) for line in after.splitlines()]
    recovered = rows[-2:]
    assert recovered[0]["run"] == recovered[1]["run"]
    assert recovered[1]["code"] == "stopped" and recovered[1]["cost_usd"] == "3.00"
    assert r.spent_today() == 3.25
    assert run in r.open_runs()


@pytest.mark.parametrize("step", ["write", "fsync", "replace"])
def test_b6_repair_crash_keeps_old_or_full_new_record(env, monkeypatch, step):
    root, _, r = env
    start(r, limit="0.25")
    with r.path.open("ab") as stream:
        stream.write(b'{"partial":')
    old = r.path.read_bytes()
    original = getattr(os, step)

    def fail(*args):
        raise OSError("simulated " + step + " failure")

    monkeypatch.setattr(os, step, fail)
    with pytest.raises(OSError):
        r.repair_tail()
    assert r.path.read_bytes() == old
    assert not list(root.glob(".records.jsonl.*"))
    monkeypatch.setattr(os, step, original)
    r.repair_tail()
    new = r.path.read_bytes()
    assert new.startswith(old[:old.rfind(b"\n") + 1])
    assert json.loads(new.splitlines()[-1])["cost_usd"] == "3.00"


def test_b7_corruption_and_bad_endings_fail_without_writes(env):
    root, _, r = env
    run = start(r)
    original = r.path.read_bytes()
    for data in (original + b"{broken}\n", original + b'{broken}\n{"type":"sta', original + (json.dumps({"type": "end", "run": "f" * 16,
             "time": "2026-12-27T12:00:00-08:00", "code": "stopped", "cost_usd": "3",
             "tokens": None, "seconds": 0}) + "\n").encode()):
        r.path.write_bytes(data)
        saved = r.path.read_bytes()
        with pytest.raises(RecordUnreadable):
            r.repair_tail()
        assert r.path.read_bytes() == saved
    r.path.write_bytes(original)
    r.end(run, "stopped", None, None, 0)
    good = r.path.read_bytes()
    with pytest.raises(RecordUnreadable):
        r.end(run, "stopped", 3, None, 0)
    assert r.path.read_bytes() == good


@pytest.mark.parametrize("order", [("key-found", "api-error"), ("api-error", "key-found")])
def test_b8_pauses_expire_and_unreadable_blocks(env, order):
    root, now, _ = env
    state = State(root / "pause.json")
    next_day = datetime(2026, 12, 28, 0, 0, tzinfo=now[0].tzinfo)
    for kind in order:
        state.pause(kind, kind, next_day if kind == "api-error" else None)
    assert state.blocked(now[0]) == "api-error"
    assert state.blocked(next_day) == "key-found"
    state.resume()
    assert state.blocked(next_day) is None
    state.pause("wall", "a" * 64, None)
    assert state.blocked(next_day) == "wall"
    assert state.blocked(next_day, "c" * 64) is None
    state.pause("wall", "b" * 64, None)
    assert state.blocked(next_day) == "wall"
    assert state.blocked(next_day, "c" * 64) is None
    state.path.write_text("not json")
    assert state.blocked(next_day) == "state-unreadable"
    state.resume()
    state.pause("key-found", "x", None)
    assert state.blocked(next_day) == "key-found"


def test_b9_keychain_errors_hide_output_and_good_control():
    secret = "invented-secret-value"
    cases = [(44, KeyMissing), (36, KeychainLocked), (51, KeychainLocked), (1, KeyMissing)]
    for code, exception in cases:
        stub = lambda *args, _code=code, **kwargs: SimpleNamespace(returncode=_code, stdout=secret)
        with pytest.raises(exception) as caught:
            read_key(stub)
        assert secret not in str(caught.value) and secret not in repr(caught.value)
    def timeout(*args, **kwargs):
        raise subprocess.TimeoutExpired("security", 10, output=secret)
    with pytest.raises(KeychainLocked) as caught:
        read_key(timeout)
    assert secret not in repr(caught.value)
    assert caught.value.__context__ is None and caught.value.__cause__ is None
    stub = lambda *args, **kwargs: SimpleNamespace(returncode=0, stdout="")
    with pytest.raises(KeyMissing):
        read_key(stub)
    assert read_key(lambda *a, **k: SimpleNamespace(returncode=0, stdout=secret + "\n")) == secret


def test_b10_key_scanner_forms_and_controls():
    key = "sk-ant-api03-0123456789abcdefghij"
    assert contains_key(key, key)
    assert contains_key(key.encode(), key)
    raw = key.encode()
    for offset in range(3):
        for alphabet in (base64.b64encode, base64.urlsafe_b64encode):
            encoded = alphabet(b"\x01" * offset + raw + b"\xffXYZ").decode()
            assert contains_key("Q" + encoded, key)
            assert contains_key("ab" + encoded, key)
            assert contains_key("abc" + encoded, key)
    other = "invented~~~???key"
    assert contains_key("Q" + base64.urlsafe_b64encode(other.encode()).decode(), other)
    assert contains_key("Q" + base64.b64encode(other.encode()).decode(), other)
    from urllib.parse import quote
    assert contains_key(quote(key, safe=""), key)
    assert contains_key(json.dumps(key), key)
    assert contains_key("another sk-ant-abcdefghijklmnopqrstuvwxyz0123456789", key)
    assert not contains_key("ordinary text", key)
    assert not contains_key("sk-ant-", key)
    assert contains_key("sk-ant-abcdefghijklmnopqrstuvwxyz0123456789", "")
    assert contains_key("sk-ant-abcdefghijklmnopqrstuvwxyz0123456789", None)
    assert not contains_key("None is ordinary text", None)


def test_b11_secure_modes_and_symlink_refusal(env):
    root, _, r = env
    start(r)
    assert stat.S_IMODE(r.path.stat().st_mode) == 0o600
    state = State(root / "state.json")
    state.pause("key-found", "x", None)
    assert stat.S_IMODE(state.path.stat().st_mode) == 0o600
    target = root / "target"
    target.write_bytes(r.path.read_bytes())
    free = root / "free"
    free.write_text('{"pauses":{}}')
    assert State(free).blocked(datetime.now(timezone.utc)) is None
    assert Record(target, lambda: datetime.now(timezone.utc)).open_runs()
    link = root / "linked.jsonl"
    link.symlink_to(target)
    with pytest.raises(RecordUnreadable):
        Record(link, lambda: datetime.now(timezone.utc)).spent_today()
    linked_state = State(root / "linked-state.json")
    linked_state.path.symlink_to(free)
    assert linked_state.blocked(datetime.now(timezone.utc)) == "state-unreadable"
    assert target.read_bytes() == r.path.read_bytes()
    assert free.read_text() == '{"pauses":{}}'
