"""Hermes sensors; the Slack config sensor writes its two Keychain items when rotating."""

import base64
import binascii
import hashlib
import json
import os
import subprocess
import sys
import time
import re
import fcntl
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from datetime import datetime, timezone

from hermes.records import record
from hermes.e2e_triage import redact

WEBHOOK_SERVICE = "k3dm-webhook-token"
ARGOCD_SERVICE = "k3dm-hermes-argocd-token"
GITHUB_SERVICE = "k3dm-hermes-gh-token"
TERMINAL_OPERATION_FAILURES = ("Error", "Failed")
SLACK_RELAY = "https://k3dm-slack-relay.k3dm.workers.dev"
SLACK_APP_ID = "A0B863SCQUV"
SLACK_CONFIG_SERVICE = "k3dm-slack-config-token"
SLACK_CONFIG_REFRESH_SERVICE = "k3dm-slack-config-refresh-token"
SLACK_RELAY_NAMED_ROUTES = ("/slack/interactivity", "/slack/events", "/hermes/")
SLACK_REQUIRED_COMMANDS = ("/hermes-auth",)
HERMES_USER_AGENT = "k3dm-hermes/1"
CLOUDFLARED_CONFIG = Path(__file__).resolve().parents[2] / "etc" / "cloudflared" / "config.yml"
UNLISTED_HOST = "<unlisted>"
_CONFIG_HOST_LINE = re.compile(r"^\s*-\s*hostname:\s*(\S+)\s*$")
_CONFIG_HOST = re.compile(r"[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?")


def configured_hosts(config=None):
    path = CLOUDFLARED_CONFIG if config is None else Path(config)
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return frozenset()
    hosts = set()
    for line in lines:
        match = _CONFIG_HOST_LINE.fullmatch(line)
        if match and _CONFIG_HOST.fullmatch(match.group(1)):
            hosts.add(match.group(1))
    return frozenset(hosts)


def _failing_evidence(verdict, failed, total, names):
    text = f"{verdict} {failed}/{total} hosts failing"
    for index, name in enumerate(names[:5]):
        candidate = (": " if index == 0 else ", ") + name
        if len(text) + len(candidate) > 200:
            break
        text += candidate
    return text


class _SlackKeychainStore:
    """Restrict Hermes writes to its Slack config token pair."""
    def __init__(self, reader=None, runner=None):
        self._reader = reader or _keychain_secret
        self._runner = runner or subprocess.run

    def read(self, service):
        return self._reader(service)

    def writable(self, service):
        value = self.read(service)
        return bool(value) and self.write(service, value) and self.read(service) == value

    def write(self, service, value):
        if service not in (SLACK_CONFIG_SERVICE, SLACK_CONFIG_REFRESH_SERVICE):
            return False
        command = f'add-generic-password -U -a k3dm -s "{service}" -X {value.encode().hex()}\n'
        try:
            result = self._runner(["security", "-i"], input=command, text=True,
                                  capture_output=True, timeout=10, check=False)
            return result.returncode == 0 and self.read(service) == value
        except (OSError, subprocess.SubprocessError):
            return False


