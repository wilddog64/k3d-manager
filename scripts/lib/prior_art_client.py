#!/usr/bin/env python3
"""Bounded, best-effort client for the hub's prior-art lookup."""

import argparse
import http.client
import json
import math
import os
import re
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _read_token(timeout):
    result = subprocess.run(
        ["/usr/bin/security", "find-generic-password", "-a", "k3dm", "-s", "k3dm-webhook-token-reader", "-w"],
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if result.returncode != 0:
        return None
    return result.stdout


def _base_url(value):
    raw = value or "http://127.0.0.1:19443"
    if any(ord(char) < 33 or ord(char) == 127 for char in raw) or any(char in raw for char in "@?#"):
        return None
    try:
        parsed = urllib.parse.urlsplit(raw)
        port = parsed.port
    except ValueError:
        return None
    if parsed.scheme != "http" or parsed.hostname != "127.0.0.1" or port is None or not 1 <= port <= 65535:
        return None
    if parsed.path not in ("", "/") or parsed.query or parsed.fragment or parsed.username is not None:
        return None
    return "http://127.0.0.1:%d" % port


def _transport_reason(exc):
    if isinstance(exc, (TimeoutError, socket.timeout)):
        return "timeout"
    if isinstance(exc, urllib.error.URLError):
        return "timeout" if isinstance(exc.reason, (TimeoutError, socket.timeout)) else "forward_down"
    if isinstance(exc, (ConnectionError, http.client.HTTPException)):
        return "forward_down"
    return None


def _remaining(clock, start, budget):
    return budget - (clock() - start)


def _read_json_response(response):
    body = response.read(262144)
    try:
        value = json.loads(body.decode("utf-8") if isinstance(body, bytes) else body)
    except (UnicodeDecodeError, json.JSONDecodeError, TypeError):
        return None
    return value if isinstance(value, dict) else None


def _parse_results(output, k):
    if not isinstance(output, str):
        return None
    try:
        data = json.loads(output)
    except (json.JSONDecodeError, TypeError):
        return None
    if not isinstance(data, list):
        return None
    results = []
    optional = ("title", "url", "priority", "state")
    for item in data:
        if not isinstance(item, dict):
            return None
        path = item.get("path")
        score = item.get("score")
        if not isinstance(path, str) or not path or isinstance(score, bool) or not isinstance(score, (int, float)):
            return None
        try:
            finite_score = math.isfinite(score)
        except (OverflowError, TypeError):
            finite_score = False
        if not finite_score:
            return None
        result = {"score": score, "path": path}
        for key in optional:
            if key in item:
                if not isinstance(item[key], str):
                    return None
                result[key] = item[key]
        indexed_at = item.get("corpus_indexed_at")
        if (isinstance(indexed_at, str) and re.fullmatch(
                r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", indexed_at)):
            result["corpus_indexed_at"] = indexed_at
        results.append(result)
    return results[:k]


def lookup(query, k=5, budget_seconds=30, *, base_url=None, token_reader=None,
           opener=None, clock=time.monotonic, sleep=time.sleep):
    """Return ("ok", results) or ("unavailable", reason), without raising."""
    try:
        url = _base_url(base_url if base_url is not None else os.environ.get("K3DM_PRIOR_ART_URL"))
        if url is None:
            return "unavailable", "bad_config"
        if (isinstance(k, bool) or not isinstance(k, int) or not 1 <= k <= 10
                or isinstance(budget_seconds, bool) or not isinstance(budget_seconds, (int, float))
                or not 0 < budget_seconds <= 300 or not math.isfinite(budget_seconds)
                or not isinstance(query, str)):
            return "unavailable", "bad_request"
        normalized = re.sub(r" +", " ", "".join(c if " " <= c <= "~" else " " for c in query)).strip()[:200].strip()
        if not normalized:
            return "unavailable", "empty_query"

        start = clock()
        remaining = _remaining(clock, start, budget_seconds)
        if remaining <= 0:
            return "unavailable", "timeout"
        reader = token_reader or _read_token
        try:
            token = reader(max(0.1, min(5, remaining)))
        except (OSError, subprocess.TimeoutExpired):
            return "unavailable", "no_credential"
        except Exception:
            return "unavailable", "internal"
        if not isinstance(token, str) or not token.strip():
            return "unavailable", "no_credential"
        token = token.strip()
        if _remaining(clock, start, budget_seconds) <= 0:
            return "unavailable", "timeout"
        http = opener or urllib.request.build_opener(urllib.request.ProxyHandler({}), _NoRedirect())

        def request(method, endpoint, data=None):
            remaining_now = _remaining(clock, start, budget_seconds)
            if remaining_now <= 0:
                return "timeout", None, None
            headers = {"Authorization": "Bearer " + token}
            if data is not None:
                headers["Content-Type"] = "application/json"
            req = urllib.request.Request(url + endpoint, data=data, headers=headers, method=method)
            try:
                response = http.open(req, timeout=max(0.1, min(5, remaining_now)))
            except urllib.error.HTTPError as exc:
                return None, exc.code, None
            except Exception as exc:
                reason = _transport_reason(exc)
                return (reason or "internal"), None, None
            try:
                code = getattr(response, "status", response.getcode())
                body = _read_json_response(response)
            except Exception as exc:
                return _transport_reason(exc) or "bad_output", None, None
            return None, code, body

        payload = json.dumps({"target": "find-similar-docs", "args": {"Q": normalized, "K": str(k), "FORMAT": "json"}, "quiet": True}).encode("utf-8")
        failure, code, body = request("POST", "/api/v1/make", payload)
        if failure:
            return "unavailable", failure
        if code == 409:
            return "unavailable", "busy"
        if code != 202:
            return "unavailable", "http_%03d" % code
        job_id = body.get("job_id") if body else None
        if not isinstance(job_id, str) or re.fullmatch(r"[0-9a-f]{8}", job_id) is None:
            return "unavailable", "bad_output"

        intervals = (0.5, 0.5, 0.5, 1, 1, 2)
        poll_count = 0
        missing_exit_repolled = False
        while True:
            remaining = _remaining(clock, start, budget_seconds)
            if remaining <= 0:
                return "unavailable", "timeout"
            try:
                sleep(min(intervals[min(poll_count, len(intervals) - 1)], remaining))
            except Exception:
                return "unavailable", "internal"
            if _remaining(clock, start, budget_seconds) <= 0:
                return "unavailable", "timeout"
            failure, code, body = request("GET", "/api/v1/status/" + job_id)
            poll_count += 1
            if failure:
                return "unavailable", failure
            if code != 200:
                return "unavailable", "http_%03d" % code
            if body is None or not isinstance(body.get("status"), str):
                return "unavailable", "bad_output"
            status = body["status"]
            if status in ("queued", "running"):
                continue
            if status == "success" and "exit_code" not in body and not missing_exit_repolled:
                missing_exit_repolled = True
                continue
            if status != "success" or type(body.get("exit_code")) is not int or body["exit_code"] != 0:
                return "unavailable", "job_failed"
            results = _parse_results(body.get("output"), k)
            if results is None:
                return "unavailable", "bad_output"
            return "ok", results
    except Exception:
        return "unavailable", "internal"


def main(argv=None, *, lookup_fn=lookup):
    parser = argparse.ArgumentParser()
    parser.add_argument("--k", type=int, default=5)
    parser.add_argument("--budget", type=float, default=30.0)
    parser.add_argument("QUERY", nargs="+")
    args = parser.parse_args(argv)
    state, value = lookup_fn(" ".join(args.QUERY), k=args.k, budget_seconds=args.budget)
    if state == "ok":
        print(json.dumps({"state": "ok", "results": value}, allow_nan=False))
        return 0
    print(json.dumps({"state": "unavailable", "reason": value}, allow_nan=False))
    return 1


if __name__ == "__main__":
    sys.exit(main())
