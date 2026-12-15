import builtins
import importlib.util
import io
import json
import sys
import time
from importlib.machinery import SourceFileLoader
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
spec = importlib.util.spec_from_file_location("webhook_papercut_test", ROOT / "bin" / "k3dm-webhook", loader=SourceFileLoader("webhook_papercut_test", str(ROOT / "bin" / "k3dm-webhook")))
wh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wh)
import webhook.auth as auth


class Request:
    path = "/api/v1/papercut"
    base_headers = {"X-K3DM-Actor": "slack:fake", "X-K3DM-Source-Command": "/papercut"}

    def __init__(self, body, token_role="admin", role_header="admin", path="/api/v1/papercut"):
        raw = json.dumps(body).encode()
        self.rfile = io.BytesIO(raw)
        self.headers = dict(self.base_headers)
        if role_header is not None:
            self.headers["X-K3DM-Role"] = role_header
        self.headers["Content-Length"] = str(len(raw))
        self._token_role = token_role
        self.path = path
        self.response = None

    def _auth(self):
        return True

    def _json(self, status, data):
        self.response = (status, data)


def test_route_rules(tmp_path, monkeypatch, caplog):
    assert tmp_path.is_dir()
    import papercut_notes
    assert wh._POST_ROUTES["/api/v1/papercut"]["handler"] == "papercut"
    assert wh._POST_ROUTES["/api/v1/papercut"]["min_role"] == "admin"
    assert wh._policy._ACTION_POLICY["/api/v1/papercut"] == {"name": "papercut", "min_role": "admin"}
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path / "jobs")
    monkeypatch.setattr(wh._policy, "AUDIT_DIR", tmp_path / "audit")
    monkeypatch.setattr(wh.commands, "COMMAND_LEDGER", tmp_path / "commands.jsonl")
    monkeypatch.setattr(auth, "SLACK_ROLE_MAP", {"mapped-admin": "admin", "mapped-unlisted-admin": "admin", "mapped-operator": "operator"})
    monkeypatch.setenv("K3DM_PAPERCUT_HUB_DIR", str(tmp_path / "hub"))
    monkeypatch.setenv("HOME", str(tmp_path / "home"))
    home = tmp_path / "home"
    home.mkdir()
    assert home.is_dir()
    assert wh._slack_user_role("mapped-admin") == "admin"
    assert wh._slack_user_is_allowlisted("mapped-admin")
    assert wh._slack_user_role("unmapped") == "reader"
    assert not wh._slack_user_is_allowlisted("unmapped")

    request = Request({"slack_user_id": "mapped-admin", "text": "route-note-canary"}, role_header=None)
    wh._Handler.do_POST(request)
    assert request.response == (200, {"recorded": True})
    rows = papercut_notes.read_notes(tmp_path / "hub", time.time())
    assert rows and rows[0]["text"] == "route-note-canary"
    assert not (tmp_path / "jobs").exists()
    assert not (tmp_path / "commands.jsonl").exists()
    audit = (tmp_path / "audit" / "remote-operator.jsonl").read_text()
    assert "route-note-canary" not in audit
    assert "papercut" not in wh._THREAD_COMMANDS | wh._STANDALONE_CMDS
    before = len(rows)
    wh._handle_thread_command("parent", "papercut x", role="admin", channel_id="C1", user_id="mapped-admin")
    assert len(papercut_notes.read_notes(tmp_path / "hub", time.time())) == before

    for uid in ("unmapped", "mapped-operator"):
        denied = Request({"slack_user_id": uid, "text": "must-not-store"}, role_header=None)
        wh._Handler.do_POST(denied)
        assert denied.response[0] == 403, (uid, denied.response)
        assert len(papercut_notes.read_notes(tmp_path / "hub", time.time())) == before
    with monkeypatch.context() as scoped:
        real_role = wh._slack_user_role
        scoped.setattr(wh, "_slack_user_is_allowlisted", lambda uid: False if uid == "mapped-unlisted-admin" else auth._slack_user_is_allowlisted(uid))
        scoped.setattr(wh._policy, "_slack_user_role", real_role)
        denied = Request({"slack_user_id": "mapped-unlisted-admin", "text": "must-not-store"}, role_header=None)
        wh._Handler.do_POST(denied)
        assert denied.response == (403, {"error": "forbidden"})
        assert len(papercut_notes.read_notes(tmp_path / "hub", time.time())) == before
    reader = Request({"slack_user_id": "mapped-admin", "text": "no"}, token_role="reader", role_header="admin")
    wh._Handler.do_POST(reader)
    assert reader.response[0] == 403
    assert len(papercut_notes.read_notes(tmp_path / "hub", time.time())) == before

    # The route catches import, handler, and storage failures without returning note text.
    with monkeypatch.context() as scoped:
        scoped.setattr(papercut_notes, "handle_phone", lambda *_args, **_kwargs: (_ for _ in ()).throw(RuntimeError("route-exception-canary")))
        caplog.clear()
        failed = Request({"slack_user_id": "mapped-admin", "text": "route-body-canary"})
        wh._Handler.do_POST(failed)
        assert failed.response == (200, {"recorded": False})
        assert "route-exception-canary" not in caplog.text
        assert "route-body-canary" not in caplog.text
        assert "route-exception-canary" not in repr(failed.response)
        assert "route-body-canary" not in repr(failed.response)
    with monkeypatch.context() as scoped:
        original_import = builtins.__import__
        def missing_notes(name, *args, **kwargs):
            if name == "papercut_notes":
                raise ModuleNotFoundError("hidden-import-canary")
            return original_import(name, *args, **kwargs)
        scoped.setattr(builtins, "__import__", missing_notes)
        caplog.clear()
        failed = Request({"slack_user_id": "mapped-admin", "text": "import-body-canary"})
        wh._Handler.do_POST(failed)
        assert failed.response == (200, {"recorded": False})
        assert "hidden-import-canary" not in caplog.text and "import-body-canary" not in caplog.text
    with monkeypatch.context() as scoped:
        scoped.setattr(papercut_notes, "hub_dir", lambda *_args, **_kwargs: None)
        caplog.clear()
        failed = Request({"slack_user_id": "mapped-admin", "text": "refused-body-canary"})
        wh._Handler.do_POST(failed)
        assert failed.response == (200, {"recorded": False})
        assert "refused-body-canary" not in repr(failed.response)
        assert "refused-body-canary" not in caplog.text

    # ask-docs is the positive control: it creates a queued job in the same fixture.
    class ImmediateThread:
        def __init__(self, *args, **kwargs):
            pass
        def start(self):
            pass
    monkeypatch.setattr(wh.threading, "Thread", ImmediateThread)
    ask = Request({"question": "control question"}, path="/api/v1/ask-docs")
    wh._Handler.do_POST(ask)
    assert ask.response[0] == 202
    assert (tmp_path / "jobs" / ask.response[1]["job_id"]).is_dir()
    assert (tmp_path / "commands.jsonl").is_file()
    assert not (tmp_path / "hub" / "notes.jsonl").read_text().count("control question")