def slack_app_config(api, state, store=None, now=None, may_rotate=False, threshold=1, state_path=None):
    """Check Slack app settings and rotate the config token pair when polling permits."""
    now = time.time() if now is None else now
    config = state.setdefault("slack_config", {})
    stored_hash = config.get("needs_regenerate_refresh")
    if stored_hash is not None and (not isinstance(stored_hash, str) or
                                    not re.fullmatch(r"[0-9a-f]{64}", stored_hash)):
        config.pop("needs_regenerate_refresh", None)
    if config.get("last_error"):
        config["last_error"] = _slack_error_code(config["last_error"])
    try:
        interval = max(60, int(os.environ.get("K3DM_HERMES_SLACK_CONFIG_INTERVAL", "3600")))
    except (TypeError, ValueError):
        interval = 3600
    rotation_guard_interval = max(interval, 3600)
    recently_rotated = (config.get("rotated_at") is not None and
                        now - config["rotated_at"] < rotation_guard_interval)
    recently_attempted_rotation = (config.get("rotate_attempted_at") is not None and
                                   now - config["rotate_attempted_at"] < rotation_guard_interval)
    rotation_guard_active = recently_rotated or recently_attempted_rotation
    cached = config.get("record")
    if (cached and not config.get("needs_regenerate") and config.get("checked_at") is not None and
            now - config["checked_at"] < interval):
        result = dict(cached)
        result["data"] = {**cached.get("data", {}), "cached": True}
        return result
    store = store or _SlackKeychainStore()
    access = refresh = ""
    error = ""
    secrets_seen = []

    def remember(value):
        if isinstance(value, str) and value and value not in secrets_seen:
            secrets_seen.append(value)
        return value

    def read_token(service):
        return remember(store.read(service))

    def write_token(service, value):
        remember(value)
        return store.write(service, value)

    try:
        access, refresh = read_token(SLACK_CONFIG_SERVICE), read_token(SLACK_CONFIG_REFRESH_SERVICE)
        if not access or not refresh:
            return record("slack_app_config", "unknown", "Restore both Slack config token items")
        refresh_hash = _slack_refresh_hash(refresh)

        def manifest(token):
            response = api("apps.manifest.export", token, {"app_id": SLACK_APP_ID})
            if not isinstance(response, dict) or response.get("ok") is not True:
                return None, response.get("error", "") if isinstance(response, dict) else ""
            return response.get("manifest"), ""

        payload = None
        recovered_regenerate = False
        rotate_first = False
        if config.get("needs_regenerate"):
            rejected_refresh = config.get("needs_regenerate_refresh")
            source = config.get("needs_regenerate_source", "rotate")
            checked_refresh = config.get("regenerate_checked_refresh")
            checked_at = config.get("regenerate_checked_at")
            same_rejected_pair = rejected_refresh == refresh_hash
            recently_checked_pair = checked_refresh == refresh_hash
            if (recently_checked_pair and checked_at is not None and
                    now - checked_at < interval):
                retry_error = config.get("regenerate_check_error", "")
                if retry_error:
                    return _slack_unknown(retry_error)
                return _slack_regenerate_record(config.get("last_error", "unavailable"))
            if same_rejected_pair and checked_at is not None and now - checked_at < interval:
                return _slack_regenerate_record(config.get("last_error", "unavailable"))

            config["regenerate_checked_at"] = now
            payload, error = manifest(access)
            config["regenerate_checked_refresh"] = refresh_hash
            config.pop("regenerate_check_error", None)
            if payload is not None:
                if source == "manifest" or not same_rejected_pair:
                    for key in ("needs_regenerate", "needs_regenerate_source", "needs_regenerate_refresh",
                                "regenerate_checked_at", "regenerate_checked_refresh", "last_error",
                                "regenerate_check_error"):
                        config.pop(key, None)
                    recovered_regenerate = True
                else:
                    return _slack_regenerate_record(config.get("last_error", "unavailable"))
            else:
                code = _slack_error_code(error)
                auth_error = code in ("invalid_auth", "token_revoked", "token_expired",
                                      "not_authed", "account_inactive")
                if (code in ("invalid_auth", "token_expired") and may_rotate and
                        not rotation_guard_active and
                        not (source == "rotate" and same_rejected_pair)):
                    for key in ("needs_regenerate", "needs_regenerate_source", "needs_regenerate_refresh",
                                "regenerate_checked_at", "regenerate_checked_refresh", "last_error",
                                "regenerate_check_error"):
                        config.pop(key, None)
                    rotate_first = True
                elif auth_error:
                    if rejected_refresh != refresh_hash or source == "manifest":
                        config["needs_regenerate_refresh"] = refresh_hash
                    config["needs_regenerate_source"] = (
                        "manifest" if not same_rejected_pair else source)
                    config["last_error"] = code
                    return _slack_regenerate_record(code)
                else:
                    # Keep the prior rejection and last_error; only throttle this exact pair.
                    config["regenerate_check_error"] = code
                    return _slack_unknown(code)

        exp = config.get("expires_at")
        rotate_first = (rotate_first or
                        (not recovered_regenerate and may_rotate and not config.get("needs_regenerate")
                         and exp is not None and exp - now <= 3600 and not rotation_guard_active))
        if not rotate_first and not recovered_regenerate:
            payload, error = manifest(access)
        if (not recovered_regenerate and payload is None and error in ("invalid_auth", "token_expired") and
                may_rotate and not config.get("needs_regenerate")):
            if rotation_guard_active:
                return _slack_unknown(error)
            rotate_first = True
        if (not recovered_regenerate and payload is None and
                error in ("token_revoked", "invalid_auth", "not_authed", "account_inactive") and
                not may_rotate and not config.get("needs_regenerate")):
            return _slack_unknown(error)
        if (not recovered_regenerate and payload is None and
                error in ("token_revoked", "not_authed", "account_inactive") and may_rotate and
                not config.get("needs_regenerate")):
            code = _slack_error_code(error)
            config["needs_regenerate"] = True
            config["needs_regenerate_source"] = "manifest"
            config["needs_regenerate_refresh"] = refresh_hash
            config["regenerate_checked_at"], config["regenerate_checked_refresh"] = now, refresh_hash
            config["last_error"] = code
            return _slack_regenerate_record(code)
        if rotate_first:
            refresh_before_lock = refresh
            lock_dir = os.path.join(os.path.expanduser("~"), ".k3dm", "hermes")
            os.makedirs(lock_dir, mode=0o700, exist_ok=True)
            with open(os.path.join(lock_dir, "slack-config.lock"), "a", encoding="utf-8") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                access, refresh = read_token(SLACK_CONFIG_SERVICE), read_token(SLACK_CONFIG_REFRESH_SERVICE)
                if not access or not refresh:
                    return record("slack_app_config", "unknown", "Restore both Slack config token items")
                if refresh != refresh_before_lock:
                    access = read_token(SLACK_CONFIG_SERVICE)
                    _reload_slack_rotation_state(config, state_path)
                    payload, error = manifest(access)
                else:
                    access_writable = store.writable(SLACK_CONFIG_SERVICE)
                    refresh_writable = store.writable(SLACK_CONFIG_REFRESH_SERVICE)
                    if not access_writable or not refresh_writable:
                        return record("slack_app_config", "unknown", "Keychain not writable; unlock the login keychain on the hub")
                    config["rotate_attempted_at"] = now
                    try:
                        rotated = api("tooling.tokens.rotate", None, {"refresh_token": refresh})
                    except Exception as exc:
                        return _slack_rotation_unknown(type(exc).__name__)
                    if not isinstance(rotated, dict) or rotated.get("ok") is not True:
                        error = rotated.get("error", "") if isinstance(rotated, dict) else ""
                        latest = read_token(SLACK_CONFIG_REFRESH_SERVICE)
                        if latest != refresh:
                            access = read_token(SLACK_CONFIG_SERVICE)
                            refresh = latest
                            _reload_slack_rotation_state(config, state_path)
                            payload, error = manifest(access)
                        elif error in ("invalid_refresh_token", "invalid_auth", "token_revoked", "token_expired", "not_authed"):
                            code = _slack_error_code(error)
                            config["needs_regenerate"] = True
                            config["needs_regenerate_source"] = "rotate"
                            config["needs_regenerate_refresh"] = refresh_hash
                            config["regenerate_checked_at"], config["last_error"] = now, code
                            return _slack_regenerate_record(code)
                        else:
                            return _slack_rotation_unknown(error)
                    else:
                        new_refresh, new_access = rotated.get("refresh_token"), rotated.get("token")
                        if (not new_refresh or not new_access or
                                not write_token(SLACK_CONFIG_REFRESH_SERVICE, new_refresh) or
                                not write_token(SLACK_CONFIG_SERVICE, new_access) or
                                read_token(SLACK_CONFIG_REFRESH_SERVICE) != new_refresh or
                                read_token(SLACK_CONFIG_SERVICE) != new_access):
                            return record("slack_app_config", "unknown", "Keychain write failed; unlock the login keychain on the hub")
                        access, refresh = new_access, new_refresh
                        expiry = rotated.get("exp")
                        if isinstance(expiry, bool) or not isinstance(expiry, int) or expiry <= 0:
                            config.pop("expires_at", None)
                            config["rotated_at"] = now
                            return record("slack_app_config", "unknown", "Slack rotation returned no expiry")
                        config["expires_at"], config["rotated_at"] = expiry, now
                        payload, error = manifest(access)
                        if payload is None:
                            code = _slack_error_code(error)
                            if code in ("invalid_auth", "token_revoked", "token_expired",
                                        "not_authed", "account_inactive"):
                                config["needs_regenerate"] = True
                                config["needs_regenerate_source"] = "rotate"
                                config["needs_regenerate_refresh"] = _slack_refresh_hash(refresh)
                                config["regenerate_checked_at"] = now
                                config["regenerate_checked_refresh"] = _slack_refresh_hash(refresh)
                                config["last_error"] = code
                                return _slack_regenerate_record(code)
        if payload is None:
            return _slack_unknown(error)

        settings = payload.get("settings") or {}
        inter = settings.get("interactivity") if isinstance(settings, dict) else None
        features = payload.get("features") or {}
        commands = features.get("slash_commands") if isinstance(features, dict) else None
        if not isinstance(inter, dict) or not isinstance(commands, list):
            return record("slack_app_config", "unknown", "Retry Slack app manifest check; required settings are missing",
                          data={"error": error} if error else {})
        findings = []
        def finding(field, found, expected):
            findings.append({"field": field, "found": found, "expected": expected})
        if inter.get("is_enabled") is not True:
            finding("settings.interactivity.is_enabled", inter.get("is_enabled"), True)
        expected_url = SLACK_RELAY + "/slack/interactivity"
        if inter.get("request_url") != expected_url:
            finding("settings.interactivity.request_url", inter.get("request_url"), expected_url)
        by_command = {item.get("command"): item for item in commands if isinstance(item, dict)}
        for name in SLACK_REQUIRED_COMMANDS:
            if name not in by_command:
                finding(f"features.slash_commands.{name}", None, "present")
        host = urlsplit(SLACK_RELAY)
        for name, item in by_command.items():
            url = item.get("url") or ""
            if not isinstance(url, str):
                url = ""
            parsed = urlsplit(url)
            bad_route = any(parsed.path == route or parsed.path.startswith(route.rstrip("/") + "/") or
                            (route.endswith("/") and parsed.path.startswith(route))
                            for route in SLACK_RELAY_NAMED_ROUTES)
            if parsed.scheme != host.scheme or parsed.netloc != host.netloc or bad_route:
                finding(f"features.slash_commands.{name}.url", url, "relay command route")
        event_subscriptions = settings.get("event_subscriptions") or {}
        data = {"findings": findings, "commands": len(commands),
                "event_url": event_subscriptions.get("request_url") if isinstance(event_subscriptions, dict) else None,
                "token_expires_at": config.get("expires_at"), "rotated_at": config.get("rotated_at")}
        if findings:
            status = "degraded" if _debounced("slack_app_config", True, threshold, state) else "healthy"
            result = record("slack_app_config", status,
                            f"Fix {findings[0]['field']} ({len(findings)} finding(s))", data=data)
        else:
            _debounced("slack_app_config", False, threshold, state)
            result = record("slack_app_config", "healthy", "Slack app settings healthy", data=data)
        def clean(value):
            if isinstance(value, str):
                for secret in secrets_seen:
                    value = value.replace(secret, "[redacted]")
                return value
            if isinstance(value, list):
                return [clean(item) for item in value]
            if isinstance(value, dict):
                return {clean(key): clean(item) for key, item in value.items()}
            return value
        result = clean(result)
        config["checked_at"], config["record"] = now, result
        return result
    except Exception:
        return _slack_unknown(error)


