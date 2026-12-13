#!/usr/bin/env python3
"""Structural and equality guards for webhook authorization policy."""
import importlib.util
import io
import json
import sys
import tempfile
from importlib.machinery import SourceFileLoader
import unittest
from unittest.mock import patch
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(_ROOT / "scripts" / "lib"))
from webhook import policy
import webhook.auth as auth
from webhook.auth import _resolve_token_role
_WEBHOOK = _ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook", _WEBHOOK, loader=SourceFileLoader("k3dm_webhook", str(_WEBHOOK))
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)


class WebhookPolicyTests(unittest.TestCase):
    def test_resolve_token_role(self):
        with patch.object(auth, "_get_token", return_value="admin-tok"), \
                patch.object(auth, "_get_reader_token", return_value="reader-tok"), \
                patch.object(auth, "_get_cloud_runner_token", return_value="cloud-runner-tok"):
            self.assertEqual(_resolve_token_role("admin-tok"), "admin")
            self.assertEqual(_resolve_token_role("reader-tok"), "reader")
            self.assertEqual(_resolve_token_role("cloud-runner-tok"), "cloud-runner")
            self.assertIsNone(_resolve_token_role("unknown-tok"))
            self.assertIsNone(_resolve_token_role(""))

    def test_resolve_token_role_prefers_admin_when_tokens_match(self):
        with patch.object(auth, "_get_token", return_value="same-tok"), \
                patch.object(auth, "_get_reader_token", return_value="same-tok"), \
                patch.object(auth, "_get_cloud_runner_token", return_value="same-tok"):
            self.assertEqual(_resolve_token_role("same-tok"), "admin")

    def test_cloud_runner_token_uses_env_fake_without_keychain_or_token_output(self):
        with patch.dict(auth.os.environ, {"K3DM_WEBHOOK_TOKEN_CLOUD_RUNNER": "test-runner-token"}, clear=False), \
                patch.object(auth, "_keychain_secret", side_effect=AssertionError("keychain access")):
            self.assertEqual(auth._get_cloud_runner_token(), "test-runner-token")

    def test_cloud_runner_authorization_is_exactly_the_two_target_set(self):
        self.assertNotIn("cloud-runner", policy._ROLE_LEVELS)
        self.assertEqual(policy.CLOUD_RUNNER_TARGETS, {"e2e-remote", "e2e", "e2e-sandbox"})
        self.assertEqual(policy.CLOUD_RUNNER_LIFECYCLE, {"cluster-up@aws", "cluster-down@aws"})
        for target in ("e2e-remote", "e2e"):
            with self.subTest(target=target):
                self.assertTrue(policy._policy_allows("cloud-runner", policy._action_policy("/api/v1/make", {"target": target})))
        # agent-audit: allow assert-removed e2e-sandbox moved from denied to allowed by spec
        for target in ("test-pytest", "e2e-sandbox-provision", "e2e-replay",
                       "e2e-runner-unlock", "cleanup-stale-sandbox", "sync-apps",
                       "up", "down", "fix-delete-pod"):
            with self.subTest(target=target):
                self.assertFalse(policy._policy_allows("cloud-runner", policy._action_policy("/api/v1/make", {"target": target})))
        self.assertTrue(policy._policy_allows(
            "cloud-runner", policy._action_policy("/api/v1/make", {"target": "e2e-sandbox"})))

    def test_cloud_runner_only_matches_make_policy_names(self):
        self.assertFalse(policy._policy_allows("cloud-runner", {"name": "e2e", "min_role": "reader"}))
        self.assertTrue(policy._policy_allows("cloud-runner", {"name": "make:e2e", "min_role": "operator"}))

    def test_cloud_runner_lifecycle_capability_binds_provider(self):
        route = wh._POST_ROUTES["/api/v1/cluster"]
        for action in ("up", "down"):
            for provider in ("hostinger", "", "AWS", "gcp"):
                body = {"action": action}
                if provider:
                    body["provider"] = provider
                with self.subTest(action=action, provider=provider):
                    self.assertFalse(policy._policy_allows(
                        "cloud-runner", wh.effective_policy(route, "/api/v1/cluster", body)))
            self.assertTrue(policy._policy_allows(
                "cloud-runner", wh.effective_policy(
                    route, "/api/v1/cluster", {"action": action, "provider": "aws"})))
        self.assertFalse(policy._policy_allows(
            "cloud-runner", wh.effective_policy(route, "/api/v1/cluster", {"action": "kill"})))

    def test_reader_cannot_use_sandbox_lifecycle_policies(self):
        route = wh._POST_ROUTES["/api/v1/cluster"]
        for action in ("up", "down"):
            with self.subTest(action=action):
                self.assertFalse(policy._policy_allows(
                    "reader", wh.effective_policy(
                        route, "/api/v1/cluster", {"action": action, "provider": "aws"})))

    def test_trust_vault_ca_action_requires_admin(self):
        route = {"handler": "cluster", "min_role": "reader", "action_name": "cluster"}
        policy_result = policy.effective_policy(
            route, "/api/v1/cluster", {"action": "trust-vault-ca"})
        self.assertFalse(policy._policy_allows("reader", policy_result))
        self.assertEqual(policy_result, {
            "name": "cluster-trust-vault-ca", "min_role": "admin"
        })
        self.assertTrue(policy._policy_allows("admin", policy_result))

    def test_trust_vault_ca_flag_requires_admin_and_is_not_cluster_up(self):
        route = {"handler": "cluster", "min_role": "reader", "action_name": "cluster"}
        policy_result = policy.effective_policy(
            route, "/api/v1/cluster",
            {"action": "up", "provider": "aws", "trust_vault_ca": True})
        self.assertEqual(policy_result["min_role"], "admin")
        self.assertNotEqual(policy_result["name"], "cluster-up")
        self.assertFalse(policy._policy_allows("cloud-runner", policy_result))
        self.assertTrue(policy._policy_allows("admin", policy_result))

    def test_trust_vault_ca_truthy_flag_matches_webhook_bool(self):
        route = {"handler": "cluster", "min_role": "reader", "action_name": "cluster"}
        for flag in (1, "true"):
            with self.subTest(flag=flag):
                policy_result = policy.effective_policy(
                    route, "/api/v1/cluster", {"action": "up", "trust_vault_ca": flag})
                self.assertEqual(policy_result["name"], "cluster-trust-vault-ca")
                self.assertEqual(policy_result["min_role"], "admin")

    def test_cluster_up_down_kill_policies_remain_unchanged(self):
        route = {"handler": "cluster", "min_role": "reader", "action_name": "cluster"}
        expected = {"up": "admin", "down": "admin", "kill": "operator"}
        for action, role in expected.items():
            with self.subTest(action=action):
                result = policy.effective_policy(
                    route, "/api/v1/cluster", {"action": action})
                self.assertEqual(result["min_role"], role)

    def test_reader_token_role_is_ceiling_without_header(self):
        self.assertEqual(wh._request_role({}, "reader"), "reader")

    def test_reader_token_role_caps_admin_header(self):
        self.assertEqual(wh._request_role({"X-K3DM-Role": "admin"}, "reader"), "reader")

    def test_admin_token_role_still_allows_header_narrowing(self):
        self.assertEqual(wh._request_role({"X-K3DM-Role": "reader"}, "admin"), "reader")

    def test_request_role_default_behavior_is_unchanged(self):
        cases = [({}, "admin"), ({"X-K3DM-Role": "admin"}, "admin"),
                 ({"X-K3DM-Role": "reader"}, "reader"),
                 ({"X-K3DM-Role": "bogus"}, "reader")]
        for headers, expected in cases:
            with self.subTest(headers=headers):
                self.assertEqual(wh._request_role(headers), expected)

    def test_reader_token_cannot_reach_operator_make_target(self):
        self.assertEqual(wh._effective_make_role({}, {"target": "fix-sync"}, "reader"), "reader")
        self.assertFalse(policy._policy_allows("reader", policy._action_policy("/api/v1/make", {"target": "e2e-remote"})))

    def test_get_role_gate_uses_copied_route_table(self):
        routes = dict(wh._GET_ROUTES)
        routes["/api/v1/above-reader"] = {
            "handler": "synthetic", "min_role": "operator", "action_name": "synthetic"
        }

        class Request:
            path = "/api/v1/above-reader"
            headers = {}
            _token_role = "reader"

            def __init__(self):
                self.responses = []

            def _auth(self):
                return True

            def _json(self, code, response):
                self.responses.append((code, response))

        request = Request()
        with patch.object(wh, "_GET_ROUTES", routes), \
                patch.object(wh, "_rate_limited", return_value=False):
            wh._Handler.do_GET(request)
        self.assertEqual(request.responses, [(403, {"error": "forbidden"})])

        request = Request()
        request.path = "/api/v1/health"
        with patch.object(wh, "_GET_ROUTES", routes), \
                patch.object(wh, "_rate_limited", return_value=False), \
                patch.object(wh, "_smoke_test_services", return_value=[]):
            request._token_role = None
            wh._Handler.do_GET(request)
        self.assertEqual(request.responses[0][0], 200)

    def test_get_role_gate_covers_health_query_string_form(self):
        routes = dict(wh._GET_ROUTES)
        routes["/api/v1/health"] = {
            "handler": "health", "min_role": "operator", "action_name": "health"
        }

        class Request:
            path = "/api/v1/health?quick=1"
            headers = {}
            _token_role = "reader"

            def __init__(self):
                self.responses = []

            def _auth(self):
                return True

            def _json(self, code, response):
                self.responses.append((code, response))

        request = Request()
        with patch.object(wh, "_GET_ROUTES", routes), \
                patch.object(wh, "_rate_limited", return_value=False), \
                patch.object(wh, "_smoke_test_services", return_value=[]):
            wh._Handler.do_GET(request)
        self.assertEqual(request.responses, [(403, {"error": "forbidden"})])

    def test_route_table_every_entry_declares_valid_min_role(self):
        valid_roles = {"reader", "operator", "admin"}
        routes = {**wh._POST_ROUTES, **wh._GET_ROUTES}
        self.assertTrue(routes)
        for path, route in routes.items():
            with self.subTest(path=path):
                self.assertIn("min_role", route)
                self.assertIn(route["min_role"], valid_roles)

    def test_effective_authorization_pairs_match_baseline(self):
        expected_static = {
            "/api/v1/argocd-upgrade": "admin",
            "/api/v1/cve-remediate": "operator",
            "/api/v1/cluster-status": "reader",
            "/api/v1/diagnostics": "reader",
            "/api/v1/hostinger-status": "reader",
            "/api/v1/cluster-refresh": "operator",
            "/api/v1/cluster-resume": "admin",
            "/api/v1/cleanup-stale-sandbox": "admin",
            "/api/v1/analyze": "operator",
            "/api/v1/ask": "reader",
        }
        for path, expected_role in expected_static.items():
            with self.subTest(path=path):
                self.assertEqual(wh._action_policy(path, {}), {"name": path.rsplit("/", 1)[-1], "min_role": expected_role})

        dynamic = (
            ("/api/v1/cluster", {"action": "kill"}, "operator"),
            ("/api/v1/cluster", {"action": "up"}, "admin"),
            ("/api/v1/cluster", {"action": "down"}, "admin"),
            ("/api/v1/make", {"target": "unknown"}, "reader"),
        )
        for path, body, expected_role in dynamic:
            with self.subTest(path=path, body=body):
                self.assertEqual(wh._action_policy(path, body)["min_role"], expected_role)

    def test_effective_policy_matches_the_measured_table(self):
        expected_floors = {
            "/api/v1/argocd-upgrade": "admin",
            "/api/v1/cve-remediate": "operator",
            "/api/v1/cluster": "reader",
            "/api/v1/cluster-status": "reader",
            "/api/v1/diagnostics": "reader",
            "/api/v1/hostinger-status": "reader",
            "/api/v1/cluster-refresh": "operator",
            "/api/v1/cluster-resume": "admin",
            "/api/v1/cleanup-stale-sandbox": "admin",
            "/api/v1/make": "reader",
            "/api/v1/analyze": "operator",
            "/api/v1/ask": "reader",
            "/api/v1/health": "reader",
            "/api/v1/status/": "reader",
        }
        expected = [
            (("/api/v1/argocd-upgrade", {}), {"name": "argocd-upgrade", "min_role": "admin"}),
            (("/api/v1/cve-remediate", {}), {"name": "cve-remediate", "min_role": "operator"}),
            (("/api/v1/cluster", {"action": "up"}), {"name": "cluster-up", "min_role": "admin", "provider": ""}),
            (("/api/v1/cluster", {"action": "down"}), {"name": "cluster-down", "min_role": "admin", "provider": ""}),
            (("/api/v1/cluster", {"action": "kill"}), {"name": "cluster-kill", "min_role": "operator"}),
            (("/api/v1/cluster", {"action": "other"}), {"name": "cluster", "min_role": "reader"}),
            (("/api/v1/cluster-status", {}), {"name": "cluster-status", "min_role": "reader"}),
            (("/api/v1/diagnostics", {}), {"name": "diagnostics", "min_role": "reader"}),
            (("/api/v1/hostinger-status", {}), {"name": "hostinger-status", "min_role": "reader"}),
            (("/api/v1/cluster-refresh", {}), {"name": "cluster-refresh", "min_role": "operator"}),
            (("/api/v1/cluster-resume", {}), {"name": "cluster-resume", "min_role": "admin"}),
            (("/api/v1/cleanup-stale-sandbox", {}), {"name": "cleanup-stale-sandbox", "min_role": "admin"}),
            (("/api/v1/make", {"target": "fix-list"}), {"name": "make:fix-list", "min_role": "reader"}),
            (("/api/v1/make", {"target": "unknown"}), {"name": "make:unknown", "min_role": "reader"}),
            (("/api/v1/analyze", {}), {"name": "analyze", "min_role": "operator"}),
            (("/api/v1/ask", {}), {"name": "ask", "min_role": "reader"}),
            (("/api/v1/health", {}), {"name": "health", "min_role": "reader"}),
            (("/api/v1/status/", {}), {"name": "status", "min_role": "reader"}),
        ]
        for (path, body), expected_policy in expected:
            with self.subTest(path=path, body=body):
                route = {**wh._POST_ROUTES, **wh._GET_ROUTES}[path]
                self.assertEqual(route["min_role"], expected_floors[path])
                self.assertEqual(wh.effective_policy(route, path, body), expected_policy)

    def test_a_route_with_no_dynamic_policy_still_has_a_floor(self):
        routes = dict(wh._POST_ROUTES)
        routes["/api/v1/synthetic"] = {
            "handler": "synthetic", "min_role": "operator", "action_name": "synthetic"
        }
        self.assertEqual(
            wh.effective_policy(routes["/api/v1/synthetic"], "/api/v1/synthetic", {}),
            {"name": "synthetic", "min_role": "operator"},
        )

    def test_strictest_role_picks_the_highest_and_defaults_closed(self):
        self.assertEqual(wh.strictest_role("reader", "admin"), "admin")
        self.assertEqual(wh.strictest_role("operator", None), "operator")
        self.assertEqual(wh.strictest_role(None, None), "admin")
        self.assertEqual(wh.strictest_role("nonsense"), "admin")

    def test_normalize_actor_role_fails_closed(self):
        for role in ("", "nonsense", None, "  "):
            with self.subTest(role=role):
                self.assertEqual(policy._normalize_actor_role(role), "reader")
        self.assertEqual(policy._normalize_actor_role("ADMIN"), "admin")
        self.assertEqual(policy._normalize_actor_role("  operator  "), "operator")

    def test_role_allows_is_asymmetric(self):
        self.assertFalse(policy._role_allows("nonsense", "operator"))
        self.assertFalse(policy._role_allows("reader", "nonsense"))

    def test_normalize_role_still_defaults_to_admin(self):
        self.assertEqual(policy._normalize_role("nonsense"), "admin")

    def test_strictest_role_is_unchanged(self):
        self.assertEqual(policy.strictest_role(), "admin")
        self.assertEqual(policy.strictest_role("reader", None), "reader")

    def test_audit_records_the_actor_role_fail_closed(self):
        with tempfile.TemporaryDirectory() as audit_dir, patch.object(policy, "AUDIT_DIR", Path(audit_dir)):
            policy._audit_remote_action("/api/v1/ask", "ask", "actor", "nonsense", False)
            line = (Path(audit_dir) / "remote-operator.jsonl").read_text(encoding="utf-8").strip()
        self.assertEqual(json.loads(line)["role"], "reader")

    def test_current_call_sites_are_unaffected(self):
        expected = {
            ("reader", "operator"): False,
            ("operator", "operator"): True,
            ("admin", "admin"): True,
            ("reader", "reader"): True,
            ("operator", "admin"): False,
        }
        for (actual, required), result in expected.items():
            with self.subTest(actual=actual, required=required):
                self.assertEqual(policy._role_allows(actual, required), result)

    def test_every_route_declares_a_floor_and_dynamic_routes_say_so(self):
        valid_roles = {"reader", "operator", "admin"}
        routes = {**wh._POST_ROUTES, **wh._GET_ROUTES}
        dynamic_paths = {"/api/v1/cluster", "/api/v1/make"}
        for path, route in routes.items():
            with self.subTest(path=path):
                self.assertIn("min_role", route)
                self.assertIn(route["min_role"], valid_roles)
                if path in dynamic_paths:
                    self.assertIsInstance(route.get("dynamic"), str)
                    self.assertTrue(route["dynamic"])

    def test_audit_is_written_exactly_once_per_request(self):
        class Request:
            def __init__(self, body, role=None):
                self.path = "/api/v1/cluster"
                self.headers = {"Content-Length": str(len(body))}
                if role is not None:
                    self.headers["X-K3DM-Role"] = role
                self.rfile = io.BytesIO(body)
                self.responses = []

            def _auth(self):
                return True

            def _json(self, code, response):
                self.responses.append((code, response))

        def drive(body, role=None):
            request = Request(json.dumps(body).encode(), role)
            with patch.object(wh._Handler, "_auth", Request._auth), patch.object(wh._Handler, "_json", Request._json), patch.object(wh, "_audit_remote_action") as audit:
                wh._Handler.do_POST(request)
            return request, audit

        # agent-audit: allow assert-removed replaced: a request answered 400 is now audited as denied, not allowed
        refused, refused_audit = drive({"action": "other"}, "reader")
        self.assertEqual(len(refused_audit.call_args_list), 1)
        self.assertFalse(refused_audit.call_args.args[4])
        self.assertEqual(refused.responses[0][0], 400)

        denied, denied_audit = drive({"action": "kill"}, "reader")
        self.assertEqual(len(denied_audit.call_args_list), 1)
        self.assertFalse(denied_audit.call_args.args[4])
        self.assertEqual(denied.responses[0][0], 403)

        no_dynamic, no_dynamic_audit = drive({"action": "other"}, "reader")
        self.assertEqual(len(no_dynamic_audit.call_args_list), 1)
        self.assertFalse(no_dynamic_audit.call_args.args[4])
        self.assertEqual(no_dynamic.responses[0][0], 400)


if __name__ == "__main__":
    unittest.main()
