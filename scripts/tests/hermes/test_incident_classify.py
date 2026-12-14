from hermes import incident_classify as ic
import json


def source(name, data=None, result="ok"):
    return {"name": name, "collection_result": result, "data": data or {}}


def bundle(*rows, version=2):
    return {"schema_version": version, "sources": list(rows)}


def verdicts(value):
    return {row["cause"]: row["verdict"] for row in ic.classify(value)}


def test_scope_for_each_verdict():
    assert [ic.scope(bundle(source("reachability", {"verdict": v}))) for v in
            ("edge-down", "single-service", "ok", "unknown")] == ["all_sites", "some_sites", "no_site", "unknown"]
    assert ic.scope(bundle(source("reachability", {"verdict": "edge-down"}, "timeout"))) == "unknown"


def test_every_rule_of_every_cause():
    reach = source("reachability", {"hosts": [{"host": "a", "healthy": False}]})
    ready = source("tunnel_ready", {"connector_status": "ready"})
    assert verdicts(bundle())["check_missing"] == "supported"
    assert verdicts(bundle(source("reachability")))["check_missing"] == "contradicted"

    for code in ("200", "302", "401", "403"):
        local = source("local_origins", {"hosts": [{"host": "a", "code": code,
                                                       "transport_result": "answered"}]})
        result = verdicts(bundle(reach, local, ready))
        assert result["tunnel_or_edge"] == "supported" and result["service_behind"] == "contradicted"
    for code in ("404", "500", "503"):
        local = source("local_origins", {"hosts": [{"host": "a", "code": code,
                                                       "transport_result": "answered"}]})
        result = verdicts(bundle(reach, local, ready))
        assert result["tunnel_or_edge"] == "contradicted" and result["service_behind"] == "supported"
    timed_out = source("local_origins", {"hosts": [{"host": "a", "code": "200",
                                                       "transport_result": "timed_out"}]})
    result = verdicts(bundle(reach, timed_out, ready))
    assert result["tunnel_or_edge"] == "contradicted" and result["service_behind"] == "supported"

    two_fail = source("reachability", {"hosts": [{"host": "a", "healthy": False},
                                                   {"host": "b", "healthy": False}]})
    one_up = source("local_origins", {"hosts": [{"host": "a", "code": "200",
                                                   "transport_result": "answered"}]})
    assert verdicts(bundle(two_fail, one_up, ready))["tunnel_or_edge"] == "possible"
    local_down = source("local_origins", {"hosts": [{"host": "a", "code": "000",
                                                       "transport_result": "refused"}]})
    assert verdicts(bundle(reach, local_down))["service_behind"] == "supported"
    assert verdicts(bundle(two_fail, local_down))["service_behind"] == "possible"
    assert verdicts(bundle(reach, local_down))["tunnel_or_edge"] == "insufficient_evidence"
    zero = source("tunnel_ready", {"connector_status": "zero"})
    assert verdicts(bundle(reach, local_down, zero))["tunnel_or_edge"] == "possible"

    healthy = source("reachability", {"hosts": [{"host": "a", "healthy": True}]})
    local_without_failure = source("local_origins", {"hosts": [{"host": "a", "code": "500",
                                                                    "transport_result": "answered"}]})
    no_failures = verdicts(bundle(healthy, local_without_failure, ready))
    assert no_failures["tunnel_or_edge"] == no_failures["service_behind"] == "insufficient_evidence"

    for api in ("timed_out", "not_resolved", "refused"):
        assert verdicts(bundle(source("app_api", {"transport_result": api})))['app_cluster_unreachable'] == "supported"
    for api in ("not_configured", "other"):
        assert verdicts(bundle(source("app_api", {"transport_result": api})))['app_cluster_unreachable'] == "insufficient_evidence"
    for api, expected in (("answered", "contradicted"), ("unauthorised", "contradicted"), ("server_error", "possible")):
        assert verdicts(bundle(source("app_api", {"transport_result": api})))['app_cluster_unreachable'] == expected
    assert verdicts(bundle(source("app_workloads", {"total": 1, "not_ready": 1})))['app_not_ready'] == "supported"
    assert verdicts(bundle(source("app_workloads", {"total": 1, "not_ready": 0})))['app_not_ready'] == "contradicted"
    assert verdicts(bundle(source("app_workloads", {"total": 0, "not_ready": 0})))['app_not_ready'] == "insufficient_evidence"
    assert verdicts(bundle(source("app_workloads")))['app_not_ready'] == "insufficient_evidence"