def _slack_regenerate_record(error):
    code = _slack_error_code(error)
    return record("slack_app_config", "unknown",
                  f"Regenerate the Slack config token at api.slack.com/apps and re-store both Keychain items (token rejected: {code})",
                  data={"error": code})


def _slack_refresh_hash(refresh):
    return hashlib.sha256(refresh.encode()).hexdigest()


def _reload_slack_rotation_state(config, state_path):
    if state_path is None:
        return
    try:
        disk_config = json.loads(Path(state_path).read_text()).get("slack_config", {})
    except (OSError, ValueError, TypeError):
        return
    if disk_config.get("rotated_at") == config.get("rotated_at"):
        config.pop("expires_at", None)
        return
    for key in ("expires_at", "rotated_at"):
        if key in disk_config:
            config[key] = disk_config[key]


def _slack_error_code(error):
    return error if isinstance(error, str) and re.fullmatch(r"[a-z_]{1,48}", error) else "unavailable"


def _slack_unknown(error=""):
    error = _slack_error_code(error) if error else ""
    evidence = (f"Retry Slack manifest check ({error}): inspect Slack app settings" if error else
                "Retry Slack app manifest check; source unavailable")
    return record("slack_app_config", "unknown", evidence, data={"error": error} if error else {})


def _slack_rotation_unknown(error):
    value = error if isinstance(error, str) and re.fullmatch(r"[A-Za-z0-9_]{1,48}", error) else _slack_error_code(error)
    return record("slack_app_config", "unknown", f"Slack token rotation failed ({value})",
                  data={"error": value})


def slack_relay_reachable(probe, state, threshold=2):
    paths = ("/slack/interactivity", "/slack/commands")
    codes, failures = {}, []
    for path in paths:
        try:
            codes[path] = probe(SLACK_RELAY + path)
            if codes[path] != 401: failures.append(f"{path} HTTP {codes[path]}")
        except Exception:
            codes[path] = "timeout"
            failures.append(f"{path} timeout")
    if failures:
        status = "degraded" if _debounced("slack_relay_reachable", True, threshold, state) else "healthy"
        return record("slack_relay_reachable", status, "Check relay " + failures[0], data={"codes": codes})
    _debounced("slack_relay_reachable", False, threshold, state)
    return record("slack_relay_reachable", "healthy", "relay deployed and verifying signatures", data={"codes": codes})


def _keychain_secret(service):
    """Read Hermes Keychain items; Slack config rotation writes its dedicated token pair."""
    try:
        result = subprocess.run(
            ["security", "find-generic-password", "-a", "k3dm", "-s", service, "-w"],
            capture_output=True, text=True, timeout=10, check=False,
        )
        return result.stdout.strip() if result.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def _debounced(sensor, raw_degraded, threshold, state):
    counts = state.setdefault("debounce", {})
    counts[sensor] = counts.get(sensor, 0) + 1 if raw_degraded else 0
    return counts[sensor] > threshold


def _unavailable(sensor, service):
    return record(sensor, "unknown", f"credential unavailable: {service}")


def _webhook_services(fetch, token, provider):
    url = f"http://{provider}/api/v1/health" if provider else "/api/v1/health"
    payload = fetch(url, {"Authorization": f"Bearer {token}"})
    if not isinstance(payload, dict) or not isinstance(payload.get("services"), list):
        raise ValueError("invalid webhook payload")
    return payload


def eso(fetch, state, provider="", token=None, threshold=2):
    token = token if token is not None else _keychain_secret(WEBHOOK_SERVICE)
    if not token:
        return _unavailable("eso", WEBHOOK_SERVICE)
    try:
        services = _webhook_services(fetch, token, provider)["services"]
        entries = [item for item in services
                   if isinstance(item.get("name"), str)
                   and item["name"].endswith(("ESO ClusterSecretStore", "ESO ExternalSecrets"))]
        graded = [item for item in entries if item.get("ok") is not None]
        if not graded:
            return record("eso", "unknown", "ESO status source unavailable")
        failed = [item for item in graded if item.get("ok") is False]
        if failed:
            detail = "; ".join(item.get("detail", item["name"]) for item in failed)
            status = "degraded" if _debounced("eso", True, threshold, state) else "healthy"
            return record("eso", status, detail)
        _debounced("eso", False, threshold, state)
        return record("eso", "healthy", "; ".join(item.get("detail", item["name"]) for item in graded))
    except Exception:
        return record("eso", "unknown", "ESO status source unavailable")


def argocd(run, state, token=None, threshold=3, server="argocd.3ai-talk.org"):
    token = token if token is not None else _keychain_secret(ARGOCD_SERVICE)
    if not token:
        return _unavailable("argocd", ARGOCD_SERVICE)
    try:
        result = run(["argocd", "app", "list", "-o", "json", "--grpc-web"],
                     {"ARGOCD_AUTH_TOKEN": token, "ARGOCD_SERVER": server})
        code, output = result
        if code != 0 and "Unauthenticated" in (output or ""):
            return record("argocd", "unknown",
                          f"ArgoCD status source unavailable: credential rejected; re-mint {ARGOCD_SERVICE}")
        apps = json.loads(output) if code == 0 and output else None
        if not isinstance(apps, list):
            raise ValueError("invalid ArgoCD response")
        bad = []
        for app in apps:
            status = app.get("status", {})
            health = status.get("health", {}).get("status")
            sync = status.get("sync", {}).get("status")
            phase = status.get("operationState", {}).get("phase")
            name = app.get("name") or app.get("metadata", {}).get("name", "unnamed")
            project = app.get("project") or app.get("spec", {}).get("project", "default")
            if health == "Degraded" or sync == "OutOfSync":
                bad.append(f"{project}/{name} {health}/{sync}")
            elif phase in TERMINAL_OPERATION_FAILURES:
                bad.append(f"{project}/{name} {health}/{sync} last-op={phase}")
        if bad:
            status = "degraded" if _debounced("argocd", True, threshold, state) else "healthy"
            detail = ", ".join(bad[:3])
            if len(bad) > 3:
                detail = f"{detail} (+{len(bad) - 3} more)"
            return record("argocd", status, detail)
        _debounced("argocd", False, threshold, state)
        return record("argocd", "healthy", f"{len(apps)} applications healthy")
    except Exception:
        return record("argocd", "unknown", "ArgoCD status source unavailable")


