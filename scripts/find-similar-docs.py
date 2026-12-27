#!/usr/bin/env python3
"""Find prior art in the docs corpus by semantic similarity. Advisory, never blocking.

Usage:
    scripts/find-similar-docs.py "vault policy denied on an external secret"
    scripts/find-similar-docs.py --k 10 "kine compaction stopped"
    scripts/find-similar-docs.py --json "grafana panel shows no data"

A high score means *read that document before filing a new one* — it does not mean "do not
file". Exit status is always 0: this tool is an aid to the dedup check, and a store that is
down or a missing credential must never block a commit or a Hermes run. Unavailability is
reported on stderr.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from hermes import prior_art  # noqa: E402
from hermes.prior_art import RetrievalUnavailable, search  # noqa: E402
from prior_art_client import lookup  # noqa: E402

DEFAULT_REPO_URL = "https://github.com/wilddog64/k3d-manager"
RELEASE_BRANCH = re.compile(r"\Ak3d-manager-v\d+\.\d+\.\d+\Z")
SAFE_BRANCH = re.compile(r"\A[A-Za-z0-9._/-]+\Z")


def _checkout_branch():
    try:
        result = subprocess.run(
            ["git", "-C", str(ROOT), "branch", "--show-current"],
            capture_output=True, text=True, check=True,
        )
    except (OSError, subprocess.CalledProcessError):
        return ""
    return result.stdout.strip()


def _valid_override(branch):
    return bool(branch and SAFE_BRANCH.fullmatch(branch) and ".." not in branch
                and not branch.startswith("/") and not branch.endswith("/")
                and "//" not in branch)


def resolve_branch():
    override = os.environ.get("K3DM_DOCS_BRANCH", "")
    if _valid_override(override):
        return override
    checkout = _checkout_branch()
    return checkout if RELEASE_BRANCH.fullmatch(checkout or "") else "main"


def _url_path(path):
    return "/".join(quote(component, safe="") for component in path.split("/"))


def result_url(path):
    repo_url = os.environ.get("K3DM_DOCS_REPO_URL", DEFAULT_REPO_URL).rstrip("/")
    return f"{repo_url}/blob/{quote(resolve_branch(), safe='')}/{_url_path(path)}"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("query", nargs="*", help="text to search for")
    parser.add_argument("--k", type=int, default=5, help="results to return (default 5)")
    parser.add_argument("--json", action="store_true", dest="as_json",
                        help="emit JSON instead of a table")
    args = parser.parse_args(argv)

    query = " ".join(args.query).strip()
    if not query:
        print("find-similar-docs: no query given — pass text, e.g. "
              'make find-similar-docs Q="eso 403 on a vault path"', file=sys.stderr)
        return 0

    hub_results = None
    search_error = None
    try:
        results = search(query, k=args.k)
    except RetrievalUnavailable as exc:
        search_error = str(exc)
        status, payload = lookup(query, k=args.k)
        if status == "ok":
            hub_results = payload
        else:
            print(f"find-similar-docs: retrieval unavailable — local: {search_error}; hub: {payload}",
                  file=sys.stderr)
            print("find-similar-docs: falling back to the exact-slug glob is still correct.",
                  file=sys.stderr)
            return 0

    if hub_results is not None:
        if args.as_json:
            print(json.dumps([
                {"score": item["score"], "path": item["path"],
                 **({"title": item["title"]} if "title" in item else {}),
                 "url": item.get("url") or result_url(item["path"]),
                 **({"priority": item["priority"]} if "priority" in item else {}),
                 **({"state": item["state"]} if "state" in item else {}),
                 **({"corpus_indexed_at": item["corpus_indexed_at"]}
                    if "corpus_indexed_at" in item else {})}
                for item in hub_results], indent=2))
            return 0
        if not hub_results:
            print("find-similar-docs: no indexed documents — run `make index-docs` first.")
            return 0
        print(f'Prior art for: "{query}"')
        for item in hub_results:
            print(f"  {item['score']:5.3f}  {item['path']}")
            print(f"         {item.get('url') or result_url(item['path'])}")
            if item.get("title"):
                print(f"         {item['title']}")
            if item.get("priority") is not None and item.get("state") is not None:
                print(f"         priority={item['priority']} state={item['state']}")
        print("\nA high score means read that file before filing, not that you must not file.")
        return 0

    metadata = {}
    try:
        metadata = prior_art.fetch_doc_meta([path for _s, path, _t in results])
    except Exception:
        pass
    if args.as_json:
        indexed_at = None
        if results:
            try:
                value = prior_art.corpus_indexed_at()
                if isinstance(value, str) and re.fullmatch(
                        r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", value):
                    indexed_at = value
            except Exception:
                pass
        print(json.dumps(
            [{"score": s, "path": p, "title": t, "url": result_url(p), **(
                {"priority": metadata[p][0], "state": metadata[p][1]}
                if p.startswith("docs/bugs/") and p in metadata else {}), **(
                {"corpus_indexed_at": indexed_at} if indexed_at is not None else {})}
             for s, p, t in results], indent=2))
        return 0

    if not results:
        print("find-similar-docs: no indexed documents — run `make index-docs` first.")
        return 0

    print(f'Prior art for: "{query}"')
    for score, path, title in results:
        print(f"  {score:5.3f}  {path}")
        print(f"         {result_url(path)}")
        print(f"         {title}")
        if path.startswith("docs/bugs/") and path in metadata:
            print(f"         priority={metadata[path][0]} state={metadata[path][1]}")
    print("\nA high score means read that file before filing, not that you must not file.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
