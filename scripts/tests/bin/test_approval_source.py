"""Tests for the source of an approval. Numbers refer to the spec
docs/bugs/2026-12-29-spec-gate-accepts-an-approval-nobody-gave.md. All log text is invented; the form
follows real logs of Claude Code 2.1.358 (m4, 2026-12-30, structure only)."""

import datetime as dt
import json
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from scripts.lib import spec_intent
from scripts.lib.approval_source import approval_code, find

REAL_HOME = Path.home()
REAL_LOGS = (REAL_HOME / ".claude").resolve()
CODE = "checks-0123456789"
OTHER = "checks-abcdef0123"
TODAY = dt.date(2026, 12, 31)
HUMAN = {"origin": {"kind": "human"}, "promptSource": "typed", "entrypoint": "cli"}


def _row(kind, content, *, ts="2026-12-30T12:00:00Z", **extra):
    return {"type": kind, "timestamp": ts, "sessionId": "fixture-session", **extra,
            "message": {"role": kind, "content": content}}


def ask(text, **extra):
    return _row("assistant", [{"type": "text", "text": text}], **extra)


def say(text, **extra):
    return _row("user", text, **{**HUMAN, **extra})


def late(prompt, kind="human", **note):
    human = {"humanTurn": True} if kind == "human" else {}
    return {"type": "attachment", "timestamp": "2026-12-30T12:00:00Z", "sessionId": "fixture-session", "entrypoint": "cli",
            "attachment": {"type": "queued_command", "origin": {"kind": kind}, "prompt": prompt, **human, **note}}


def window(answers, *, name="AskUserQuestion", call_extra=None, result_extra=None, asked=None):
    """Return the call and its result; answers maps each question to the answer."""
    options = [{"label": "Approve all"}, {"label": "Yes"}, {"label": "Deny"}]
    questions = [{"question": q, "options": options} for q in answers]
    call = _row("assistant", [{"type": "tool_use", "id": "tool-1", "name": name,
                               "input": {"questions": asked or questions}}], uuid="call-1", **(call_extra or {}))
    result = _row("user", [{"type": "tool_result", "tool_use_id": "tool-1", "content": "answered"}], entrypoint="cli",
                  sourceToolAssistantUUID="call-1", toolUseResult={"questions": questions, "answers": answers})
    return [call, {**result, **(result_extra or {})}]


def write_log(root, rows, name="session"):
    # agent-audit: allow assert-removed the landing keeps its temporary folder under the home; the real logs stay protected
    assert REAL_LOGS not in [root.resolve(), *root.resolve().parents]
    root.mkdir(parents=True, exist_ok=True)
    path = root / f"{name}.jsonl"
    path.write_text("".join((r if isinstance(r, str) else json.dumps(r)) + "\n" for r in rows), encoding="utf-8")
    return root


def look(tmp_path, rows, code=CODE):
    return find(code, write_log(tmp_path / "logs", rows))


# 1 and 6
@pytest.mark.parametrize("rows", [
    pytest.param([ask(CODE), say("yes")], id="typed"),
    pytest.param([ask(CODE), ask("These are all the checks."), say("yes")], id="more-text-after-the-code"),
    pytest.param([ask(CODE), ask(f"Again: {CODE}"), say("yes")], id="same-code-twice"),
    pytest.param([ask(CODE), say("yes", promptSource="queued")], id="queued-row"),
    pytest.param([ask(CODE), late("yes")], id="queued-attachment-text"),
    pytest.param([ask(CODE), late([{"type": "text", "text": "yes"}])], id="queued-attachment-blocks"),
    pytest.param([ask(CODE), _row("user", "done", origin={"kind": "task-notification"}, entrypoint="cli"), say("yes")],
                 id="task-between"),
])
def test_1_and_6_a_plain_yes_right_after_the_code_is_found(tmp_path, rows):
    answer = look(tmp_path, rows)
    assert answer and (answer.kind, answer.answer, answer.session_id) == ("chat", "yes", "fixture-session")


def test_2_another_message_between_question_and_yes(tmp_path):
    assert look(tmp_path, [ask(CODE), say("wait"), say("yes")]) is None
    assert look(tmp_path, [ask(CODE), late("wait"), say("yes")]) is None