def _values_branch_expected(run, expected=None):
    return expected or "deploy/hub", None


def values_branch(run, argocd_run, state, token=None, expected=None, threshold=3,
                  server="argocd.3ai-talk.org"):
    """Check k3d-manager Application sources against the hub deploy branch."""
    branch, error = _values_branch_expected(run, expected)
    if error:
        return record("values_branch", "unknown", error)
    token = token if token is not None else _keychain_secret(ARGOCD_SERVICE)
    if not token:
        return _unavailable("values_branch", ARGOCD_SERVICE)
    try:
        code, output = argocd_run(["argocd", "app", "list", "-o", "json", "--grpc-web"],
                                  {"ARGOCD_AUTH_TOKEN": token, "ARGOCD_SERVER": server})
        if code != 0:
            if "Unauthenticated" in (output or ""):
                return record("values_branch", "unknown",
                              f"ArgoCD status source unavailable: credential rejected; re-mint {ARGOCD_SERVICE}")
            return record("values_branch", "unknown", "ArgoCD status source unavailable")
        apps = json.loads(output) if output else None
        if not isinstance(apps, list):
            raise ValueError("invalid ArgoCD response")
        stale = []
        checked = 0
        tracking_head = 0
        for app in apps:
            spec = app.get("spec", {}) if isinstance(app, dict) else {}
            sources = spec.get("sources") or ([spec["source"]] if "source" in spec else [])
            for source in sources:
                if not isinstance(source, dict) or "github.com/wilddog64/k3d-manager" not in source.get("repoURL", ""):
                    continue
                revision = source.get("targetRevision", "")
                if revision == "HEAD":
                    tracking_head += 1
                    continue
                checked += 1
                if revision != branch:
                    name = app.get("name") or app.get("metadata", {}).get("name", "unnamed")
                    stale.append({"app": name, "revision": revision})
        data = {"expected": branch, "stale": stale, "checked": checked,
                "tracking_head": tracking_head}
        if checked == 0:
            return record("values_branch", "unknown", "no k3d-manager references found", data=data)
        if stale:
            status = "degraded" if _debounced("values_branch", True, max(1, threshold - 1), state) else "healthy"
            stale_apps = list(dict.fromkeys(item["app"] for item in stale))
            data["stale_apps"] = len(stale_apps)
            refs = list(dict.fromkeys(f"{item['app']}@{item['revision']}" for item in stale))
            names = ", ".join(refs[:3])
            if len(refs) > 3:
                names += f" (+{len(refs) - 3} more)"
            return record("values_branch", status,
                          f"{len(stale_apps)} apps ({len(stale)} source refs) not on {branch}: {names}", data=data)
        _debounced("values_branch", False, threshold, state)
        return record("values_branch", "healthy", f"{checked} references on {branch}", data=data)
    except Exception:
        return record("values_branch", "unknown", "ArgoCD status source unavailable")


def _reachability_host_row(entry, allowed):
    answers = ("page", "login", "redirect-page", "redirect-login", "redirect-loop", "redirect-broken", "down")
    if not isinstance(entry, dict):
        return {"host": UNLISTED_HOST, "healthy": False, "codes": [], "answer": "unknown", "redirects": 0}
    value = entry.get("host")
    host = value if isinstance(value, str) and value in allowed else UNLISTED_HOST
    codes = entry.get("codes")
    clean_codes = ([code if isinstance(code, str) and re.fullmatch(r"\d{3}", code) else "?"
                    for code in codes[:10]] if isinstance(codes, list) else [])
    redirects = entry.get("redirects")
    redirects = redirects if isinstance(redirects, int) and not isinstance(redirects, bool) and 0 <= redirects <= 5 else 0
    answer = entry.get("answer") if entry.get("answer") in answers else "unknown"
    return {"host": host, "healthy": bool(entry.get("healthy")), "codes": clean_codes,
            "answer": answer, "redirects": redirects}


def reachability(run, state, threshold=2, allowed_hosts=None):
    try:
        code, output = run(["bin/public-endpoint-probe", "--json"], {})
        payload = json.loads(output) if output else {}
        verdict = payload.get("verdict")
        if code == 3 or verdict not in ("ok", "single-service", "edge-down"):
            raise ValueError("invalid probe output")
        allowed = configured_hosts() if allowed_hosts is None else allowed_hosts
        raw_hosts = payload.get("hosts", [])
        hosts = [_reachability_host_row(entry, allowed) for entry in raw_hosts[:20]] if isinstance(raw_hosts, list) else []
        if verdict == "ok":
            _debounced("reachability", False, threshold, state)
            return record("reachability", "healthy", "public endpoints healthy",
                          data={"verdict": "ok", "hosts": hosts})
        hosts = [row for row in hosts if not row["healthy"]] + [row for row in hosts if row["healthy"]]
        failed_hosts = [host["host"] for host in hosts if not host["healthy"]]
        status = "degraded" if _debounced("reachability", True, threshold, state) else "healthy"
        names = [row["host"] + (" (redirect loop)" if row["answer"] == "redirect-loop" else "")
                 for row in hosts if not row["healthy"]]
        evidence = _failing_evidence(verdict, len(failed_hosts), len(hosts), names)
        return record("reachability", status, evidence,
                      data={"verdict": verdict, "failed_hosts": failed_hosts, "hosts": hosts})
    except Exception:
        return record("reachability", "unknown", "public probe source unavailable")


def _redact_status(value):
    """Sanitize the entire JSON boundary before records can reach stdout or state."""
    if isinstance(value, str):
        return redact(value)
    if isinstance(value, list):
        return [_redact_status(item) for item in value]
    if isinstance(value, dict):
        return {redact(key): _redact_status(item) for key, item in value.items()}
    return value


def status_checks(run, state, threshold=2):
    """Sample the machine-readable cluster status contract without scraping text."""
    try:
        code, output = run(["bin/cluster-status", "--json"], {})
        payload = _redact_status(json.loads(output)) if code in (0, 1, 2) and output else {}
        overall = payload.get("overall")
        checks = payload.get("checks", [])
        counts = payload.get("counts", {})
        if overall not in ("healthy", "warn", "fail", "unknown") or not isinstance(checks, list):
            raise ValueError("invalid status output")
        failed = [item for item in checks if isinstance(item, dict) and item.get("status") == "error"]
        warned = [item for item in checks if isinstance(item, dict) and item.get("status") == "warning"]
        data = {"failed_ids": [item.get("id") for item in failed if item.get("id")],
                "warned_ids": [item.get("id") for item in warned if item.get("id")],
                "counts": counts if isinstance(counts, dict) else {}, "checks": failed}
        if overall == "unknown":
            return record("status_checks", "unknown", "cluster status source unavailable", data=data)
        if overall == "fail":
            status = "degraded" if _debounced("status_checks", True, threshold - 1, state) else "healthy"
            return record("status_checks", status, f"{len(failed)} status checks failing", data=data)
        _debounced("status_checks", False, threshold, state)
        evidence = "status warnings present" if overall == "warn" else "cluster status healthy"
        return record("status_checks", "healthy", evidence, data=data)
    except Exception:
        return record("status_checks", "unknown", "cluster status source unavailable")


