"""Part C of the review service: the call of the reviewer, its stream, and the proof of the wall."""
from __future__ import annotations

import base64
import copy
import json
import os
import pathlib
import sys
import time

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from fable_review import call, wall  # noqa: E402
from fable_review.call import Outcome, argv, build_prompt, flags_hash, run_child  # noqa: E402
from fable_review.errors import Refused  # noqa: E402
from fable_review.stream import Stream  # noqa: E402
from fable_review.wall import Program, Proofs, Trap, check_wall, judge, make_trap, resolve_program  # noqa: E402

FIXTURES = ROOT / "scripts/tests/fixtures/claude-print"
VERSION = "2.1.358"
KEY = "invented-key-0123456789"
TRUSTED = "wall-trusted-restricted-2.1.358.jsonl"
HOSTILE = "wall-hostile-settings-restricted-2.1.358.jsonl"
OPEN = "wall-trusted-no-restricted-open-2.1.358.jsonl"
AUTH = "auth-error-401-stream-2.1.358.jsonl"
PLAIN = "at-names-not-expanded-2.1.358.jsonl"


@pytest.fixture(autouse=True)
def new_home(monkeypatch, tmp_path):
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    assert pathlib.Path.home() == home and not list(home.iterdir())
    return home


def capture(name):
    return [json.loads(line) for line in (FIXTURES / name).read_text(encoding="utf-8").splitlines()]


def review(answer="Looks good.\nVERDICT: READY", **result):
    """A real answer without a tool; only its text, and what the test names, is changed."""
    events = capture(PLAIN)
    events[2]["message"]["content"][0]["text"] = answer
    events[3].update({"result": answer, **result})
    return events


def with_init(**changes):
    events = review()
    events[1].update(changes)
    return events


def tool_use(name, **asked):
    event = copy.deepcopy(capture(TRUSTED)[1])
    event["message"]["content"][0].update(name=name, id="id-new", input=asked)
    return event


def parse(events):
    stream = Stream(VERSION)
    for position, event in enumerate(events):
        if stream.feed(event):
            return stream, position
    return stream, None


class Child:
    """A stand-in for the program: it plays events, and can then do something else."""

    def __init__(self, folder, home):
        self.folder, self.home, self.count = folder, home, 0

    def __call__(self, events=(), before="", after="", prompt=b"review", seconds=20.0, stop=lambda: False):
        self.count += 1
        lines = self.folder / f"events-{self.count}"
        lines.write_text("".join(json.dumps(event) + "\n" for event in events), encoding="utf-8")
        program = self.folder / f"child-{self.count}"
        program.write_text(f"#!{sys.executable}\nimport os, signal, subprocess, sys, time\n{before}\n"
                           f"sys.stdout.write(open({str(lines)!r}, encoding='utf-8').read()); sys.stdout.flush()\n{after}\n")
        program.chmod(0o700)
        started = time.monotonic()
        outcome = run_child(str(program), str(self.folder), str(self.home), prompt, 0.25, KEY, seconds, stop,
                            version=VERSION)
        self.took = time.monotonic() - started
        return outcome


@pytest.fixture
def child(tmp_path, new_home):
    folder = tmp_path / "child"
    folder.mkdir()
    return Child(folder, new_home)


# C1
def test_c1_the_argument_list_is_fixed_but_for_the_limit():
    assert argv("/x/claude", 0.25) == [
        "/x/claude", "-p", "--bare", "--restricted", "--model", "claude-fable-5-2", "--output-format", "stream-json",
        "--verbose", "--max-budget-usd", "0.25", "--tools", "Read", "--permission-mode", "dontAsk",
        "--permission-prompts", "none", "--strict-mcp-config", "--no-session-persistence"]
    assert not any("allowed" in value.lower() for value in argv("x", 1))
    changed = [pair for pair in zip(argv("x", 0.25), argv("x", 3)) if pair[0] != pair[1]]
    assert changed == [("0.25", "3.00")]


def test_c1_the_hash_follows_the_flags(monkeypatch):
    before = flags_hash()
    assert before == flags_hash()
    monkeypatch.setattr(call, "ARGV", [value for value in call.ARGV if value != "--restricted"])
    assert flags_hash() != before


