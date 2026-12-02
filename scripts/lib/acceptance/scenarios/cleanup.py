"""Cleanup guard scenarios."""
from .k3dm_tests import ROOT, _assert
from ..guard import run


def cleanup_preview(ctx):
    proc = run([ROOT / "bin/cleanup-stale-sandbox"], ctx.run_dir, {"CLUSTER_PROVIDER": "k3s-aws"})
    log = (ctx.run_dir / "stub.log").read_text() if (ctx.run_dir / "stub.log").exists() else ""
    return [_assert("preview avoids destructive commands", proc.returncode == 0 and "bootout" not in log and "delete-context" not in log), _assert("scratch HOME remains empty", not any((ctx.run_dir / "home").rglob("*.plist")))]


def cleanup_confirm(ctx):
    proc = run([ROOT / "bin/cleanup-stale-sandbox"], ctx.run_dir, {"CLUSTER_PROVIDER": "k3s-aws", "CONFIRM": "1"})
    log_path = ctx.run_dir / "stub.log"
    ambient_log = log_path.read_text() if log_path.exists() else ""
    ambient_ok = proc.returncode == 0 and " bootout" not in ambient_log
    before_confirm = len(ambient_log.splitlines())
    confirm_proc = run([ROOT / "bin/cleanup-stale-sandbox", "--confirm"], ctx.run_dir, {"CLUSTER_PROVIDER": "k3s-aws"})
    added_lines = log_path.read_text().splitlines()[before_confirm:]
    calls = [line for line in added_lines if "launchctl" in line]
    stubbed = all(line.startswith(str(ctx.run_dir / "stubs" / "launchctl") + " ") for line in calls)
    return [_assert("ambient CONFIRM does not trigger cleanup", ambient_ok, "bootout was recorded: " + ambient_log),
            _assert("every launchctl call came from the scratch stub", confirm_proc.returncode == 0 and bool(calls) and stubbed, "\n".join(added_lines))]


def cleanup_vocabulary(_ctx):
    thread = (ROOT / "bin/k3dm-webhook").read_text()
    slash = (ROOT / "workers/slack-relay/index.js").read_text()
    mismatch = '_cleanup_action == "apply"' in thread and "'apply'" in slash
    return [_assert("thread parser does not reject slash-command apply", not mismatch)]
