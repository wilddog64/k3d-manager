"""Allowlisted read-only probes for host and Kubernetes versions."""
import json
import os
import re
import subprocess
import time

TOKEN = re.compile(r"^[A-Za-z0-9._+-]{1,64}$")
CONTEXT = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:@/-]*$")


def _run(argv):
    allowed = {("sw_vers", "-productVersion"), ("orbctl", "version"), ("brew", "--version"),
               ("brew", "list", "--versions", "cloudflared"),
               ("brew", "list", "--cask", "--versions", "tailscale-app"), ("tailscale", "version")}
    if tuple(argv) not in allowed and not (argv[0] == "launchctl" and argv[1:3] == ["print", f"gui/{os.getuid()}/com.k3d-manager.cloudflare-tunnel"]):
        if not (len(argv) == 7 and argv[0] == "/usr/sbin/lsof" and argv[1] == "-p" and
                re.fullmatch(r"[1-9][0-9]*", argv[2]) and argv[3:] == ["-a", "-d", "txt", "-Fn"]):
            if not (len(argv) == 2 and argv[1] == "--version" and os.path.isabs(argv[0]) and
                    ".." not in argv[0].split("/") and os.path.basename(argv[0]) == "cloudflared"):
                if not _cluster_argv(argv):
                    raise ValueError("command outside read-only allowlist")
    return subprocess.run(argv, capture_output=True, text=True, timeout=30, check=False)


def _cluster_argv(argv):
    if argv[0] == "helm":
        return len(argv) == 7 and argv[1] == "--kube-context" and bool(CONTEXT.fullmatch(argv[2])) and argv[3:] == ["list", "-A", "-o", "json"]
    return (argv[0] == "kubectl" and len(argv) == 8 and argv[1].startswith("--context=") and
            bool(CONTEXT.fullmatch(argv[1].split("=", 1)[1])) and argv[2] == "get" and argv[-2:] == ["-o", "json"] and
            argv[3] in ("applications.argoproj.io", "deploy", "pods") and argv[4] == "-n" and
            argv[5] in {"cicd", "secrets", "monitoring", "trivy-system", "identity", "istio-system"})


def _version_token(image):
    image = image.split("@sha256:", 1)[0]
    tail = image.rsplit("/", 1)[-1]
    if ":" not in tail:
        return None
    value = tail.rsplit(":", 1)[1]
    return value if TOKEN.fullmatch(value) else None


def _entry(value, method, source, observed=None):
    return {"value": value if value and TOKEN.fullmatch(value) else None,
            "method": method if value and TOKEN.fullmatch(value) else "unavailable",
            "observed_at": int(time.time()) if value and TOKEN.fullmatch(value) else None, "source": source}


def _probe(argv, parser, source, method):
    try:
        result = _run(argv)
        if result.returncode:
            return _entry(None, "unavailable", source)
        value = parser(result.stdout)
        return _entry(value, method, source)
    except (OSError, ValueError, subprocess.SubprocessError, IndexError, json.JSONDecodeError):
        return _entry(None, "unavailable", source)


def _json_probe(argv):
    try:
        result = _run(argv)
        return json.loads(result.stdout) if result.returncode == 0 else None
    except (OSError, ValueError, subprocess.SubprocessError, json.JSONDecodeError):
        return None


def _firstline(text):
    return text.splitlines()[0].strip() if text.splitlines() else None