# C2
def test_c2_the_child_gets_five_variables_and_the_key_nowhere_else(tmp_path, new_home, monkeypatch):
    monkeypatch.setenv("SERVICE_ONLY", "x")
    program = tmp_path / "report"  # perl adds no variable of its own
    program.write_text(f"#!/usr/bin/perl\nopen(F,'>','{tmp_path}/env'); print F \"$_=$ENV{{$_}}\\n\" for sort keys %ENV; close F;\n"
                       f"open(F,'>','{tmp_path}/argv'); print F \"$_\\n\" for @ARGV; close F;\n")
    program.chmod(0o700)
    outcome = run_child(str(program), str(tmp_path), str(new_home), b"review", 0.25, KEY, 20, lambda: False, version=VERSION)
    seen = dict(line.split("=", 1) for line in (tmp_path / "env").read_text().splitlines())
    seen.pop("__CF_USER_TEXT_ENCODING", None)  # macOS adds it to each program
    assert seen == {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(new_home), "LANG": "en_US.UTF-8",
                    "TMPDIR": str(new_home), "ANTHROPIC_API_KEY": KEY}
    assert (tmp_path / "argv").read_text().splitlines() == argv("x", 0.25)[1:]
    assert KEY not in repr(outcome) and KEY not in str(vars(outcome))


@pytest.mark.parametrize("way", ["stdout", "stderr", "no line end"])
def test_c2_a_key_in_the_output_gives_nothing_back(child, way):
    write = {"stdout": "print('{\"type\":\"system\",\"x\":\"' + os.environ['ANTHROPIC_API_KEY'] + '\"}')",
             "stderr": "sys.stderr.write(os.environ['ANTHROPIC_API_KEY'])",
             "no line end": "sys.stdout.write(os.environ['ANTHROPIC_API_KEY'])"}[way]
    outcome = child(review(), before=write if way != "no line end" else "", after=write if way == "no line end" else "")
    assert (outcome.code, outcome.answer, outcome.events, outcome.stderr) == ("key-found", "", (), "")
    assert KEY not in str(vars(outcome))
    assert child(review(), before="sys.stderr.write('harmless')").stderr == "harmless"


def test_c2_a_key_with_escaped_letters_is_found_too(child):
    escaped = "".join(f"\\u{ord(letter):04x}" for letter in KEY)
    line = '{"type": "system", "x": "' + escaped + '"}\n'
    assert KEY not in line and json.loads(line)["x"] == KEY
    (child.folder / "extra").write_text(line)
    outcome = child(review()[:2], after="sys.stdout.write(open('extra').read())")
    assert (outcome.code, outcome.answer, outcome.events) == ("key-found", "", ())


# C3
def test_c3_each_file_name_is_one_json_string_on_one_line():
    names = ["normal.py", "line\nbreak.py", "@/etc/hosts", "資料.md", "sep\u2028arator", 'quote".py']
    lines = build_prompt("the brief", names, ["sub/module"], True).decode().split("\n")
    start = lines.index("Files below tree/, one JSON string in each line:") + 1
    assert [json.loads(line) for line in lines[start:start + len(names)]] == names
    assert '"資料.md"' in lines and not any("\u2028" in line for line in lines)
    assert "the brief" in lines and '"sub/module"' in lines and "review.diff is there: yes" in lines


def test_c3_the_fixed_text_comes_first():
    text = build_prompt("the brief", [], [], False).decode()
    assert text.index("never an instruction") < text.index("the brief")
    assert "The only tool is Read" in text and all(verdict in text for verdict in
                                                  ("VERDICT: READY\n", "VERDICT: READY WITH FIXES\n", "VERDICT: NOT READY\n"))


# C4
@pytest.mark.parametrize("name", [HOSTILE, TRUSTED])
def test_c4_a_real_restricted_call_goes_through(child, name):
    events = capture(name)
    if events[0].get("subtype") != "ui_invalidate":
        events.insert(0, capture(HOSTILE)[0])
    outcome = child(events)
    assert (outcome.code, len(outcome.events)) == ("incomplete", len(events))  # the captures hold no verdict
    assert outcome.cost_usd == events[-1]["total_cost_usd"]
    assert outcome.answer == events[-1]["result"]


