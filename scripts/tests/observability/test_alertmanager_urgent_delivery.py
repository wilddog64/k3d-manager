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
    # agent-audit: allow assert-removed the critical route now has its own group_interval; the two other times stay forbidden
    assert sms["matchers"] == ["severity = critical"]
    assert sms["group_interval"] == "5m"
    assert not any(key in sms for key in ("group_wait", "repeat_interval"))
    acg = next(
        route for route in routes
        if route["receiver"] == "platform-warning" and 'cluster =~ "acg|ubuntu-k3s"' in route["matchers"]
    )
    warning = next(route for route in routes if route["matchers"] == ["severity = warning"])
    jobs = next(route for route in routes if route["matchers"][0].startswith('alertname =~ "KubeJobFailed|'))
    assert (jobs["group_wait"], jobs["group_interval"], jobs["repeat_interval"]) == ("5m", "2h", "24h")
    assert not any(key in acg for key in ("group_wait", "group_interval", "repeat_interval"))
    assert (warning["group_wait"], warning["group_interval"], warning["repeat_interval"]) == ("10m", "6h", "72h")
    assert routes.index(urgent) == routes.index(next(route for route in routes if route["receiver"] == "null")) + 1


def test_base_config_is_valid_without_slack_and_critical_receivers_keep_sms_and_mail() -> None:
    config = yaml.safe_load(TEMPLATE.read_text())
    for name in ("sms-critical", "urgent"):
        receiver = next(item for item in config["receivers"] if item["name"] == name)
        assert [item["to"] for item in receiver["email_configs"]] == [
            "${ALERTMANAGER_SMS_GATEWAY}", "${ALERTMANAGER_GMAIL_FROM}"
        ]
        assert all(item["send_resolved"] is True for item in receiver["email_configs"])
        assert "slack_configs" not in receiver
    urgent = next(receiver for receiver in config["receivers"] if receiver["name"] == "urgent")
    assert urgent["email_configs"][0]["send_resolved"] is True
    assert "slack_configs" not in urgent
    assert "# slack for urgent alerts" in TEMPLATE.read_text()
    assert TEMPLATE.read_text().count("# slack for urgent alerts") == 2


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


def render(
    tmp_path: Path, slack_url: str | None, context: str = "k3d-k3d-cluster", apply_status: int = 0,
    script_root: Path | None = None,
):
    out = tmp_path / "alertmanager.yaml"
    slack = "" if slack_url is None else json.dumps({"data": {"data": {"url": slack_url}}})
    env = {**os.environ, "OUT": str(out), "SLACK_JSON": slack, "APPLY_STATUS": str(apply_status)}
    result = subprocess.run(
        ["bash", "-c", RENDER, "_", str(script_root or REPO_ROOT / "scripts"), context],
        env=env, text=True, capture_output=True,
    )
    return result, out


def test_a_good_address_adds_slack_to_both_receivers_and_a_bad_one_only_warns(tmp_path: Path) -> None:
    result, out = render(tmp_path, GOOD_URL)
    assert result.returncode == 0, result.stderr
    config = yaml.safe_load(out.read_text())
    for name in ("sms-critical", "urgent"):
        receiver = next(item for item in config["receivers"] if item["name"] == name)
        assert len(receiver["email_configs"]) == 2
        assert receiver["email_configs"][1]["to"] == "a@example.invalid"
        assert receiver["slack_configs"][0]["api_url"] == GOOD_URL
    urgent = next(item for item in config["receivers"] if item["name"] == "urgent")
    assert urgent["slack_configs"][0]["api_url"] == GOOD_URL and urgent["email_configs"]
    assert "WARN" not in result.stdout and GOOD_URL not in result.stdout + result.stderr
    for name, url in {"no entry": None, **BAD_URLS}.items():
        result, out = render(tmp_path, url)
        assert result.returncode == 0, name
        assert "slack_configs" not in out.read_text() and yaml.safe_load(out.read_text()), name
        assert result.stdout.count("WARN") == 1 and "alertmanager-slack" in result.stdout, name
        assert "critical and urgent alerts will use mail and text message only" in result.stdout, name
        config = yaml.safe_load(out.read_text())
        for receiver_name in ("sms-critical", "urgent"):
            receiver = next(item for item in config["receivers"] if item["name"] == receiver_name)
            assert [item["to"] for item in receiver["email_configs"]] == [
                "s@example.invalid", "a@example.invalid"
            ], name
        assert not url or url not in result.stdout + result.stderr, name
    for context in ("ubuntu-k3s", "ubuntu-hostinger"):
        result, out = render(tmp_path, GOOD_URL, context)
        assert result.returncode == 0 and "slack_configs" not in out.read_text() and "WARN" not in result.stdout
        config = yaml.safe_load(out.read_text())
        for name in ("sms-critical", "urgent"):
            receiver = next(item for item in config["receivers"] if item["name"] == name)
            assert receiver["email_configs"][1]["to"] == "a@example.invalid"


def test_missing_one_slack_marker_leaves_both_receivers_without_slack(tmp_path: Path) -> None:
    script_root = tmp_path / "scripts"
    (script_root / "plugins").mkdir(parents=True)
    (script_root / "etc/prometheus").mkdir(parents=True)
    (script_root / "plugins/observability.sh").write_text(
        (REPO_ROOT / "scripts/plugins/observability.sh").read_text()
    )
    template = TEMPLATE.read_text()
    marker = "    # slack for urgent alerts\n"
    if template.count(marker) == 1:
        template = template.replace(marker, marker + marker, 1)
    template = template.replace(marker, "", 1)
    (script_root / "etc/prometheus/alertmanager.yaml.tmpl").write_text(template)
    (script_root / "etc/prometheus/alertmanager-urgent-slack.yaml.tmpl").write_text(SLACK_FRAGMENT.read_text())

    result, out = render(tmp_path, GOOD_URL, script_root=script_root)
    assert result.returncode == 0
    config = yaml.safe_load(out.read_text())
    assert all("slack_configs" not in item for item in config["receivers"])
    assert "critical and urgent alerts will use mail and text message only" in result.stdout
    for name in ("sms-critical", "urgent"):
        receiver = next(item for item in config["receivers"] if item["name"] == name)
        assert len(receiver["email_configs"]) == 2