def _host(row):
    name = row["installed_ref"]
    if name == "macos":
        return _probe(["sw_vers", "-productVersion"], _firstline, "sw_vers", "os")
    if name == "orbstack":
        return _probe(["orbctl", "version"], lambda s: (re.search(r"Version:\s*(\S+)", s) or [None, None])[1], "orbctl", "app")
    if name == "homebrew":
        return _probe(["brew", "--version"], lambda s: (re.search(r"Homebrew\s+(\S+)", s) or [None, None])[1], "brew", "cli")
    if name == "cloudflared":
        installed = _probe(["brew", "list", "--versions", "cloudflared"], lambda s: s.split()[-1], "brew:cloudflared", "brew")
        try:
            launch = _run(["launchctl", "print", f"gui/{os.getuid()}/com.k3d-manager.cloudflare-tunnel"])
            pidmatch = re.search(r"(?m)^\s+pid = ([1-9][0-9]*)\s*$", launch.stdout)
            if not pidmatch:
                running = _entry(None, "unavailable", "process:cloudflared")
            else:
                process = _run(["/usr/sbin/lsof", "-p", pidmatch.group(1), "-a", "-d", "txt", "-Fn"])
                paths = [line[1:] for line in process.stdout.splitlines() if line.startswith("n")]
                path = next((candidate for candidate in paths if os.path.isabs(candidate) and
                             ".." not in candidate.split("/") and os.path.basename(candidate) == "cloudflared"), None)
                cellar = re.fullmatch(r"/(?:opt/homebrew|usr/local)/Cellar/cloudflared/([^/]+)/bin/cloudflared", path or "")
                if process.returncode or not path:
                    running = _entry(None, "unavailable", "process:cloudflared")
                elif cellar:
                    version = re.sub(r"_[0-9]+$", "", cellar.group(1))
                    running = _entry(version, "process", "process:cloudflared")
                elif not os.path.isfile(path) or os.path.islink(path):
                    running = _entry(None, "unavailable", "process:cloudflared")
                else:
                    running = _probe([path, "--version"], lambda s: (re.search(r"cloudflared version\s+(\S+)", s) or [None, None])[1], "process:cloudflared", "process")
        except (OSError, ValueError, subprocess.SubprocessError):
            running = _entry(None, "unavailable", "process:cloudflared")
        return installed, running
    installed = _probe(["brew", "list", "--cask", "--versions", "tailscale-app"], lambda s: s.split()[-1], "brew:cask:tailscale-app", "brew")
    running = _probe(["tailscale", "version"], _firstline, "/usr/local/bin/tailscale", "cli")
    return installed, running


def collect(row, context):
    if row["installed_kind"] == "host":
        if row["installed_ref"] in ("macos", "orbstack", "homebrew"):
            installed = _host(row)
            running = dict(installed)
        else:
            installed, running = _host(row)
        return installed, running
    ref = row["installed_ref"]
    if row["installed_kind"] == "helm":
        namespace, name = ref.split("/", 1)
        raw = _json_probe(["helm", "--kube-context", context, "list", "-A", "-o", "json"])
        installed = _entry(None, "unavailable", f"helm:{ref}")
        if raw is not None:
            entry = next((x for x in raw if x.get("name") == name and x.get("namespace") == namespace), {})
            match = re.search(r"-([0-9][A-Za-z0-9._+-]*)$", entry.get("chart", ""))
            installed = _entry(match.group(1) if match else None, "helm", f"helm:{ref}")
    elif row["installed_kind"] == "application":
        namespace, name = ref.split("/", 1)
        raw = _json_probe(["kubectl", f"--context={context}", "get", "applications.argoproj.io", "-n", namespace, "-o", "json"])
        installed = _entry(None, "unavailable", f"application:{ref}")
        if raw:
            app = next((x for x in raw.get("items", []) if x.get("metadata", {}).get("name") == name), {})
            chart = next((i for i, src in enumerate(app.get("spec", {}).get("sources", [])) if src.get("chart")), None)
            value = app.get("status", {}).get("sync", {}).get("revisions", [])[chart] if chart is not None and chart < len(app.get("status", {}).get("sync", {}).get("revisions", [])) else app.get("status", {}).get("sync", {}).get("revision")
            installed = _entry(value, "kubectl", f"application:{ref}")
    else:
        namespace, rest = ref.split("/", 1)
        deployment, container = rest.split("/")
        raw = _json_probe(["kubectl", f"--context={context}", "get", "deploy", "-n", namespace, "-o", "json"])
        image = next((c.get("image") for d in (raw or {}).get("items", []) if d.get("metadata", {}).get("name") == deployment for c in d.get("spec", {}).get("template", {}).get("spec", {}).get("containers", []) if c.get("name") == container), None) if raw else None
        installed = _entry(_version_token(image) if image else None, "kubectl", f"deployment:{ref}")
    running = _running_pod(row, context)
    return installed, running


def _running_pod(row, context):
    namespace, rest = row["running_ref"].split("/", 1)
    prefix, container = rest.split("/")
    source = f"pod:{row['running_ref']}"
    raw = _json_probe(["kubectl", f"--context={context}", "get", "pods", "-n", namespace, "-o", "json"])
    if not raw:
        return _entry(None, "unavailable", source)
    image = next((c.get("image") for p in raw.get("items", []) if p.get("metadata", {}).get("name", "").startswith(prefix) and (row["id"] != "external-secrets" or not any(x in p["metadata"]["name"] for x in ("-cert-controller-", "-webhook-"))) and (row["id"] != "keycloak" or not p["metadata"]["name"].startswith("postgres-keycloak-")) for c in p.get("status", {}).get("containerStatuses", []) if c.get("name") == container), None)
    return _entry(_version_token(image) if image else None, "kubectl", source)