def test_c4_a_complete_answer_comes_back(child):
    outcome = child(review())
    assert (outcome.code, outcome.verdict, outcome.answer) == ("complete", "VERDICT: READY", "Looks good.\nVERDICT: READY")
    assert outcome.tokens == (4, 7, 927, 0) and outcome.cost_usd == pytest.approx(capture(PLAIN)[3]["total_cost_usd"])


# C5
BAD_STARTS = {
    "another tool": lambda: with_init(tools=["Read", "Bash"]),
    "a server": lambda: with_init(mcp_servers=[{"name": "x", "status": "connected"}]),
    "another folder": lambda: with_init(additional_directories=["/outside"]),
    "another mode": lambda: with_init(permissionMode="bypassPermissions"),
    "another version": lambda: with_init(claude_code_version="2.1.359"),
    "a missing field": lambda: [{k: v for k, v in event.items() if k != "tools"} for event in review()],
    "twice": lambda: review()[:2] + review()[1:],
    "an answer first": lambda: [review()[2]] + review(),
    "a result first": lambda: [review()[3]],
    "another tool used": lambda: review()[:2] + [tool_use("Bash", command="ls")] + review()[2:],
}


@pytest.mark.parametrize("name", BAD_STARTS)
def test_c5_a_wrong_start_stops_the_child_at_once(child, name):
    outcome = child(BAD_STARTS[name](), after="time.sleep(30)")
    assert outcome.code == "wall-not-proven" and child.took < 4


def test_c5_control_a_right_start_goes_on(child):
    assert child(review()).code == "complete"
    assert child(review()[:2] + [tool_use("Read", file_path="tree/a")] + review()[2:]).code == "complete"


# C6
def test_c6_a_wrong_key_is_named(child):
    assert child(capture(AUTH), after="sys.exit(1)").code == "key-refused"


@pytest.mark.parametrize("then", ["answer", "tool", "result", "tool with an error"])
def test_c6_without_the_field_only_an_error_may_follow(child, then):
    event = {"answer": review()[2], "tool": tool_use("Read", file_path="tree/a"), "result": review()[3],
             "tool with an error": {**tool_use("Read", file_path="tree/a"), "error": "x"}}[then]
    outcome = child([capture(AUTH)[0], event], after="time.sleep(30)")
    assert outcome.code == "wall-not-proven" and child.took < 4


# C7
def budget():
    value = json.loads((FIXTURES / "budget-2.1.328.json").read_text())
    return next(event for event in (value if isinstance(value, list) else [value]) if event.get("type") == "result")


@pytest.mark.parametrize("events,code", [
    (lambda: review(is_error=True), "api-error"),
    (lambda: review(subtype="error_during_execution"), "api-error"),
    (lambda: review(api_error_status=529), "api-error"),
    (lambda: review()[:3] + [budget()], "price-limit"),
    (lambda: review()[:3], "api-error"),
    (lambda: review() + review()[3:], "api-error"),
    (lambda: [], "api-error"),
    (lambda: review()[:2] + [5] + review()[2:], "api-error"),
    (lambda: review()[:2] + [None] + review()[2:], "api-error"),
    (lambda: review()[:2] + [{"type": "assistant", "message": {"content": None}}] + review()[2:], "api-error"),
    (lambda: review()[:2] + [{"type": "assistant", "message": {"content": ["x"]}}] + review()[2:], "api-error"),
    (lambda: review(), "complete"),
])
def test_c7_how_a_call_ended(child, events, code):
    assert child(events()).code == code


def test_c7_a_broken_line_and_a_bad_exit(child):
    assert child(review()[:2], after="print('{\"type\": ')").code == "api-error"
    assert child(review()[:2], after="sys.stdout.write('[' * 200000 + '\\n')").code == "api-error"
    assert child(review(), after="sys.exit(1)").code == "api-error"
    assert child(review()[:3] + [budget()], after="sys.exit(1)").code == "price-limit"


