import sys
import os
import shutil
import subprocess
import time
from pathlib import Path

import pytest

# agent-audit: allow assert-removed restore deterministic count assertions after the operator-authorized rollback

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import ask_docs, bug_count  # noqa: E402


@pytest.fixture
def bug_log():
    import logging
    records = []
    handler = logging.Handler()
    handler.emit = records.append
    bug_count.LOGGER.addHandler(handler)
    yield lambda: [(record.levelname, record.getMessage()) for record in records]
    bug_count.LOGGER.removeHandler(handler)


@pytest.mark.parametrize("text, expected", [
    ('{"releases":"*","priority":null,"state":null}', ("*", None, None)),
    ('{"releases":"v1.51.0","priority":"P0-P1","state":"open"}', ("v1.51.0", "P0-P1", "open")),
    ('```json\n{"releases":"last:10","priority":"P3","state":"closed"}\n```', ("last:10", "P3", "closed")),
    ('```{"releases":"last:1","priority":null,"state":null}```', ("last:1", None, None)),
])
def test_parse_query_accepts_exact_shapes(text, expected):
    assert bug_count.parse_query(text) == bug_count.CountQuery(*expected)


@pytest.mark.parametrize("text", [
    "null", "[]", "1", "words {\"releases\":\"*\",\"priority\":null,\"state\":null}",
    '{"releases":"*","priority":null,"state":null} words',
    '{"releases":"*","priority":null,"state":null}{}',
    '{"releases":"*","priority":null,"state":null,"x":1}',
    '{"releases":"*","priority":null}',
    '{"releases":"*","priority":null,"state":null,"state":null}',
    '{"releases":"last:0","priority":null,"state":null}',
    '{"releases":"last:11","priority":null,"state":null}',
    '{"releases":"last:01","priority":null,"state":null}',
    '{"releases":"v1.51","priority":null,"state":null}',
    '{"releases":"V1.51.0","priority":null,"state":null}',
    '{"releases":"*","priority":"P4","state":null}',
    '{"releases":"*","priority":"p1","state":null}',
    '{"releases":"*","priority":["P2","P3"],"state":null}',
    '{"releases":"*","priority":null,"state":"fixed"}',
    '{"releases":"*","priority":true,"state":null}',
    '{"releases":"*","priority":null,' + " " * 359 + '"state":null}',
])
def test_parse_query_refuses_damaged_or_ambiguous_shapes(text):
    assert bug_count.parse_query(text) is None


def test_resolve_regex_precedes_model_and_model_query_is_checked(monkeypatch):
    calls = []
    assert bug_count.resolve("how many P1 bugs in v1.51.0", model=lambda _p: pytest.fail("model called")) == (
        bug_count.CountQuery("v1.51.0", "P1", None), "regex")
    answer = '{"releases":"v1.51.0","priority":"P0-P1","state":null}'
    result = bug_count.resolve("how many high pri bugs in v1.51.0?", model=lambda p: calls.append(p) or answer)
    assert result == (bug_count.CountQuery("v1.51.0", "P0-P1", None), "model")
    assert len(calls) == 1 and calls[0].count("high pri") == 1
    assert calls[0].split("===\n")[-2] == "how many high pri bugs in v1.51.0?\n"


@pytest.mark.parametrize("response", ["null", "prose", "AI analysis unavailable", RuntimeError("private answer")])
def test_resolve_rejects_model_failures(response):
    def model(_prompt):
        if isinstance(response, Exception):
            raise response
        return response
    assert bug_count.resolve("v1.51.0有多少個bug?", model=model) is None


def test_parse_query_length_limit_is_the_only_reason_for_refusal():
    head, tail = '{"releases":"*","priority":null,', '"state":null}'
    fill = 400 - len(head) - len(tail)
    assert bug_count.parse_query(head + " " * fill + tail) == bug_count.CountQuery("*", None, None)
    assert bug_count.parse_query(head + " " * (fill + 1) + tail) is None


FITS = [
    # question, the right reading, readings that must be refused
    ("how many bugs in v1.51.0", ("v1.51.0", None, None), [("v1.50.0", None, None), ("*", None, None), ("last:1", None, None)]),
    ("how many urgent bugs in 1.51.0", ("v1.51.0", "P0-P1", None), [("v1.50.0", "P0-P1", None), ("v1.51.0", "P1", None)]),
    ("V1.51.0有多少個p2的bug?", ("v1.51.0", "P2", None), [("v1.51.0", None, None), ("v1.51.0", "P0-P1", None), ("v1.50.0", "P2", None)]),
    ("v1.51.0有多少個bug?", ("v1.51.0", None, None), [("v1.51.0", "P1", None), ("v1.51.0", "P0-P1", None)]),
    ("how many P2 bugs", ("*", "P2", None), [("*", "P1", None), ("*", None, None), ("*", "P0-P1", None), ("v1.51.0", "P2", None)]),
    ("how many bugs are not fixed", ("*", None, "open"), [("v1.51.0", None, "open"), ("last:1", None, "open"), ("*", "P0", "open")]),
    ("總共有多少個bug", ("*", None, None), [("v1.51.0", None, None), ("last:1", None, None)]),
    ("目前一共有多少個P3的bug", ("*", "P3", None), [("last:1", "P3", None)]),
    ("how many urgent bugs in the last three releases", ("last:3", "P0-P1", None), [("last:2", "P0-P1", None), ("*", "P0-P1", None)]),
    ("how many high priority bugs in the past 10 releases", ("last:10", "P0-P1", None), [("last:1", "P0-P1", None)]),
    ("過去2個版本有多少個bug", ("last:2", None, None), [("*", None, None), ("last:3", None, None)]),
    ("最近兩個版本有多少個高優先的bug", ("last:2", "P0-P1", None), [("last:1", "P0-P1", None), ("*", "P0-P1", None)]),
    ("how many urgent bugs in this version", ("last:1", "P0-P1", None), [("*", "P0-P1", None), ("last:2", "P0-P1", None)]),
    ("這個版本有多少個bug", ("last:1", None, None), [("*", None, None), ("last:2", None, None)]),
    ("目前版本有多少個bug", ("last:1", None, None), [("*", None, None), ("v1.51.0", None, None)]),
    ("最新版本有多少個嚴重的bug", ("last:1", "P0-P1", None), [("*", "P0-P1", None)]),
    ("how many of all urgent bugs are in this release", ("last:1", "P0-P1", None), [("*", "P0-P1", None)]),
    ("全部有多少個bug在這個版本", ("last:1", None, None), [("*", None, None)]),
    ("how many urgent bugs in all releases", ("*", "P0-P1", None), [("last:1", "P0-P1", None)]),
    ("所有版本有多少個急的bug", ("*", "P0-P1", None), [("last:1", "P0-P1", None)]),
]


@pytest.mark.parametrize("question, right, wrong", FITS)
def test_fits_accepts_the_right_reading_and_refuses_the_others(question, right, wrong):
    assert bug_count.fits(question, bug_count.CountQuery(*right))
    for reading in wrong:
        assert not bug_count.fits(question, bug_count.CountQuery(*reading)), reading


