import importlib.util
import os
import subprocess
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
from importlib.machinery import SourceFileLoader
from pathlib import Path

import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
SOURCE = ROOT / "scripts" / "lib" / "webhook" / "lifecycle.py"
SPEC = importlib.util.spec_from_file_location(
    "webhook_lifecycle_test_module", SOURCE,
    loader=SourceFileLoader("webhook_lifecycle_test_module", str(SOURCE)),
)
lifecycle = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(lifecycle)


class WebhookLifecycleTests(unittest.TestCase):
    def test_trust_vault_ca_spawns_bounded_standalone_command(self):
        job_id = "a1b2c3f1"
        (lifecycle.JOB_DIR / job_id).mkdir()
        original_waitpid = lifecycle.os.waitpid
        original_wifexited = lifecycle.os.WIFEXITED
        original_wexitstatus = lifecycle.os.WEXITSTATUS
        original_killpg = lifecycle.os.killpg
        recorded = []
        checked = []
        cleaned = []
        old_record = lifecycle._helpers["record_acg_state"]
        old_check = lifecycle._run_post_provision_check
        old_cleanup = lifecycle._run_cleanup
        old_global_record = lifecycle._record_acg_state
        try:
            lifecycle._helpers["record_acg_state"] = lambda provider: recorded.append(provider)
            lifecycle._record_acg_state = lifecycle._helpers["record_acg_state"]
            lifecycle._run_post_provision_check = lambda *args: checked.append(args)
            lifecycle._run_cleanup = lambda *args: cleaned.append(args)
            lifecycle.os.waitpid = lambda pid, options: (pid, 0)
            lifecycle.os.WIFEXITED = lambda status: True
            lifecycle.os.WEXITSTATUS = lambda status: 0
            lifecycle.os.killpg = lambda pid, sig: None
            lifecycle._run_cluster(job_id, "up", "aws", trust_vault_ca=True)
            cmd, _, _, env = self.spawned[0]
            self.assertEqual(cmd, ["./bin/cluster-up", "--trust-vault-ca"])
            self.assertEqual(env["K3DM_ALLOW_GUI_SECURITY_AGENT"], "1")
            self.assertEqual(recorded, [])
            self.assertEqual(checked, [])
            self.assertEqual(cleaned, [])
            self.assertEqual(self.published_metrics, [])
        finally:
            lifecycle.os.waitpid = original_waitpid
            lifecycle.os.WIFEXITED = original_wifexited
            lifecycle.os.WEXITSTATUS = original_wexitstatus
            lifecycle.os.killpg = original_killpg
            lifecycle._helpers["record_acg_state"] = old_record
            lifecycle._run_post_provision_check = old_check
            lifecycle._run_cleanup = old_cleanup
            lifecycle._record_acg_state = old_global_record

    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        lifecycle.JOB_DIR = Path(self.temp_dir.name)
        self.notifications = []
        self.spawned = []
        self.published_metrics = []
        self.lock = threading.Lock()
        self.lock.acquire()
        lifecycle.configure_runtime(
            lambda message: None,
            lambda job_id, text: self.notifications.append((job_id, text)),
            lambda *args: self.published_metrics.append(args),
            lambda lines: "stall",
            lambda lines: "failure",
            lambda text: text,
            self._spawn_job,
            {
                "current_label": lambda env: "",
                "cluster_name": lambda env: "cluster",
                "patch_label": lambda name, version: None,
                "running_procs": {},
                "running_procs_lock": threading.Lock(),
                "record_acg_state": lambda provider: None,
                "run_post_provision_check": lambda job_id, provider: None,
                "running_cluster_job": lambda: None,
                "make_job_lock": self.lock,
                "publish_test_metrics": lambda *args: self.published_metrics.append(args),
            },
        )
        lifecycle._run_cleanup = lambda *args: None

    def tearDown(self):
        if self.lock.locked():
            self.lock.release()
        self.temp_dir.cleanup()

    def _spawn_job(self, cmd, output_path, cwd=None, env=None):
        self.spawned.append((cmd, output_path, cwd, env))
        Path(output_path).write_text("")
        return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}))

    def test_make_target_passes_validated_argv_as_a_list(self):
        job_id = "a1b2c3d4"
        (lifecycle.JOB_DIR / job_id).mkdir()
        lifecycle._run_make_target(job_id, ["app-cve-scan", "CRONJOB=app-cve-scan"], 731, "actor-1")
        self.assertEqual(self.spawned[0][0], ["make", "--no-print-directory", "app-cve-scan", "CRONJOB=app-cve-scan"])
        self.assertEqual(self.spawned[0][2], lifecycle.REPO_ROOT)
        self.assertTrue(any("actor-1" in text for _, text in self.notifications))
        self.assertTrue(self.notifications)
        self.assertTrue(all(f"job `{job_id}`" in text for _, text in self.notifications))

    def test_make_target_never_uses_shell_or_concatenated_command(self):
        job_id = "a1b2c3d5"
        (lifecycle.JOB_DIR / job_id).mkdir()
        lifecycle._run_make_target(job_id, ["fix-list"], 12, "actor")
        self.assertEqual(self.spawned[0][0], ["make", "--no-print-directory", "fix-list"])
        self.assertEqual(self.published_metrics, [])

    def test_make_target_progress_notice_includes_job_id(self):
        job_id = "a1b2c3da"
        (lifecycle.JOB_DIR / job_id).mkdir()

        class ImmediateTimer:
            def __init__(self, _interval, callback):
                self.callback = callback
                self.daemon = False

            def start(self):
                self.callback()

            def cancel(self):
                return None

        with patch.object(lifecycle.threading, "Timer", ImmediateTimer):
            lifecycle._run_make_target(job_id, ["fix-list"], 12, "actor")

        progress = [text for _, text in self.notifications if "still running" in text]
        self.assertEqual(len(progress), 1)
        self.assertIn(f"job `{job_id}`", progress[0])

    def test_make_target_failure_notice_includes_job_id(self):
        job_id = "a1b2c3db"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_failing_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("failure output\n")
            return lifecycle.os.posix_spawn("/usr/bin/false", ["false"], dict(env or {}))

        lifecycle._spawn_job = spawn_failing_job
        lifecycle._run_make_target(job_id, ["fix-list"], 12, "actor")

        self.assertEqual((job_dir / "status").read_text(), "failed")
        self.assertTrue(any("failed (rc 1)" in text for _, text in self.notifications))
        self.assertTrue(all(f"job `{job_id}`" in text for _, text in self.notifications))

    def test_test_all_publishes_captured_log_once_after_completion(self):
        job_id = "a1b2c3d6"
        (lifecycle.JOB_DIR / job_id).mkdir()

        lifecycle._run_make_target(job_id, ["test-all"], 731, "cloud-bridge")

        self.assertEqual(len(self.published_metrics), 1)
        published_job, log_path, exit_code, duration = self.published_metrics[0]
        self.assertEqual(published_job, job_id)
        self.assertEqual(log_path, lifecycle.JOB_DIR / job_id / "make.log")
        self.assertEqual(exit_code, 0)
        self.assertGreaterEqual(duration, 0)
        self.assertEqual((lifecycle.JOB_DIR / job_id / "status").read_text(), "success")

    def test_test_all_does_not_duplicate_make_published_metrics(self):
        job_id = "a1b2c3e0"
        (lifecycle.JOB_DIR / job_id).mkdir()
        original_spawn = lifecycle._spawn_job

        def spawn_with_published_metrics(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("[k3dm-test-metrics] metrics pushed: test-all/local\n")
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}))

        lifecycle._spawn_job = spawn_with_published_metrics
        try:
            lifecycle._run_make_target(job_id, ["test-all"], 731, "cloud-bridge")
        finally:
            lifecycle._spawn_job = original_spawn
        self.assertEqual(self.published_metrics, [])

    def test_make_target_times_out_and_kills_the_job(self):
        job_id = "a1b2c3d8"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()
        child = {}

        def spawn_long_running_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("")
            child["pid"] = lifecycle.os.posix_spawn(
                "/bin/sleep", ["sleep", "30"], dict(env or {}), setsid=True
            )
            return child["pid"]

        lifecycle._spawn_job = spawn_long_running_job
        started = time.monotonic()
        lifecycle._run_make_target(job_id, ["fix-list"], 0.3, "actor")
        elapsed = time.monotonic() - started

        self.assertEqual((job_dir / "status").read_text(), "failed")
        self.assertTrue(any("timed out after" in text for _, text in self.notifications))
        self.assertTrue(all(f"job `{job_id}`" in text for _, text in self.notifications))
        self.assertLess(elapsed, 5)
        with self.assertRaises(ProcessLookupError):
            os.kill(child["pid"], 0)

    def test_make_target_includes_actor_in_audit_notification(self):
        lifecycle._spawn_capture_text = lambda cmd, **kwargs: (0, "", False)
        job_id = "a1b2c3d9"
        (lifecycle.JOB_DIR / job_id).mkdir()
        lifecycle._run_make_target(job_id, ["fix-list"], 12, "audited-actor")
        self.assertTrue(any("audited-actor" in text for _, text in self.notifications))

    def test_cluster_provider_defaults_to_aws_for_unknown_value(self):
        (lifecycle.JOB_DIR / "a1b2c3d6").mkdir()
        original_waitpid = lifecycle.os.waitpid
        original_wifexited = lifecycle.os.WIFEXITED
        original_wexitstatus = lifecycle.os.WEXITSTATUS
        original_killpg = lifecycle.os.killpg
        try:
            lifecycle.os.waitpid = lambda pid, options: (pid, 0)
            lifecycle.os.WIFEXITED = lambda status: True
            lifecycle.os.WEXITSTATUS = lambda status: 0
            lifecycle.os.killpg = lambda pid, signal: None
            lifecycle._run_cluster("a1b2c3d6", "up", provider="not-a-provider")
            self.assertEqual(self.spawned[0][0], ["make", "up", "CLUSTER_PROVIDER=k3s-aws"])
        finally:
            lifecycle.os.waitpid = original_waitpid
            lifecycle.os.WIFEXITED = original_wifexited
            lifecycle.os.WEXITSTATUS = original_wexitstatus
            lifecycle.os.killpg = original_killpg

    def test_cluster_refuses_a_concurrent_job(self):
        calls = []
        lifecycle._helpers["running_cluster_job"] = lambda: ("other123", "up")
        lifecycle._helpers["running_procs"] = {}
        lifecycle._spawn_job = lambda *args, **kwargs: calls.append(args)
        lifecycle._run_cluster("a1b2c3d7", "up", provider="aws")
        self.assertEqual(calls, [])
        self.assertTrue(any("already running" in text for _, text in self.notifications))

    def test_cluster_timeout_kills_sleep_and_marks_failed(self):
        job_id = "a1b2c3e0"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()
        child = {}

        def spawn_long_running_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("")
            child["pid"] = lifecycle.os.posix_spawn(
                "/bin/sleep", ["sleep", "60"], dict(env or {}), setsid=True
            )
            return child["pid"]

        lifecycle._spawn_job = spawn_long_running_job
        lifecycle._posix_spawn_job = spawn_long_running_job
        old_timeout = os.environ.get("K3DM_CLUSTER_UP_TIMEOUT")
        os.environ["K3DM_CLUSTER_UP_TIMEOUT"] = "1"
        try:
            started = time.monotonic()
            lifecycle._run_cluster(job_id, "up")
            elapsed = time.monotonic() - started
        finally:
            if old_timeout is None:
                os.environ.pop("K3DM_CLUSTER_UP_TIMEOUT", None)
            else:
                os.environ["K3DM_CLUSTER_UP_TIMEOUT"] = old_timeout

        self.assertLess(elapsed, 40)
        self.assertEqual((job_dir / "status").read_text(), "failed")
        self.assertIn("timed out after 1s", (job_dir / "output").read_text())
        self.assertEqual((job_dir / "exit_code").read_text(), "124")
        with self.assertRaises(ProcessLookupError):
            os.kill(child["pid"], 0)

    def test_cluster_normal_exit_is_success(self):
        job_id = "a1b2c3e1"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_quick_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("")
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._spawn_job = spawn_quick_job
        lifecycle._posix_spawn_job = spawn_quick_job
        lifecycle._run_cluster(job_id, "up")
        self.assertEqual((job_dir / "status").read_text(), "success")

    def test_cluster_nothing_to_teardown_requires_the_whole_line_and_zero_exit(self):
        job_id = "a1b2c3f1"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_noop(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("cluster-down: nothing to tear down: k3s-gcp\n")
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._posix_spawn_job = spawn_noop
        lifecycle._run_cluster(job_id, "down", provider="gcp")
        self.assertEqual(self.notifications[-1][1], "ℹ️ gcp: nothing to tear down, no GCP sandbox is set up")
        self.assertEqual((job_dir / "status").read_text(), "success")
        self.assertEqual((job_dir / "exit_code").read_text(), "0")

    def test_cluster_nothing_text_inside_another_line_is_not_enough(self):
        job_id = "a1b2c3f6"
        (lifecycle.JOB_DIR / job_id).mkdir()

        def spawn_other_text(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("note: cluster-down: nothing to tear down: k3s-gcp was seen before\n")
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._posix_spawn_job = spawn_other_text
        lifecycle._run_cluster(job_id, "down", provider="gcp")
        self.assertEqual(self.notifications[-1][1], "✅ gcp is down")

    def test_cluster_nothing_line_does_not_override_a_failed_exit(self):
        job_id = "a1b2c3f3"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_failed_noop(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("cluster-down: nothing to tear down: k3s-gcp\n")
            return lifecycle.os.posix_spawn("/usr/bin/false", ["false"], dict(env or {}), setsid=True)

        lifecycle._posix_spawn_job = spawn_failed_noop
        lifecycle._run_cluster(job_id, "down", provider="gcp")
        self.assertEqual(self.notifications[-1][1], f"❌ gcp could not be torn down. Log: job {job_id}")
        self.assertEqual((job_dir / "exit_code").read_text(), "1")

    def test_failure_after_a_clean_exit_never_records_exit_code_zero(self):
        def spawn_ok(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("done\n")
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        def broken_state(_provider):
            raise RuntimeError("state store broken")

        # agent-audit: allow assert-removed the operator approved three short messages, 2026-12-13; output, code and analysis are now checked in the job folder
        saved = lifecycle._record_acg_state, lifecycle._analyze_failure
        lifecycle._posix_spawn_job = spawn_ok
        lifecycle._record_acg_state = broken_state
        lifecycle._analyze_failure = lambda _lines: "see https://hooks.slack.com/services/T0/B0/private"
        try:
            for job_id, start in (("a1b2c3f4", lambda j: lifecycle._run_cluster(j, "up", provider="aws")),
                                  ("a1b2c3f5", lambda j: lifecycle._run_cluster_resume(j, provider="aws"))):
                (lifecycle.JOB_DIR / job_id).mkdir()
                start(job_id)
                self.assertEqual((lifecycle.JOB_DIR / job_id / "exit_code").read_text(), "1")
                self.assertTrue((lifecycle.JOB_DIR / job_id / "failure.md").is_file())
                analysis = (lifecycle.JOB_DIR / job_id / "analysis").read_text()
                self.assertEqual(analysis, "see [SLACK_RESPONSE_URL_REDACTED]")
                self.assertFalse(any("REDACTED" in text for _, text in self.notifications))
                self.assertEqual(self.notifications[-1][1], f"❌ aws could not be brought up. Log: job {job_id}")
        finally:
            lifecycle._record_acg_state, lifecycle._analyze_failure = saved

    def test_trust_vault_ca_has_its_approved_terminal_messages(self):
        job_id = "a1b2c3f2"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_quick_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("done\n")
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._posix_spawn_job = spawn_quick_job
        lifecycle._run_cluster(job_id, "up", provider="aws", trust_vault_ca=True)
        self.assertEqual(self.notifications[-1][1], "✅ trust-vault-ca is done")

    def test_short_cluster_down_posts_redacted_bounded_terminal_summary(self):
        job_id = "a1b2c3e3"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_with_output(cmd, output_path, cwd=None, env=None):
            # agent-audit: allow assert-removed both down assertions replaced: the argv and its error text now name the provider
            self.assertEqual(cmd, ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"])
            Path(output_path).write_text(
                "Deleting stack acg-sandbox\n"
                "Removed resources: 3\n"
                "credential=secret-value\n"
                "Environment:\n  API_TOKEN: raw-env-secret\n"
                "response https://hooks.slack.com/actions/T123/B456/secret-response\n"
            )
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._spawn_job = spawn_with_output
        lifecycle._posix_spawn_job = spawn_with_output
        lifecycle._redact_secrets = lambda text: text.replace("secret-value", "[REDACTED]")
        lifecycle._run_cluster(job_id, "down", provider="aws")

        terminal = self.notifications[-1][1]
        self.assertEqual(terminal, "✅ aws is down")
        self.assertEqual((job_dir / "exit_code").read_text(), "0")
        self.assertIn("Removed resources: 3", (job_dir / "output").read_text())
        self.assertNotIn("Command exit", terminal)
        self.assertNotIn("Removed resources", terminal)
        self.assertNotIn("secret-value", terminal)
        self.assertNotIn("raw-env-secret", terminal)
        self.assertNotIn("secret-response", terminal)
        self.assertNotIn("SLACK_RESPONSE_URL_REDACTED", terminal)
        self.assertEqual(len(terminal), len("✅ aws is down"))

    def test_cluster_down_labels_verified_teardown_only_when_marker_is_present(self):
        job_id = "a1b2c3e8"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_verified_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text(
                "cloud teardown: verified (stack k3d-manager-cluster deleted or absent in us-west-2)\n"
            )
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._spawn_job = spawn_verified_job
        lifecycle._posix_spawn_job = spawn_verified_job
        lifecycle._run_cluster(job_id, "down", provider="aws")

        terminal = self.notifications[-1][1]
        self.assertEqual(terminal, "✅ aws is down")

    def test_cluster_up_posts_a_bounded_terminal_summary(self):
        job_id = "a1b2c3e9"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_with_output(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("Node ready\n")
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._spawn_job = spawn_with_output
        lifecycle._posix_spawn_job = spawn_with_output
        lifecycle._run_cluster(job_id, "up", provider="aws")

        terminal = self.notifications[-1][1]
        self.assertEqual(terminal, "✅ aws is up")
        self.assertIn("Node ready", (job_dir / "output").read_text())
        self.assertEqual(len(self.published_metrics), 1)
        self.assertEqual(self.published_metrics[0][0:3], ("up", "aws", "success"))

    def test_cluster_terminal_summary_handles_empty_output_and_nonzero_exit(self):
        job_id = "a1b2c3e4"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_failing_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("")
            return lifecycle.os.posix_spawn("/usr/bin/false", ["false"], dict(env or {}), setsid=True)

        lifecycle._spawn_job = spawn_failing_job
        lifecycle._posix_spawn_job = spawn_failing_job
        lifecycle._run_cluster(job_id, "down", provider="aws")

        terminal = self.notifications[-1][1]
        self.assertEqual(terminal, f"❌ aws could not be torn down. Log: job {job_id}")
        self.assertIn("RuntimeError: make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-aws exited 1", (job_dir / "output").read_text())
        self.assertEqual((job_dir / "exit_code").read_text(), "1")
        self.assertTrue((job_dir / "failure.md").is_file())
        self.assertTrue((job_dir / "analysis").is_file())

    def test_cluster_summary_truncates_very_long_output(self):
        job_id = "a1b2c3e5"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_with_long_output(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("useful teardown line\n" + ("x" * 5000))
            return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}), setsid=True)

        lifecycle._spawn_job = spawn_with_long_output
        lifecycle._posix_spawn_job = spawn_with_long_output
        lifecycle._run_cluster(job_id, "down", provider="aws")

        terminal = self.notifications[-1][1]
        self.assertEqual(terminal, "✅ aws is down")

    def test_cluster_progress_is_kept_without_repeating_its_tail_at_finish(self):
        job_id = "a1b2c3e6"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()
        timers = []

        class DeferredTimer:
            def __init__(self, _interval, callback):
                self.callback = callback
                timers.append(self)

            def start(self):
                return None

            def cancel(self):
                return None

        def spawn_with_progress(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("stack deletion still running\n")
            return 4242

        original_waitpid = lifecycle.os.waitpid
        original_exit = lifecycle.os.WEXITSTATUS
        original_wifexited = lifecycle.os.WIFEXITED
        original_killpg = lifecycle.os.killpg

        def finish_after_progress(pid, _options):
            if len([text for _, text in self.notifications if "still running" in text]) == 0:
                timers[0].callback()
            return pid, 0

        lifecycle._spawn_job = spawn_with_progress
        lifecycle._posix_spawn_job = spawn_with_progress
        lifecycle.os.waitpid = finish_after_progress
        lifecycle.os.WIFEXITED = lambda _status: True
        lifecycle.os.WEXITSTATUS = lambda _status: 0
        lifecycle.os.killpg = lambda *_args: None
        try:
            with patch.object(lifecycle.threading, "Timer", DeferredTimer):
                lifecycle._run_cluster(job_id, "down", provider="aws")
        finally:
            lifecycle.os.waitpid = original_waitpid
            lifecycle.os.WEXITSTATUS = original_exit
            lifecycle.os.WIFEXITED = original_wifexited
            lifecycle.os.killpg = original_killpg

        progress = [text for _, text in self.notifications if "still running" in text]
        terminal = self.notifications[-1][1]
        self.assertGreaterEqual(len(progress), 1, repr(self.notifications))
        self.assertIn("stack deletion still running", progress[0])
        self.assertNotIn("stack deletion still running", terminal)
        self.assertEqual(terminal, "✅ aws is down")

    def test_cluster_resume_posts_only_the_approved_terminal_message(self):
        job_id = "a1b2c3e7"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()

        def spawn_with_output(cmd, output_path, cwd=None, env=None):
            self.assertIn("K3DM_RESUME=1", cmd)
            Path(output_path).write_text("Resumed checkpoint\npassword=hidden-value\n")
            return 5151

        original_waitpid = lifecycle.os.waitpid
        original_killpg = lifecycle.os.killpg
        lifecycle._spawn_job = spawn_with_output
        lifecycle._posix_spawn_job = spawn_with_output
        lifecycle.os.waitpid = lambda pid, _options: (pid, 0)
        lifecycle.os.killpg = lambda *_args: None
        lifecycle._redact_secrets = lambda text: text.replace("hidden-value", "[REDACTED]")
        try:
            lifecycle._run_cluster_resume(job_id, provider="aws")
        finally:
            lifecycle.os.waitpid = original_waitpid
            lifecycle.os.killpg = original_killpg

        terminal = self.notifications[-1][1]
        self.assertEqual(terminal, "✅ aws is up")
        self.assertIn("Resumed checkpoint", (job_dir / "output").read_text())
        self.assertEqual((job_dir / "exit_code").read_text(), "0")

    def test_cluster_timeout_escalates_to_sigkill(self):
        job_id = "a1b2c3e2"
        job_dir = lifecycle.JOB_DIR / job_id
        job_dir.mkdir()
        child = {}

        def spawn_term_resistant_job(cmd, output_path, cwd=None, env=None):
            Path(output_path).write_text("")
            child["pid"] = lifecycle.os.posix_spawn(
                "/bin/sh", ["sh", "-c", "trap '' TERM; exec sleep 60"],
                dict(env or {}), setsid=True
            )
            return child["pid"]

        lifecycle._spawn_job = spawn_term_resistant_job
        lifecycle._posix_spawn_job = spawn_term_resistant_job
        old_timeout = os.environ.get("K3DM_CLUSTER_UP_TIMEOUT")
        os.environ["K3DM_CLUSTER_UP_TIMEOUT"] = "1"
        try:
            started = time.monotonic()
            lifecycle._run_cluster(job_id, "up")
            elapsed = time.monotonic() - started
        finally:
            if old_timeout is None:
                os.environ.pop("K3DM_CLUSTER_UP_TIMEOUT", None)
            else:
                os.environ["K3DM_CLUSTER_UP_TIMEOUT"] = old_timeout

        self.assertLess(elapsed, 40)
        self.assertEqual((job_dir / "status").read_text(), "failed")
        with self.assertRaises(ProcessLookupError):
            os.kill(child["pid"], 0)

    def test_cluster_timeout_defaults_and_bridge_bounds(self):
        bridge_spec = importlib.util.spec_from_loader(
            "k3dm_cloud_bridge",
            SourceFileLoader("k3dm_cloud_bridge", str(ROOT / "bin" / "k3dm-cloud-bridge")),
        )
        bridge = importlib.util.module_from_spec(bridge_spec)
        bridge_spec.loader.exec_module(bridge)
        old_up = os.environ.get("K3DM_CLUSTER_UP_TIMEOUT")
        old_down = os.environ.get("K3DM_CLUSTER_DOWN_TIMEOUT")
        try:
            os.environ.pop("K3DM_CLUSTER_UP_TIMEOUT", None)
            os.environ.pop("K3DM_CLUSTER_DOWN_TIMEOUT", None)
            self.assertEqual(lifecycle._cluster_job_timeout("up"), 3300)
            self.assertEqual(lifecycle._cluster_job_timeout("down"), 1500)
            os.environ["K3DM_CLUSTER_UP_TIMEOUT"] = "17"
            os.environ["K3DM_CLUSTER_DOWN_TIMEOUT"] = "19"
            self.assertEqual(lifecycle._cluster_job_timeout("up"), 17)
            self.assertEqual(lifecycle._cluster_job_timeout("down"), 19)
            os.environ["K3DM_CLUSTER_UP_TIMEOUT"] = "not-an-int"
            os.environ["K3DM_CLUSTER_DOWN_TIMEOUT"] = "not-an-int"
            self.assertEqual(lifecycle._cluster_job_timeout("up"), 3300)
            self.assertEqual(lifecycle._cluster_job_timeout("down"), 1500)
            self.assertLess(3300, bridge.LIFECYCLE_TIMEOUTS["sandbox-up"])
            self.assertLess(1500, bridge.LIFECYCLE_TIMEOUTS["sandbox-down"])
        finally:
            for name, value in (("K3DM_CLUSTER_UP_TIMEOUT", old_up), ("K3DM_CLUSTER_DOWN_TIMEOUT", old_down)):
                if value is None:
                    os.environ.pop(name, None)
                else:
                    os.environ[name] = value


HOSTINGER_DOWN = "`cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`."
HOSTINGER_UP = "`cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."
RESUME_TEXT = "`cluster-resume` from Slack accepts exactly one of `aws`, `gcp`, `az`; nothing ran."
CANARY = "CANARY-lemon-42"
SCRUBBED = (
    "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
    "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT", "BASH_ENV", "ENV",
)


class SlackClusterPolicyTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        snapshot = dict(vars(lifecycle))

        def restore():
            for key in set(vars(lifecycle)) - set(snapshot):
                delattr(lifecycle, key)
            vars(lifecycle).update(snapshot)

        self.addCleanup(restore)
        self.hits = []
        self.notifications = []
        self.recorded = []
        self.checked = []
        self.cleaned = []
        self.threads = []
        lifecycle.JOB_DIR = Path(self.temp_dir.name)
        self.assertTrue(str(lifecycle.JOB_DIR).startswith(self.temp_dir.name))

        def make(label):
            def recorder(*args, **kwargs):
                self.hits.append(label)
                raise AssertionError("unstubbed spawner reached")
            recorder.guard_name = label
            return recorder

        self.make = make
        self.guarded = []
        for obj, name in ((lifecycle.os, "posix_spawn"), (subprocess, "Popen"), (subprocess, "run"),
                          (lifecycle, "write_failure_note")):
            patcher = patch.object(obj, name, make(f"{obj.__name__}.{name}"))
            patcher.start()
            self.addCleanup(patcher.stop)
            self.guarded.append((obj, name))
        ledger = patch.object(lifecycle.commands, "COMMAND_LEDGER", Path(self.temp_dir.name) / "commands.jsonl")
        ledger.start()
        self.addCleanup(ledger.stop)
        suite = self

        real_thread = threading.Thread

        class FakeThread(real_thread):
            def __init__(self, group=None, target=None, name=None, args=(), kwargs=None, *, daemon=None):
                if target is None:
                    real_thread.__init__(self, group, target, name, args, kwargs, daemon=daemon)
                else:
                    suite.threads.append((target, args, kwargs or {}))

            def start(self):
                return None

        fake = patch.object(lifecycle.threading, "Thread", FakeThread)
        fake.start()
        self.addCleanup(fake.stop)
        self.lock = threading.Lock()
        lifecycle.configure_runtime(
            lambda message: None,
            lambda job_id, text: self.notifications.append((job_id, text)),
            make("lifecycle._push_metrics"),
            lambda lines: "",
            make("lifecycle._analyze_failure"),
            lambda text: text,
            make("lifecycle._spawn_job"),
            {
                "current_label": lambda env: "", "cluster_name": lambda env: "cluster",
                "patch_label": lambda name, version: None, "running_procs": {},
                "running_procs_lock": threading.Lock(), "record_acg_state": lambda provider: self.recorded.append(provider),
                "run_post_provision_check": lambda job_id, provider: self.checked.append(provider),
                "running_cluster_job": lambda: None, "make_job_lock": self.lock,
                "publish_test_metrics": lambda *args: None,
            },
        )
        lifecycle._run_cleanup = lambda *args: self.cleaned.append(args)
        for name in ("_posix_spawn_job", "_spawn_job", "_push_metrics", "_analyze_failure"):
            self.guarded.append((lifecycle, name))
        self._assert_guard()

    def _assert_guard(self):
        for obj, name in self.guarded:
            self.assertTrue(hasattr(getattr(obj, name), "guard_name"), f"{name} is not a recorder")

    def _job(self, job_id):
        (lifecycle.JOB_DIR / job_id).mkdir()
        return lifecycle.JOB_DIR / job_id

    def _run_with_stub(self, job_id, action, provider, rc=0, **kwargs):
        return self._stubbed(job_id, lambda: lifecycle._run_cluster(job_id, action, provider, **kwargs), rc)

    def _stubbed(self, job_id, run, rc=0):
        self._assert_guard()
        self._job(job_id)
        spawned = []
        metrics = []

        def spawn(cmd, output_path, cwd=None, env=None):
            spawned.append((list(cmd), None if env is None else dict(env)))
            Path(output_path).write_text("")
            return 424242

        recorders = (lifecycle._posix_spawn_job, lifecycle._push_metrics, lifecycle._analyze_failure,
                     lifecycle.write_failure_note)
        lifecycle._posix_spawn_job = spawn
        lifecycle._push_metrics = lambda *args: metrics.append(args)
        lifecycle._analyze_failure = lambda lines: "analysis"
        lifecycle.write_failure_note = lambda *args, **kwargs: None
        try:
            with patch.object(lifecycle.os, "waitpid", lambda pid, options: (pid, rc << 8)), \
                    patch.object(lifecycle.os, "killpg", lambda pid, sig: None):
                run()
        finally:
            (lifecycle._posix_spawn_job, lifecycle._push_metrics, lifecycle._analyze_failure,
             lifecycle.write_failure_note) = recorders
        return spawned, metrics

    def test_spawner_guard_is_installed(self):
        self._assert_guard()
        for obj, name in self.guarded:
            with self.assertRaisesRegex(AssertionError, "unstubbed spawner reached"):
                getattr(obj, name)()
        self.assertEqual(len(self.hits), len(self.guarded))

    def test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action(self):
        cases = [("down", "hostinger"), ("down", "k3s-hostinger"), ("down", "hub"), ("down", "k3d"),
                 ("down", ""), ("down", CANARY), (CANARY, "aws"), ("up", "hostinger"), ("up", "k3s-hostinger"),
                 ("down", "AWS"), ("down", "aws dry-run")]
        for index, (action, provider) in enumerate(cases):
            job_id = f"a1b2c3{index:02x}"
            job_dir = self._job(job_id)
            before = len(self.notifications)
            lifecycle._run_cluster(job_id, action, provider)
            self.assertEqual(self.hits, [], (action, provider))
            self.assertEqual((job_dir / "status").read_text(), "refused", (action, provider))
            self.assertFalse((job_dir / "output").exists(), (action, provider))
            self.assertEqual(len(self.notifications), before + 1)
            text = self.notifications[-1][1]
            self.assertNotIn(CANARY, text)
            if (action, provider) == ("down", "hostinger"):
                self.assertEqual(text, HOSTINGER_DOWN)
            if (action, provider) == ("up", "hostinger"):
                self.assertEqual(text, HOSTINGER_UP)
        self.assertIn("Unsupported cluster action", self.notifications[6][1])
        self.assertEqual((self.recorded, self.checked, self.cleaned, self.threads), ([], [], [], []))

    def test_run_cluster_down_pins_each_acg_provider(self):
        for index, provider in enumerate(("aws", "gcp", "az")):
            spawned, metrics = self._run_with_stub(f"a1b2c4{index:02x}", "down", provider)
            self.assertEqual(len(spawned), 1)
            self.assertEqual(spawned[0][0], ["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER=k3s-{provider}"])
            self.assertNotIn("hostinger", " ".join(spawned[0][0]))
            self.assertEqual(len(metrics), 1)
            self.assertEqual(self.hits, [])

    def test_run_cluster_down_scrubs_inherited_environment(self):
        inherited = {name: "k3s-hostinger" for name in SCRUBBED}
        with patch.dict(os.environ, inherited, clear=False):
            os.environ.pop("DRY_RUN", None)
            wet, _ = self._run_with_stub("a1b2c502", "down", "aws")
        for name in SCRUBBED:
            self.assertNotIn(name, sorted(wet[0][1]))
        self.assertIn("PATH", sorted(wet[0][1]))
        self.assertNotIn("DRY_RUN", sorted(wet[0][1]))

    def test_run_cluster_and_resume_refuse_an_inherited_dry_run_without_spawning(self):
        for index, action in enumerate(("down", "up")):
            job_id = f"a1b2c51{index}"
            with patch.dict(os.environ, {"DRY_RUN": "1"}, clear=False):
                spawned, metrics = self._run_with_stub(job_id, action, "aws")
            self.assertEqual((spawned, metrics), ([], []))
            self.assertEqual((lifecycle.JOB_DIR / job_id / "status").read_text(), "refused")
            self.assertIn("DRY_RUN", self.notifications[-1][1])
            self.assertIn("nothing ran", self.notifications[-1][1])
        with patch.dict(os.environ, {"DRY_RUN": ""}, clear=False):
            spawned, _ = self._run_with_stub("a1b2c513", "down", "aws")
        self.assertEqual(len(spawned), 1)
        with patch.dict(os.environ, {"DRY_RUN": "1"}, clear=False):
            spawned, _ = self._stubbed("a1b2c514", lambda: lifecycle._run_cluster_resume("a1b2c514", "aws"))
        self.assertEqual(spawned, [])
        self.assertEqual((lifecycle.JOB_DIR / "a1b2c514" / "status").read_text(), "refused")

    def test_run_cluster_down_ignores_trust_vault_ca(self):
        with patch.dict(os.environ, {"K3DM_ALLOW_GUI_SECURITY_AGENT": "1", "CLUSTER_PROVIDER": "k3s-hostinger"}):
            spawned, metrics = self._run_with_stub("a1b2c601", "down", "aws", trust_vault_ca=True)
        self.assertEqual(spawned[0][0], ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"])
        self.assertNotIn("K3DM_ALLOW_GUI_SECURITY_AGENT", sorted(spawned[0][1]))
        self.assertNotIn("CLUSTER_PROVIDER", sorted(spawned[0][1]))
        self.assertEqual(len(metrics), 1)
        self._job("a1b2c602")
        lifecycle._run_cluster("a1b2c602", "down", "hostinger", trust_vault_ca=True)
        self.assertEqual(self.hits, [])

    def test_run_cluster_up_is_unchanged_for_acg_providers_and_trust_only(self):
        with patch.dict(os.environ, {"CLUSTER_PROVIDER": "k3s-inherited"}):
            spawned, _ = self._run_with_stub("a1b2c701", "up", "aws")
            trust, _ = self._run_with_stub("a1b2c702", "up", "trust-vault-ca", trust_vault_ca=True)
        self.assertEqual(spawned[0][0], ["make", "up", "CLUSTER_PROVIDER=k3s-aws"])
        self.assertEqual(spawned[0][1]["CLUSTER_PROVIDER"], "k3s-inherited")
        self.assertNotIn("DRY_RUN", sorted(spawned[0][1]))
        self.assertEqual(trust[0][0], ["./bin/cluster-up", "--trust-vault-ca"])
        self.assertEqual(trust[0][1]["K3DM_ALLOW_GUI_SECURITY_AGENT"], "1")
        started = [text for _job_id, text in self.notifications if "started" in text]
        self.assertTrue(any("(trust-vault-ca)" in text for text in started))
        self.assertTrue(all("hostinger" not in text.lower() for _job_id, text in self.notifications))

    def test_run_cluster_wet_up_still_records_state_runs_checks_and_cleans_up_on_failure(self):
        self._run_with_stub("a1b2c811", "up", "aws")
        self.assertEqual(self.recorded, ["aws"])
        self.assertEqual([item[0] is lifecycle._run_post_provision_check for item in self.threads], [True])
        self.threads.clear()
        self._run_with_stub("a1b2c812", "up", "aws", rc=1)
        self.assertEqual([item[0] is lifecycle._run_cleanup for item in self.threads], [True])
        self.assertEqual(self.threads[0][1], ("a1b2c812", "aws"))

    def test_run_upgrade_acg_pins_the_provider_and_scrubs_the_environment(self):
        inherited = {name: "k3s-hostinger" for name in SCRUBBED}
        with patch.dict(os.environ, inherited, clear=False):
            spawned, _ = self._stubbed("a1b2c901", lambda: lifecycle._run_upgrade("a1b2c901", "1.2.3", "acg"))
        self.assertEqual([argv for argv, _env in spawned], [["make", "up", "CLUSTER_PROVIDER=k3s-aws"]])
        for name in SCRUBBED:
            self.assertNotIn(name, sorted(spawned[0][1]))
        self.assertIn("PATH", sorted(spawned[0][1]))
        self.assertEqual((lifecycle.JOB_DIR / "a1b2c901" / "status").read_text(), "success")
        self.assertEqual((lifecycle.JOB_DIR / "a1b2c901" / "action").read_text(), "up")
        self.assertTrue((lifecycle.JOB_DIR / "a1b2c901" / "pid").exists())

    def test_run_upgrade_infra_spawns_nothing(self):
        spawned, _ = self._stubbed("a1b2c902", lambda: lifecycle._run_upgrade("a1b2c902", "1.2.3", "infra"))
        self.assertEqual(spawned, [])
        self.assertEqual((lifecycle.JOB_DIR / "a1b2c902" / "status").read_text(), "success")
        self.assertFalse((lifecycle.JOB_DIR / "a1b2c902" / "action").exists())

    def test_run_upgrade_acg_already_at_version_writes_no_action(self):
        current_label = lifecycle._current_label
        lifecycle._current_label = lambda _env: "1.2.3"
        try:
            spawned, _ = self._stubbed("a1b2c904", lambda: lifecycle._run_upgrade("a1b2c904", "1.2.3", "acg"))
        finally:
            lifecycle._current_label = current_label
        job_dir = lifecycle.JOB_DIR / "a1b2c904"
        self.assertEqual(spawned, [])
        self.assertEqual((job_dir / "status").read_text(), "success")
        self.assertFalse((job_dir / "action").exists())

    def test_run_upgrade_acg_refuses_when_cluster_job_is_running(self):
        running_cluster_job = lifecycle._helpers["running_cluster_job"]
        lifecycle._helpers["running_cluster_job"] = lambda: ("other123", "down")
        try:
            spawned, _ = self._stubbed("a1b2c903", lambda: lifecycle._run_upgrade("a1b2c903", "1.2.3", "acg"))
        finally:
            lifecycle._helpers["running_cluster_job"] = running_cluster_job
        job_dir = lifecycle.JOB_DIR / "a1b2c903"
        self.assertEqual(spawned, [])
        self.assertEqual((job_dir / "status").read_text(), "refused")
        self.assertFalse((job_dir / "action").exists())
        self.assertIn("Cluster job already running: `other123` (down) — wait for it to finish",
                      (job_dir / "output").read_text())

    def test_run_cluster_resume_refuses_everything_but_one_acg_provider_first(self):
        for index, provider in enumerate(("hostinger", "k3s-hostinger", "hub", "", None, CANARY, "AWS")):
            job_id = f"a1b2ca{index:02x}"
            job_dir = self._job(job_id)
            before = len(self.notifications)
            lifecycle._run_cluster_resume(job_id, provider)
            self.assertEqual(self.hits, [], provider)
            self.assertEqual((job_dir / "status").read_text(), "refused")
            self.assertFalse((job_dir / "output").exists())
            self.assertEqual([text for _job, text in self.notifications[before:]], [RESUME_TEXT])
        self.assertEqual((self.recorded, self.checked, self.cleaned, self.threads), ([], [], [], []))

    def test_run_cluster_resume_still_pins_each_acg_provider(self):
        for index, provider in enumerate(("aws", "gcp", "az")):
            spawned, _ = self._stubbed(f"a1b2cb{index:02x}", lambda p=provider, i=index: lifecycle._run_cluster_resume(f"a1b2cb{i:02x}", p))
            self.assertEqual([argv for argv, _env in spawned],
                             [["make", "up", f"CLUSTER_PROVIDER=k3s-{provider}", "K3DM_RESUME=1"]])


if __name__ == "__main__":
    unittest.main()