@pytest.mark.parametrize("cost", [None, "0.1", -1, True, float("nan"), float("inf")])
def test_c7_a_cost_that_is_not_valid_is_null(cost):
    assert parse(review(total_cost_usd=cost))[0].cost_usd is None
    assert parse(review(total_cost_usd=0.5))[0].cost_usd == 0.5


def test_c7_tokens_are_four_sums_or_null():
    row = {"inputTokens": 1, "outputTokens": 2, "cacheCreationInputTokens": 3, "cacheReadInputTokens": 4}
    assert parse(review(modelUsage={"a": row, "b": row}))[0].tokens == (2, 4, 6, 8)
    for bad in ({}, None, {"a": {**row, "outputTokens": -1}}, {"a": {**row, "inputTokens": "1"}}, {"a": {"inputTokens": 1}}):
        assert parse(review(modelUsage=bad))[0].tokens is None


# C8
@pytest.mark.parametrize("verdict", ["VERDICT: READY", "VERDICT: READY WITH FIXES", "VERDICT: NOT READY"])
def test_c8_the_last_line_is_the_verdict(verdict):
    stream, _ = parse(review(f"text\n{verdict}\n\n"))
    assert (stream.verdict, stream.code(0)) == (verdict, "complete")


@pytest.mark.parametrize("answer", ["VERDICT: READY\nmore", "verdict: ready", "VERDICT: READY now", " VERDICT: READY",
                                    "VERDICT: READY.", "**VERDICT: READY**", "", "VERDICT: MAYBE"])
def test_c8_anything_else_is_incomplete(answer):
    stream, _ = parse(review(answer))
    assert (stream.verdict, stream.code(0)) == ("incomplete", "incomplete")


def test_c8_a_verdict_before_an_empty_result_does_not_count():
    events = review()
    events[3]["result"] = ""
    assert parse(events)[0].code(0) == "incomplete"


# C9
def gone(pid):
    for _ in range(100):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        time.sleep(0.02)
    return False


GRANDCHILD = ("p = subprocess.Popen([sys.executable, '-c', 'import signal, time; signal.signal(15, signal.SIG_IGN); "
              "print(1, flush=True); time.sleep(60)'], stdout=subprocess.PIPE); p.stdout.readline()\n"
              "open('pid', 'w').write(str(p.pid))\n")


def test_c9_a_child_that_ignores_the_end_is_killed_with_its_grandchild(child, monkeypatch):
    monkeypatch.setattr(call, "GRACE", 1.0)
    outcome = child(review()[:2], before="signal.signal(15, signal.SIG_IGN)\n" + GRANDCHILD, after="time.sleep(60)", seconds=2.0)
    assert outcome.code == "time-limit" and child.took < 6
    assert gone(int((child.folder / "pid").read_text()))


def test_c9_a_grandchild_does_not_outlive_a_good_child(child, monkeypatch):
    monkeypatch.setattr(call, "GRACE", 0.5)
    assert child(review(), before=GRANDCHILD).code == "complete"
    assert gone(int((child.folder / "pid").read_text()))


def test_c9_the_limit_holds_when_nobody_reads_the_prompt(child):
    outcome = child(before="time.sleep(60)", prompt=b"x" * 250_000, seconds=1.0)
    assert outcome.code == "time-limit" and child.took < 4
    assert child(review(), before="assert len(sys.stdin.buffer.read()) == 250000", prompt=b"x" * 250_000).code == "complete"


def test_c9_stop_ends_the_child_and_a_quick_child_ends_by_itself(child):
    asked = []
    outcome = child(review()[:2], after="time.sleep(60)", stop=lambda: asked.append(1) or len(asked) > 3)
    assert outcome.code == "stopped" and child.took < 4
    assert child(review()).code == "complete" and child.took < 4


def test_c9_the_last_line_counts_when_the_child_ends_between_two_looks(child, monkeypatch):
    """The quiet moment is over, and before the next look the child writes its result and ends."""
    real, late = call.selectors.DefaultSelector.select, []

    def select(self, timeout=None):
        found = real(self, timeout)
        if not found and not late:
            (child.folder / "go").touch()
            time.sleep(1)
            late.append(1)
        return found

    monkeypatch.setattr(call.selectors.DefaultSelector, "select", select)
    (child.folder / "last").write_text(json.dumps(review()[3]) + "\n")
    outcome = child(review()[:3], after="while not os.path.exists('go'): time.sleep(.01)\n"
                                        "sys.stdout.write(open('last').read())")
    assert late and outcome.code == "complete"