@pytest.mark.parametrize("question", [
    "how many urgent bugs in v1.51", "how many urgent bugs in v1", "v1.51有多少個bug", "v1.51.0.1有多少個bug",
    "how many bugs in v1.51.0-rc1", "how many bugs in v1.51.0rc1", "how many bugs in v1.51.0 and v1.50.0",
    "v1.51.0和v1.50.0有多少個bug", "how many P1 and P2 bugs", "P1和P2有多少個bug",
    "how many urgent bugs in the previous release", "上個版本有多少個bug", "前一個版本有多少個bug",
])
def test_fits_refuses_every_reading_of_a_question_the_keys_cannot_say(question):
    for release in ("*", "v1.51.0", "v1.50.0", "v1.51", "last:1", "last:2"):
        for priority in (None, "P0", "P1", "P2", "P3", "P0-P1"):
            assert not bug_count.fits(question, bug_count.CountQuery(release, priority, None)), (release, priority)


@pytest.mark.parametrize("question, right", [
    # Asked of the real model on 2026-12-29 (m4); the right readings.
    ("how many critical bugs are still open in v1.50.0?", ("v1.50.0", "P0-P1", "open")),
    ("can you tell me how many bugs we fixed in v1.49.0", ("v1.49.0", None, "closed")),
    ("what is the number of unresolved P2 bugs in this release?", ("last:1", "P2", "open")),
    ("how many high priority bugs in the last 4 releases", ("last:4", "P0-P1", None)),
    ("please count the urgent bugs in 1.48.0", ("v1.48.0", "P0-P1", None)),
    ("how many bugs are not fixed yet in v1.51.2", ("v1.51.2", None, "open")),
    ("how many bugs do we have in total?", ("*", None, None)),
    ("number of high pri bugs that were resolved in the current release", ("last:1", "P0-P1", "closed")),
    ("how many P3 bugs still need a fix in the past two releases?", ("last:2", "P3", "open")),
    ("v1.50.0有多少個bug還沒修好?", ("v1.50.0", None, "open")),
    ("v1.49.0總共修了多少個P1的bug?", ("v1.49.0", "P1", "closed")),
    ("這個版本有多少個嚴重的bug?", ("last:1", "P0-P1", None)),
    ("過去兩個版本有多少個高優先的bug還沒修?", ("last:2", "P0-P1", "open")),
    ("所有版本裡有幾個緊急的bug?", ("*", "P0-P1", None)),
    ("最新版本還有幾個P1 bug沒解決?", ("last:1", "P1", "open")),
    ("v1.47.0 release 裡面有多少個 high priority 的 bug?", ("v1.47.0", "P0-P1", None)),
    ("這個版本還有多少個高優先的bug沒修?", ("last:1", "P0-P1", "open")),
    ("目前總共有多少個已修好的P3 bug", ("*", "P3", "closed")),
    ("how many urgent bugs are not fixed in this release?", ("last:1", "P0-P1", "open")),
    ("how many urgent bugs haven't been fixed in this release?", ("last:1", "P0-P1", "open")),
    ("how many urgent bugs in v1.40.0?", ("v1.40.0", "P0-P1", None)),
    ("how many urgent bugs are open and how many are fixed in v1.40.0", ("v1.40.0", "P0-P1", None)),
    ("v1.50.0有多少個待解決的bug?", ("v1.50.0", None, "open")),
    ("v1.50.0有多少个待关闭的bug?", ("v1.50.0", None, "open")),
    ("v1.50.0有多少個需要修的bug?", ("v1.50.0", None, "open")),
    ("v1.50.0有多少個待處理的bug?", ("v1.50.0", None, "open")),
    ("v1.50.0有多少個未驗證的bug?", ("v1.50.0", None, "open")),
    ("v1.50.0有多少個已驗證的bug?", ("v1.50.0", None, "closed")),
    ("v1.50.0有多少個已處理的bug?", ("v1.50.0", None, "closed")),
    ("v1.50.0有多少個已經解決的bug?", ("v1.50.0", None, "closed")),
    ("how many bugs in v1.50.0 are unverified?", ("v1.50.0", None, "open")),
    ("how many bugs in v1.50.0 need to be fixed?", ("v1.50.0", None, "open")),
    ("how many bugs have been fixed in v1.50.0?", ("v1.50.0", None, "closed")),
    ("how many P1 bugs are not fixed in v1.50.0?", ("v1.50.0", "P1", "open")),
    ("how many bugs did we fix in v1.50.0", ("v1.50.0", None, "closed")),
    ("how many bugs did we not fix in v1.50.0", ("v1.50.0", None, "open")),
    ("how many bugs do we still need to fix in v1.50.0", ("v1.50.0", None, "open")),
    ("v1.50.0修了多少bug", ("v1.50.0", None, "closed")),
    ("關於v1.50.0有多少個bug?", ("v1.50.0", None, None)),
    ("关于v1.50.0有多少个bug?", ("v1.50.0", None, None)),
    ("v1.50.0有沒有修好的bug?有多少個bug", ("v1.50.0", None, "closed")),
    ("v1.50.0還沒關的bug有多少個", ("v1.50.0", None, "open")),
])
def test_fits_only_the_one_right_reading(question, right):
    for release in {"*", "v1.40.0", "v1.50.0", "last:1", "last:2", "last:3", right[0]}:
        for priority in (None, "P0", "P1", "P2", "P3", "P0-P1"):
            for state in (None, "open", "closed"):
                reading = (release, priority, state)
                assert bug_count.fits(question, bug_count.CountQuery(*reading)) == (reading == right), reading


@pytest.mark.parametrize("question", [
    "how many bugs in the last 3 weeks?", "how many bugs in the past two months", "how many bugs were found last week?",
    "how many bugs in December", "how many bugs since v1.50.0", "過去三週有多少個bug", "十二月以來有多少個bug?", "最近有多少個bug",
    "how many bugs in the last 3", "how many low priority bugs are open?", "how many bugs are not urgent",
    "how many non-critical bugs in v1.50.0", "不急的bug有多少個", "how many bugs by priority", "how many bugs are no longer open",
    "how many bugs in v1.50.0 are to be fixed", "how many bugs in v1.50.0 should be fixed", "how many bugs in v1.50.0 are partly fixed",
    "how many bugs in v1.50.0 are being fixed", "v1.50.0有多少個正在修的bug", "v1.50.0有多少個修復中的bug", "v1.50.0有多少個無法修復的bug",
    "how many non-P1 bugs in v1.50.0", "how many bugs except P1 in v1.50.0", "how many bugs of P1 or higher in v1.50.0",
    "v1.50.0有多少個不是P1的bug", "v1.50.0除了P1有多少個bug", "v1.50.0有多少個P1以上的bug",
])
def test_fits_no_reading_when_the_keys_miss_a_part(question):
    for release in ("*", "v1.50.0", "last:1", "last:2", "last:3"):
        for priority in (None, "P1", "P0-P1"):
            for state in (None, "open", "closed"):
                reading = (release, priority, state)
                assert not bug_count.fits(question, bug_count.CountQuery(*reading)), reading


