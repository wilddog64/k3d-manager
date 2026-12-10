"""Stable table, JSON artifact and bounded Prometheus exposition."""
import json
import re
import time
from pathlib import Path


def _label(value):
    return str(value).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def render(components, max_age=3600, now=None):
    now = int(time.time()) if now is None else int(now)
    rows = []
    for item in components:
        measured = [item[key]["observed_at"] for key in ("installed", "running") if item[key]["value"] is not None and item[key]["observed_at"] is not None]
        observed = min(measured) if measured else None
        freshness = "unknown" if observed is None else ("stale" if now - observed > max_age else "fresh")
        row = dict(item, observed_at=observed, freshness=freshness)
        rows.append(row)
    return rows


def table(rows):
    lines = ["component | role | desired | installed | running | drift | freshness"]
    for row in rows:
        desired = row["desired"]["value"] or ("—" if row["desired"]["method"] == "none" else row["desired"]["method"] if row["desired"]["method"] == "unpinned" else "unknown")
        values = [row["id"], row["role"], desired, row["installed"]["value"] or "unknown", row["running"]["value"] or "unknown", str(row["drift"]).lower() if row["drift"] is not None else "unknown", row["freshness"]]
        lines.append(" | ".join(values))
    return "\n".join(lines) + "\n"


def metrics(rows):
    lines = []
    for row in rows:
        for kind in ("desired", "installed", "running"):
            entry = row[kind]
            if kind == "desired" and entry["method"] in ("none", "unpinned"):
                continue
            version = entry["value"] if entry["value"] and re.fullmatch(r"[A-Za-z0-9._+-]{1,64}", entry["value"]) else "unknown"
            labels = f'role="{_label(row["role"])}",component="{_label(row["id"])}",version_kind="{kind}",version="{_label(version)}"'
            lines.append(f"k3dm_component_info{{{labels}}} 1")
        drift = 1 if row["drift"] is True else (0 if row["drift"] is False else -1)
        lines.append(f'k3dm_component_drift{{role="{_label(row["role"])}",component="{_label(row["id"])}"}} {drift}')
        if row["observed_at"] is not None:
            lines.append(f'k3dm_component_observed_timestamp_seconds{{role="{_label(row["role"])}",component="{_label(row["id"])}"}} {row["observed_at"]}')
    return "\n".join(lines) + "\n"


def write_artifact(path, rows):
    target = Path(path).expanduser()
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps({"generated_at": int(time.time()), "role": "hub", "components": rows}, indent=2) + "\n", encoding="utf-8")