def test_missing_slack_fragment_keeps_both_receivers_without_slack(tmp_path: Path) -> None:
    script_root = tmp_path / "scripts"
    (script_root / "plugins").mkdir(parents=True)
    (script_root / "etc/prometheus").mkdir(parents=True)
    (script_root / "plugins/observability.sh").write_text(
        (REPO_ROOT / "scripts/plugins/observability.sh").read_text()
    )
    (script_root / "etc/prometheus/alertmanager.yaml.tmpl").write_text(TEMPLATE.read_text())

    result, out = render(tmp_path, GOOD_URL, script_root=script_root)
    assert result.returncode == 0
    config = yaml.safe_load(out.read_text())
    assert all("slack_configs" not in item for item in config["receivers"])
    assert "critical and urgent alerts will use mail and text message only" in result.stdout
    for name in ("sms-critical", "urgent"):
        receiver = next(item for item in config["receivers"] if item["name"] == name)
        assert [item["to"] for item in receiver["email_configs"]] == [
            "s@example.invalid", "a@example.invalid"
        ]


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
def alertmanager(tmp_path: Path, sms: str, mail: str, slack: str):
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
            channel = "mail" if hook["url"].endswith("-mail") else "sms"
            hook["url"] = f"{base}/{channel}/{sms if channel == 'sms' else mail}"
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
@pytest.mark.parametrize(
    "receiver,sms,mail,slack",
    [(receiver, *channels) for receiver in ("urgent", "sms-critical") for channels in (
        ("ok", "ok", "ok"), ("broken", "ok", "ok"), ("ok", "broken", "ok"),
        ("ok", "ok", "broken"), ("silent", "ok", "ok"), ("ok", "silent", "ok"),
        ("ok", "ok", "silent"),
    )],
)
def test_critical_and_urgent_ways_are_independent(
    tmp_path: Path, docker, receiver: str, sms: str, mail: str, slack: str
) -> None:
    labels = notify.firing("PortOpen")
    if receiver == "urgent":
        labels["delivery"] = "urgent"
    with alertmanager(tmp_path, sms, mail, slack) as endpoint:
        started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 30))
        notify.post(endpoint, labels, starts_at=started)
        notify.wait_for(lambda: got("sms") and got("mail"), timeout=15)
        if slack == "ok":
            notify.wait_for(lambda: got("slack"), timeout=15)
            sent = got("slack")[0]["attachments"][0]
            assert sent["title"] == "[firing] PortOpen" and "behaviour test" in sent["text"]
        for channel, result in (("sms", sms), ("mail", mail)):
            if result == "ok":
                assert got(channel), f"{channel} must work independently of failed integrations"
        notify.post(endpoint, labels, time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 1)), started)
        for channel, result in (("sms", sms), ("mail", mail)):
            if result == "ok":
                notify.wait_for(lambda: any(body["status"] == "resolved" for body in got(channel)))
        if slack == "ok":
            notify.wait_for(lambda: "[resolved] PortOpen" in titles())


@pytest.mark.external("runs the pinned Alertmanager image in Docker")
def test_critical_alert_reaches_all_three_ways_and_resolves(tmp_path: Path, docker) -> None:
    labels = notify.firing("CriticalPortOpen")
    with alertmanager(tmp_path, "ok", "ok", "ok") as endpoint:
        started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 30))
        notify.post(endpoint, labels, starts_at=started)
        notify.wait_for(lambda: got("sms") and got("mail") and got("slack"))
        ended = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 1))
        notify.post(endpoint, labels, ended, starts_at=started)
        for channel in ("sms", "mail"):
            notify.wait_for(lambda: any(body["status"] == "resolved" for body in got(channel)))
        notify.wait_for(lambda: "[resolved] CriticalPortOpen" in titles())


@pytest.mark.external("runs the pinned Alertmanager image in Docker")
def test_amtool_accepts_the_files_and_routes_by_the_label(tmp_path: Path, docker) -> None:
    def amtool(*args: str) -> str:
        return notify.run(
            "docker", "run", "--rm", "-v", f"{out}:/c.yaml:ro", "--entrypoint", "amtool", notify.ALERTMANAGER_IMAGE, *args
        ).stdout

    for url in (None, GOOD_URL):
        _, out = render(tmp_path, url)
        assert "SUCCESS" in amtool("check-config", "/c.yaml")
        config = yaml.safe_load(out.read_text())
        for name in ("sms-critical", "urgent"):
            receiver = next(item for item in config["receivers"] if item["name"] == name)
            assert len(receiver["email_configs"]) == 2
            assert bool(receiver.get("slack_configs")) is (url is not None)
    for labels, receiver in (
        (("delivery=urgent", "severity=critical", "cluster=hub"), "urgent"),
        (("delivery=urgent", "severity=critical", "cluster=acg"), "urgent"),
        (("severity=critical", "cluster=hub"), "sms-critical"),
        (("severity=critical", "cluster=acg"), "platform-warning"),
    ):
        assert amtool("config", "routes", "test", "--config.file=/c.yaml", *labels).strip() == receiver