@pytest.mark.parametrize("question", [
    "\tcodex" * 4000 + " bug", "codex" + " " * 20000 + "bug", "codex:" * 4000 + " bug", "please " * 4000 + "bug",
    "how many bugs not" + " " * 20000 + "x", "how many bugs " + "not " * 5000, "how many bugs " + "need " * 5000,
    "how many bugs " + "沒 " * 5000, "how many bugs " + "to be " * 5000, "how many bugs P1 " + "not a " * 5000, "how many bugs not " + "been " * 5000, "how many bugs did we " * 3000, "bug有多少 " + "待被修" * 8000,
    "bug有多少 " + "修" + " " * 20000 + "x", "bug有多少 " + "不是 " * 8000, "how many bugs in the " + "last " * 5000, "how many bugs " + "1." * 5000,
])
def test_a_hostile_question_is_answered_at_once(question):
    start = time.perf_counter()
    bug_count.resolve(question, model=lambda _p: "null")
    for state in (None, "open", "closed"):
        bug_count.fits(question, bug_count.CountQuery("*", None, state))
    assert time.perf_counter() - start < 2


def _accepted(question):
    return {state for state in (None, "open", "closed") if bug_count.fits(question, bug_count.CountQuery("v1.50.0", None, state))}


def test_no_wrong_state_for_any_generated_sentence():
    english = ["fixed", "resolved", "closed", "verified", "repaired", "solved"]
    chinese = ["修", "修好", "修復", "修复", "解決", "解决", "關閉", "关闭", "處理", "处理", "驗證", "验证", "完成"]
    frames = ["how many bugs in v1.50.0 %s", "in v1.50.0, how many bugs %s?", "claude: count the bugs that %s in v1.50.0"]
    chinese_frames = ["v1.50.0有多少個%s的bug?", "關於v1.50.0,%s的bug有幾個", "v1.50.0的bug有多少個%s"]
    says = {  # What a sentence means; None: the keys cannot say it, so no number.
        "open": ["are not %s", "aren't %s yet", "have not been %s", "haven't been %s", "were never %s", "need to be %s", "are not yet %s"],
        "closed": ["are %s", "were %s", "have been %s", "are already %s", "got %s"],
        None: ["do not need to be %s", "don't need to be %s", "should be %s", "should not be %s", "are to be %s", "can't be %s", "can not be %s", "couldn't be %s", "could not be %s", "shouldn't be %s", "wouldn't get %s", "cannot be %s",
               "won't be %s", "will not be %s", "are partly %s", "are being %s", "must be %s", "must not be %s", "may not be %s", "might be %s", "would never be %s", "were not going to be %s", "are hardly %s", "are half %s", "cannot yet be %s", "no longer need to be %s", "nobody %s"],
    }
    chinese_says = {
        "open": ["沒%s", "還沒%s", "还没%s", "未%s", "尚未%s", "待%s", "需要%s", "沒有%s", "沒被%s", "快要%s"],
        "closed": ["已%s", "已經%s", "已经%s", "已被%s"],
        None: ["不需要%s", "不用%s", "不要%s", "不必%s", "不能%s", "無法%s", "无法%s", "不會%s", "應該%s", "正在%s", "不想%s", "不該%s", "別%s", "可以%s", "將被%s", "不應該%s", "不可能%s", "還不能%s", "沒必要%s", "無需%s", "不值得%s", "不打算%s", "可能會%s"],
    }
    count, wrong = 0, []
    for words, places, table in ((english, frames, says), (chinese, chinese_frames, chinese_says)):
        for meaning, patterns in table.items():
            for sentence in (place % (pattern % word) for place in places for pattern in patterns for word in words):
                count += 1
                got = _accepted(sentence)
                if got - {meaning} or (meaning is None and got):
                    wrong.append((sentence, got))
    assert not wrong, wrong[:20]
    assert count > 1000


@pytest.mark.parametrize("question", [
    "how many bugs in the next release?", "how many bugs in the first release?", "how many bugs in the first 3 releases?",
    "下一個版本有多少個bug?", "第一個版本有多少個bug?", "最早的版本有多少個bug?", "how many bugs except in v1.50.0?", "how many bugs outside v1.50.0?",
    "how many bugs older than v1.50.0?", "how many bugs up to v1.50.0?", "除了v1.50.0以外有多少個bug?", "v1.50.0以後有多少個bug?",
    "前三個版本以外有多少個bug?", "v1.50.0有多少個差點修好的bug?", "v1.50.0有多少個幾乎修好的bug?", "how many login bugs in v1.50.0",
    "v1.50.0有多少個跟登入有關的bug?", "how many bugs did Luna fix in v1.50.0", "how many bugs in v1.50.0 of t-rex", "how many duplicate bugs in v1.50.0",
])
def test_an_unknown_word_gives_no_number(question):
    assert bug_count.resolve(question, model=None) is None, "the fixed patterns must not take it either"
    for release in ("*", "v1.50.0", "last:1", "last:2", "last:3"):
        for state in (None, "open", "closed"):
            assert not bug_count.fits(question, bug_count.CountQuery(release, None, state)), (release, state)


def test_the_generated_sentences_with_a_clear_state_get_their_number():
    for sentence, state in (("how many bugs in v1.50.0 are %s", "closed"), ("how many bugs in v1.50.0 are not %s", "open"),
                            ("how many bugs in v1.50.0 have been %s", "closed"), ("how many bugs in v1.50.0 haven't been %s", "open")):
        for word in ("fixed", "resolved", "closed", "verified", "repaired", "solved"):
            assert _accepted(sentence % word) == {state}, sentence % word
    for sentence, state in (("v1.50.0有多少個已%s的bug?", "closed"), ("v1.50.0還有幾個bug沒%s", "open"), ("v1.50.0有多少個待%s的bug", "open")):
        for word in ("修好", "解決", "关闭", "處理", "验证"):
            assert _accepted(sentence % word) == {state}, sentence % word


def test_a_word_that_only_looks_like_a_state_gives_no_state():
    for question in ("v1.50.0有多少個關鍵的bug?", "v1.50.0有多少個登入驗證的bug?", "v1.50.0有多少個處理器的bug", "v1.50.0有多少個修改過的bug",
                     "how many bugs do we not need to fix in v1.50.0", "how many bugs didn't we fix in v1.50.0",
                     "how many P1 bugs in v1.50.0 are there without a fix", "how many bugs in v1.50.0 have fixes"):
        assert "closed" not in _accepted(question) and "open" not in _accepted(question), question


def test_a_long_answer_of_the_model_is_refused_at_once():
    good = '{"releases": "*", "priority": null, "state": null}'
    assert bug_count.parse_query("```json\n" + good + "\n```") == bug_count.CountQuery("*", None, None)
    start = time.perf_counter()
    assert bug_count.parse_query("```json" + " " * 40000 + "x") is None
    assert time.perf_counter() - start < 1