def test_redirect_loop_and_login_only_rules():
    valid = ("page", "login", "redirect-page", "redirect-login", "redirect-loop", "redirect-broken", "down")
    for answer in valid:
        result = verdicts(bundle(source("reachability", {"hosts": [{"host": "a", "healthy": False,
                                                                          "answer": answer}]}), version=3))
        assert result["redirect_loop"] == ("supported" if answer == "redirect-loop" else "contradicted")
        assert result["login_only"] == ("possible" if answer in ("login", "redirect-login") else "contradicted")
    for row in ({"host": "a", "healthy": False, "answer": "unknown"},
                {"host": "a", "healthy": False}):
        result = verdicts(bundle(source("reachability", {"hosts": [row]}), version=3))
        assert result["redirect_loop"] == result["login_only"] == "insufficient_evidence"
    no_rows = verdicts(bundle(source("reachability", {"hosts": []}), version=3))
    assert no_rows["redirect_loop"] == no_rows["login_only"] == "insufficient_evidence"

    def mixed(loop_only=False, other_status=None):
        hosts = [{"host": "loop", "healthy": False, "answer": "redirect-loop"}]
        sources = [source("reachability", {"verdict": "single-service", "hosts": hosts})]
        if not loop_only:
            hosts.append({"host": "other", "healthy": False, "answer": "down"})
            code = "200" if other_status == "up" else "503"
            sources.append(source("local_origins", {"hosts": [{"host": "other", "code": code,
                "transport_result": "answered"}]}))
            sources.append(source("tunnel_ready", {"connector_status": "ready"}))
        return bundle(*sources, version=3)
    up = verdicts(mixed(other_status="up"))
    assert up["redirect_loop"] == "supported" and up["tunnel_or_edge"] == "supported"
    assert up["service_behind"] == "contradicted"
    down = verdicts(mixed(other_status="down"))
    assert down["redirect_loop"] == "supported" and down["tunnel_or_edge"] == "contradicted"
    assert down["service_behind"] == "supported"
    alone = verdicts(mixed(loop_only=True))
    assert alone["redirect_loop"] == "supported"
    assert alone["tunnel_or_edge"] == alone["service_behind"] == "contradicted"
    empty_f = verdicts(bundle(source("reachability", {"hosts": [{"host": "a", "healthy": True,
        "answer": "page"}]}), version=3))
    assert empty_f["tunnel_or_edge"] == empty_f["service_behind"] == "insufficient_evidence"
    assert ic.scope(bundle(source("reachability", {"verdict": "ok", "hosts": []}), version=2)) == "no_site"
    for invalid in (1, 4):
        rows = ic.classify(bundle(source("reachability", {"hosts": []}), version=invalid))
        assert len(rows) == 7 and all(row["verdict"] == "insufficient_evidence" for row in rows)


