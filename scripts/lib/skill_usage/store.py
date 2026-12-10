"""Incremental transcript cache containing only validated names and integers."""
import json
import os
import tempfile
from pathlib import Path

from .scan import scan_file


def refresh(projects_dir, cache_path):
    projects = Path(projects_dir)
    if not projects.is_dir() or not os.access(str(projects), os.R_OK):
        raise OSError("projects unavailable")
    cache_file = Path(cache_path)
    old = {"files": {}}
    try:
        loaded = json.loads(cache_file.read_text(encoding="utf-8"))
        if isinstance(loaded, dict) and isinstance(loaded.get("files"), dict):
            old = loaded
    except FileNotFoundError:
        pass
    files = old["files"]
    for path in projects.rglob("*.jsonl"):
        relative = str(path.relative_to(projects))
        stat = path.stat()
        cached = files.get(relative, {})
        if cached.get("size") == stat.st_size and cached.get("mtime_ns") == stat.st_mtime_ns:
            continue
        files[relative] = {"size": stat.st_size, "mtime_ns": stat.st_mtime_ns,
                           "scan": scan_file(path)}
    cache_file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if cache_file.parent.stat().st_mode & 0o777 != 0o700:
        raise PermissionError("cache directory permissions")
    fd, temporary = tempfile.mkstemp(dir=str(cache_file.parent), prefix=".sessions-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump({"files": files}, stream, separators=(",", ":"))
            stream.write("\n")
        os.replace(temporary, cache_file)
        if cache_file.stat().st_mode & 0o777 != 0o600:
            raise PermissionError("cache file permissions")
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    return {"files": files}