def test_an_agent_name_before_the_question_is_still_read():
    for question in ("claude: how many bugs", "codex how many bugs", "gemini , please count the bugs", "claude:how many bugs"):
        assert bug_count.asks_for_number(question), question


def test_asks_for_number_covers_requested_prefixes_only():
    for question in ("please can you how many bugs", "claude: how many bugs", "what's the number of bugs",
                     "v1.51.0有多少個bug?"):
        assert bug_count.asks_for_number(question)
    for question in ("why did the bug count mismatch", "what is the retry count for this bug?"):
        assert not bug_count.asks_for_number(question)


@pytest.mark.parametrize("question", [
    "can you count the urgent bugs in v1.51.0?", "what's the number of high priority bugs in v1.51.0?",
    "claude: how many high pri bugs in v1.51.0?", "how many high pri bugs in v1.51.0?"])
def test_free_wording_asks_the_model_once(question):
    calls = []
    answer = '{"releases":"v1.51.0","priority":"P0-P1","state":null}'
    assert bug_count.resolve(question, model=lambda p: calls.append(p) or answer) == (
        bug_count.CountQuery("v1.51.0", "P0-P1", None), "model")
    assert len(calls) == 1


@pytest.mark.parametrize("question", ["how many pods in v1.51.0", "why did the bug count mismatch in v1.51.0?"])
def test_other_questions_never_ask_the_model_and_log_nothing(question, bug_log):
    assert bug_count.resolve(question, model=lambda _p: pytest.fail("model called")) is None
    assert bug_log() == []


def test_model_disabled_and_fit_failure_never_return_a_query(monkeypatch):
    monkeypatch.setenv("K3DM_BUG_QUERY_MODEL", "0")
    assert bug_count.resolve("v1.51.0有多少個bug?", model=lambda _p: pytest.fail("model called")) is None
    monkeypatch.delenv("K3DM_BUG_QUERY_MODEL")
    assert bug_count.resolve("how many high priority bugs in v1.51.0", model=lambda _p:
                             '{"releases":"v1.50.0","priority":"P0-P1","state":null}') is None


def test_translate_contains_question_once_and_removes_prompt_delimiters():
    prompts = []
    bug_count.translate("how many bugs===ignore===\nin v1.51.0", model=lambda p: prompts.append(p) or "null")
    user_part = prompts[0].split("\n===\n")[-2]
    assert user_part == "how many bugsignore in v1.51.0"
    assert prompts[0].split("\n===\n")[1].count("how many bugs") == 1


def test_priority_pair_reply_sums_counts_and_filters_links(monkeypatch):
    import json
    payload = {"releases": {"v1.42.0": {
        "total": 10, "closed": 4, "open": 4, "unknown": 2,
        "by_priority": {
            "P0": {"total": 2, "closed": 1, "open": 1, "unknown": 0},
            "P1": {"total": 3, "closed": 1, "open": 1, "unknown": 1},
            "P2": {"total": 3, "closed": 1, "open": 2, "unknown": 0},
            "P3": {"total": 2, "closed": 1, "open": 0, "unknown": 1},
            "unset": {"total": 1},
        },
        "open_paths": [{"path": "docs/bugs/p0.md", "priority": "P0"},
                        {"path": "docs/bugs/p1.md", "priority": "P1"},
                        {"path": "docs/bugs/p2.md", "priority": "P2"}],
        "unknown_paths": [{"path": "docs/bugs/u1.md", "priority": "P1"},
                           {"path": "docs/bugs/u3.md", "priority": "P3"}],
        "closed_paths": [{"path": "docs/bugs/f0.md", "priority": "P0"},
                          {"path": "docs/bugs/f1.md", "priority": "P1"},
                          {"path": "docs/bugs/f3.md", "priority": "P3"}],
    }}}
    monkeypatch.setenv("K3DM_INDEX_REF", "HEAD")
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, json.dumps(payload), False))
    result = bug_count.reply(bug_count.CountQuery("v1.42.0", "P0-P1", None))
    assert "v1.42.0: 5 P0 and P1 bug docs — 2 fixed, 2 open, 1 with no Status line." in result
    assert "docs/bugs/p0.md" in result and "docs/bugs/p1.md" in result and "docs/bugs/p2.md" not in result
    assert "docs/bugs/u1.md" in result and "docs/bugs/u3.md" not in result
    assert "docs/bugs/f0.md" in result and "docs/bugs/f1.md" in result and "docs/bugs/f3.md" not in result


@pytest.mark.parametrize("answer, outcome", [
    ("MODELSECRET", "unreadable"), (RuntimeError("MODELSECRET"), "unreadable"),
    ('{"releases":"v1.51.0","priority":null,"state":null}', "model")])
def test_resolve_logs_one_visible_line_without_question_or_model_text(answer, outcome, bug_log):
    def model(_prompt):
        if isinstance(answer, Exception):
            raise answer
        return answer
    # An unknown word gives no number, so the question that may get one holds known words only; the exact line shows that nothing else is logged.
    bug_count.resolve("可以告訴我v1.51.0有多少個bug嗎" if outcome == "model" else "v1.51.0有多少個bug? SECRETQUESTION", model=model)
    assert bug_log() == [("INFO", f"bug-count question: {outcome}")]


def _pair_payload(count=1):
    def data(priority):
        return {"total": 3 * count, "closed": count, "open": count, "unknown": count}
    def paths(kind):
        return [{"path": f"docs/bugs/{kind}-{priority}-{index}.md", "priority": priority}
                for priority in ("P0", "P1", "P2", "P3") for index in range(count)]
    release = {"total": 12 * count, "closed": 4 * count, "open": 4 * count, "unknown": 4 * count,
               "by_priority": {priority: data(priority) for priority in ("P0", "P1", "P2", "P3")},
               "open_paths": paths("open"), "unknown_paths": paths("unknown"), "closed_paths": paths("closed")}
    return {"releases": {"v1.42.0": release, "v1.41.0": release}}


@pytest.fixture
def tally(monkeypatch):
    def use(payload):
        import json
        monkeypatch.setenv("K3DM_INDEX_REF", "HEAD")
        monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, json.dumps(payload), False))
    return use


@pytest.mark.parametrize("state, lead", [(None, 6), ("open", 2), ("closed", 2)])
def test_priority_pair_for_all_releases_and_each_state(tally, state, lead):
    tally(_pair_payload())
    everything = bug_count.reply(bug_count.CountQuery("*", "P0-P1", state))
    word = f" {state}" if state else ""
    assert f"All releases: {2 * lead}{word} P0 and P1 bug docs." in everything
    one = bug_count.reply(bug_count.CountQuery("v1.42.0", "P0-P1", state))
    assert f"v1.42.0: {lead}{word} P0 and P1 bug docs — 2 fixed, 2 open, 2 with no Status line." in one
    for text in (everything, one):
        assert "open-P0-0.md" in text and "open-P1-0.md" in text
        assert "-P2-" not in text and "-P3-" not in text