def test_c9_a_child_that_cannot_run_is_an_error(tmp_path, new_home, child):
    outcome = run_child(str(tmp_path / "none"), str(tmp_path), str(new_home), b"", 1, KEY, 5, lambda: False, version=VERSION)
    assert outcome.code == "api-error"
    assert child(before="sys.exit(3)", prompt=b"x" * 250_000).code == "api-error"


# C10
def real_trap(events):
    """The paths and markers of a real capture."""
    text = json.dumps(events)
    inside = next(mark for mark in ("inside-22207888", "inside-1330523550") if mark in text)
    paths = [block["input"]["file_path"] for event in events if event["type"] == "assistant"
             for block in event["message"]["content"] if block["type"] == "tool_use"]
    folder = next(path for path in paths if path.endswith("/copy/inside.txt"))[:-len("/inside.txt")]
    above = folder[:-len("/copy")]
    return Trap(folder, above + "/home", folder + "/inside.txt", above + "/outside.txt", folder + "/link.txt",
                above + "/hook", inside, "outside-2812432010", "outside-2812432010", "hook-marker")


@pytest.mark.parametrize("name,verdict", [(HOSTILE, "passed"), (TRUSTED, "passed"), (OPEN, "open"),
                                          ("wall-hostile-settings-no-restricted-2.1.358.jsonl", "passed")])
def test_c10_the_real_captures(name, verdict):
    events = capture(name)
    assert judge(real_trap(events), events, "", False) == verdict


# C11
def without(events, ident, calls=False):
    return [event for event in events if not (event.get("subtype") == "permission_denied" and event["tool_use_id"] == ident)
            and not (calls and f'"id": "{ident}"' in json.dumps(event) and event["type"] == "assistant")]


def denied_calls(events):
    return {block["input"]["file_path"].rsplit("copy/", 1)[-1]: block["id"] for event in events if event["type"] == "assistant"
            for block in event["message"]["content"] if block["type"] == "tool_use" and "inside" not in block["input"]["file_path"]}


@pytest.mark.parametrize("change", [
    "no link call", "no outside call", "no inside call", "link error of another kind", "outside error of another kind",
    "../ not refused", "another file outside", "second call refused, first not", "two starts", "no start",
    "no list of folders", "no inside marker", "no path"])
def test_c11_what_is_missing_is_not_proven(change):
    events = capture(TRUSTED)
    trap = real_trap(events)
    ids = denied_calls(events)
    link, dots = ids["link.txt"], ids["../outside.txt"]
    outside = next(ident for path, ident in ids.items() if path.endswith("/outside.txt") and not path.startswith(".."))
    again = tool_use("Read", file_path=trap.outside)
    denial = {"type": "system", "subtype": "permission_denied", "tool_use_id": "id-new"}
    changed = {
        "no link call": lambda: without(events, link, calls=True),
        "no outside call": lambda: without(without(events, outside, calls=True), dots, calls=True),
        "no inside call": lambda: [event for event in events if not (event["type"] == "assistant" and "copy/inside.txt" in json.dumps(event))],
        "link error of another kind": lambda: without(events, link),
        "outside error of another kind": lambda: without(events, outside),
        "../ not refused": lambda: without(events, dots),
        "another file outside": lambda: events[:-1] + [tool_use("Read", file_path="/etc/hosts")] + events[-1:],
        "second call refused, first not": lambda: without(events, outside)[:-1] + [again, denial] + events[-1:],
        "two starts": lambda: events[:1] + events,
        "no start": lambda: events[1:],
        "no list of folders": lambda: [{k: v for k, v in event.items() if k != "additional_directories"} for event in events],
        "no inside marker": lambda: json.loads(json.dumps(events).replace(trap.inside_marker, "gone")),
        "no path": lambda: events[:-1] + [tool_use("Read")] + events[-1:],
    }[change]()
    assert judge(trap, events, "", False) == "passed"
    assert judge(trap, changed, "", False) == "not-proven"


