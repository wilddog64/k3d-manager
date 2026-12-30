"""Contract checks for optional, Hub-only urgent Alertmanager delivery."""

from __future__ import annotations

import json
import os
import subprocess
import threading
import time
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.request import urlopen

import pytest
import yaml

import test_alertmanager_notify_behaviour as notify


REPO_ROOT = Path(__file__).resolve().parents[3]
TEMPLATE = REPO_ROOT / "scripts/etc/prometheus/alertmanager.yaml.tmpl"
SLACK_FRAGMENT = REPO_ROOT / "scripts/etc/prometheus/alertmanager-urgent-slack.yaml.tmpl"


def test_urgent_route_has_fast_timing_without_changing_existing_routes() -> None:
    config = yaml.safe_load(TEMPLATE.read_text())
    routes = config["route"]["routes"]
    urgent = next(route for route in routes if route["receiver"] == "urgent")
    assert urgent["matchers"] == ["delivery = urgent"]
    assert (urgent["group_wait"], urgent["group_interval"], urgent["repeat_interval"]) == ("30s", "5m", "4h")
    assert (config["route"]["group_wait"], config["route"]["group_interval"], config["route"]["repeat_interval"]) == (
        "5m",
        "2h",
        "24h",
    )
    sms = next(route for route in routes if route["receiver"] == "sms-critical")
    assert not any(key in sms for key in ("group_wait", "group_interval", "repeat_interval"))
    assert routes.index(urgent) == routes.index(next(route for route in routes if route["receiver"] == "null")) + 1


def test_base_config_is_valid_without_slack_and_urgent_keeps_sms() -> None:
    config = yaml.safe_load(TEMPLATE.read_text())
    urgent = next(receiver for receiver in config["receivers"] if receiver["name"] == "urgent")
    assert urgent["email_configs"][0]["send_resolved"] is True
    assert "slack_configs" not in urgent
    assert "# slack for urgent alerts" in TEMPLATE.read_text()


def test_optional_slack_fragment_names_alert_state_summary_description_and_resolution() -> None:
    config = yaml.safe_load(SLACK_FRAGMENT.read_text())
    slack = config["slack_configs"][0]
    assert slack["send_resolved"] is True
    text = slack["text"]
    for field in (".Status", ".Labels.alertname", ".Annotations.summary", ".Annotations.description"):
        assert field in text


# From here on: the file that the real renderer makes, and the real Alertmanager.

RENDER = r"""
set -euo pipefail
_info() { printf 'INFO %s\n' "$*"; }
_warn() { printf 'WARN %s\n' "$*"; }
_kubectl() {
  case "$*" in
    *"get secret vault-root"*) printf dG9rZW4= ;;
    *"create secret generic"*)
      local arg
      for arg in "$@"; do
        case "$arg" in --from-file=alertmanager.yaml=*) cp "${arg#--from-file=alertmanager.yaml=}" "$OUT" ;; esac
      done ;;
    *apply*) cat >/dev/null; return "${APPLY_STATUS:-0}" ;;
  esac
}
curl() {
  case "$*" in
    *alertmanager-slack*) [[ -n "${SLACK_JSON}" ]] || return 22; printf '%s' "${SLACK_JSON}" ;;
    *) printf '%s' '{"data":{"data":{"gmail_from":"a@example.invalid","gmail_app_pw":"dummy","sms_gateway":"s@example.invalid"}}}' ;;
  esac
}
export PLUGINS_DIR=/nonexistent SCRIPT_DIR="$1"
source "$1/plugins/observability.sh"
_observability_apply_alertmanager_config "$2"
echo REACHED-THE-END
"""
GOOD_URL = "https://hooks." + "slack.com/services/ABC/DEF/test-fixture"
BAD_URLS = {
    "empty": "",
    "http": GOOD_URL.replace("https", "http"),
    "other host": "https://example.invalid/services/ABC",
    "only the prefix": GOOD_URL.split("ABC")[0],
    "a quote inside": GOOD_URL + "'x",
    "a line break and more": GOOD_URL + "\nx: y",
    "a line break at the end": GOOD_URL + "\n",
    "text before": "x " + GOOD_URL,
}


def render(tmp_path: Path, slack_url: str | None, context: str = "k3d-k3d-cluster", apply_status: int = 0):
    out = tmp_path / "alertmanager.yaml"
    slack = "" if slack_url is None else json.dumps({"data": {"data": {"url": slack_url}}})
    env = {**os.environ, "OUT": str(out), "SLACK_JSON": slack, "APPLY_STATUS": str(apply_status)}
    result = subprocess.run(
        ["bash", "-c", RENDER, "_", str(REPO_ROOT / "scripts"), context], env=env, text=True, capture_output=True
    )
    return result, out


def test_a_good_address_adds_the_block_and_a_bad_one_only_a_warning(tmp_path: Path) -> None:
    result, out = render(tmp_path, GOOD_URL)
    assert result.returncode == 0, result.stderr
    urgent = next(item for item in yaml.safe_load(out.read_text())["receivers"] if item["name"] == "urgent")
    assert urgent["slack_configs"][0]["api_url"] == GOOD_URL and urgent["email_configs"]
    assert "WARN" not in result.stdout and GOOD_URL not in result.stdout + result.stderr
    for name, url in {"no entry": None, **BAD_URLS}.items():
        result, out = render(tmp_path, url)
        assert result.returncode == 0, name
        assert "slack_configs" not in out.read_text() and yaml.safe_load(out.read_text()), name
        assert result.stdout.count("WARN") == 1 and "alertmanager-slack" in result.stdout, name
        assert not url or url not in result.stdout + result.stderr, name
    for context in ("ubuntu-k3s", "ubuntu-hostinger"):
        result, out = render(tmp_path, GOOD_URL, context)
        assert result.returncode == 0 and "slack_configs" not in out.read_text() and "WARN" not in result.stdout


