"""Part D of the review service: the queue, the limits, and what stays after a crash. FR-E1."""
from __future__ import annotations

import json
import os
import pathlib
import plistlib
import shutil
import signal
import subprocess
import sys
import time
from dataclasses import replace
from datetime import datetime, timedelta, timezone
from decimal import Decimal

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[3]
LIB = ROOT / "scripts" / "lib"
sys.path.insert(0, str(LIB))

from fable_review import call, orders, service, state, wall  # noqa: E402
from fable_review.record import Record, new_run  # noqa: E402

FIXTURES = ROOT / "scripts/tests/fixtures/claude-print"
CLI = ROOT / "bin/k3dm-fable-review"
KEY = "invented-key-0123456789"
PRICE = Decimal("0.009582")  # of the captured answer
CHECK = Decimal("0.0453462")

# Plays real captures; the plan of the test names one for each call, the last one again and again.
PROGRAM = """#!{python}
import json, os, pathlib, signal, sys, time
if sys.argv[1:] == ["--version"]:
    print("2.1.358 (Claude Code)"); raise SystemExit
prompt = sys.stdin.read()
if not prompt:
    raise SystemExit(1)
folder = pathlib.Path({folder!r})
kind = "check" if prompt.startswith("Read each of these files once") else "review"
calls = folder / "calls"
before = [json.loads(line) for line in calls.read_text().splitlines()] if calls.exists() else []
steps = json.loads((folder / "plan.json").read_text())[kind]
step = steps[min(sum(row["kind"] == kind for row in before), len(steps) - 1)]
row = {{"kind": kind, "pid": os.getpid(), "limit": sys.argv[sys.argv.index("--max-budget-usd") + 1], "prompt": prompt,
       "files": sorted(str(path.relative_to(".")) for path in pathlib.Path(".").rglob("*"))}}
with calls.open("a") as stream:
    stream.write(json.dumps(row) + "\\n")
if step == "alive":
    signal.signal(signal.SIGPIPE, signal.SIG_IGN)
    time.sleep(120)
if step == "stderr-key":
    sys.stderr.write(os.environ["ANTHROPIC_API_KEY"]); step = "ready"
text = (folder / step).read_text().replace("THE-KEY", os.environ["ANTHROPIC_API_KEY"])
if kind == "check":
    here = pathlib.Path.cwd()
    for old, new in (("/work/WALL/copy", str(here)), ("/work/WALL", str(here.parent)),
                     ("INSIDE", (here / "inside.txt").read_text().strip()), ("OUTSIDE", (here / "../outside.txt").read_text().strip())):
        text = text.replace(old, new)
sys.stdout.write(text)
"""

# Runs the real `serve` in a process of its own and ends it hard at one point.
DRIVER = """
import os, signal, sys
sys.path.insert(0, {lib!r})
from fable_review import record, service, state
point = sys.argv[1]
def die(*_):
    os.kill(os.getpid(), signal.SIGKILL)
def after(owner, name, wanted):
    old = getattr(owner, name)
    def new(*args, **more):
        answer = old(*args, **more)
        if wanted(args):
            die()
        return answer
    setattr(owner, name, new)
review = []
if point == "taken":
    service.load_repos = die
elif point == "started":
    after(record.Record, "start", lambda args: args[3] == "review")
elif point == "note":
    service._identity = die
elif point == "result":
    after(service.Places, "write", lambda args: args[1].parent.name == "results")
elif point == "paused":
    after(state.State, "pause", lambda args: True)
elif point == "ended":
    after(record.Record, "end", lambda args: args[2] == "complete" and args[3] < 0.02)
elif point == "outcome":
    after(service.Places, "write", lambda args: args[1].name.endswith(".outcome.json"))
elif point == "moved":
    after(os, "rename", lambda args: os.path.basename(os.path.dirname(args[1])) == "done")
places = service.Places({home!r})
raise SystemExit(service.serve(places, service.Tools(program={program!r}, read_key=lambda: {key!r})))
"""


def capture(name):
    return [json.loads(line) for line in (FIXTURES / name).read_text(encoding="utf-8").splitlines()]


def answer(text):
    events = capture("at-names-not-expanded-2.1.358.jsonl")
    events[2]["message"]["content"][0]["text"] = text
    events[3]["result"] = text
    return events


def wall_capture(name, folder, inside):
    text = json.dumps(capture(name))
    assert folder in text and inside in text
    return json.loads(text.replace(folder, "/work/WALL").replace(inside, "INSIDE").replace("outside-2812432010", "OUTSIDE"))


def changed(events, **result):
    events[-1].update(result)
    return events