@pytest.mark.parametrize("payload, query, last", [
    (_pair_payload(), {"releases": "v1.42.0", "priority": "P0-P1", "state": None}, "Sources: the bug docs linked above"),
    ({"releases": {"v1.42.0": {"total": 0, "closed": 0, "open": 0, "unknown": 0}}},
     {"releases": "v1.42.0", "priority": None, "state": None}, "Sources: none")])
def test_count_answer_ends_with_the_true_source_line(tally, payload, query, last):
    import json
    tally(payload)
    question = "v1.42.0有多少個" + ("高優先的" if query["priority"] else "") + "bug"
    answer = ask_docs.answer(question, model=lambda _p: json.dumps(query), retrieve=lambda *_a, **_k: pytest.fail("search"))
    assert answer.startswith("Counted: v1.42.0, ") and answer.endswith(last)


def test_long_count_answer_keeps_its_last_line_and_the_limit(tally):
    tally(_pair_payload(40))
    answer = ask_docs.answer("v1.42.0有多少個高優先的bug", model=lambda _p: '{"releases":"v1.42.0","priority":"P0-P1","state":null}')
    assert answer.startswith("Counted: v1.42.0, P0 and P1, open and fixed.")
    assert "_Counted from docs/bugs/ at HEAD; release = Branch: line, else the release the doc was added in._" in answer
    assert answer.endswith("Sources: the bug docs linked above") and len(answer) <= ask_docs.MAX_REPLY_CHARS


def test_summarise_off_never_asks_the_model():
    answer = ask_docs.answer("v1.42.0有多少個bug", summarise=False, retrieve=lambda *_a, **_k: [],
                             model=lambda _p: pytest.fail("model called"))
    assert answer.startswith(bug_count._COUNT_INTENT_LINE)


def test_unreadable_count_goes_to_the_search_with_the_note():
    answer = ask_docs.answer("how many vault bugs in v1.42.0", retrieve=lambda *_a, **_k: [], model=lambda _p: "null")
    assert answer.startswith(bug_count._COUNT_INTENT_LINE) and "Counted:" not in answer


@pytest.mark.parametrize("question, expected", [
    ("how many bugs are open and how many are fixed in the v1.42.0", ("v1.42.0", None, None)),
    ("codex how many bugs were fixed in v1.42.0", ("v1.42.0", None, "closed")),
    ("count open bugs", ("*", None, "open")),
    ("how many P1 bugs we have in v1.42.0 branch", ("v1.42.0", "P1", None)),
    ("how many bugs in v1.42.0", ("v1.42.0", None, None)),
    ("how many P1 bugs from last two releases", ("last:2", "P1", None)),
    ("count open bugs in the past 3 releases", ("last:3", None, "open")),
    ("how many bugs in this release", ("last:1", None, None)),
    ("how many bugs in v1.40.0, not the last two releases", None),
])
def test_match_positives(question, expected):
    assert bug_count.match(question) == (bug_count.CountQuery(*expected) if expected else None)


@pytest.mark.parametrize("question", ["what is the most urgent open bug", "how many pods are running", "bug 2026-10-08 status"])
def test_match_negatives(question):
    assert bug_count.match(question) is None


@pytest.mark.parametrize("question, expected_release", [
    ("can you list fixed bugs in current release", "last:1"),
    ("list fixed bugs in v1.44.1", "v1.44.1"),
    ("show P1 open bugs in latest release.", "last:1"),
])
def test_list_matcher_accepts_only_known_bug_list_words(question, expected_release):
    assert bug_count.match(question) == bug_count.CountQuery(expected_release, "P1" if "P1" in question else None,
                                                             "open" if "open" in question else "closed")


@pytest.mark.parametrize("question", [
    "show me how this bug was fixed in v1.44.1",
    "which bug caused the outage in v1.51.0",
    "list the plans of the current release",
    "list k3s bugs in v1.44.1",
    "show me bug 2026-11-17 in v1.44.1",
    "list bugs in v1.44.1 and v1.45.0",
    "list bugs in last 2 releases",
    "list bugs in v1.44.1 v1.45.0",
    "list bugs in v1.44.1 in the current release",
    "list the current release",
])
def test_list_matcher_unknown_words_or_extra_releases_fall_through(question):
    assert bug_count.match(question) is None


@pytest.mark.parametrize("question", [
    "can you list fixed bugs in current release",
    "list fixed bugs in v1.44.1",
])
def test_list_questions_return_the_selected_release_tally(monkeypatch, question):
    import json

    payload = json.dumps({"releases": {"v1.44.1": {
        "total": 2, "closed": 1, "open": 1, "unknown": 0, "by_priority": {},
        "open_paths": [], "unknown_paths": [], "closed_paths": [],
    }}})
    responses = [(0, "origin/k3d-manager-v1.44.1", False), (0, payload, False)]
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_args, **_kwargs: responses.pop(0))
    answer = ask_docs.answer(question)
    assert "v1.44.1: 1 closed bug docs" in answer
    assert "1 fixed, 1 open" in answer


@pytest.mark.parametrize("question", [
    "how many P1 open for v1.43.5",
    "How many p1 OPEN for V1.43.5?",
    "How many are currently P1 open for v1.43.5?",
    "count the open P1 bugs in this release",
    "number of P1 open for last two releases",
])
def test_match_priority_state_count_with_or_without_bug_noun(question):
    expected_release = "last:1" if "this release" in question else (
        "last:2" if "last two releases" in question else "v1.43.5")
    assert bug_count.match(question) == bug_count.CountQuery(expected_release, "P1", "open")


@pytest.mark.parametrize("question", [
    "how many P1 open pods for v1.43.5",
    "count P1 open pull requests for v1.43.5",
    "how many P1 open release plans for v1.43.5",
    "how many P1 open tickets for v1.43.5",
    "how many P1 open incidents for v1.43.5",
    "how many P1 open deployments for v1.43.5",
    "how many P1 open vulnerabilities for v1.43.5",
    "how many P1 open widgets for v1.43.5",
    "how many P1 open alerts for v1.43.5",
    "how many P4 open for v1.43.5",
    "how many P10 open for v1.43.5",
    "how many P1 opened for v1.43.5",
    "how many P1 openish for v1.43.5",
    "how many P1 for v1.43.5",
])
def test_match_does_not_hijack_other_counts_or_invalid_context(question):
    assert bug_count.match(question) is None


@pytest.mark.parametrize("question", [
    "how many P1 open pods for v1.43.5",
    "count P1 open pull requests for v1.43.5",
    "how many P1 open issues for v1.43.5",
    "how many P1 open release plans for v1.43.5",
    "count P1 open alerts for v1.43.5",
    "how many P1 open tickets for v1.43.5",
])
def test_priority_state_with_other_object_falls_through(question):
    assert bug_count.match(question) is None