def test_six_kinds_of_failure_read_differently():
    def complete(reach, origins, ready="ready"):
        return bundle(source("reachability", reach), source("local_origins", {"hosts": origins}),
                      source("tunnel_ready", {"connector_status": ready}),
                      source("app_api", {"transport_result": "answered"}),
                      source("app_workloads", {"total": 1, "not_ready": 0}), version=3)
    cases = [
        complete({"verdict": "edge-down", "hosts": [{"host": h, "healthy": False, "answer": "down"}
            for h in ("a", "b")]}, [{"host": h, "code": "200", "transport_result": "answered"}
            for h in ("a", "b")]),
        complete({"verdict": "single-service", "hosts": [{"host": "a", "healthy": False, "answer": "down"}]},
                 [{"host": "a", "code": "200", "transport_result": "answered"}]),
        complete({"verdict": "single-service", "hosts": [{"host": "a", "healthy": False, "answer": "down"}]},
                 [{"host": "a", "code": "503", "transport_result": "answered"}]),
        complete({"verdict": "single-service", "hosts": [{"host": "a", "healthy": False, "answer": "redirect-loop"}]}, []),
        complete({"verdict": "ok", "hosts": [{"host": "a", "healthy": True, "answer": "login"}]}, []),
        bundle(source("local_origins", {"hosts": []}), source("tunnel_ready", {"connector_status": "ready"}),
               source("app_api", {"transport_result": "answered"}),
               source("app_workloads", {"total": 1, "not_ready": 0}), version=3),
    ]
    expected = [
        ("all_sites", ["contradicted", "supported", "contradicted", "contradicted", "contradicted", "contradicted", "contradicted"]),
        ("some_sites", ["contradicted", "supported", "contradicted", "contradicted", "contradicted", "contradicted", "contradicted"]),
        ("some_sites", ["contradicted", "contradicted", "supported", "contradicted", "contradicted", "contradicted", "contradicted"]),
        ("some_sites", ["contradicted", "contradicted", "contradicted", "contradicted", "contradicted", "supported", "contradicted"]),
        ("no_site", ["contradicted", "insufficient_evidence", "insufficient_evidence", "contradicted", "contradicted", "contradicted", "possible"]),
        ("unknown", ["supported", "insufficient_evidence", "insufficient_evidence", "contradicted", "contradicted", "insufficient_evidence", "insufficient_evidence"]),
    ]
    observed = []
    for item in cases:
        findings = ic.classify(item)
        observed.append((ic.scope(item), [row["verdict"] for row in findings]))
    assert observed == expected
    assert len({json.dumps(value, sort_keys=True) for value in observed}) == 6

def test_all_sites_one_site_bad_origin_and_missing_check_read_differently():
    all_down = bundle(
        source("reachability", {"verdict": "edge-down", "hosts": [
            {"host": "a", "healthy": False}, {"host": "b", "healthy": False}]}),
        source("local_origins", {"hosts": [{"host": host, "code": "200", "transport_result": "answered"}
                                            for host in ("a", "b")]}),
        source("tunnel_ready", {"connector_status": "ready"}),
        source("app_api", {"transport_result": "answered"}),
        source("app_workloads", {"total": 1, "not_ready": 0}))
    one_up = bundle(
        source("reachability", {"verdict": "single-service", "hosts": [{"host": "a", "healthy": False}]}),
        source("local_origins", {"hosts": [{"host": "a", "code": "401", "transport_result": "answered"}]}),
        source("tunnel_ready", {"connector_status": "ready"}),
        source("app_api", {"transport_result": "answered"}),
        source("app_workloads", {"total": 1, "not_ready": 0}))
    one_down = bundle(
        source("reachability", {"verdict": "single-service", "hosts": [{"host": "a", "healthy": False}]}),
        source("local_origins", {"hosts": [{"host": "a", "code": "503", "transport_result": "answered"}]}),
        source("tunnel_ready", {"connector_status": "ready"}),
        source("app_api", {"transport_result": "answered"}),
        source("app_workloads", {"total": 1, "not_ready": 0}))
    no_check = bundle(source("local_origins", {"hosts": [{"host": "a", "code": "200", "transport_result": "answered"}]}),
                      source("tunnel_ready", {"connector_status": "ready"}),
                      source("app_api", {"transport_result": "answered"}),
                      source("app_workloads", {"total": 1, "not_ready": 0}))
    expected = [
        ("all_sites", {"check_missing": "contradicted", "tunnel_or_edge": "supported",
                       "service_behind": "contradicted", "app_cluster_unreachable": "contradicted",
                       "app_not_ready": "contradicted", "redirect_loop": "insufficient_evidence", "login_only": "insufficient_evidence"}),
        ("some_sites", {"check_missing": "contradicted", "tunnel_or_edge": "supported",
                         "service_behind": "contradicted", "app_cluster_unreachable": "contradicted",
                         "app_not_ready": "contradicted", "redirect_loop": "insufficient_evidence", "login_only": "insufficient_evidence"}),
        ("some_sites", {"check_missing": "contradicted", "tunnel_or_edge": "contradicted",
                         "service_behind": "supported", "app_cluster_unreachable": "contradicted",
                         "app_not_ready": "contradicted", "redirect_loop": "insufficient_evidence", "login_only": "insufficient_evidence"}),
        ("unknown", {"check_missing": "supported", "tunnel_or_edge": "insufficient_evidence",
                     "service_behind": "insufficient_evidence", "app_cluster_unreachable": "contradicted",
                     "app_not_ready": "contradicted", "redirect_loop": "insufficient_evidence", "login_only": "insufficient_evidence"}),
    ]
    observed = [(ic.scope(item), verdicts(item)) for item in (all_down, one_up, one_down, no_check)]
    assert observed == expected
    assert len({(scope_name, tuple(verdict.items())) for scope_name, verdict in observed}) == 4