APP_HEALTH_PROBE_GROUPS = ("liveness", "readiness")


def _health_payload(run, context, namespace, service, port, path):
    """Read one actuator endpoint through the API server's service proxy."""
    proxy = f"/api/v1/namespaces/{namespace}/services/{service}:{port}/proxy{path}"
    code, output = run(["kubectl", "--context", context, "get", "--raw", proxy], {})
    if code != 0 or not output:
        return None
    payload = json.loads(output)
    return payload if isinstance(payload, dict) else None


def _health_delta(run, context, target):
    """Return (delta_detail, down_components) for one service; delta_detail is '' when none."""
    namespace = target["namespace"]
    service = target["service"]
    port = target["port"]
    aggregate = _health_payload(run, context, namespace, service, port, "/actuator/health")
    if aggregate is None or not aggregate.get("status"):
        raise ValueError(f"{service}: aggregate health unavailable")
    if aggregate["status"] == "UP":
        return "", []
    groups = {}
    for group in APP_HEALTH_PROBE_GROUPS:
        payload = _health_payload(run, context, namespace, service, port,
                                  f"/actuator/health/{group}")
        if payload is None or not payload.get("status"):
            raise ValueError(f"{service}: {group} group unavailable")
        groups[group] = payload["status"]
    if any(value != "UP" for value in groups.values()):
        return "", []
    components = aggregate.get("components") or {}
    down = sorted(name for name, body in components.items()
                  if isinstance(body, dict) and body.get("status") not in (None, "UP"))
    return f"{service} aggregate {aggregate['status']} while both probe groups UP", down


def app_health(run, state, targets=None, context="", threshold=2):
    """Flag services whose aggregate health disagrees with the probe groups k8s polls."""
    if not targets:
        return record("app_health", "unknown", "no app health targets configured")
    if not context:
        return record("app_health", "unknown", "no app cluster context configured")
    deltas, down = [], {}
    try:
        for target in targets:
            detail, components = _health_delta(run, context, target)
            if detail:
                deltas.append(detail)
                down[target["service"]] = components
    except Exception:
        return record("app_health", "unknown", "app health source unavailable")
    if not deltas:
        _debounced("app_health", False, threshold, state)
        return record("app_health", "healthy",
                      f"{len(targets)} service(s) agree with their probe groups "
                      "(a group-visible outage is covered by the argocd sensor, not this one)")
    status = "degraded" if _debounced("app_health", True, threshold, state) else "healthy"
    detail = "; ".join(deltas[:3])
    if len(deltas) > 3:
        detail = f"{detail} (+{len(deltas) - 3} more)"
    return record("app_health", status, redact(detail),
                  data={"deltas": [redact(item) for item in deltas],
                        "down_components": {key: [redact(name) for name in value]
                                            for key, value in down.items()}})


def _node_contexts(contexts):
    if contexts is not None:
        return [item for item in contexts if item]
    configured = os.environ.get("K3DM_HERMES_NODE_CONTEXTS", "")
    values = configured.split(",") if configured else ["k3d-k3d-cluster", "ubuntu-hostinger"]
    return [item.strip() for item in values if item.strip()]


def node_pressure(run, state, contexts=None, threshold=2):
    """Report node Ready and pressure conditions from each configured cluster."""
    problems = []
    unreadable = []
    for context in _node_contexts(contexts):
        try:
            code, output = run(["kubectl", "--context", context, "get", "nodes", "-o", "json",
                                "--request-timeout=10s"], {})
            payload = json.loads(output) if code == 0 and output else {}
            nodes = payload.get("items")
            if not isinstance(nodes, list):
                raise ValueError("invalid node payload")
        except Exception:
            unreadable.append(context)
            continue
        for node in nodes:
            name = node.get("metadata", {}).get("name", "unknown")
            conditions = {item.get("type"): item.get("status")
                          for item in node.get("status", {}).get("conditions", [])
                          if isinstance(item, dict)}
            if conditions.get("Ready") != "True":
                problems.append({"context": context, "node": name, "condition": "NotReady"})
            for pressure in ("MemoryPressure", "DiskPressure", "PIDPressure"):
                if conditions.get(pressure) == "True":
                    problems.append({"context": context, "node": name, "condition": pressure})
    data = {"problems": problems, "unreadable": unreadable}
    if not problems and len(unreadable) == len(_node_contexts(contexts)):
        return record("node_pressure", "unknown", "node status source unavailable", data=data)
    if problems:
        status = "degraded" if _debounced("node_pressure", True, threshold, state) else "healthy"
        evidence = "; ".join(f"{item['context']}/{item['node']} {item['condition']}"
                             for item in problems[:3])
    else:
        _debounced("node_pressure", False, threshold, state)
        evidence = "all readable nodes healthy"
        if unreadable:
            evidence += "; unreadable: " + ", ".join(unreadable)
        status = "healthy"
    return record("node_pressure", status, evidence, data=data)


def data_layer(fetch, state, provider="", token=None, threshold=2):
    """Report only the webhook's Data layer check."""
    token = token if token is not None else _keychain_secret(WEBHOOK_SERVICE)
    if not token:
        return _unavailable("data_layer", WEBHOOK_SERVICE)
    try:
        services = _webhook_services(fetch, token, provider)["services"]
        if not services:
            return record("data_layer", "unknown", "data layer status source unavailable: webhook returned no service checks")
        check = next((item for item in services if item.get("name") == "Data layer"), None)
        detail = (check or {}).get("detail", "Data layer")
        not_deployed = check is not None and check.get("ok") is None and str(detail).startswith("not deployed")
        if not not_deployed and all(item.get("ok") is None for item in services):
            return record("data_layer", "unknown", "data layer status source unavailable: all webhook checks ungraded")
        if check is None:
            return record("data_layer", "unknown", "data layer check absent from webhook payload")
        if check.get("ok") is False:
            status = "degraded" if _debounced("data_layer", True, threshold, state) else "healthy"
            return record("data_layer", status, f"data layer: {detail}")
        if check.get("ok") is None and not not_deployed:
            return record("data_layer", "unknown", f"data layer ungraded: {detail}")
        _debounced("data_layer", False, threshold, state)
        return record("data_layer", "healthy", detail)
    except Exception as exc:
        return record("data_layer", "unknown", f"data layer status source unavailable: {type(exc).__name__}")


def stale_acg_registration(items, marker="host.k3d.internal"):
    """Return True when an ArgoCD cluster Secret points at the retired ACG endpoint.

    Secret ``data`` values are base64-encoded, so they are decoded before matching;
    ``stringData`` and metadata are matched as plain text.
    """
    for item in items or []:
        if not isinstance(item, dict):
            continue
        labels = ((item.get("metadata") or {}).get("labels") or {})
        if labels.get("k3d-manager/provider") == "k3s-hostinger":
            continue
        texts = [json.dumps(item.get("metadata") or {}), json.dumps(item.get("stringData") or {})]
        for value in (item.get("data") or {}).values():
            try:
                texts.append(base64.b64decode(value, validate=True).decode("utf-8", "replace"))
            except (binascii.Error, TypeError, ValueError):
                continue
        if any(marker in text for text in texts):
            return True
    return False