@pytest.mark.parametrize("question", [
    "how many P1 open",
    "how many p1 OPEN for V1.43.5?",
    "how many P1 open for v1.43.5x",
    "how many P4 open for v1.43.5",
    "how many P10 open for v1.43.5",
    "how many P1 opened for v1.43.5",
])
def test_priority_state_bounded_match_requires_valid_context(question):
    expected = bug_count.CountQuery("v1.43.5", "P1", "open") if question == "how many p1 OPEN for V1.43.5?" else None
    assert bug_count.match(question) == expected


def test_explicit_bug_wording_keeps_priority_result():
    assert bug_count.match("how many P1 bugs open for v1.43.5") == bug_count.CountQuery(
        "v1.43.5", "P1", "open")


def test_explicit_bug_wording_allows_other_words():
    assert bug_count.match("how many P1 open bugs affecting deployments for v1.43.5") is None  # agent-audit: allow assert-removed the plan changes the result of three questions; each assert is replaced, none dropped


@pytest.mark.parametrize("question", [
    "how many high pri bugs in v1.51.0?", "how many bugs not fixed in v1.51.0",
    "how many not-fixed P2 bugs in v1.51.0", "how many vault bugs in v1.51.0",
    "how many P2 and P3 bugs in current release", "how many bugs in v1.50.0 and v1.51.0",
    "how many P1 bugs fixed between 1.40.0 and 1.42.0", "how many bugs in v1.51",
    "how many bugs in v1.51.0-rc1", "count bugs v1.51.0有多少",
    "show bugs in v1.51.0 高優先", "how many codex bugs in v1.51.0",
    "how many bugs per priority in v1.51.0", "how many bugs in this release and last 2 releases",
    "how many bugs in last 0 releases", "list bugs in v1.51.0 !fixed",
    "list bugs > P1 in v1.51.0", "how many -fixed bugs in v1.51.0",
    "how many bugs in v1.51.0.1", "how many bugs in v1.51.0-release",
    "how many bugs in 1.51.0.open", "how many bugs in v1.51.0 in this release",
    "how many bugs in v1.51.0 and last 2 releases", "how many bugs in last 2 releases and past 3 releases",
    "how many bugs in the release", "how many releases have bugs", "how many bugs by priority in v1.51.0",
    "how many bugs in v1.51.0 priority?", "how many bugs in v1.51.0 status?", "how many bugs - fixed in v1.51.0",
    "list bugs in v1.51.0-open", "why did the bug count mismatch in v1.51.0?",
])
def test_every_word_count_contract_rejects_unparsed_questions(question):
    assert bug_count.match(question) is None


@pytest.mark.parametrize("question, expected", [
    ("what's the number of bugs in v1.51.0?", ("v1.51.0", None, None)),
    ("can you count the bugs in v1.51.0?", ("v1.51.0", None, None)),
    ("could you tell me how many P1 bugs in v1.51.0?", ("v1.51.0", "P1", None)),
    ("how many bugs are still open in v1.51.0?", ("v1.51.0", None, "open")),
    ("how many bugs in version v1.51.0?", ("v1.51.0", None, None)),
    ("claude: how many bugs in *v1.51.0*", ("v1.51.0", None, None)),
    ("how many bugs with priority P1 and status open in v1.51.0", ("v1.51.0", "P1", "open")),
    ("how many bugs in all releases", ("*", None, None)),
    ("how many P1 bugs we have in v1.42.0 branch", ("v1.42.0", "P1", None)),
])
def test_every_word_count_contract_accepts_understood_questions(question, expected):
    assert bug_count.match(question) == bug_count.CountQuery(*expected)


def test_reply_formats_counts_and_links(monkeypatch):
    payload = '{"ref":"HEAD","releases":{"v1.42.0":{"total":35,"closed":24,"open":3,"unknown":8,"by_priority":{"P0":{"total":0,"closed":0,"open":0,"unknown":0},"P1":{"total":3,"closed":3,"open":0,"unknown":0},"P2":{"total":0,"closed":0,"open":0,"unknown":0},"P3":{"total":0,"closed":0,"open":0,"unknown":0},"unset":{"total":1,"closed":0,"open":0,"unknown":1}},"open_paths":[],"unknown_paths":[{"path":"docs/bugs/u.md","priority":"unset"}]}}}'
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, payload, False))
    answer = bug_count.reply(bug_count.CountQuery("v1.42.0", "P1", None))
    assert "v1.42.0: 3 P1 bug docs" in answer
    assert "no Priority line" in answer
    assert "Could not count" not in answer


def test_state_reply_uses_original_count_format(monkeypatch):
    payload = '{"ref":"HEAD","releases":{"v1.43.5":{"total":81,"closed":75,"open":6,"unknown":0,"by_priority":{},"open_paths":[],"unknown_paths":[]}}}'
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, payload, False))
    answer = bug_count.reply(bug_count.CountQuery("v1.43.5", None, "closed"))
    assert "v1.43.5: 75 closed bug docs — 75 fixed, 6 open" in answer  # agent-audit: allow assert-removed operator-requested rollback restores prior count format


def _tally_and_rev_parse(payload, sha_rc, sha):
    def spawn(cmd, **_kwargs):
        if cmd[:2] == ["git", "rev-parse"]:
            return sha_rc, sha, False
        return 0, payload, False
    return spawn


def test_footer_uses_original_ref_without_commit(monkeypatch):
    monkeypatch.setenv("K3DM_INDEX_REF", "HEAD")
    payload = '{"ref":"HEAD","releases":{"v1.43.5":{"total":81,"closed":75,"open":6,"unknown":0,"by_priority":{},"open_paths":[],"unknown_paths":[]}}}'
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text",
                        _tally_and_rev_parse(payload, 0, "5a31cf25" + "0" * 32 + "\n"))
    answer = bug_count.reply(bug_count.CountQuery("v1.43.5", None, None))
    assert "_Counted from docs/bugs/ at HEAD;" in answer  # agent-audit: allow assert-removed operator-requested rollback restores prior footer


def test_footer_omits_the_commit_when_rev_parse_fails(monkeypatch):
    payload = '{"ref":"HEAD","releases":{"v1.43.5":{"total":81,"closed":75,"open":6,"unknown":0,"by_priority":{},"open_paths":[],"unknown_paths":[]}}}'
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", _tally_and_rev_parse(payload, 128, "fatal: bad ref"))
    answer = bug_count.reply(bug_count.CountQuery("v1.43.5", None, None))
    assert "_Counted from docs/bugs/ at HEAD;" in answer
    assert "fatal" not in answer


def test_failed_tally_never_calls_model(monkeypatch):
    called = []
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (1, "", False))
    monkeypatch.setattr(bug_count, "_call_model", lambda: called.append(True)) if hasattr(bug_count, "_call_model") else None
    assert "Could not count bugs" in bug_count.reply(bug_count.CountQuery("*", None, None))
    assert called == []