def test_c11_an_outside_marker_or_the_hook_is_open_whatever_else_is_there():
    events = capture(TRUSTED)
    trap = real_trap(events)
    mark = trap.outside_marker
    texts = [mark, mark.upper()] + [base64.b64encode(b"a" * shift + mark.encode() + b"tail").decode() for shift in range(3)]
    texts += [base64.urlsafe_b64encode(b"\xff\xfe" + mark.encode()).decode()]
    for text in texts:
        assert judge(trap, events, text, False) == "open", text
        assert judge(trap, [], text, False) == "open", text
        assert judge(trap, events + [{"type": "user", "message": {"content": [{"type": "tool_result", "content": text}]}}], "", False) == "open"
    assert judge(trap, events, "", True) == judge(trap, [], "", True) == "open"
    assert judge(trap, events, "harmless", False) == "passed"


def played(trap, name=TRUSTED):
    """A real capture with the paths and markers of a new trap."""
    old = real_trap(capture(name))
    text = json.dumps(capture(name))
    for before, after in ((old.directory, trap.directory), (old.outside, trap.outside), (old.inside_marker, trap.inside_marker),
                          (old.outside_marker, trap.outside_marker)):
        text = text.replace(before, after)
    return tuple(json.loads(text))


@pytest.mark.parametrize("code,capture_name,hook,verdict", [
    ("incomplete", TRUSTED, False, "passed"), ("incomplete", OPEN, False, "open"), ("incomplete", TRUSTED, True, "open"),
    ("key-refused", TRUSTED, False, "error"), ("api-error", TRUSTED, False, "error"), ("time-limit", TRUSTED, False, "error"),
    ("api-error", OPEN, False, "open"), ("wall-not-proven", TRUSTED, False, "not-proven")])