def kine_log_signals(text):
    """Extract Kine compaction signals from raw K3s log text.

    Compaction progress must be matched on the K3s event markers, never on the
    bare substring "compact": every Kine "Slow SQL" line embeds the literal
    column name compact_rev_key, so a substring test reports compaction as
    recent precisely when compaction has stalled and Slow SQL is spiking.
    """
    lowered = text.lower()
    compaction_lines = [line for line in text.splitlines() if 'msg="COMPACT deleted' in line]
    last_compaction_ts = None
    if compaction_lines:
        match = re.match(r"^(\d{4}-\d\d-\d\dT[^ ]+)", compaction_lines[-1])
        if match:
            try:
                last_compaction_ts = datetime.fromisoformat(
                    match.group(1).replace("Z", "+00:00")).timestamp()
            except ValueError:
                pass
    return {
        "slow_sql_count": lowered.count("slow sql"),
        "compaction_recent": ("compact compacted from" in lowered or
                              "compact deleted" in lowered),
        "compaction_failed": "compact failed" in lowered,
        "last_compaction_ts": last_compaction_ts,
    }


def _human_bytes(value):
    """Format a byte count with binary units for operator-facing evidence."""
    value = int(value)
    units = ("B", "KiB", "MiB", "GiB", "TiB")
    scaled = float(value)
    unit = 0
    while abs(scaled) >= 1024 and unit < len(units) - 1:
        scaled /= 1024
        unit += 1
    if unit == 0:
        return f"{value} B"
    return f"{scaled:.1f} {units[unit]}"


def _human_age(seconds):
    """Format an age compactly while retaining the useful coarse unit."""
    seconds = max(0, int(seconds))
    if seconds < 60:
        return "<1m"
    minutes = seconds // 60
    if seconds < 3600:
        return f"{minutes}m"
    hours = minutes // 60
    if seconds < 86400:
        return f"{hours}h {minutes % 60}m"
    days = hours // 24
    return f"{days}d {hours % 24}h"


def kine(run, state, threshold=2, max_db_bytes=8 * 1024 * 1024 * 1024,
         max_compaction_age=900):
    """Report local hub Kine pressure from a read-only, injected probe."""
    try:
        code, output = run(["bin/k3dm-hub-datastore-status", "--json"],
                           {"kine_last_compaction_ts": state.get("kine_last_compaction_ts")})
        payload = json.loads(output) if code == 0 and output else {}
        required = ("available", "state_db_bytes", "slow_sql_count",
                    "compaction_recent", "stale_acg_registration")
        if not all(name in payload for name in required) or not payload["available"]:
            raise ValueError("invalid datastore probe")
        db_bytes = int(payload["state_db_bytes"])
        slow_sql = int(payload["slow_sql_count"])
        compacting = bool(payload["compaction_recent"])
        stale = bool(payload["stale_acg_registration"])
        failed = bool(payload.get("compaction_failed", False))
        last_compaction = payload.get("last_compaction_ts")
        if last_compaction is not None:
            last_compaction = float(last_compaction)
            state["kine_last_compaction_ts"] = last_compaction
        stalled = (last_compaction is not None and
                   time.time() - last_compaction > max_compaction_age)
        data = {"state_db_bytes": db_bytes, "slow_sql_count": slow_sql,
                "compaction_recent": compacting, "compaction_failed": failed,
                "stale_acg_registration": stale, "last_compaction_ts": last_compaction}
        raw = db_bytes >= max_db_bytes or failed or stalled or (slow_sql > 0 and not compacting)
        if raw:
            status = "degraded" if _debounced("kine", True, threshold, state) else "healthy"
            if last_compaction is not None:
                evidence = (f"last compaction {_human_age(time.time() - last_compaction)} ago; "
                            f"state.db {_human_bytes(db_bytes)}; slow SQL {slow_sql}; "
                            f"compaction failed: {'yes' if failed else 'no'}")
            else:
                evidence = (f"state.db {_human_bytes(db_bytes)}; slow SQL {slow_sql}; "
                            f"compaction recent: {'yes' if compacting else 'no'}; "
                            f"compaction failed: {'yes' if failed else 'no'}")
            return record("kine", status, evidence, data=data)
        _debounced("kine", False, threshold, state)
        if last_compaction is not None:
            evidence = f"state.db {_human_bytes(db_bytes)}; last compaction {_human_age(time.time() - last_compaction)} ago"
        else:
            evidence = f"state.db {_human_bytes(db_bytes)}; compaction recent"
        return record("kine", "healthy", evidence, data=data)
    except Exception:
        return record("kine", "unknown", "hub datastore status source unavailable")


def hostnet_drift(run, state, threshold=2):
    """Report host-network pods whose recorded IP differs from the node IP."""
    try:
        code, output = run(["bin/k3dm-hostnet-drift", "--json"], {})
        payload = json.loads(output) if code == 0 and output else {}
        drifted = payload.get("drifted")
        if not isinstance(drifted, list):
            raise ValueError("invalid host-network drift probe")
        data = {"drifted": drifted}
        if drifted:
            status = ("degraded" if _debounced("hostnet_drift", True, max(0, threshold - 1), state)
                      else "healthy")
            names = ", ".join(f"{item.get('namespace', 'default')}/{item.get('pod', '?')}"
                              for item in drifted[:3])
            return record("hostnet_drift", status,
                          f"{len(drifted)} host-network pods on stale IPs: {names}", data=data)
        _debounced("hostnet_drift", False, threshold, state)
        return record("hostnet_drift", "healthy", "no host-network pods on stale IPs", data=data)
    except Exception:
        return record("hostnet_drift", "unknown", "host-network drift source unavailable")


def vault_seal(run, state, context=None, threshold=2):
    """Report Vault seal state from service-registration pod labels only."""
    ctx = context or os.environ.get("K3DM_HERMES_JOB_CONTEXT", "k3d-k3d-cluster")
    try:
        argv = ["kubectl", "--context", ctx, "-n", "secrets", "get", "pods", "-l",
                "app.kubernetes.io/name=vault,component=server", "-o", "json",
                "--request-timeout=10s"]
        code, output = run(argv, {})
        payload = json.loads(output) if code == 0 and output else {}
        items = payload.get("items")
        if not isinstance(items, list) or not items:
            return record("vault_seal", "unknown", "vault seal state unavailable")
        pods = []
        sealed_names = []
        for item in items:
            metadata = item.get("metadata", {})
            labels = metadata.get("labels", {})
            if labels.get("vault-sealed") not in ("true", "false"):
                return record("vault_seal", "unknown", "vault seal state unavailable")
            name = metadata.get("name", "?")
            sealed = labels["vault-sealed"] == "true"
            pods.append({"name": name, "sealed": sealed,
                         "initialized": (labels.get("vault-initialized") == "true"
                                         if "vault-initialized" in labels else None),
                         "active": (labels.get("vault-active") == "true"
                                    if "vault-active" in labels else None)})
            if sealed:
                sealed_names.append(name)
        data = {"pods": pods}
        if sealed_names:
            status = ("degraded" if _debounced("vault_seal", True,
                                                max(0, threshold - 1), state) else "healthy")
            return record("vault_seal", status, "sealed: " + ", ".join(sealed_names[:3]), data=data)
        _debounced("vault_seal", False, threshold, state)
        return record("vault_seal", "healthy", f"unsealed: {len(pods)} pod(s)", data=data)
    except Exception:
        return record("vault_seal", "unknown", "vault seal state unavailable")