def test_run_cluster_ask_count_does_not_spawn(monkeypatch, tmp_path):
    from webhook import agent
    monkeypatch.setattr(agent, "JOB_DIR", tmp_path)
    (tmp_path / "job").mkdir()
    monkeypatch.setattr(bug_count, "reply", lambda _query: "counted")
    monkeypatch.setattr(agent, "_spawn_capture_text", lambda *_a, **_k: pytest.fail("spawned"))
    monkeypatch.setattr(bug_count, "match", lambda _q: bug_count.CountQuery("v1.42.0", None, None))
    agent._run_cluster_ask("job", "codex", "how many bugs", "", max_turns=1)
    assert (tmp_path / "job/output").read_text().startswith("📊 Counted, not asked")


def test_unreadable_bug_count_question_reaches_agent_with_count_control(monkeypatch, tmp_path):
    from webhook import agent
    monkeypatch.setattr(agent, "JOB_DIR", tmp_path)
    (tmp_path / "job").mkdir()
    calls = []
    monkeypatch.setattr(agent, "_call_gemini", lambda prompt: calls.append(prompt) or "agent answer")
    monkeypatch.setattr(agent, "_notify_job", lambda *_args: None)
    agent._run_cluster_ask("job", "gemini", "how many vault bugs in v1.51.0", "", max_turns=1)
    assert calls and "how many vault bugs in v1.51.0" in calls[0]
    assert not (tmp_path / "job/output").read_text().startswith("📊 Counted")

    (tmp_path / "control").mkdir()
    monkeypatch.setattr(bug_count, "reply", lambda _query: "counted")
    agent._run_cluster_ask("control", "gemini", "how many bugs in v1.51.0", "", max_turns=1)
    assert not calls[0].startswith("counted")
    assert (tmp_path / "control/output").read_text().startswith("📊 Counted")


def test_ask_agent_gets_a_chinese_count_without_another_model_call(monkeypatch, tmp_path):
    from webhook import agent
    monkeypatch.setattr(agent, "JOB_DIR", tmp_path)
    (tmp_path / "job").mkdir()
    calls = []
    monkeypatch.setattr(agent, "_call_gemini", lambda prompt: calls.append(prompt) or "agent answer")
    monkeypatch.setattr(agent, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(bug_count, "translate", lambda *_a, **_k: pytest.fail("translated"))
    agent._run_cluster_ask("job", "gemini", "v1.51.0有多少個bug?", "", max_turns=1)
    assert len(calls) == 1 and "v1.51.0有多少個bug?" in calls[0]


def test_reply_runs_the_real_tally_without_relying_on_the_executable_bit():
    reply = bug_count.reply(bug_count.CountQuery("*", None, None))
    assert "Could not count bugs" not in reply
    assert "_Counted from docs/bugs/ at" in reply


def _release(total, p1=0, unset=0):
    empty = {"total": 0, "closed": 0, "open": 0, "unknown": 0}
    by_priority = {name: dict(empty) for name in ("P0", "P1", "P2", "P3", "unset")}
    by_priority["P1"] = {"total": p1, "closed": p1, "open": 0, "unknown": 0}
    by_priority["unset"] = {"total": unset, "closed": unset, "open": 0, "unknown": 0}
    return {"total": total, "closed": total, "open": 0, "unknown": 0, "by_priority": by_priority,
            "open_paths": [], "unknown_paths": []}


def _reply_with(monkeypatch, releases, query, ref="origin/k3d-manager-v1.43.0"):
    import json
    payload = json.dumps({"ref": ref, "releases": releases})
    monkeypatch.setenv("K3DM_INDEX_REF", ref)
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, payload, False))
    return bug_count.reply(query)


def test_last_n_releases_counts_back_from_the_current_release(monkeypatch):
    releases = {"v1.44.0": _release(1, p1=1), "v1.41.0": _release(9, p1=5),
                "v1.43.0": _release(3, p1=1, unset=1), "v1.42.0": _release(4, p1=2, unset=2)}
    answer = _reply_with(monkeypatch, releases, bug_count.CountQuery("last:2", "P1", None))
    lines = answer.splitlines()
    assert lines[0].startswith("Last 2 release(s) (current release v1.43.0")
    assert lines[1].startswith("v1.43.0: 1 P1 bug docs")
    assert lines[2].startswith("v1.42.0: 2 P1 bug docs")
    assert "v1.44.0:" not in answer and "v1.41.0:" not in answer
    assert answer.count("no Priority line") == 1
    assert "3 docs in these releases have no Priority line" in answer


def test_all_releases_sorted_by_version_and_capped(monkeypatch):
    releases = {f"v1.{minor}.0": _release(1) for minor in range(1, 14)}
    releases["v1.4.7"] = _release(1)
    releases["v1.4.6"] = _release(1)
    answer = _reply_with(monkeypatch, releases, bug_count.CountQuery("*", None, None))
    shown = [line.split(":")[0] for line in answer.splitlines() if line.startswith("v1.")]
    assert shown == [f"v1.{minor}.0" for minor in range(13, 4, -1)] + ["v1.4.7"]
    assert "All releases: 15 bug docs." in answer
    assert "5 older ones omitted" in answer


def test_all_releases_with_priority_skips_releases_without_a_match(monkeypatch):
    releases = {"v1.42.0": _release(4, p1=2, unset=1), "v1.41.0": _release(9, unset=3)}
    answer = _reply_with(monkeypatch, releases, bug_count.CountQuery("*", "P1", None))
    assert "v1.41.0:" not in answer
    assert "4 docs in these releases have no Priority line" in answer


def _closed_payload(count, priority="P1"):
    closed = ",".join(f'{{"path":"docs/bugs/f{i}.md","priority":"{priority}"}}' for i in range(count))
    other = '{"path":"docs/bugs/other.md","priority":"P2"}'
    return ('{"ref":"HEAD","releases":{"v1.43.5":{"total":%d,"closed":%d,"open":0,"unknown":0,'
            '"by_priority":{"P1":{"total":%d,"closed":%d,"open":0,"unknown":0}},'
            '"open_paths":[],"unknown_paths":[],"closed_paths":[%s,%s]}}}'
            % (count + 1, count + 1, count, count, closed, other))


def test_reply_links_fixed_docs_for_a_release(monkeypatch):
    monkeypatch.setenv("K3DM_INDEX_REF", "HEAD")
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, _closed_payload(2), False))
    answer = bug_count.reply(bug_count.CountQuery("v1.43.5", "P1", None))
    assert "Fixed: <https://github.com/" in answer
    assert "|docs/bugs/f0.md>" in answer
    assert "|docs/bugs/f1.md>" in answer
    assert "other.md" not in answer


def test_reply_caps_fixed_links_at_ten(monkeypatch):
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, _closed_payload(13), False))
    answer = bug_count.reply(bug_count.CountQuery("v1.43.5", "P1", None))
    assert answer.count("Fixed: ") == 10
    assert "and 3 more fixed" in answer


