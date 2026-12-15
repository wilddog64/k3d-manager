"""Bounded, read-only incident evidence capture for Hermes."""

import datetime as _dt
import json
import math
import os
import re
import stat

SCHEMA_VERSION = 3
MAX_CAPTURES = 3
FOLLOWUP_SECONDS = 900
COOLDOWN_SECONDS = 3600
PRUNE_INTERVAL_SECONDS = 86400
KEEP_CAPTURES = 20
KEEP_DAYS = 14
LOG_SCAN_BYTES = 65536
MAX_BUNDLE_BYTES = 32768
CAPTURE_RE = re.compile(r"cap-(\d{8}T\d{6}Z)(?:-(\d{1,2}))?")
FAILING_VERDICTS = ("single-service", "edge-down")
UNLISTED = "<unlisted>"
HOST_RE = re.compile(r"[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?")
UTC_RE = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ")
LOG_RULES = (
    ("connection_refused", ("connection refused",)),
    ("origin_unreachable", ("unable to reach the origin service",)),
    ("timed_out", ("timed out", "context deadline exceeded")),
    ("reset_or_broken_pipe", ("connection reset by peer", "broken pipe")),
    ("name_not_resolved", ("could not resolve hostname",)),
    ("address_in_use", ("address already in use",)),
    ("auth_or_hostkey", ("permission denied", "host key verification failed")),
    ("forward_open_failed", ("open failed",)),
    ("tunnel_registered", ("registered tunnel connection",)),
)
LOG_CATEGORIES = tuple(x[0] for x in LOG_RULES)
RESULTS = ("ok", "unavailable", "timeout", "error")


def enabled(environ):
    return environ.get("K3DM_HERMES_INCIDENT_CAPTURE_ENABLED") != "0"


def _utc(value):
    if not isinstance(value, str) or not UTC_RE.fullmatch(value):
        return False
    try:
        _dt.datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ")
        return True
    except ValueError:
        return False


def _host(value, allowed):
    if isinstance(value, str) and HOST_RE.fullmatch(value) and value in allowed:
        return value
    return UNLISTED


def _integer(value, low, high):
    return isinstance(value, int) and not isinstance(value, bool) and low <= value <= high


def _schema(name, data, allowed):
    if not isinstance(data, dict):
        return {}
    out = {}
    if name == "reachability":
        if data.get("verdict") in ("ok", "single-service", "edge-down"):
            out["verdict"] = data["verdict"]
        if _utc(data.get("sampled_at")):
            out["sampled_at"] = data["sampled_at"]
        hosts = data.get("hosts")
        if isinstance(hosts, list):
            clean = []
            for item in hosts[:20]:
                if not isinstance(item, dict):
                    continue
                host = _host(item.get("host"), allowed)
                row = {"host": host}
                if isinstance(item.get("healthy"), bool):
                    row["healthy"] = item["healthy"]
                if item.get("answer") in ("page", "login", "redirect-page", "redirect-login", "redirect-loop", "redirect-broken", "down"):
                    row["answer"] = item["answer"]
                if _integer(item.get("redirects"), 0, 5):
                    row["redirects"] = item["redirects"]
                codes = item.get("codes")
                if isinstance(codes, list):
                    row["codes"] = [c if isinstance(c, str) and re.fullmatch(r"\d{3}", c) else "?" for c in codes[:10]]
                clean.append(row)
            if clean:
                out["hosts"] = clean
        failed = data.get("failed_hosts")
        if isinstance(failed, list):
            out["failed_hosts"] = [_host(x, allowed) for x in failed[:20]]
    elif name == "tunnel_launchd":
        if data.get("launchd_status") in ("loaded", "not_loaded"):
            out["launchd_status"] = data["launchd_status"]
        if data.get("state") in ("running", "not running", "waiting", "exited", "other", None):
            out["state"] = data["state"]
        if data.get("pid") is None or _integer(data.get("pid"), 0, 2**31 - 1):
            if "pid" in data: out["pid"] = data["pid"]
        if data.get("last_exit_code") is None or _integer(data.get("last_exit_code"), -1000, 1000):
            if "last_exit_code" in data: out["last_exit_code"] = data["last_exit_code"]
    elif name == "tunnel_ready":
        if data.get("connector_status") in ("ready", "zero"): out["connector_status"] = data["connector_status"]
        if _integer(data.get("ready_payload_status"), 0, 999): out["ready_payload_status"] = data["ready_payload_status"]
        if _integer(data.get("ready_connections"), 0, 100000): out["ready_connections"] = data["ready_connections"]
    elif name in ("app_api", "app_workloads"):
        if data.get("exit_status") is None or _integer(data.get("exit_status"), -255, 255):
            if "exit_status" in data: out["exit_status"] = data["exit_status"]
        if data.get("transport_result") in ("answered", "not_configured", "refused", "timed_out",
                                                "not_resolved", "unauthorised", "server_error", "other"):
            out["transport_result"] = data["transport_result"]
        for key in ("total", "not_ready"):
            if _integer(data.get(key), 0, 100000): out[key] = data[key]
    elif name == "local_origins":
        hosts = data.get("hosts")
        if isinstance(hosts, list):
            clean = []
            for item in hosts[:20]:
                if not isinstance(item, dict): continue
                row = {"host": _host(item.get("host"), allowed)}
                code = item.get("code")
                row["code"] = code if isinstance(code, str) and re.fullmatch(r"\d{3}", code) else "?"
                if item.get("exit_status") is None or _integer(item.get("exit_status"), -255, 255):
                    if "exit_status" in item: row["exit_status"] = item["exit_status"]
                if item.get("transport_result") in ("answered", "refused", "timed_out", "other"):
                    row["transport_result"] = item["transport_result"]
                clean.append(row)
            if clean: out["hosts"] = clean
    elif name in ("tunnel_log", "ssh_tunnel_log", "ssh_tunnel_vault_log"):
        for key, lo, hi in (("size_bytes", 0, 2**63 - 1), ("scanned_bytes", 0, LOG_SCAN_BYTES)):
            if _integer(data.get(key), lo, hi): out[key] = data[key]
        if _utc(data.get("mtime_utc")): out["mtime_utc"] = data["mtime_utc"]
        matches = data.get("matches")
        if isinstance(matches, dict) and set(matches) == set(LOG_CATEGORIES) and all(_integer(v, 0, 2**31 - 1) for v in matches.values()):
            out["matches"] = {k: matches[k] for k in LOG_CATEGORIES}
    return out