# 3 and 16
@pytest.mark.parametrize("words", ["no", "yes, but only the first", "wait", "I think yes would be too early, show me more",
                                   "yes\nand one more thing", "", "ok", "okay", "sure", "好"])
def test_3_and_16_not_a_plain_yes(tmp_path, words):
    assert look(tmp_path, [ask(CODE), say(words)]) is None


@pytest.mark.parametrize("words", ["yes", "Yes.", "yes please", "yes to all", "approve", "Approved!", "approve all",
                                   "approve both", "go ahead", "可以", "同意", " yes "])
def test_3_control_every_listed_yes_counts(tmp_path, words):
    assert look(tmp_path, [ask(CODE), say(words)])


def test_4_window(tmp_path):
    question = f"Approve these checks? {CODE}"
    answer = look(tmp_path, window({question: "Approve all"}))
    assert answer and (answer.kind, answer.question, answer.answer) == ("window", question, "Approve all")
    assert look(tmp_path, window({question: "Deny"})) is None
    assert look(tmp_path, window({question: "Approve, but not the second one"})) is None
    assert look(tmp_path, window({question: "Deny", "Another thing?": "Yes"})) is None


def test_4_a_no_in_the_window_is_not_healed_by_a_later_yes(tmp_path):
    assert look(tmp_path, [ask(CODE), *window({f"Start? {CODE}": "Deny"}), say("yes")]) is None


# 5
@pytest.mark.parametrize("answer", [
    pytest.param(say("yes", origin={"kind": "peer"}), id="peer"),
    pytest.param(say("yes", origin={"kind": "task-notification"}), id="task"),
    pytest.param(say("yes", promptSource="sdk"), id="sdk"),
    pytest.param(say("yes", entrypoint="sdk-cli"), id="entrypoint"),
    pytest.param(say("yes", isSidechain=True), id="side-chain"),
    pytest.param(say("yes", isMeta=True), id="meta"),
    pytest.param(_row("user", "yes", entrypoint="cli"), id="no-origin"),
    pytest.param(_row("user", [{"type": "tool_result", "tool_use_id": "x", "content": "yes"}], entrypoint="cli"), id="tool-result"),
    pytest.param(late("yes", kind="peer"), id="attachment-peer"),
    pytest.param(late("yes", kind="task-notification"), id="attachment-task"),
    pytest.param(late("yes", humanTurn=False), id="attachment-not-human-turn"),
    pytest.param(late("yes", isMeta=True), id="attachment-meta"),
])
def test_5_a_yes_of_somebody_else_never_counts(tmp_path, answer):
    assert look(tmp_path, [ask(CODE), answer]) is None


def test_7_the_newest_question_decides(tmp_path):
    first = [ask(CODE, ts="2026-12-30T10:00:00Z"), say("yes", ts="2026-12-30T10:01:00Z")]
    assert look(tmp_path, first)
    assert look(tmp_path, [*first, ask(CODE, ts="2026-12-30T11:00:00Z"), say("no", ts="2026-12-30T11:01:00Z")]) is None
    assert look(tmp_path, [*first, ask(CODE, ts="2026-12-30T11:00:00Z")]) is None


@pytest.mark.parametrize("read_first", ["refused.jsonl", "older-yes.jsonl"])
def test_7_a_refusal_in_another_session_wins_over_an_older_yes(tmp_path, monkeypatch, read_first):
    root = tmp_path / "two"
    write_log(root, [ask(CODE, ts="2026-12-30T11:00:00Z"), say("no", ts="2026-12-30T11:01:00Z")], "refused")
    write_log(root, [ask(CODE, ts="2026-12-30T10:00:00Z"), say("yes", ts="2026-12-30T10:01:00Z")], "older-yes")
    listed = sorted(root.glob("*.jsonl"), key=lambda path: path.name != read_first)
    assert len(listed) == 2 and listed[0].name == read_first
    monkeypatch.setattr(Path, "glob", lambda self, pattern: iter(listed))
    assert find(CODE, root) is None
    monkeypatch.setattr(Path, "glob", lambda self, pattern: iter([root / "older-yes.jsonl"]))
    assert find(CODE, root)


BASE = ("docs/a.md", [{"id": "E1", "kind": "offline", "intent": "see one"}, {"id": "E2", "kind": "live", "intent": "see two"}],
        ["works"], ["fails"], ["x.py"])