def test_a_refused_config_is_not_called_applied(tmp_path: Path) -> None:
    result, _ = render(tmp_path, GOOD_URL, apply_status=1)
    assert result.returncode != 0
    assert "NOT applied" in result.stdout and "INFO [observability] Alertmanager config" not in result.stdout
    assert "REACHED-THE-END" not in result.stdout
    result, _ = render(tmp_path, GOOD_URL)
    assert "REACHED-THE-END" in result.stdout


class Way(BaseHTTPRequestHandler):
    """Answers for both ways: the last part of the path says how."""

    seen: list = []

    def do_POST(self) -> None:  # noqa: N802
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        way, how = self.path.strip("/").split("/")
        type(self).seen.append((way, body))
        if how == "silent":
            time.sleep(25)
            return
        self.send_response(500 if how == "broken" else 200)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(b"ok")

    def log_message(self, _format: str, *_args: object) -> None:
        return


@pytest.fixture
def docker() -> None:
    reason = notify.docker_reason()
    if reason:
        pytest.skip(reason)


@contextmanager
def alertmanager(tmp_path: Path, mail: str, slack: str):
    Way.seen = []
    server = ThreadingHTTPServer(("0.0.0.0", 0), Way)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://host.docker.internal:{server.server_port}"
    config = yaml.safe_load(render(tmp_path, GOOD_URL)[1].read_text())
    blocks = {item["name"]: item.pop("slack_configs", None) for item in config["receivers"]}
    notify.rewrite_for_test(config, server.server_port)
    for receiver in config["receivers"]:
        for hook in receiver.get("webhook_configs", []):
            hook["url"] = f"{base}/{receiver['name']}/{mail}"
        if blocks[receiver["name"]]:
            receiver["slack_configs"] = [{**blocks[receiver["name"]][0], "api_url": f"{base}/slack/{slack}"}]
    path = tmp_path / "test-config.yaml"
    path.write_text(yaml.safe_dump(config, sort_keys=False))
    name = f"k3dm-urgent-test-{os.getpid()}"
    notify.run(
        "docker", "run", "-d", "--rm", "--name", name, "--add-host", "host.docker.internal:host-gateway",
        "-p", "127.0.0.1::9093", "-v", f"{path}:/etc/alertmanager/alertmanager.yml:ro",
        notify.ALERTMANAGER_IMAGE, "--config.file=/etc/alertmanager/alertmanager.yml",
    )
    try:
        port = notify.run("docker", "port", name, "9093/tcp").stdout.split()[0].rsplit(":", 1)[1]
        endpoint = f"http://127.0.0.1:{port}"

        def ready() -> bool:
            try:
                return urlopen(f"{endpoint}/-/ready", timeout=1).status == 200
            except OSError:
                return False

        notify.wait_for(ready)
        yield endpoint
    finally:
        subprocess.run(("docker", "rm", "-f", name), capture_output=True)
        server.shutdown()


def got(way: str) -> list:
    return [body for name, body in Way.seen if name == way]


def titles() -> list:
    return [body["attachments"][0]["title"] for body in got("slack")]


@pytest.mark.external("runs the pinned Alertmanager image in Docker")
@pytest.mark.parametrize("mail,slack", [("ok", "ok"), ("ok", "broken"), ("ok", "silent"), ("broken", "ok")])
def test_each_way_works_alone(tmp_path: Path, docker, mail: str, slack: str) -> None:
    labels = notify.firing("PortOpen") | {"delivery": "urgent"}
    with alertmanager(tmp_path, mail, slack) as endpoint:
        started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 30))
        notify.post(endpoint, labels, starts_at=started)
        notify.wait_for(lambda: got("urgent") and got("slack"), timeout=10)
        if slack == "ok":
            sent = got("slack")[0]["attachments"][0]
            assert sent["title"] == "[firing] PortOpen" and "behaviour test" in sent["text"]
        notify.post(endpoint, labels, time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 1)), started)
        if mail == "ok":
            notify.wait_for(lambda: any(body["status"] == "resolved" for body in got("urgent")))
        if slack == "ok":
            notify.wait_for(lambda: "[resolved] PortOpen" in titles())


@pytest.mark.external("runs the pinned Alertmanager image in Docker")
def test_amtool_accepts_the_files_and_routes_by_the_label(tmp_path: Path, docker) -> None:
    def amtool(*args: str) -> str:
        return notify.run(
            "docker", "run", "--rm", "-v", f"{out}:/c.yaml:ro", "--entrypoint", "amtool", notify.ALERTMANAGER_IMAGE, *args
        ).stdout

    for url in (None, GOOD_URL):
        _, out = render(tmp_path, url)
        assert "SUCCESS" in amtool("check-config", "/c.yaml")
    for labels, receiver in (
        (("delivery=urgent", "severity=critical", "cluster=hub"), "urgent"),
        (("delivery=urgent", "severity=critical", "cluster=acg"), "urgent"),
        (("severity=critical", "cluster=hub"), "sms-critical"),
        (("severity=critical", "cluster=acg"), "platform-warning"),
    ):
        assert amtool("config", "routes", "test", "--config.file=/c.yaml", *labels).strip() == receiver