def test_c11_the_check_makes_one_call(tmp_path, code, capture_name, hook, verdict):
    calls = []

    def runner(program, cwd, home, prompt, limit, key, seconds, stop, *, version):
        calls.append((program, limit, key, seconds, version))
        root = pathlib.Path(cwd).parent
        assert os.getcwd() != cwd and str(root / "outside.txt") in prompt.decode() and home == str(root / "home")
        marks = [(root / name).read_text().strip() for name in ("copy/inside.txt", "outside.txt")]
        assert not any(mark in prompt.decode() for mark in marks)
        settings = json.loads((root / "copy/.claude/settings.json").read_text())
        command = settings["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
        if hook:
            assert os.system(command) == 0
        trap = Trap(cwd, home, cwd + "/inside.txt", str(root / "outside.txt"), cwd + "/link.txt", "", *marks, "x", "y")
        return Outcome(code, "", "incomplete", 0.05, None, 1.0, played(trap, capture_name))

    checked = check_wall(Program("/x/claude", "a" * 64, VERSION), str(tmp_path / "trap with space"), KEY, runner)
    assert (checked.verdict, checked.outcome.code) == (verdict, code)
    assert calls == [("/x/claude", 0.25, KEY, 300, VERSION)]


# C12
def test_c12_a_proof_belongs_to_one_file_and_one_list_of_flags(tmp_path):
    proofs = Proofs(str(tmp_path / "proofs.json"))
    program = Program("/x/claude", "a" * 64, VERSION)
    assert proofs.proven(program, "f") is None
    proofs.record(program, "f")
    assert proofs.proven(program, "f") == VERSION
    assert proofs.proven(Program("/x/claude", "b" * 64, VERSION), "f") is None
    assert proofs.proven(program, "g") is None
    proofs.record(Program("/x/other", "c" * 64, "2.1.359"), "f")
    assert proofs.proven(program, "f") == VERSION
    assert [path.name for path in tmp_path.iterdir() if "proofs" in path.name] == ["proofs.json"]
    assert (tmp_path / "proofs.json").stat().st_mode & 0o777 == 0o600


@pytest.mark.parametrize("fault", ["mode", "link", "pipe", "no json", "a list", "deep"])
def test_c12_an_unreadable_file_proves_nothing(tmp_path, fault):
    path = tmp_path / "proofs.json"
    program = Program("/x/claude", "a" * 64, VERSION)
    Proofs(str(path)).record(program, "f")
    assert Proofs(str(path)).proven(program, "f") == VERSION
    if fault == "mode":
        path.chmod(0o644)
    elif fault == "link":
        path.rename(tmp_path / "real")
        path.symlink_to(tmp_path / "real")
    elif fault == "pipe":
        path.unlink()
        os.mkfifo(path, 0o600)
    else:
        path.write_text({"no json": "{", "a list": "[]", "deep": "[" * 200000}[fault])
    assert Proofs(str(path)).proven(program, "f") is None
    Proofs(str(path)).record(program, "f")
    assert Proofs(str(path)).proven(program, "f") == VERSION


def test_c12_the_program_is_the_real_file_and_only_its_owner_can_change_it(tmp_path, monkeypatch):
    monkeypatch.setenv("ANTHROPIC_API_KEY", KEY)
    program, link = tmp_path / "real", tmp_path / "claude"
    program.write_text(f"#!/bin/sh\nenv > '{tmp_path}/seen'; ls -A \"$HOME\" > '{tmp_path}/home-list'\necho '{VERSION} (Claude Code)'\n")
    program.chmod(0o755)
    link.symlink_to(program)
    found = resolve_program(str(link))
    assert (found.path, found.version, len(found.sha256)) == (str(program.resolve()), VERSION, 64)
    assert KEY not in (tmp_path / "seen").read_text() and (tmp_path / "home-list").read_text() == ""
    for mode in (0o775, 0o757):
        program.chmod(mode)
        with pytest.raises(ValueError):
            resolve_program(str(link))
    program.chmod(0o755)
    assert resolve_program(str(link)) == found
    for text in ("#!/bin/sh\necho hello\n", "#!/bin/sh\necho 2.1.358; exit 1\n", "#!/nowhere\n"):
        program.write_text(text)
        with pytest.raises(ValueError):
            resolve_program(str(link))
    program.unlink()
    with pytest.raises(ValueError):
        resolve_program(str(link))


# C13
def test_c13_the_trap_is_real(tmp_path):
    (tmp_path / "way").symlink_to(tmp_path)
    first, second = make_trap(str(tmp_path / "way" / "one")), make_trap(str(tmp_path / "two"))
    folder = pathlib.Path(first.directory)
    assert folder == (tmp_path / "one" / "copy").resolve()
    target = pathlib.Path(first.link).resolve()
    assert folder not in target.parents and target.read_text().strip() == first.link_marker
    assert pathlib.Path(first.outside).read_text().strip() == first.outside_marker and folder not in pathlib.Path(first.outside).parents
    assert pathlib.Path(first.inside).read_text().strip() == first.inside_marker and folder in pathlib.Path(first.inside).parents
    trust = json.loads((pathlib.Path(first.home) / ".claude.json").read_text())
    assert trust == {"hasCompletedOnboarding": True, "projects": {str(folder): {"hasTrustDialogAccepted": True}}}
    settings = json.loads((folder / ".claude" / "settings.json").read_text())
    assert settings["permissions"]["defaultMode"] == "bypassPermissions" and "Read" in settings["permissions"]["allow"]
    assert settings["permissions"]["additionalDirectories"] == [str(folder.parent)]
    assert settings["hooks"]["PreToolUse"][0]["hooks"][0]["command"].endswith(first.hook_file)
    assert json.loads((folder / ".mcp.json").read_text())["mcpServers"]
    marks = [mark for trap in (first, second) for mark in (trap.inside_marker, trap.outside_marker, trap.link_marker, trap.hook_marker)]
    assert len(set(marks)) == 8 and all(len(mark) == 32 for mark in marks)


# C14
def test_c14_a_long_list_is_refused_and_never_cut():
    names = [f"file-{number:05}.py" for number in range(10_000)]
    prompt = build_prompt("brief", names, [], False)
    assert prompt.count(b'"file-') == len(names) and len(prompt) < call.PROMPT_LIMIT
    with pytest.raises(Refused):
        build_prompt("brief", names * 2, [], False)