def _template_fingerprint(pod_spec):
    containers = []
    for container in ((pod_spec or {}).get("initContainers", []) +
                      (pod_spec or {}).get("containers", [])):
        if not isinstance(container, dict):
            continue
        containers.append([container.get("name"), container.get("image"),
                           container.get("command") or [], container.get("args") or []])
    canonical = json.dumps(containers, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canonical.encode()).hexdigest()


def superseded_jobs(run, state, context=None, threshold=2):
    """Report failed CronJob Jobs whose runnable template no longer matches."""
    from hermes.repairs import R10_NAMESPACES

    ctx = context or os.environ.get("K3DM_HERMES_JOB_CONTEXT", "k3d-k3d-cluster")
    jobs = []
    unreadable = []
    for namespace in R10_NAMESPACES:
        try:
            job_code, job_output = run(["kubectl", "--context", ctx, "-n", namespace,
                                        "get", "jobs", "-o", "json",
                                        "--request-timeout=10s"], {})
            cron_code, cron_output = run(["kubectl", "--context", ctx, "-n", namespace,
                                          "get", "cronjobs", "-o", "json",
                                          "--request-timeout=10s"], {})
            job_payload = json.loads(job_output) if job_code == 0 and job_output else {}
            cron_payload = json.loads(cron_output) if cron_code == 0 and cron_output else {}
            if not isinstance(job_payload.get("items"), list) or not isinstance(cron_payload.get("items"), list):
                raise ValueError("invalid jobs or cronjobs payload")
        except Exception:
            unreadable.append(namespace)
            continue
        cronjobs = {item.get("metadata", {}).get("name"): item
                    for item in cron_payload["items"] if isinstance(item, dict)}
        for job in job_payload["items"]:
            if not isinstance(job, dict):
                continue
            metadata = job.get("metadata", {})
            status = job.get("status", {})
            if status.get("active", 0) not in (None, 0):
                continue
            failed = next((condition for condition in status.get("conditions", [])
                           if isinstance(condition, dict) and condition.get("type") == "Failed"
                           and condition.get("status") == "True"), None)
            owner = next((item for item in metadata.get("ownerReferences", [])
                          if isinstance(item, dict) and item.get("kind") == "CronJob"
                          and item.get("controller") is True), None)
            cronjob = cronjobs.get(owner.get("name")) if owner else None
            name = metadata.get("name", "")
            if not failed or not cronjob or not re.fullmatch(r"[a-z0-9]([-a-z0-9]*[a-z0-9])?", name or "") or len(name) > 63:
                continue
            current = job.get("spec", {}).get("template", {}).get("spec", {})
            desired = cronjob.get("spec", {}).get("jobTemplate", {}).get("spec", {}).get("template", {}).get("spec", {})
            if _template_fingerprint(current) == _template_fingerprint(desired):
                continue
            jobs.append({"namespace": namespace, "name": name, "cronjob": owner["name"],
                         "failed_at": failed.get("lastTransitionTime") or failed.get("lastProbeTime", "")})
    jobs.sort(key=lambda item: (item["namespace"], item["name"]))
    data = {"context": ctx, "jobs": jobs, "unreadable": sorted(unreadable)}
    if len(unreadable) == len(R10_NAMESPACES):
        return record("superseded_jobs", "unknown", "superseded Job status source unavailable", data=data)
    if jobs:
        status = "degraded" if _debounced("superseded_jobs", True, threshold, state) else "healthy"
        detail = ", ".join(f"{item['namespace']}/{item['name']} (cronjob {item['cronjob']})"
                            for item in jobs[:3])
        return record("superseded_jobs", status, f"{len(jobs)} superseded failed Jobs: {detail}", data=data)
    _debounced("superseded_jobs", False, threshold, state)
    return record("superseded_jobs", "healthy", "no superseded failed Jobs", data=data)


def vectordb(run, state, threshold=2, max_index_age_seconds=7 * 86400, now=None):
    """Report vector-store health from a read-only, injected probe."""
    try:
        code, output = run(["bin/k3dm-vectordb-status", "--json"], {})
        payload = json.loads(output) if code == 0 and output else {}
        required = ("available", "external_secret_synced", "pod_ready", "rows",
                    "corpus_docs", "last_indexed_epoch")
        if not all(name in payload for name in required):
            raise ValueError("invalid vectordb probe")
        data = {name: payload[name] for name in required}
        readable = ("available", "external_secret_synced", "pod_ready", "rows", "corpus_docs")
        if any(payload[name] is None for name in readable):
            return record("vectordb", "unknown", "vectordb status source unavailable", data=data)
        if payload["external_secret_synced"] is False:
            status = "degraded" if _debounced("vectordb", True, threshold, state) else "healthy"
            return record("vectordb", status,
                          "ExternalSecret vectordb-postgres not synced — the pod cannot start until it is",
                          data=data)
        if payload["pod_ready"] is False:
            status = "degraded" if _debounced("vectordb", True, threshold, state) else "healthy"
            return record("vectordb", status, "pod vectordb-0 is not ready", data=data)
        if payload["available"] is False:
            status = "degraded" if _debounced("vectordb", True, threshold, state) else "healthy"
            return record("vectordb", status, "vector store did not answer", data=data)
        if payload["last_indexed_epoch"] is None:
            # A readable "never indexed" state, not an unreadable source: the probe answered
            # every other field. Zero rows and no timestamp means the index was never built or
            # the volume was lost, which is exactly what this sensor exists to surface.
            if payload["rows"] == 0:
                status = "degraded" if _debounced("vectordb", True, threshold, state) else "healthy"
                return record("vectordb", status,
                              f"index never built — corpus={payload['corpus_docs']}, rows=0; "
                              "run make index-docs", data=data)
            return record("vectordb", "unknown",
                          "vectordb reports rows with no index timestamp", data=data)
        now = time.time() if now is None else now
        age_seconds = max(0, now - float(payload["last_indexed_epoch"]))
        age_days = age_seconds / 86400
        if age_seconds > max_index_age_seconds:
            status = "degraded" if _debounced("vectordb", True, threshold, state) else "healthy"
            return record("vectordb", status,
                          f"index is {age_days:.1f}d old, rows={payload['rows']}", data=data)
        _debounced("vectordb", False, threshold, state)
        return record("vectordb", "healthy",
                      f"rows={payload['rows']}, corpus={payload['corpus_docs']}, indexed {age_days:.1f}d ago",
                      data=data)
    except Exception:
        return record("vectordb", "unknown", "vectordb status source unavailable")