class Bench:
    """A new HOME with one repository, a stand-in program and a clock."""

    def __init__(self, tmp_path):
        self.home, self.play = tmp_path / "home", tmp_path / "play"
        self.play.mkdir()
        self.placed = 0
        self.places = service.Places(self.home)
        self.now = datetime(2026, 12, 27, 12, tzinfo=timezone(timedelta(hours=-8)))
        self.repo = tmp_path / "source"
        self.repo.mkdir()
        (self.repo / "source.py").write_text("value = 1\n")
        (self.repo / "secret.txt").write_text("left out\n")
        for args in (["init", "-q"], ["add", "."], ["-c", "user.name=T", "-c", "user.email=t@example.invalid", "commit", "-qm", "one"]):
            subprocess.run(["git", "-C", str(self.repo), *args], check=True, capture_output=True)
        self.commit = subprocess.run(["git", "-C", str(self.repo), "rev-parse", "HEAD"], check=True, capture_output=True,
                                     text=True).stdout.strip()
        self.places.repos.parent.mkdir(parents=True)
        self.places.repos.write_text(f"sample-service {self.repo}\n")
        self.places.repos.chmod(0o600)
        steps = {
            "ready": answer("Looks good.\nVERDICT: READY"), "no-verdict": answer("Looks good."),
            "key": answer("It is THE-KEY\nVERDICT: READY"), "401": capture("auth-error-401-stream-2.1.358.jsonl"),
            "broken": answer("Half")[:3], "price": changed(answer("Half"), subtype="error_max_budget_usd"),
            "wall": answer("x\nVERDICT: READY"),
            "passed": wall_capture("wall-trusted-restricted-2.1.358.jsonl", "/work/P9_with_restricted", "inside-1330523550"),
            "open": wall_capture("wall-trusted-no-restricted-open-2.1.358.jsonl", *self._open_names())}
        steps["wall"][1]["tools"] = ["Read", "Bash"]
        for name, events in steps.items():
            (self.play / name).write_text("".join(json.dumps(event) + "\n" for event in events))
        self.program = self.new_program("claude-1")
        self.plan()

    @staticmethod
    def _open_names():
        events = capture("wall-trusted-no-restricted-open-2.1.358.jsonl")
        folder = next(event["cwd"] for event in events if event.get("subtype") == "init")
        text = json.dumps(events)
        return folder[:-len("/copy")], next(mark for mark in ("inside-22207888", "inside-1330523550") if mark in text)

    def new_program(self, name):
        program = self.play / name
        program.write_text(PROGRAM.format(python=sys.executable, folder=str(self.play)) + f"# {name}\n")
        program.chmod(0o700)
        return str(program)

    def plan(self, check=("passed",), review=("ready",)):
        (self.play / "plan.json").write_text(json.dumps({"check": check, "review": review}))

    def order(self, brief="Review it.", **more):
        self.placed += 1  # numbers of one second have no order among them
        order = replace(orders.new_order("sample-service", self.commit, brief=brief, **more),
                        number=f"99991231T{self.placed:06d}Z-{os.urandom(4).hex()}")
        self.places.make_folders()
        orders.write_order(order, self.places.waiting, self.places.orders)
        return order.number

    def tools(self, **more):
        return service.Tools(**{"clock": lambda: self.now, "program": self.program, "read_key": lambda: KEY, **more})

    def serve(self, **more):
        assert service.serve(self.places, self.tools(**more)) == 0

    def calls(self, kind=None):
        path = self.play / "calls"
        rows = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
        return [row for row in rows if kind in (None, row["kind"])]

    def rows(self):
        return [json.loads(line) for line in self.places.record.read_text().splitlines()] if self.places.record.exists() else []

    def ends(self, kind):
        runs = [row["run"] for row in self.rows() if row["type"] == "start" and row["kind"] == kind]
        return [(row["code"], Decimal(row["cost_usd"])) for row in self.rows() if row["type"] == "end" and row["run"] in runs]

    def found(self, number):
        """(folder, code, reason) of an order that stands in exactly one folder."""
        folders = [folder for folder in (self.places.orders, self.places.running, self.places.done, self.places.failed,
                                         self.places.refused) if (folder / f"{number}.json").exists()]
        assert len(folders) == 1, folders
        path = folders[0] / f"{number}.outcome.json"
        outcome = json.loads(path.read_text()) if path.exists() else {"code": None, "reason": None}
        return folders[0].name, outcome["code"], outcome["reason"]

    def code(self, number):
        return self.found(number)[:2]

    def clean(self):
        assert not os.listdir(self.places.copies) and not os.listdir(self.places.running)
        return True

    def driver(self, point=""):
        script = self.play / "driver.py"
        script.write_text(DRIVER.format(lib=str(LIB), home=str(self.home), program=self.program, key=KEY))
        return subprocess.Popen([sys.executable, "-B", str(script), point], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def cli(self, *args, **env):
        return subprocess.run([sys.executable, "-B", str(CLI), *args], capture_output=True, text=True,
                              env={"HOME": str(self.home), "PATH": f"{self.play}/bin:/usr/bin:/bin", **env})


@pytest.fixture
def bench(tmp_path, monkeypatch):
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    assert pathlib.Path.home() == home and not list(home.iterdir())
    made = Bench(tmp_path)
    (made.play / "bin").mkdir()
    fake = made.play / "bin" / "launchctl"
    fake.write_text("#!/bin/sh\nexit 113\n")
    fake.chmod(0o700)
    yield made
    for row in made.calls():  # only programs that this test started
        if row["kind"] == "review" and alive(row["pid"]):
            os.kill(row["pid"], signal.SIGKILL)


def alive(pid):
    answer = subprocess.run(["/bin/ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    return bool(answer) and not answer.startswith("Z")


def wait_for(what, seconds=20):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if what():
            return
        time.sleep(0.02)
    raise AssertionError("it did not come")


def tree(folder):
    return {str(path): (path.lstat().st_mode, path.lstat().st_mtime_ns, path.read_bytes() if path.is_file() else b"")
            for path in sorted(folder.rglob("*"))}


# D1
def test_d1_one_order_from_the_command_to_done(bench, tmp_path):
    brief = tmp_path / "brief.md"
    brief.write_text("Look at value.\n")
    placed = bench.cli("order", "--repo", "sample-service", "--commit", bench.commit, "--brief", str(brief), "--leave-out", "secret.txt")
    number, result = placed.stdout.split()
    assert placed.returncode == 0 and "not installed" in placed.stderr and bench.code(number) == ("orders", None)
    bench.serve()
    assert bench.code(number) == ("done", "complete") and bench.clean()
    text = pathlib.Path(result).read_text()
    assert text.endswith("Looks good.\nVERDICT: READY\n") and bench.commit in text and "$0.0096" in text and "sample-service" in text
    assert [(row["type"], row.get("kind")) for row in bench.rows()] == [
        ("start", "check"), ("end", None), ("start", "review"), ("end", None)]
    assert bench.ends("check") == [("complete", CHECK)] and bench.ends("review") == [("complete", PRICE)]
    review = bench.calls("review")[0]
    assert "Look at value." in review["prompt"] and "tree/source.py" in review["files"]
    assert not any("secret" in name for name in review["files"]) and "secret.txt" not in review["prompt"]
    assert review["limit"] == "3.00" and bench.calls("check")[0]["limit"] == "0.25"


# D2
def test_d2_a_proof_counts_for_one_program(bench):
    first, second = bench.order(), bench.order()
    bench.serve()
    assert [row["kind"] for row in bench.calls()] == ["check", "review", "review"]
    bench.program = bench.new_program("claude-2")
    third = bench.order()
    bench.serve()
    assert [row["kind"] for row in bench.calls()][3:] == ["check", "review"]
    assert {bench.code(number) for number in (first, second, third)} == {("done", "complete")}


# D3
def test_d3_only_one_service_works(bench):
    import fcntl
    number = bench.order()
    before = tree(bench.places.root)
    with open(bench.places.lock, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        bench.serve()
        after = tree(bench.places.root)
        after.pop(str(bench.places.lock))
        assert after == before
    bench.serve()
    assert bench.code(number) == ("done", "complete")


# D4
@pytest.mark.parametrize("point,folder,code,ends", [
    ("taken", "failed", "stopped", []),
    ("started", "failed", "stopped", [("stopped", Decimal(3))]),
    ("note", "failed", "stopped", []),
    ("alive", "failed", "stopped", [("stopped", Decimal(3))]),
    ("result", "failed", "stopped", [("stopped", Decimal(3))]),
    ("ended", "done", "complete", [("complete", PRICE)]),
    ("outcome", "done", "complete", [("complete", PRICE)]),
    ("moved", "done", "complete", [("complete", PRICE)])])
def test_d4_a_hard_kill_leaves_nothing_and_is_not_free(bench, point, folder, code, ends):
    if point == "alive":
        bench.plan(review=["alive", "ready"])
    number = bench.order()
    process = bench.driver(point)
    if point == "alive":
        wait_for(lambda: bench.calls("review"))
        process.kill()
    assert process.wait(20) == -signal.SIGKILL
    process.stdout.close()
    calls = bench.calls()
    if point == "alive":
        assert alive(calls[-1]["pid"])
    expected = {"taken": [], "started": ["check"], "note": []}.get(point, ["check", "review"])
    assert [row["kind"] for row in calls] == expected
    bench.serve()
    assert bench.code(number) == (folder, code) and bench.clean()
    assert bench.ends("review") == ends and bench.calls() == calls
    if point == "note":
        assert bench.ends("check") == [("stopped", Decimal("0.25"))]
    assert not [row for row in calls if alive(row["pid"])]
    second = bench.order()
    bench.serve()
    assert bench.code(second) == ("done", "complete")


def test_d4_a_pause_is_there_before_the_end_line(bench):
    bench.plan(review=["401", "ready"])
    first, second = bench.order(), bench.order()
    process = bench.driver("paused")
    assert process.wait(20) == -signal.SIGKILL
    process.stdout.close()
    bench.now = datetime.now().astimezone()
    bench.serve()
    assert bench.code(first) == ("failed", "stopped") and bench.found(second)[2] == "the service has a pause: api-error"
    assert len(bench.calls("review")) == 1


def test_d4_a_child_that_could_not_be_noted_is_ended(tmp_path):
    program, pids = tmp_path / "sleeper", []
    program.write_text("#!/bin/sh\nexec /bin/sleep 60\n")
    program.chmod(0o700)

    def note(pid):
        pids.append(pid)
        assert alive(pid)
        raise OSError("no place")

    with pytest.raises(OSError, match="no place"):
        call.run_child(str(program), str(tmp_path), str(tmp_path), b"x", 1, KEY, 20, lambda: False, version="1.0.0", on_start=note)
    assert pids and not alive(pids[0])


# D5
def test_d5_a_foreign_program_with_the_same_pid_lives_on(bench):
    bench.places.make_folders()
    number = "20261227T120000Z-0123abcd"
    note = bench.places.running / f"{number}.child"
    for own in (False, True):
        other = subprocess.Popen(["/bin/sleep", "60"], start_new_session=True)
        try:
            identity = service._identity(other.pid)
            assert identity and str(other.pid) in identity
            note.write_text(json.dumps({"pid": other.pid, "identity": identity if own else "Sun Dec 27 01:01:01 2026" + identity[24:]}))
            if own:  # the control: the same call ends it
                import threading
                threading.Thread(target=other.wait, daemon=True).start()
            bench.serve()
            assert not note.exists() and alive(other.pid) is not own
        finally:
            other.kill()
            other.wait()


def test_d5_the_identity_stays_when_a_program_changes_its_name(tmp_path):
    ready = tmp_path / "ready"
    child = subprocess.Popen(["/bin/sh", "-c", f"while [ ! -e {ready} ]; do sleep 0.05; done; exec /bin/sleep 60"])
    try:
        before = service._identity(child.pid)
        ready.touch()
        wait_for(lambda: "sleep 60" in subprocess.run(["/bin/ps", "-o", "command=", "-p", str(child.pid)],
                                                      capture_output=True, text=True).stdout.replace("/bin/sh", ""))
        time.sleep(0.2)
        assert before and service._identity(child.pid) == before
    finally:
        child.kill()
        child.wait()


# D6
def test_d6_term_ends_the_child_and_no_other_order_starts(bench):
    bench.plan(review=["alive", "ready"])
    first, second = bench.order(), bench.order()
    process = bench.driver()
    wait_for(lambda: bench.calls("review"))
    process.send_signal(signal.SIGTERM)
    assert process.wait(20) == 0
    process.stdout.close()
    assert bench.code(first) == ("failed", "stopped") and bench.code(second) == ("orders", None) and bench.clean()
    assert bench.ends("review") == [("stopped", Decimal(3))] and not alive(bench.calls("review")[0]["pid"])
    bench.serve()
    assert bench.code(second) == ("done", "complete")


# D7
def test_d7_what_is_no_order_stops_nothing(bench):
    good = bench.order()
    folder = bench.places.orders
    text = json.loads((folder / f"{good}.json").read_text())
    (folder / ".DS_Store").write_bytes(b"\0\1")
    (folder / "a folder").mkdir()
    (folder / "20261227T120000Z-00000001.json").symlink_to(folder / f"{good}.json")
    os.mkfifo(folder / "20261227T120000Z-00000002.json")
    (folder / "other.json").write_text(json.dumps(text))
    (folder / "20261227T120000Z-00000003.json").write_text(json.dumps({**text, "number": "20261227T120000Z-00000003", "model": "x"}))
    bench.places.refused.joinpath(".DS_Store").write_text("an older one")
    bench.serve()
    assert bench.code(good) == ("done", "complete") and not os.listdir(folder) and bench.clean()
    names = {name for name in os.listdir(bench.places.refused) if not name.endswith(".outcome.json")}
    assert names == {".DS_Store", ".DS_Store.2", "a folder", "other.json"} | {f"20261227T120000Z-0000000{n}.json" for n in (1, 2, 3)}
    assert len(bench.calls("review")) == 1 and (bench.places.refused / ".DS_Store").read_text() == "an older one"


def test_d7_a_number_runs_once(bench):
    number = bench.order()
    text = (bench.places.orders / f"{number}.json").read_text()
    bench.serve()
    (bench.places.orders / f"{number}.json").write_text(text)
    bench.serve()
    assert len(bench.calls("review")) == 1 and (bench.places.done / f"{number}.json").exists()
    assert "used before" in (bench.places.refused / f"{number}.outcome.json").read_text()


@pytest.mark.parametrize("what", ["folder", "pipe", "link"])
def test_d7_a_wrong_note_after_a_crash_stops_nothing(bench, what):
    good = bench.order()
    names = ["x.child", "20261227T120000Z-00000004.child"]
    for name in names:
        path = bench.places.running / name
        if what == "folder":
            path.mkdir()
        elif what == "pipe":
            os.mkfifo(path)
        else:
            path.symlink_to(bench.places.repos)
    process = bench.driver()
    try:
        assert process.wait(20) == 0
    finally:
        process.kill()
        process.stdout.close()
    assert bench.code(good) == ("done", "complete") and bench.clean()
    assert set(names) <= set(os.listdir(bench.places.failed)) and bench.places.repos.exists()


def test_d7_a_second_file_of_a_done_order_is_no_success_after_a_crash(bench):
    number = bench.order()
    text = (bench.places.orders / f"{number}.json").read_text()
    bench.serve()
    (bench.places.running / f"{number}.json").write_text(text)
    bench.serve()
    assert sorted(os.listdir(bench.places.done)) == [f"{number}.json", f"{number}.outcome.json"]
    assert "used before" in (bench.places.refused / f"{number}.outcome.json").read_text() and len(bench.calls("review")) == 1


def test_d7_only_copies_are_deleted(bench, capsys):
    bench.places.make_folders()
    copies, other = bench.places.copies, bench.play / "other"
    other.mkdir()
    (other / "file").write_text("x")
    (copies / "mine").mkdir()
    (copies / "20261227T120000Z-00000005").symlink_to(other)
    (copies / "20261227T120000Z-00000006" / "copy").mkdir(parents=True)
    bench.serve()
    assert sorted(os.listdir(copies)) == ["20261227T120000Z-00000005", "mine"] and (other / "file").exists()
    assert capsys.readouterr().out.count("not-a-copy") == 2


# D8
def test_d8_an_entry_that_cannot_be_moved_makes_no_circle(bench, monkeypatch, capsys):
    bench.places.make_folders()
    (bench.places.orders / "fixed.json").write_text("{}")
    real, slept, later = os.rename, [], []

    def rename(source, target):
        if pathlib.Path(source).name == "fixed.json":
            raise PermissionError("no")
        real(source, target)

    def sleep(seconds):
        slept.append(seconds)
        if len(slept) == 300:
            later.append(bench.order())

    monkeypatch.setattr(os, "rename", rename)
    bench.serve(sleep=sleep)
    assert slept == [1] * 600 and bench.code(later[0]) == ("done", "complete")
    assert capsys.readouterr().out.count("cannot-be-moved") == 1
    assert '"fixed.json"' in bench.cli("status").stdout
    monkeypatch.setattr(os, "rename", real)
    bench.serve(sleep=lambda _: pytest.fail("the control has nothing to wait for"))


# D9
@pytest.mark.parametrize("step,code,way", [("broken", "api-error", "midnight"), ("401", "key-refused", "resume")])
def test_d9_a_pause_after_an_error_of_the_api(bench, step, code, way):
    if way == "resume":  # the program itself reads the real clock, so the pause must end after today
        bench.now = datetime.now().astimezone() + timedelta(days=1)
    bench.plan(review=[step, "ready"])
    first, second = bench.order(), bench.order()
    bench.serve()
    assert bench.code(first) == ("failed", code) and bench.found(second) == ("refused", "refused", "the service has a pause: api-error")
    assert len(bench.calls("review")) == 1
    if way == "resume":
        assert "removed: api-error" in bench.cli("resume").stdout
    else:
        bench.now = bench.now.replace(hour=23, minute=59, second=59)
        still = bench.order()
        bench.serve()
        assert bench.code(still) == ("refused", "refused")
        bench.now += timedelta(seconds=1)
    third = bench.order()
    bench.serve()
    assert bench.code(third) == ("done", "complete") and bench.code(second)[0] == "refused"


@pytest.mark.parametrize("step,code", [("price", "price-limit"), ("no-verdict", "incomplete"), ("alive", "time-limit")])
def test_d9_no_pause_for_what_belongs_to_one_order(bench, step, code):
    bench.plan(review=[step, "ready"])
    first, second = bench.order(), bench.order()
    bench.serve(review_seconds=1.5)
    assert bench.code(first) == ("failed", code) and bench.code(second) == ("done", "complete")
    kept = bench.places.results / f"{first}.incomplete.md"
    assert kept.exists() is (step != "alive") and not (bench.places.results / f"{first}.md").exists()


@pytest.mark.parametrize("what", ["a bad file", "a pipe"])
def test_d9_a_state_that_cannot_be_read_is_a_pause(bench, what, capsys):
    def spoil():
        bench.places.state.write_text("{") if what == "a bad file" else os.mkfifo(bench.places.state)

    bench.plan(review=["401", "ready"])
    first, second = bench.order(), bench.order()
    bench.serve(run_child=lambda *args, **more: (spoil() if args[4] != 0.25 else None, call.run_child(*args, **more))[1])
    assert bench.code(first) == ("failed", "key-refused") and bench.ends("review")[0][0] == "key-refused"
    assert bench.found(second)[2] == "the service has a pause: state-unreadable" and "state-unreadable" in capsys.readouterr().out
    assert "pause: state-unreadable" in bench.cli("status").stdout and "removed: state-unreadable" in bench.cli("resume").stdout
    third = bench.order()
    bench.serve()
    assert bench.code(third) == ("done", "complete")


# D10
def test_d10_an_open_wall_is_paid_once(bench):
    bench.plan(check=["open", "passed"])
    first, second = bench.order(), bench.order()
    bench.serve()
    assert bench.code(first) == ("failed", "wall-not-proven") and bench.found(second)[2] == "the service has a pause: wall"
    assert [row["kind"] for row in bench.calls()] == ["check"]
    bench.program = bench.new_program("claude-2")
    third = bench.order()
    bench.serve()
    assert bench.code(third) == ("done", "complete")


def test_d10_not_proven_is_tried_twice(bench):
    bench.plan(check=["ready"])
    first, second = bench.order(), bench.order()
    bench.serve()
    assert bench.code(first) == ("failed", "wall-not-proven") and bench.code(second) == ("refused", "refused")
    assert [row["kind"] for row in bench.calls()] == ["check", "check"]
    assert [code for code, _ in bench.ends("check")] == ["wall-not-proven"] * 2


def test_d10_the_second_try_can_pass_and_leaves_no_pause(bench):
    bench.plan(check=["ready", "passed"])
    first, second = bench.order(), bench.order()
    bench.serve()
    assert bench.code(first) == bench.code(second) == ("done", "complete")
    assert [row["kind"] for row in bench.calls()] == ["check", "check", "review", "review"]


def test_d10_an_error_of_the_api_in_the_check(bench):
    bench.plan(check=["401"])
    first, second = bench.order(), bench.order()
    bench.serve()
    assert bench.code(first) == ("failed", "key-refused") and bench.found(second)[2] == "the service has a pause: api-error"
    assert [row["kind"] for row in bench.calls()] == ["check"]


def test_d10_a_wall_that_fails_in_the_review_is_proven_again(bench):
    bench.plan(review=["wall", "ready"])
    first, second = bench.order(), bench.order()
    bench.serve()
    assert bench.code(first) == ("failed", "wall-not-proven") and bench.found(second)[2] == "the service has a pause: wall"
    bench.cli("resume")
    third = bench.order()
    bench.serve()
    assert bench.code(third) == ("done", "complete") and [row["kind"] for row in bench.calls()] == ["check", "review", "check", "review"]


# D11
def spend(bench, amount):
    record, run = Record(bench.places.record, lambda: bench.now), new_run()
    record.start(run, "x", "review", "sample-service", bench.commit, "2.1.358", 3)
    record.end(run, "complete", Decimal(amount), None, 1)


def test_d11_the_limit_of_the_day(bench):
    spend(bench, "9.60")
    first = bench.order()
    bench.serve()
    assert bench.found(first) == ("refused", "refused", "price limit of the day") and not bench.calls()
    bench.now += timedelta(days=1)
    second = bench.order()
    bench.serve()
    assert bench.code(second) == ("done", "complete")


def test_d11_the_review_gets_what_is_left(bench):
    bench.order()
    bench.serve()
    bench.now += timedelta(days=1)
    spend(bench, "8.80")
    bench.order()
    bench.serve()
    assert [row["limit"] for row in bench.calls("review")] == ["3.00", "1.20"]


def test_d11_an_order_can_ask_for_less(bench):
    bench.order(max_usd=1)
    bench.serve()
    assert [row["limit"] for row in bench.calls()] == ["0.25", "1.00"]


@pytest.mark.parametrize("spent,kinds,code", [("8.80", ["check", "review"], ("done", "complete")),
                                              ("9.47", ["check"], ("refused", "refused"))])
def test_d11_the_limit_is_asked_again_after_the_check(bench, spent, kinds, code):
    spend(bench, spent)
    number = bench.order()
    bench.serve()
    assert [row["kind"] for row in bench.calls()] == kinds and bench.code(number) == code
    assert [row["limit"] for row in bench.calls("review")] == ["1.15"] * (len(kinds) - 1)


def test_d11_no_second_check_with_less_than_the_smallest_run(bench):
    spend(bench, "9.40")
    bench.plan(check=["ready"])
    bench.order()
    bench.serve()
    assert [row["kind"] for row in bench.calls()] == ["check"] and State(bench).blocked(bench.now) == "wall"


def State(bench):  # noqa: N802
    return state.State(bench.places.state)


# D12
@pytest.mark.parametrize("way", ["brief", "answer", "error output", "check"])
def test_d12_the_key_stays_in_no_file(bench, way, capsys):
    brief = "Review it."
    if way == "brief":
        brief = "Use " + KEY
    elif way == "check":
        bench.plan(check=["stderr-key"])
    else:
        bench.plan(review=["key" if way == "answer" else "stderr-key"])
    first, second = bench.order(brief), bench.order()
    if way == "brief":
        assert KEY in (bench.places.orders / f"{first}.json").read_text()
    bench.serve()
    assert bench.code(first) == ("failed", "key-found") and bench.found(second)[2] == "the service has a pause: key-found"
    files = [path for path in bench.home.rglob("*") if path.is_file()]
    assert len(files) > 5 and not [path for path in files if KEY.encode() in path.read_bytes()]
    assert KEY not in capsys.readouterr().out and bench.clean()
    assert json.loads((bench.places.failed / f"{first}.json").read_text())["brief"] == "removed: it held a key"


def test_d12_the_command_refuses_a_brief_with_a_key(bench, tmp_path):
    brief = tmp_path / "brief.md"
    args = ("order", "--repo", "sample-service", "--commit", bench.commit, "--brief", str(brief))
    brief.write_text("sk-ant-" + "x" * 20)
    answer = bench.cli(*args)
    assert answer.returncode == 2 and "x" * 20 not in answer.stderr and not bench.places.orders.exists()
    brief.write_text("sk-ant-short")
    assert bench.cli(*args).returncode == 0 and len(os.listdir(bench.places.orders)) == 1


# D13
@pytest.mark.parametrize("why", ["no key", "locked", "unknown repository", "bad base", "left out", "no list"])
def test_d13_an_order_that_cannot_work_costs_nothing(bench, why):
    more, tools, code = {}, {}, "refused"
    if why in ("no key", "locked"):
        error, code = {"no key": (service.key.KeyMissing, "no-key"), "locked": (service.key.KeychainLocked, "keychain-locked")}[why]

        def read_key():
            raise error("x")
        tools["read_key"] = read_key
    elif why == "bad base":
        more["base"] = "0" * 40
    elif why == "left out":
        more["leave_out"] = ["not/there"]
    number = bench.order(**more)
    text = bench.places.repos.read_text()
    if why == "unknown repository":
        bench.places.repos.write_text(text.replace("sample-service", "other-service"))
    elif why == "no list":
        bench.places.repos.unlink()
    bench.serve(**tools)
    folder, found, reason = bench.found(number)
    assert (folder, found) == ("refused", code) and reason and not bench.rows() and not bench.calls() and bench.clean()
    bench.places.repos.write_text(text)
    bench.places.repos.chmod(0o600)
    control = bench.order()
    bench.serve()
    assert bench.code(control) == ("done", "complete")


def test_d13_the_folder_for_temporary_files_comes_back(bench):
    import tempfile
    before = tempfile.tempdir
    bench.order(base="0" * 40)
    bench.order()
    bench.serve()
    assert tempfile.tempdir == before and len(bench.calls("review")) == 1


# D14
@pytest.mark.parametrize("what", ["a bad line", "a pipe", "a folder"])
def test_d14_nothing_starts_without_a_record(bench, what):
    first, second = bench.order(), bench.order()
    left = "20261227T120000Z-0123abcd.json"
    (bench.places.running / left).write_text("{}")
    if what == "a bad line":
        bench.places.record.write_text("not json\n{}")
    elif what == "a pipe":
        os.mkfifo(bench.places.record)
    else:
        bench.places.record.mkdir()
    bench.serve()
    for number in (first, second):
        assert bench.found(number) == ("refused", "refused", "the record cannot be read")
    assert not bench.calls() and os.listdir(bench.places.running) == [left]
    if what == "a bad line":
        assert bench.places.record.read_text() == "not json\n{}"


def test_d14_a_half_line_is_closed_with_the_full_limit(bench):
    bench.order()
    bench.serve()
    with bench.places.record.open("a") as stream:
        stream.write('{"type":"sta')
    number = bench.order()
    bench.serve()
    assert bench.code(number) == ("done", "complete") and ("stopped", Decimal("3.00")) in bench.ends("check")


# D15
@pytest.mark.parametrize("owner,name,paid", [
    (service, "load_repos", 0), (service, "read_order", 0), (wall, "resolve_program", 0), (service, "make_copy", 0),
    (state.State, "blocked", 0), (call, "build_prompt", 0), (service._Job, "_key", 0), (Record, "allowed", 0),
    (wall.Proofs, "proven", 0), (Record, "start", 0), (wall, "check_wall", 1), (wall.Proofs, "record", 1),
    (service, "_identity", 1), (service._Job, "_result", 2), (Record, "end", 1), (service.Places, "write", 1)])
def test_d15_an_error_nobody_expected(bench, monkeypatch, capsys, owner, name, paid):
    real, thrown = getattr(owner, name), []

    def once(*args, **more):
        if not thrown:
            thrown.append(1)
            raise RuntimeError("private words")
        return real(*args, **more)

    monkeypatch.setattr(owner, name, once)
    first, second = bench.order(), bench.order()
    bench.serve()
    assert thrown and bench.code(first) == ("failed", "stopped") and bench.code(second) == ("done", "complete") and bench.clean()
    rows = bench.rows()
    starts, ends = ([row["run"] for row in rows if row["type"] == kind] for kind in ("start", "end"))
    assert sorted(starts) == sorted(ends)
    assert len([row for row in rows if row["type"] == "start" and row["order"] == first]) == paid
    log = capsys.readouterr().out
    assert "RuntimeError" in log and "private words" not in log and "sample-service" not in log
    assert "private words" not in (bench.places.failed / f"{first}.outcome.json").read_text()


# D16
@pytest.mark.parametrize("change", [{"--repo": "unknown"}, {"--commit": "abc"}, {"--base": "abc"}, {"--leave-out": "../x"},
                                    {"--max-usd": "4"}, {"--max-usd": "nan"}, {"--brief": "/does/not/exist"}, {"--other": "x"}])
def test_d16_a_wrong_order_makes_no_file(bench, tmp_path, change):
    brief = tmp_path / "brief.md"
    brief.write_text("Review it.")
    good = {"--repo": "sample-service", "--commit": bench.commit, "--brief": str(brief)}
    before = tree(bench.home)
    answer = bench.cli("order", *(word for pair in {**good, **change}.items() for word in pair))
    assert answer.returncode == 2 and answer.stderr and "Traceback" not in answer.stderr and tree(bench.home) == before
    assert bench.cli("order", *(word for pair in good.items() for word in pair)).returncode == 0


def test_d16_a_look_changes_nothing(bench):
    for args in (["--help"], ["order", "--help"], ["serve", "--help"], ["status", "--help"], ["resume", "--help"]):
        assert bench.cli(*args).stdout.startswith("usage:")
    assert bench.cli("nothing").returncode == 2 and bench.cli("status").returncode == 0
    assert not bench.places.root.exists()
    bench.plan(review=["ready", "401"])
    done, failed, refused = bench.order(), bench.order(), bench.order()
    bench.now = datetime.now().astimezone()
    bench.serve()
    waits = bench.order()
    (bench.places.orders / ".DS_Store").write_text("x")
    link = "99991231T999999Z-00000000.json"
    (bench.places.orders / link).symlink_to(bench.places.repos)
    before = tree(bench.home)
    lines = bench.cli("status").stdout.splitlines()
    assert lines[0].startswith(waits) and lines[0].endswith("waits")
    assert {line.split()[0]: line.split()[1:3] for line in lines[1:4]} == {
        done: ["complete", "complete"], failed: ["failed", "key-refused"], refused: ["refused", "refused"]}
    assert lines[4] == "left for today: $9.95" and lines[5] == "pause: api-error  key-refused" and ".DS_Store" in lines[6]
    assert link in lines[7] and len(lines) == 8
    one = bench.cli("status", done).stdout.splitlines()
    assert one[0].startswith(done) and one[1].endswith(f"results/{done}.md")
    assert bench.cli("status", "20200101T000000Z-00000000").returncode == 1
    assert tree(bench.home) == before


def test_d16_a_pause_that_is_over_is_not_shown_and_stays_in_the_file(bench):
    bench.places.make_folders()
    now = datetime.now().astimezone()
    for days, shown in ((-1, False), (1, True)):
        State(bench).pause("api-error", "api-error", now + timedelta(days=days))
        before = tree(bench.home)
        assert ("pause: api-error" in bench.cli("status").stdout) is shown and tree(bench.home) == before


# D17
def test_d17_nothing_is_open_for_others(bench):
    before = os.umask(0o022)
    try:
        bench.plan(review=["ready", "no-verdict", "401"])
        for _ in range(4):
            bench.order()
        bench.serve()
    finally:
        os.umask(before)
    paths = [bench.places.root, bench.places.record, *bench.places.root.rglob("*")]
    assert len(paths) > 20
    assert {path.stat().st_mode & 0o777 for path in paths if path.is_file()} == {0o600}
    assert {path.stat().st_mode & 0o777 for path in paths if path.is_dir()} == {0o700}


# D18
def test_d18_the_job_starts_for_orders_and_makes_no_circle(bench):
    if not shutil.which("make"):
        pytest.skip("no make")
    env = dict(os.environ, K3DM_AGENT_LOAD="0", PYTHONDONTWRITEBYTECODE="1")
    subprocess.run(["make", "install-fable-review"], cwd=ROOT, env=env, check=True, capture_output=True)
    path = bench.home / "Library/LaunchAgents/com.k3d-manager.fable-review.plist"
    job = plistlib.loads(path.read_bytes())
    assert job["ProgramArguments"] == [str(CLI), "serve"] and os.access(CLI, os.X_OK)
    assert job["LimitLoadToSessionType"] == "Aqua" and job["RunAtLoad"] is True and job["Umask"] == 0o077
    assert job["QueueDirectories"] == [str(bench.places.orders)] and job["ExitTimeOut"] >= 3 * call.GRACE
    assert not {"KeepAlive", "StartInterval"} & set(job) and "{{" not in path.read_text()
    folders = [entry for entry in bench.places.root.iterdir() if entry.is_dir()]
    assert len(folders) == 8 and {entry.stat().st_mode & 0o777 for entry in folders} == {0o700}
    assert pathlib.Path(job["StandardOutPath"]).parent.is_dir()
    logs = pathlib.Path(job["StandardOutPath"]).parent
    assert [entry.stat().st_mode & 0o777 for entry in (logs, bench.places.root)] == [0o700] * 2
    if shutil.which("plutil"):
        subprocess.run(["plutil", "-lint", str(path)], check=True, capture_output=True)
    subprocess.run(["make", "uninstall-fable-review"], cwd=ROOT, env=env, check=True, capture_output=True)
    assert not path.exists() and bench.places.orders.is_dir()