def collect(sources, now, allowed_hosts):
    results = []
    allowed = set(allowed_hosts or ())
    for name, fn in sources:
        observed = _iso(now)
        try:
            value = fn()
        except Exception as exc:
            kind = type(exc).__name__
            safe = kind if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,63}", kind) else "Exception"
            result = "timeout" if kind in ("TimeoutExpired", "TimeoutError") else "error"
            if result == "timeout":
                safe = None
            results.append(dict(name=name, collection_result=result, observed_at=observed,
                                data={}, error_class=safe))
            continue
        if value is None:
            result, data, safe = "unavailable", {}, None
        else:
            data = _schema(name, value, allowed)
            result, safe = ("ok", None) if data else ("error", "InvalidData")
        results.append(dict(name=name, collection_result=result, observed_at=observed,
                            data=data if result == "ok" else {}, error_class="InvalidData" if result == "error" else None))
    return results


def _iso(value):
    return _dt.datetime.fromtimestamp(float(value), _dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def log_facts(path):
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    try:
        fd = os.open(path, flags)
    except OSError:
        return None
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
            return None
        scan = min(st.st_size, LOG_SCAN_BYTES)
        os.lseek(fd, max(st.st_size - scan, 0), os.SEEK_SET)
        raw = os.read(fd, LOG_SCAN_BYTES)
        data = raw.decode("utf-8", errors="replace").lower()
        lines = data.splitlines()
        matches = {category: sum(any(phrase in line for phrase in phrases) for line in lines)
                   for category, phrases in LOG_RULES}
        return {"size_bytes": st.st_size, "mtime_utc": _iso(st.st_mtime), "scanned_bytes": len(raw), "matches": matches}
    except OSError:
        return None
    finally:
        os.close(fd)


def build_bundle(capture_id, incident_id, number, trigger, results, now):
    valid_trigger = isinstance(trigger, dict) and trigger.get("sensor") in ("reachability", "manual") and trigger.get("status") in ("healthy", "degraded", "unknown") and trigger.get("verdict") in ("ok", *FAILING_VERDICTS, None)
    trig = {k: trigger[k] for k in ("sensor", "status", "verdict")} if valid_trigger else {"sensor": "manual", "status": "unknown", "verdict": None}
    source_rows = []
    counts = {x: 0 for x in RESULTS}
    for row in results:
        if not isinstance(row, dict) or row.get("collection_result") not in RESULTS: continue
        name = row.get("name") if row.get("name") in ("reachability", "tunnel_launchd", "tunnel_ready", "tunnel_log", "ssh_tunnel_log", "ssh_tunnel_vault_log", "local_origins", "app_api", "app_workloads") else "unknown"
        result = row["collection_result"]; counts[result] += 1
        source_rows.append({"name": name, "collection_result": result, "observed_at": row.get("observed_at") if _utc(row.get("observed_at")) else _iso(now),
                            "data": row.get("data", {}) if result == "ok" and isinstance(row.get("data"), dict) else {},
                            "error_class": row.get("error_class") if result == "error" and isinstance(row.get("error_class"), str) and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,63}", row["error_class"]) else ("InvalidData" if result == "error" else None)})
    counts["total"] = len(source_rows)
    try:
        from hermes import incident_classify
        classified_scope = incident_classify.scope({"schema_version": SCHEMA_VERSION, "sources": source_rows})
        findings = incident_classify.classify({"schema_version": SCHEMA_VERSION, "sources": source_rows})
    except Exception:
        classified_scope, findings = "unknown", []
    return {"schema_version": SCHEMA_VERSION, "capture_id": capture_id, "incident_id": incident_id,
            "capture_number": number if _integer(number, 1, MAX_CAPTURES) else 1, "captured_at": _iso(now), "trigger": trig, "sources": source_rows, "summary": counts,
            "scope": classified_scope, "findings": findings}


def render_report(bundle):
    trig = bundle["trigger"]
    lines = ["# Incident evidence capture", f"Incident: {bundle['incident_id']}", f"Capture: {bundle['capture_number']}",
             f"Trigger: {trig['sensor']} / {trig['status']} / {trig['verdict']}"]
    for row in bundle["sources"]:
        suffix = f" ({row['error_class']})" if row["error_class"] else ""
        lines.append(f"- {row['name']}: {row['collection_result']}{suffix}")
        for host in row.get("data", {}).get("hosts", []):
            if host.get("healthy") is False:
                suffix = " (redirect loop)" if host.get("answer") == "redirect-loop" else ""
                lines.append(f"  - {host['host']}{suffix}: {', '.join(host.get('codes', []))}")
    lines.extend(["", "## Likely causes", f"Scope: {bundle.get('scope', 'unknown')}"])
    for finding in bundle.get("findings", []):
        line = f"- {finding.get('cause', 'unknown')}: {finding.get('verdict', 'insufficient_evidence')}"
        missing = finding.get("missing", [])
        if missing: line += f" (not checked: {', '.join(missing)})"
        lines.append(line)
    return "\n".join(lines) + "\n"


def _root(root, writing=False):
    if writing: os.makedirs(root, mode=0o700, exist_ok=True)
    root_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    try: fd = os.open(root, root_flags)
    except FileNotFoundError:
        if not writing: return None
        raise
    st = os.fstat(fd)
    if st.st_uid != os.getuid() or st.st_mode & 0o077:
        os.close(fd); raise ValueError("unsafe capture root")
    return fd


def _capture_name(ts):
    return _dt.datetime.fromtimestamp(float(ts), _dt.timezone.utc).strftime("cap-%Y%m%dT%H%M%SZ")


def capture_once(root, now, trigger, sources, allowed_hosts, incident_id=None, number=1, notes=None):
    rootfd = _root(root, True); capfd = None; name = None; created = False
    try:
        base = _capture_name(now)
        for n in range(1, 100):
            name = base if n == 1 else f"{base}-{n}"
            try:
                os.mkdir(name, 0o700, dir_fd=rootfd)
                created = True
                break
            except FileExistsError:
                continue
        else: raise ValueError("capture name exhausted")
        capfd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=rootfd)
        incident_id = name if number == 1 else (incident_id if isinstance(incident_id, str) and CAPTURE_RE.fullmatch(incident_id) else name)
        results = collect(sources, now, allowed_hosts)
        bundle = build_bundle(name, incident_id, number, trigger, results, now)
        encoded = json.dumps(bundle, sort_keys=True, ensure_ascii=True).encode()
        if len(encoded) > MAX_BUNDLE_BYTES: raise ValueError("bundle too large")
        for filename, content in (("bundle.json", encoded), ("report.md", render_report(bundle).encode())):
            fd = os.open(filename, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=capfd)
            try:
                with os.fdopen(fd, "wb", closefd=False) as stream: stream.write(content)
            finally: os.close(fd)
    except Exception:
        if capfd is not None:
            for filename in ("bundle.json", "report.md"):
                try: os.unlink(filename, dir_fd=capfd)
                except OSError: pass
            os.close(capfd); capfd = None
        if created:
            try: os.rmdir(name, dir_fd=rootfd)
            except OSError: pass
        raise
    finally:
        if capfd is not None: os.close(capfd)
        os.close(rootfd)
    try:
        prune(root, now)
    except Exception as exc:
        if notes is not None:
            notes["prune_warning"] = type(exc).__name__
    return name


def _parse_name(name):
    match = CAPTURE_RE.fullmatch(name)
    if not match: return None
    try: stamp = _dt.datetime.strptime(match.group(1), "%Y%m%dT%H%M%SZ").replace(tzinfo=_dt.timezone.utc).timestamp()
    except ValueError: return None
    return stamp, int(match.group(2) or 1)


def prune(root, now, keep=KEEP_CAPTURES, days=KEEP_DAYS):
    rootfd = _root(root)
    if rootfd is None: return []
    removed = []
    try:
        entries = []
        for name in os.listdir(rootfd):
            parsed = _parse_name(name)
            if parsed is None: continue
            try: st = os.stat(name, dir_fd=rootfd, follow_symlinks=False)
            except OSError: continue
            if stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid(): entries.append((parsed[0], parsed[1], name))
        entries.sort(key=lambda e: (e[0], e[1]), reverse=True)
        cutoff = float(now) - float(days) * 86400
        for index, (stamp, _num, name) in enumerate(entries):
            if index < keep and stamp >= cutoff: continue
            try:
                fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=rootfd)
                dirfd = fd
                try:
                    if not set(os.listdir(dirfd)) <= {"bundle.json", "report.md"}: continue
                    children = os.listdir(dirfd)
                    safe = True
                    for filename in children:
                        child = os.stat(filename, dir_fd=fd, follow_symlinks=False)
                        if not stat.S_ISREG(child.st_mode) or child.st_uid != os.getuid():
                            safe = False
                    if not safe: continue
                    for filename in {"bundle.json", "report.md"} & set(children): os.unlink(filename, dir_fd=fd)
                finally: os.close(fd)
                os.rmdir(name, dir_fd=rootfd); removed.append(name)
            except OSError: continue
        return removed
    finally: os.close(rootfd)


