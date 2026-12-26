"""Offline tests for the webhook AI candidate fallback."""

import os
import io
import json
import logging
import stat
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import agent  # noqa: E402
# Avoid the auth module's import-time Keychain lookup; the helper is stubbed in each test.
from webhook import proc  # noqa: E402
_real_spawn_capture = proc._spawn_capture_text
proc._spawn_capture_text = lambda *_args, **_kwargs: (1, "", False)
from webhook import auth  # noqa: E402
proc._spawn_capture_text = _real_spawn_capture


class WebhookAIFallbackTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.bin_dir = Path(self.tmp.name)
        self.old_env = os.environ.copy()
        for key in (
            "K3DM_GEMINI_BIN", "K3DM_AI_BIN_ORDER", "K3DM_ANALYSIS_MODEL_GEMINI",
            "K3DM_AI_TOTAL_BUDGET_S", "K3DM_ANALYSIS_MODEL",
        ):
            os.environ.pop(key, None)
        os.environ["PATH"] = f"{self.bin_dir}:{self.old_env.get('PATH', '')}"
        os.environ["K3DM_AI_TOTAL_BUDGET_S"] = "30"
        os.environ["K3DM_AI_BIN_ORDER"] = "agy,gemini"
        self.old_model = agent.GEMINI_MODEL
        self.old_root = agent.REPO_ROOT
        agent.REPO_ROOT = str(ROOT)
        agent.GEMINI_MODEL = "gemini-4-neon-medium"
        self.key_patch = patch.object(auth, "_keychain_secret", return_value="TEST-GEMINI-KEY")
        self.security_patch = patch.object(auth, "_spawn_capture_text", side_effect=AssertionError("real security call"))
        self.key_patch.start()
        self.security_patch.start()
        if not hasattr(agent, "_LOG"):
            agent._LOG = logging.getLogger("webhook.agent")
            agent._LOG.propagate = False
        self.log_output = io.StringIO()
        self.log_handler = logging.StreamHandler(self.log_output)
        self.log_handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(name)s %(message)s"))
        agent._LOG.addHandler(self.log_handler)

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self.old_env)
        agent.GEMINI_MODEL = self.old_model
        agent.REPO_ROOT = self.old_root
        self.key_patch.stop()
        self.security_patch.stop()
        agent._LOG.removeHandler(self.log_handler)
        self.log_handler.close()
        self.tmp.cleanup()

    def fake(self, name, body):
        path = self.bin_dir / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(path.stat().st_mode | stat.S_IXUSR)
        return path

    def call(self, prompt="synthetic prompt"):
        return agent._call_gemini(prompt)

    def test_default_model_is_neon_medium_when_env_unset(self):
        code = "from webhook import agent; print(agent.GEMINI_MODEL)"
        env = os.environ.copy()
        env.pop("K3DM_ANALYSIS_MODEL", None)
        env["PYTHONPATH"] = str(ROOT / "scripts" / "lib")
        result = subprocess.run([sys.executable, "-c", code], env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "gemini-4-neon-medium")
        self.assertFalse(result.stdout.strip().startswith("gemini-3.8-flash"))
        env["K3DM_ANALYSIS_MODEL"] = "gemini-custom-x"
        result = subprocess.run([sys.executable, "-c", code], env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "gemini-custom-x")

    def test_fallback_success_records_failures_and_logs_once(self):
        self.fake("agy", 'echo "model gemini-2.5-flash is not recognized as a known model OUTPUT-SECRET-MARKER"; exit 0')
        self.fake("gemini", 'echo ANSWER-OK; exit 0')
        os.environ["K3DM_TEST_SECRET"] = "ENV-SECRET-MARKER"
        result = self.call("PROMPT-SECRET-MARKER")
        self.assertEqual(result, "ANSWER-OK")
        metadata = result.metadata
        self.assertEqual(metadata["status"], "success")
        self.assertNotIn("failure_class", metadata)
        self.assertEqual(metadata["candidate"], "gemini")
        self.assertEqual(metadata["failures"], ["agy: unknown-model"])
        self.assertEqual(set(metadata["failure_details"][0]), {"candidate", "category", "exit_code", "timed_out", "elapsed_s"})
        self.assertEqual(metadata["failure_details"][0]["candidate"], "agy")
        self.assertLessEqual(len(json.dumps(metadata)), 1200)
        records = self.log_output.getvalue().splitlines()
        self.assertEqual(len(records), 1)
        self.assertIn(" WARNING webhook.agent AI candidate fallback: agy: unknown-model — answered by gemini", records[0])
        for marker in ("PROMPT-SECRET-MARKER", "OUTPUT-SECRET-MARKER", "ENV-SECRET-MARKER"):
            self.assertNotIn(marker, self.log_output.getvalue())
            self.assertNotIn(marker, json.dumps(metadata))

    def test_pinned_path_candidate_logs_basename_only(self):
        secret_dir = self.bin_dir / "PATH-SECRET-MARKER-DIR"
        secret_dir.mkdir()
        pinned = secret_dir / "private-ai"
        pinned.write_text('#!/bin/sh\necho "model retired is not recognized as a known model"\nexit 0\n')
        pinned.chmod(pinned.stat().st_mode | stat.S_IXUSR)
        os.environ["K3DM_GEMINI_BIN"] = str(pinned)
        result = self.call()
        self.assertTrue(result.startswith("AI analysis unavailable"))
        self.assertIn("private-ai: unknown-model", self.log_output.getvalue())
        self.assertNotIn("PATH-SECRET-MARKER-DIR", self.log_output.getvalue())

    def test_healthy_first_candidate_logs_nothing(self):
        self.fake("agy", 'echo HEALTHY; exit 0')
        result = self.call()
        self.assertEqual(result, "HEALTHY")
        self.assertEqual(self.log_output.getvalue(), "")
        self.assertNotIn("failures", result.metadata)
        self.assertNotIn("failure_details", result.metadata)

    def test_unavailable_logs_one_line(self):
        self.fake("agy", 'echo "model retired is not recognized as a known model OUTPUT-SECRET-MARKER"; exit 0')
        self.fake("gemini", 'echo "not logged into Antigravity"; exit 1')
        os.environ["K3DM_TEST_SECRET"] = "ENV-SECRET-MARKER"
        result = self.call("PROMPT-SECRET-MARKER")
        self.assertEqual(result, "AI analysis unavailable — agy: unknown-model; gemini: not-logged-in")
        records = self.log_output.getvalue().splitlines()
        self.assertEqual(len(records), 1)
        self.assertIn(" ERROR webhook.agent AI analysis unavailable: agy: unknown-model; gemini: not-logged-in", records[0])
        for marker in ("PROMPT-SECRET-MARKER", "OUTPUT-SECRET-MARKER", "ENV-SECRET-MARKER"):
            self.assertNotIn(marker, records[0])

    def test_fallback_happens(self):
        self.fake("agy", 'echo "Authentication required. Please visit the URL to log in:"; echo "https://accounts.google.com/o/oauth2/auth?state=abc"; exit 1')
        self.fake("gemini", 'echo PONG; exit 0')
        self.assertEqual(self.call(), "PONG")

    def test_no_oauth_url_escapes(self):
        self.fake("agy", 'echo "Authentication required. Please visit the URL to log in:"; echo "https://accounts.google.com/o/oauth2/auth?state=abc"; exit 1')
        self.fake("gemini", 'echo "not logged into Antigravity"; exit 1')
        result = self.call()
        self.assertTrue(result.startswith("AI analysis unavailable"))
        self.assertIn("not-logged-in", result)
        self.assertNotIn("accounts.google.com", result)

    def test_unavailable_result_carries_safe_failure_metadata(self):
        self.fake("agy", 'echo "Authentication required. Please visit the URL"; exit 1')
        self.fake("gemini", 'echo "not logged into Antigravity"; exit 1')
        result = self.call()
        self.assertEqual(result.metadata["status"], "failed")
        self.assertEqual(result.metadata["failure_class"], "summary_model_unavailable")
        self.assertIn("agy: not-logged-in", result.metadata["failures"])
        self.assertIn("gemini: not-logged-in", result.metadata["failures"])
        first = result.metadata["failure_details"][0]
        self.assertEqual(first["candidate"], "agy")
        self.assertEqual(first["exit_code"], 1)
        self.assertIsInstance(first["elapsed_s"], float)
        self.assertFalse(first["timed_out"])

    def test_nonzero_exit_is_failure_even_with_answer_like_output(self):
        self.fake("agy", 'echo "STALLED — waiting on a pod"; exit 1')
        self.fake("gemini", 'echo PROGRESSING; exit 0')
        self.assertEqual(self.call(), "PROGRESSING")

    def test_pinned_candidate_disables_fallback(self):
        agy = self.fake("agy", 'echo "Authentication required. Please visit the URL"; exit 1')
        marker = self.bin_dir / "gemini-called"
        self.fake("gemini", f'touch "{marker}"; echo PROGRESSING; exit 0')
        os.environ["K3DM_GEMINI_BIN"] = str(agy)
        result = self.call()
        self.assertTrue(result.startswith("AI analysis unavailable"))
        self.assertFalse(marker.exists())

    def test_trust_gate_is_classified_and_falls_back(self):
        self.fake("agy", 'echo "Gemini CLI is not running in a trusted directory"; exit 55')
        self.fake("gemini", 'echo TRUSTED; exit 0')
        self.assertEqual(self.call(), "TRUSTED")

    def test_model_drift_is_classified_even_with_zero_exit(self):
        self.fake("agy", 'echo "model gemini-2.5-flash is not recognized as a known model"; exit 0')
        self.fake("gemini", 'echo RECOVERED; exit 0')
        self.assertEqual(self.call(), "RECOVERED")

    def test_healthy_first_candidate_does_not_spawn_second(self):
        marker = self.bin_dir / "gemini-called"
        self.fake("agy", 'echo HEALTHY; exit 0')
        self.fake("gemini", f'touch "{marker}"; echo SECOND; exit 0')
        self.assertEqual(self.call(), "HEALTHY")
        self.assertFalse(marker.exists())

    def test_candidate_argv_shape(self):
        agy_args = self.bin_dir / "agy.args"
        gemini_args = self.bin_dir / "gemini.args"
        self.fake("agy", f'printf "%s\\n" "$@" > "{agy_args}"; exit 1')
        self.fake("gemini", f'printf "%s\\n" "$@" > "{gemini_args}"; echo OK; exit 0')
        self.assertEqual(self.call(), "OK")
        self.assertIn("--model\ngemini-4-neon-medium", agy_args.read_text())  # agent-audit: allow assert-removed Flash default replaced by Neon (spec change 4)
        self.assertIn("--skip-trust", gemini_args.read_text())
        self.assertIn(f"--admin-policy\n{ROOT / 'scripts/etc/webhook/gemini-no-tools.toml'}\n", gemini_args.read_text())
        self.assertNotIn("--model", gemini_args.read_text())

        os.environ["K3DM_ANALYSIS_MODEL_GEMINI"] = "gemini-custom"
        gemini_args.unlink()
        self.assertEqual(self.call(), "OK")
        self.assertIn("--model\ngemini-custom", gemini_args.read_text())

    def test_default_order_is_gemini_then_agy(self):
        os.environ.pop("K3DM_AI_BIN_ORDER", None)
        self.assertEqual([name for name, _ in agent._ai_candidates()], ["gemini", "agy"])

    def test_gemini_key_uses_the_keychain_without_running_security_in_tests(self):
        self.assertEqual(agent._gemini_key(), "TEST-GEMINI-KEY")
        auth._spawn_capture_text.assert_not_called()
        auth._keychain_secret.assert_called_once_with("k3dm-gemini-api-key")

    def test_gemini_without_a_key_is_not_started(self):
        os.environ["K3DM_AI_BIN_ORDER"] = "gemini,agy"
        marker = self.bin_dir / "gemini-called"
        self.fake("gemini", f'touch "{marker}"; echo NO; exit 0')
        self.fake("agy", 'echo AGY-ANSWER; exit 0')
        with patch.object(auth, "_keychain_secret", return_value=""):
            result = self.call()
        self.assertEqual(result, "AGY-ANSWER")
        self.assertFalse(marker.exists())
        self.assertIn("gemini: no-key", result.metadata["failures"])

    def test_gemini_without_the_policy_file_is_not_started(self):
        os.environ["K3DM_AI_BIN_ORDER"] = "gemini,agy"
        marker = self.bin_dir / "gemini-called"
        self.fake("gemini", f'touch "{marker}"; echo NO; exit 0')
        self.fake("agy", 'echo AGY-ANSWER; exit 0')
        original = agent.REPO_ROOT
        agent.REPO_ROOT = str(self.bin_dir / "missing-repo")
        try:
            result = self.call()
        finally:
            agent.REPO_ROOT = original
        self.assertEqual(result, "AGY-ANSWER")
        self.assertIn("gemini: no-policy", result.metadata["failures"])
        self.assertFalse(marker.exists())

    def test_a_policy_that_does_not_deny_every_tool_is_no_policy(self):
        os.environ["K3DM_AI_BIN_ORDER"] = "gemini,agy"
        marker = self.bin_dir / "gemini-called"
        self.fake("gemini", f'touch "{marker}"; echo GEMINI-ANSWER; exit 0')
        self.fake("agy", 'echo AGY-ANSWER; exit 0')
        policy = self.bin_dir / "repo/scripts/etc/webhook/gemini-no-tools.toml"
        policy.parent.mkdir(parents=True)
        agent.REPO_ROOT = str(self.bin_dir / "repo")
        deny = '[[rule]]\ntoolName = "*"\ndecision = "deny"\npriority = 999\n'
        for text in ("", "not toml [", "rule = 1\n", deny.replace("*", "read_file"), deny.replace("deny", "allow"),
                     deny + '[[rule]]\ntoolName = "read_file"\ndecision = "allow"\npriority = 1000\n'):
            with self.subTest(text=text):
                policy.write_text(text)
                result = self.call()
                self.assertEqual(result, "AGY-ANSWER")
                self.assertIn("gemini: no-policy", result.metadata["failures"])
                self.assertFalse(marker.exists())
        policy.write_text(deny)
        self.assertEqual(self.call(), "GEMINI-ANSWER")

    def test_a_program_that_is_not_installed_gets_no_time(self):
        os.environ["K3DM_AI_TOTAL_BUDGET_S"] = "15"
        self.fake("gemini", 'echo GEMINI-ANSWER; exit 0')
        with patch.object(agent, "_ai_candidates", return_value=[("gemini", [str(self.bin_dir / "gemini")]), ("agy", None)]):
            self.assertEqual(self.call(), "GEMINI-ANSWER")

    def test_a_hanging_first_program_leaves_time_for_the_second(self):
        self.fake("gemini", 'exec sleep 60')
        self.fake("agy", 'sleep 10; echo AGY-ANSWER; exit 0')
        os.environ["K3DM_AI_BIN_ORDER"] = "gemini,agy"
        os.environ["K3DM_AI_TOTAL_BUDGET_S"] = "30"
        started = __import__("time").monotonic()
        result = self.call()
        self.assertEqual(result, "AGY-ANSWER")
        elapsed = __import__("time").monotonic() - started
        self.assertLess(elapsed, 30)  # agent-audit: allow assert-removed stricter flag check above; the limit is the total time
        self.assertGreaterEqual(result.metadata["failure_details"][0]["elapsed_s"], 17)
        self.assertTrue(result.metadata["failure_details"][0]["timed_out"])

    def test_an_answer_with_the_key_is_dropped(self):
        os.environ["K3DM_AI_BIN_ORDER"] = "gemini,agy"
        self.fake("gemini", 'printf "%s\\n" "$GEMINI_API_KEY"; exit 0')
        self.fake("agy", 'echo AGY-CLEAN; exit 0')
        result = self.call()
        self.assertEqual(result, "AGY-CLEAN")
        self.assertNotIn("TEST-GEMINI-KEY", str(result))
        self.assertNotIn("TEST-GEMINI-KEY", json.dumps(result.metadata))
        self.assertNotIn("TEST-GEMINI-KEY", self.log_output.getvalue())
        self.assertIn("gemini: leaked-key", result.metadata["failures"])
        self.fake("gemini", 'exit 1')
        self.fake("agy", 'echo TEST-GEMINI-KEY; exit 0')
        result = self.call()
        self.assertIn("agy: leaked-key", str(result))
        self.assertNotIn("TEST-GEMINI-KEY", str(result))
        self.fake("agy", 'echo AGY-CLEAN; exit 0')
        with patch.object(auth, "_keychain_secret", return_value=""):
            self.assertEqual(self.call(), "AGY-CLEAN")

    def test_the_policy_file_denies_every_tool(self):
        import tomllib
        policy = ROOT / "scripts/etc/webhook/gemini-no-tools.toml"
        data = tomllib.loads(policy.read_text())
        self.assertEqual(data, {"rule": [{"toolName": "*", "decision": "deny", "priority": 999}]})

    def test_lines_of_the_program_are_not_in_the_answer(self):
        os.environ["K3DM_AI_BIN_ORDER"] = "agy"
        self.fake("agy", "printf '%s\\n' 'Warning: terminal' '[STARTUP] cleanup skipped' PONG; exit 0")
        self.assertEqual(self.call(), "PONG")
        self.fake("agy", "printf '%s\\n' 'Warning: terminal' '[STARTUP] cleanup skipped'; exit 0")
        result = self.call()
        self.assertTrue(result.startswith("AI analysis unavailable — agy: no-output"))
        self.fake("agy", "printf '%s\\n' 'Warning: terminal' 'Root cause: a crash loop.' 'Warning: Readiness probe failed' 'Next: the logs.'; exit 0")
        self.assertEqual(self.call(), "Root cause: a crash loop.\nWarning: Readiness probe failed\nNext: the logs.")


if __name__ == "__main__":
    unittest.main()
