#!/usr/bin/env python3
"""Print a read-only digest of recent approvals, landings, and waits."""

import argparse
import datetime as dt
import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

import decision_digest  # noqa: E402
import waiting_queue  # noqa: E402


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--days", type=int, default=7)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--offline", action="store_true")
    args = parser.parse_args(argv)
    if not 1 <= args.days <= 90:
        parser.error("--days must be between 1 and 90")
    root = ROOT
    now = dt.datetime.now(dt.timezone.utc)
    since = now - dt.timedelta(days=args.days)
    try:
        queue_items = waiting_queue.collect(offline=args.offline)
    except Exception as error:
        queue_items = None
        queue_error = type(error).__name__
    else:
        queue_error = None
    ledger_root = os.environ.get("K3DM_WORKTREE_ROOT")
    ledger = Path(ledger_root) / "ledger.jsonl" if ledger_root else None
    data = decision_digest.build(root, since, ledger_path=ledger, queue_items=queue_items, now=now)
    if queue_error:
        data["unknown"]["queue"] = queue_error
    if args.json:
        print(json.dumps(data, ensure_ascii=True, sort_keys=True))
    else:
        print(decision_digest.render(data))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