def _num(value, default):
    return value if isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) else default


def capture_advisory(records, state, now, sources_factory, root, environ, allowed_hosts):
    try:
        if not enabled(environ): return "disabled"
        raw = state.get("incident_capture")
        cap = raw if isinstance(raw, dict) else {}
        state["incident_capture"] = cap
        ts = float(now)
        captures = cap.get("captures")
        captures = captures if isinstance(captures, int) and not isinstance(captures, bool) and captures >= 0 else 0
        captures = min(captures, MAX_CAPTURES)
        last = _num(cap.get("last_capture_at"), 0.0)
        last = last if 0.0 <= last <= ts else 0.0
        incident = cap.get("incident_id")
        incident = incident if isinstance(incident, str) and CAPTURE_RE.fullmatch(incident) else None
        ok_since = _num(cap.get("ok_since"), None)
        if ok_since is not None and not 0.0 <= ok_since <= ts: ok_since = None
        if ts - _num(cap.get("last_prune_at"), 0.0) >= PRUNE_INTERVAL_SECONDS:
            try: prune(root, now); cap["last_prune_at"] = ts; cap.pop("prune_warning", None)
            except Exception as exc: cap["prune_warning"] = type(exc).__name__
        reading = "unknown"
        rec = records[0] if isinstance(records, list) and records else None
        if isinstance(rec, dict) and isinstance(rec.get("data"), dict) and rec.get("status") in ("healthy", "degraded", "unknown"):
            verdict = rec["data"].get("verdict")
            reading = "failure" if verdict in FAILING_VERDICTS else ("ok" if rec["status"] == "healthy" and verdict == "ok" else "unknown")
        if reading == "unknown":
            return "idle"
        if reading == "ok":
            if cap.get("active") is True and ok_since is None: cap["ok_since"] = ts
            elif cap.get("active") is not True:
                cap.update({"active": False, "captures": 0, "last_capture_at": 0.0})
                cap.pop("incident_id", None)
                cap.pop("ok_since", None)
            return "idle"
        if cap.get("active") is True and ok_since is not None and ts - ok_since >= COOLDOWN_SECONDS:
            cap.clear(); captures = 0; last = 0.0; incident = None; ok_since = None
        elif cap.get("active") is True and ok_since is not None:
            cap.pop("ok_since", None); ok_since = None
        elif cap.get("active") is not True:
            captures = 0; last = 0.0; incident = None; ok_since = None
        cap["active"] = True
        cap["captures"] = captures
        if captures > 0 and ts - last < FOLLOWUP_SECONDS:
            return "already"
        if captures >= MAX_CAPTURES: return "budget"
        if incident is None: incident = _capture_name(ts)
        number = captures + 1
        cap.update({"incident_id": incident, "captures": number, "last_capture_at": ts})
        note = {}
        try:
            sources = sources_factory()
            capture_once(root, now, {"sensor": "reachability", "status": rec["status"], "verdict": rec["data"].get("verdict")}, sources, allowed_hosts, incident, number, note)
            cap.pop("warning", None); cap.pop("prune_warning", None); cap.update(note)
            return "captured"
        except Exception as exc:
            cap["warning"] = type(exc).__name__
            cap.update(note)
            return "error"
    except Exception:
        return "error"