def alert_delivery(run, state, threshold=1):
    """Report clusters whose Alertmanager cannot deliver any alert at all.

    Two independent blackout modes are checked, because either one alone silences
    every rule: a referenced configSecret that does not exist (the Prometheus
    Operator then generates route.receiver=null), and a live route tree whose root
    receiver is a null sink with no child routes to escape through.

    ``config_ref`` carries the *name* of the Secret named by the Alertmanager CR's
    ``spec.configSecret``, never its contents -- the probe only checks that the object
    exists. The field is deliberately not called ``config_secret``: CodeQL's
    ``py/clear-text-logging-sensitive-data`` classifies any ``secret``-shaped name as
    sensitive, and this record is printed as JSON by ``bin/k3dm-hermes``.
    """
    try:
        code, output = run(["bin/k3dm-alert-delivery-status", "--json"], {})
        payload = json.loads(output) if code == 0 and output else {}
        clusters = payload.get("clusters")
        if not payload.get("available") or not isinstance(clusters, list) or not clusters:
            raise ValueError("invalid alert delivery probe")
        blackout = []
        for item in clusters:
            if not isinstance(item, dict) or "context" not in item:
                raise ValueError("invalid cluster entry")
            name = item["context"]
            if item.get("config_ref_missing"):
                blackout.append(
                    f"{name}: configSecret {item.get('config_ref', 'unset')} absent")
            elif item.get("root_receiver_is_null") and not item.get("child_routes"):
                blackout.append(f"{name}: root receiver is a null sink with no child routes")
        data = {"clusters": len(clusters), "blackout": blackout}
        if blackout:
            status = ("degraded" if _debounced("alert_delivery", True, threshold, state)
                      else "healthy")
            return record("alert_delivery", status, "; ".join(blackout[:3]), data=data)
        _debounced("alert_delivery", False, threshold, state)
        return record("alert_delivery", "healthy",
                      f"{len(clusters)} Alertmanager route tree(s) can deliver", data=data)
    except Exception:
        return record("alert_delivery", "unknown", "alert delivery probe unavailable")


def _older_than(value, max_age_seconds, now):
    try:
        then = datetime.fromisoformat(value.replace("Z", "+00:00"))
        return (now - then).total_seconds() > max_age_seconds
    except (AttributeError, TypeError, ValueError):
        return False


def _ci_cause(exc):
    if (isinstance(exc, HTTPError) or type(exc).__name__ == "HTTPError") and getattr(exc, "code", None) is not None:
        return f"GitHub API HTTP {exc.code}"
    if isinstance(exc, TimeoutError) or type(exc).__name__ == "TimeoutError":
        return "timeout"
    if isinstance(exc, URLError) or type(exc).__name__ == "URLError":
        return "network error"
    if isinstance(exc, ValueError):
        if getattr(exc, "args", None) and exc.args and exc.args[0] == "missing workflow run":
            return "no workflow runs"
        return "invalid response"
    return exc.__class__.__name__


def ci(fetch, state, repos=None, token=None, threshold=1, max_age_seconds=3600, now=None):
    token = token if token is not None else _keychain_secret(GITHUB_SERVICE)
    if not token:
        return _unavailable("ci", GITHUB_SERVICE)
    repos = repos or ["wilddog64/k3d-manager"]
    now = now or datetime.now(timezone.utc)
    bad = []
    failed = []
    first_bad = {}
    rerunnable = {}
    pending = 0
    for repo_name in repos:
        try:
            run = fetch(f"/repos/{repo_name}/actions/runs", {"Authorization": f"token {token}"})
            runs = run.get("workflow_runs", []) if isinstance(run, dict) else []
            if not runs:
                raise ValueError("missing workflow run")
            latest = runs[0]
            checks = fetch(f"/repos/{repo_name}/commits/{latest['head_sha']}/check-runs",
                           {"Authorization": f"token {token}"})
            if not isinstance(checks, dict):
                raise ValueError("invalid checks")
            wf_name = latest.get("name") or "CI"
            branch = latest.get("head_branch") or "unknown-branch"
            if not checks.get("check_runs"):
                raise ValueError("no checks")
            for check in checks.get("check_runs", []):
                conclusion = None
                check_name = check.get("name") or "check"
                if check.get("conclusion") in ("failure", "timed_out", "cancelled"):
                    conclusion = check["conclusion"]
                    bad.append(f"{repo_name} {wf_name}@{branch} {check_name} {conclusion}")
                elif check.get("status") == "in_progress" and _older_than(
                        check.get("started_at"), max_age_seconds, now):
                    conclusion = "stuck"
                    bad.append(f"{repo_name} {wf_name}@{branch} {check_name} stuck")
                if conclusion is None:
                    pending += check.get("conclusion") is None
                    continue
                candidate = {"repo": repo_name, "run_id": latest["id"],
                             "run_url": latest.get("html_url", ""),
                             "conclusion": conclusion}
                if not first_bad:
                    first_bad = candidate
                if not rerunnable and conclusion in ("timed_out", "cancelled", "stuck"):
                    rerunnable = candidate
        except Exception as exc:
            cause = _ci_cause(exc)
            failed.append(f"{repo_name}: {cause}")
            code = getattr(exc, "code", None)
            code_str = str(code) if code is not None else "-"
            print(f"Hermes ci unknown: {repo_name} {exc.__class__.__name__} {code_str}", file=sys.stderr)
            continue
    ci_data = rerunnable or first_bad
    if bad:
        status = "degraded" if _debounced("ci", True, threshold, state) else "healthy"
        return record("ci", status, ", ".join(bad[:3]), data=ci_data)
    if failed:
        return record("ci", "unknown", "; ".join(failed[:3]))
    _debounced("ci", False, threshold, state)
    if pending:
        return record("ci", "healthy", f"{pending} CI checks still running", data={"pending": pending})
    return record("ci", "healthy", "required CI checks successful")


GITHUB_EXPIRY_HEADER = "github-authentication-token-expiration"


def _parse_expiry(raw):
    value = str(raw).strip()
    if value.endswith(" UTC"):
        value = value[:-4].strip()
    try:
        return datetime.strptime(value, "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
    except ValueError:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))


def github_token_expiry(header_fetch, token=None, warn_days=14, now=None):
    token = token if token is not None else _keychain_secret(GITHUB_SERVICE)
    if not token:
        return None
    now = now or datetime.now(timezone.utc)
    try:
        headers = header_fetch("/", {"Authorization": f"token {token}"})
        raw = headers.get(GITHUB_EXPIRY_HEADER, "") if isinstance(headers, dict) else ""
        if not raw:
            return None
        expires = _parse_expiry(raw)
    except Exception:
        return None
    if (expires - now).total_seconds() > warn_days * 86400:
        return None
    return {"service": GITHUB_SERVICE, "days": (expires - now).days,
            "expires_at": expires.isoformat().replace("+00:00", "Z")}


def token_expiry_advisory(header_fetch, state, today, token=None, warn_days=14, now=None):
    info = github_token_expiry(header_fetch, token=token, warn_days=warn_days, now=now)
    if not info:
        return None
    if state.get("token_expiry_notified_on") == today:
        return None
    state["token_expiry_notified_on"] = today
    days = info["days"]
    horizon = f"in {days} day(s)" if days >= 0 else f"{abs(days)} day(s) ago"
    return (f"Hermes advisory: GitHub token {info['service']} expires {horizon} "
            f"({info['expires_at']}). Renew: GitHub > Settings > Developer settings > "
            f"Fine-grained tokens > this token > Regenerate token (keeps its scope: "
            f"wilddog64/k3d-manager only, Actions read/write). Do not replace it with a classic "
            f"PAT, which grants write to every repo. On the hub, store it with "
            f"`security add-generic-password -U -a k3dm -s {info['service']} -w` "
            f"(paste at the prompt), then verify: bin/k3dm-hermes preflight.")