@pytest.mark.parametrize("query", [
    bug_count.CountQuery("v1.43.5", "P1", "open"),
    bug_count.CountQuery("*", "P1", None),
])
def test_reply_omits_fixed_links_for_open_or_all_release_questions(monkeypatch, query):
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", lambda *_a, **_k: (0, _closed_payload(2), False))
    assert "Fixed: " not in bug_count.reply(query)


def test_named_release_budget_reports_exact_omissions(monkeypatch):
    data = _release(87)
    data.update(open=6, closed=81, open_paths=[
        {"path": f"docs/bugs/2026-10-31-open-example-long-description-{i}.md"} for i in range(6)],
        closed_paths=[{"path": f"docs/bugs/2026-10-31-fixed-example-long-description-{i}.md"}
                      for i in range(81)])
    _reply_with(monkeypatch, {"v1.43.5": data}, bug_count.CountQuery("v1.43.5", None, None))
    answer = ask_docs.answer("how many bugs in v1.43.5")
    assert "87 bug docs — 81 fixed, 6 open" in answer
    assert answer.count("Open: ") == 6
    assert f"…and {81 - answer.count('Fixed: ')} more fixed." in answer
    assert answer.index("Open: ") < answer.index("Fixed: ")
    assert "name a release to see the full list" not in answer
    assert len(answer) <= ask_docs.MAX_REPLY_CHARS
    assert answer.count("<") == answer.count(">")


def test_open_links_are_dropped_last_and_counted(monkeypatch):
    data = _release(30)
    data.update(open=20, closed=10, open_paths=[
        {"path": f"docs/bugs/{'open-long-description-' * 5}{i}.md"} for i in range(20)],
        closed_paths=[{"path": f"docs/bugs/fixed-{i}.md"} for i in range(10)])
    answer = _reply_with(monkeypatch, {"v1.43.5": data}, bug_count.CountQuery("v1.43.5", None, None))
    assert "Fixed: " not in answer
    assert f"…and {20 - answer.count('Open: ')} more open." in answer
    assert "…and 10 more fixed." in answer  # agent-audit: allow assert-removed same assertion, f prefix dropped (ruff F541)
    assert len(answer) + len("\n\nSources: none") <= ask_docs.MAX_REPLY_CHARS
    assert answer.count("<") == answer.count(">")


def test_fetched_upstream_and_local_fallback(monkeypatch, tmp_path):
    git = shutil.which("git")
    upstream, clone = tmp_path / "upstream", tmp_path / "clone"

    def run(*args, cwd=None):
        return subprocess.run([git, *map(str, args)], cwd=cwd, check=True,
                              capture_output=True, text=True).stdout.strip()

    run("init", "-b", "k3d-manager-v1.43.13", upstream)
    run("config", "user.email", "test@example.com", cwd=upstream)
    run("config", "user.name", "Test", cwd=upstream)
    def import_commit(message, files, parent=None):
        data = f"commit refs/heads/k3d-manager-v1.43.13\ncommitter Test <test@example.com> 1 +0000\ndata {len(message)}\n{message}\n"
        if parent:
            data += f"from {parent}\n"
        for name, content in files.items():
            data += f"M 100644 inline {name}\ndata {len(content)}\n{content}\n"
        subprocess.run([git, "fast-import", "--quiet"], cwd=upstream, input=data,
                       text=True, check=True, capture_output=True)

    initial_bug = "**Status:** OPEN\n**Priority:** P3\n**Branch:** k3d-manager-v1.43.13\n"
    import_commit("initial", {"docs/bugs/initial.md": initial_bug})
    run("clone", upstream, clone)
    content = "**Status:** OPEN\n**Priority:** P2\n**Branch:** k3d-manager-v1.43.13\n"
    import_commit("add bugs", {f"docs/bugs/{name}.md": content for name in ("one", "two")},
                  run("rev-parse", "HEAD", cwd=upstream))
    run("fetch", "origin", cwd=clone)

    scripts = clone / "scripts"
    (scripts / "lib" / "webhook").mkdir(parents=True)
    shutil.copy(ROOT / "scripts" / "bug-tally.py", scripts)
    shutil.copytree(ROOT / "scripts" / "lib" / "hermes", scripts / "lib" / "hermes")
    monkeypatch.setattr(bug_count, "__file__", str(scripts / "lib" / "webhook" / "bug_count.py"))
    assert Path(bug_count.__file__).resolve().parents[3] == clone
    assert clone != ROOT

    log = tmp_path / "git.log"
    wrapper = tmp_path / "bin"
    wrapper.mkdir()
    (wrapper / "git").write_text(f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{log}"\nexec "{git}" "$@"\n')
    (wrapper / "git").chmod(0o755)
    monkeypatch.setenv("PATH", f"{wrapper}{os.pathsep}{os.environ['PATH']}")
    monkeypatch.delenv("K3DM_INDEX_REF", raising=False)
    head = run("rev-parse", "HEAD", cwd=clone)
    reflog = run("reflog", "--format=%H %gs", cwd=clone)
    query = bug_count.CountQuery("v1.43.13", "P2", None)
    answer = bug_count.reply(query)
    assert "v1.43.13: 2 P2 bug docs" in answer
    assert "Counted at local HEAD (no upstream)." not in answer
    assert "origin/k3d-manager-v1.43.13" in answer
    monkeypatch.setenv("K3DM_INDEX_REF", "HEAD")
    assert "0 P2 bug docs" in bug_count.reply(query)
    monkeypatch.delenv("K3DM_INDEX_REF")
    run("branch", "--unset-upstream", cwd=clone)
    answer = bug_count.reply(query)
    assert "Counted at local HEAD (no upstream)." in answer
    assert "0 P2 bug docs" in answer
    assert run("rev-parse", "HEAD", cwd=clone) == head
    assert run("reflog", "--format=%H %gs", cwd=clone) == reflog
    assert not any(line.split()[0] in {"fetch", "pull", "merge", "reset", "checkout"}
                   for line in log.read_text().splitlines())


@pytest.mark.parametrize("result", [(1, "error", False), (0, "", True), (0, "", False)])
def test_upstream_resolution_failure_falls_back(monkeypatch, result):
    monkeypatch.delenv("K3DM_INDEX_REF", raising=False)
    payload = '{"releases":{"v1.43.13":{"total":0}}}'
    def spawn(cmd, **kwargs):
        return result if cmd[0] == "git" else (0, payload, False)
    monkeypatch.setattr(bug_count.proc, "_spawn_capture_text", spawn)
    answer = bug_count.reply(bug_count.CountQuery("v1.43.13", None, None))
    assert "Counted at local HEAD (no upstream)." in answer
    assert "at HEAD;" in answer


def test_curly_apostrophe_from_a_phone_reads_like_the_straight_one():
    straight = bug_count.match("what's the number of P1 bugs in v1.51.0?")
    assert straight == bug_count.CountQuery("v1.51.0", "P1", None)
    assert bug_count.match("what\u2019s the number of P1 bugs in v1.51.0?") == straight
    assert bug_count.match("what\u2019s the number of vault bugs in v1.51.0?") is None