@pytest.mark.parametrize("position,value", [
    pytest.param(0, "docs/b.md", id="name"),
    pytest.param(1, [{**BASE[1][0], "intent": "other"}, BASE[1][1]], id="intent"),
    pytest.param(1, [{**BASE[1][0], "kind": "live"}, BASE[1][1]], id="kind"),
    pytest.param(1, [{**BASE[1][0], "id": "E9"}, BASE[1][1]], id="id"),
    pytest.param(1, BASE[1][::-1], id="order"),
    pytest.param(2, ["works partly"], id="must"),
    pytest.param(3, ["fails often"], id="must_not"),
    pytest.param(4, ["x.py", "y.py"], id="files"),
])
def test_8_the_code_binds_each_part(position, value):
    changed = list(BASE)
    changed[position] = value
    assert approval_code(*changed) != approval_code(*BASE)


def test_8_white_space_and_the_order_of_files_do_not_matter():
    spaced = ("docs/a.md", [{**BASE[1][0], "intent": " see   one "}, BASE[1][1]], ["  works"], ["fails "], ["x.py"])
    assert approval_code(*spaced) == approval_code(*BASE)
    assert approval_code(*BASE[:4], ["b", "a"]) == approval_code(*BASE[:4], ["a", "b"])


def test_9_broken_lines_and_missing_folders(tmp_path):
    assert find(CODE, tmp_path / "missing") is None
    (tmp_path / "empty").mkdir()
    assert find(CODE, tmp_path / "empty") is None
    assert look(tmp_path, ["not json", "[1]", '{"type":"user","message":null}', '{"type":"assistant","message":{"content":[7]}}',
                           ask(CODE), '{"type":"user","mess', say("yes"), "{"])
    (tmp_path / "logs/gone.jsonl").symlink_to(tmp_path / "nowhere")
    (tmp_path / "logs/folder.jsonl").mkdir()
    assert find(CODE, tmp_path / "logs")


# 14
QUESTION = f"Approve? {CODE}"


@pytest.mark.parametrize("rows", [
    pytest.param(window({QUESTION: "Yes"}, name="OtherTool"), id="other-tool"),
    pytest.param(window({QUESTION: "Yes"})[1:], id="call-not-in-the-log"),
    pytest.param(window({QUESTION: "Yes"}, call_extra={"isSidechain": True}), id="call-in-side-chain"),
    pytest.param(window({QUESTION: "Yes"}, asked=[{"question": "May I read a file?", "options": [{"label": "Yes"}]}]), id="other-question"),
    pytest.param(window({QUESTION: "Yes"}, result_extra={"sourceToolAssistantUUID": "x"}), id="other-message"),
])
def test_14_a_forged_window_never_counts(tmp_path, rows):
    assert look(tmp_path, [ask(CODE), *rows]) is None


def test_14_control_the_real_call_counts(tmp_path):
    assert look(tmp_path, [ask(CODE), *window({QUESTION: "Yes"})])


@pytest.mark.parametrize("rows", [
    pytest.param([ask(f"{CODE} and {OTHER}"), say("yes")], id="one-text"),
    pytest.param([ask(CODE), ask(OTHER), say("yes")], id="two-texts"),
    pytest.param(window({f"{CODE} and {OTHER}?": "Yes"}), id="one-question"),
])
def test_15_one_yes_never_counts_for_two_codes(tmp_path, rows):
    assert look(tmp_path, rows, CODE) is None
    assert look(tmp_path, rows, OTHER) is None


def test_15_two_questions_in_one_window_decide_for_themselves(tmp_path):
    rows = window({f"First? {CODE}": "Yes", f"Second? {OTHER}": "Deny"})
    assert look(tmp_path, rows, CODE)
    assert look(tmp_path, rows, OTHER) is None


def test_15_a_code_of_an_earlier_turn_does_not_disturb(tmp_path):
    assert look(tmp_path, [ask(OTHER), say("yes"), ask(CODE), say("yes")])


# 17
SPEC = """# Spec

**Intent approved:** operator, 2026-12-31

## Files

| File | Change |
|---|---|
| `a.txt` | edit |
| `b.txt` | edit |

## Acceptance

```yaml
must:
  - it works
must_not:
  - it breaks
  - it leaks
evidence:
  - id: E1
    kind: offline
    intent: You see it work.
```
"""


