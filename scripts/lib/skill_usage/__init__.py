"""Collect privacy-preserving Claude skill usage metrics."""
import json
import sys
import time
from pathlib import Path

from .render import render
from .skills import installed as read_installed
from .store import refresh


def collect(projects_dir, skills_dir, cache_path, now=None):
    now = int(time.time()) if now is None else int(now)
    installed = {}
    cache = {}
    try:
        installed = read_installed(skills_dir)
        cache_path = Path(cache_path)
        try:
            cache = json.loads(cache_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            cache = {}
        cache = refresh(projects_dir, cache_path)
        return render(cache, installed, now, scan_ok=1)
    except Exception as exc:
        print(f"skill-usage scan failed: {type(exc).__name__}", file=sys.stderr)
        try:
            if not cache:
                cache = json.loads(Path(cache_path).read_text(encoding="utf-8"))
            return render(cache, installed, now, scan_ok=0)
        except Exception:
            return f"k3dm_skill_scan_ok 0\nk3dm_skill_last_scan_timestamp_seconds {now}\n"