def test_missing_checks_are_listed_in_order():
    for result in ("timeout", "error", "unavailable"):
        rows = ic.classify(bundle(source("reachability", {}, result), source("local_origins", {}, result),
                                  source("tunnel_ready", {}, result), source("app_api", {}, result),
                                  source("app_workloads", {}, result)))
        assert rows[0]["missing"] == ["reachability"]
        assert rows[1]["missing"] == ["reachability", "local_origins", "tunnel_ready"]
        assert rows[2]["missing"] == ["reachability", "local_origins"]
        assert rows[3]["missing"] == ["app_api"]
        assert rows[4]["missing"] == ["app_workloads"]


def test_october_20_replay():
    value = bundle(source("reachability", {"hosts": [{"host": "front", "healthy": False}]}),
                   source("local_origins", {"hosts": [{"host": "front", "code": "000", "transport_result": "refused"}]}),
                   source("tunnel_ready", {"connector_status": "ready"}),
                   source("app_api", {"transport_result": "timed_out"}))
    result = verdicts(value)
    assert result["service_behind"] == result["app_cluster_unreachable"] == "supported"
    assert result["tunnel_or_edge"] == "contradicted"


def test_totals_and_junk_give_no_cause():
    buckets = [{"date": "Oct 1", "status": 530, "count": 10},
               {"date": "Oct 5", "status": 530, "count": 20},
               {"date": "Oct 18", "status": 500, "count": 10},
               {"date": "Oct 21", "status": 524, "count": 10},
               {"date": "Oct 22", "status": 502, "count": 110}]
    complete = [source("reachability", {"verdict": "edge-down", "hosts": [{"host": "a", "healthy": False}]}),
                source("local_origins", {"hosts": [{"host": "a", "code": "200", "transport_result": "answered"}]}),
                source("tunnel_ready", {"connector_status": "ready"}),
                source("app_api", {"transport_result": "timed_out"}),
                source("app_workloads", {"total": 2, "not_ready": 1})]
    assert ic.scope(bundle(*complete)) == "all_sites"
    assert verdicts(bundle(*complete))["app_cluster_unreachable"] == "supported"
    values = [None, [], {"schema_version": 99, "totals": buckets, "total": 160, "reported_total": 7360},
              {"schema_version": 2, "totals": buckets, "total": 160, "reported_total": 7360},
              {"schema_version": 1, "sources": complete}, {"schema_version": 99, "sources": complete}]
    expected_missing = (("reachability",), ("reachability", "local_origins", "tunnel_ready"),
                        ("reachability", "local_origins"), ("app_api",), ("app_workloads",),
                        ("reachability",), ("reachability",))
    for value in values:
        rows = ic.classify(value)
        assert all(row["verdict"] == "insufficient_evidence" for row in rows)
        assert tuple(tuple(row["missing"]) for row in rows) == expected_missing
        assert ic.scope(value) == "unknown"
        assert not any(str(number) in str(rows) for number in (10, 20, 110, 160, 500, 502, 524, 530, 7360))