@pytest.fixture
def approved(tmp_path, monkeypatch):
    """A spec with a yes to its code of now; returns the file, the log folder and the code."""
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    assert Path.home() == home != REAL_HOME
    path = tmp_path / "spec.md"
    path.write_text(SPEC, encoding="utf-8")
    monkeypatch.setattr(sys, "argv", ["spec_intent.py", "code", str(path), "--name", "docs/bugs/s.md"])
    assert spec_intent.main() == 0
    saved = list((home / spec_intent.SAVED_TEXT).glob("*.txt"))
    assert len(saved) == 1
    logs = write_log(tmp_path / "logs", [ask(saved[0].stem), say("yes")])
    return path, logs, saved[0]


def gaps(path, logs):
    return spec_intent.check(path, name="docs/bugs/s.md", start_date=TODAY, projects_dir=logs)


def test_17_control_the_unchanged_spec_passes(approved):
    path, logs, _ = approved
    assert gaps(path, logs) == []
    path.write_text(SPEC + "\n## Notes\n\nMore text.\n", encoding="utf-8")
    assert gaps(path, logs) == []


@pytest.mark.parametrize("old,new,summary", [
    pytest.param("You see it work.", "You see nothing.", "evidence intent 1 changed", id="intent"),
    pytest.param("- it works", "- it works a little", "must 1 changed", id="must"),
    pytest.param("- it leaks", "- it leaks much", "must_not 2 changed", id="must_not"),
    pytest.param("| `b.txt` | edit |", "| `b.txt` | edit |\n| `bin/x` | edit |", "file added: bin/x", id="file-added"),
    pytest.param("| `b.txt` | edit |\n", "", "file removed: b.txt", id="file-removed"),
])
def test_17_the_refusal_names_exactly_what_changed(approved, monkeypatch, capsys, old, new, summary):
    path, logs, saved = approved
    assert SPEC.count(old) == 1
    path.write_text(SPEC.replace(old, new), encoding="utf-8")
    found = gaps(path, logs)
    assert found[0].startswith("no plain yes of the operator found for checks-")
    assert found[1] == f"an older version was approved on 2026-12-30; what changed: {summary}"
    assert found[2].endswith(f"diff {path} --name docs/bugs/s.md --old-code {saved.stem}")
    monkeypatch.setattr(sys, "argv", ["spec_intent.py", "diff", str(path), "--name", "docs/bugs/s.md", "--old-code", saved.stem])
    capsys.readouterr()
    assert spec_intent.main() == 0
    changed = [line for line in capsys.readouterr().out.splitlines() if line[:1] in "+-" and line[:3] not in ("+++", "---")]
    assert len(changed) == (1 if summary.startswith("file") else 2)


def test_17_without_the_saved_text_what_changed_is_not_known(approved):
    path, logs, saved = approved
    saved.unlink()
    path.write_text(SPEC.replace("it leaks", "it leaks much"), encoding="utf-8")
    assert "what changed is not known" in " ".join(gaps(path, logs))


def test_17_a_forged_saved_text_never_makes_an_approval(approved):
    path, logs, saved = approved
    weaker = SPEC.replace("  - it leaks\n", "")
    path.write_text(weaker, encoding="utf-8")
    items, must, must_not, problems = spec_intent._acceptance(weaker)
    assert not problems
    saved.write_text(spec_intent._spec_text("docs/bugs/s.md", items, must, must_not, spec_intent._files(weaker)[0]), encoding="utf-8")
    assert "an older version was approved on 2026-12-30; what changed is not known" in gaps(path, logs)


def test_find_prints_only_the_named_fields(approved):
    path, logs, saved = approved
    write_log(logs, [say("a private remark"), ask("x" * 500 + saved.stem + " text after the code"), say("yes")])
    out = subprocess.run([sys.executable, str(ROOT / "scripts/lib/spec_intent.py"), "find", str(path), "--name", "docs/bugs/s.md",
                          "--projects-dir", str(logs)], capture_output=True, text=True, timeout=30)
    assert out.returncode == 0
    assert out.stdout.rstrip("\n").endswith(f"{'x' * 283}{saved.stem} | yes")
    assert "x" * 284 not in out.stdout and "private" not in out.stdout and "after the code" not in out.stdout
