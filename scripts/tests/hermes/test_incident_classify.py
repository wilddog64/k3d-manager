from hermes import incident_classify as ic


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
                       "app_not_ready": "contradicted"}),
        ("some_sites", {"check_missing": "contradicted", "tunnel_or_edge": "supported",
                         "service_behind": "contradicted", "app_cluster_unreachable": "contradicted",
                         "app_not_ready": "contradicted"}),
        ("some_sites", {"check_missing": "contradicted", "tunnel_or_edge": "contradicted",
                         "service_behind": "supported", "app_cluster_unreachable": "contradicted",
                         "app_not_ready": "contradicted"}),
        ("unknown", {"check_missing": "supported", "tunnel_or_edge": "insufficient_evidence",
                     "service_behind": "insufficient_evidence", "app_cluster_unreachable": "contradicted",
                     "app_not_ready": "contradicted"}),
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
                        ("reachability", "local_origins"), ("app_api",), ("app_workloads",))
    for value in values:
        rows = ic.classify(value)
        assert all(row["verdict"] == "insufficient_evidence" for row in rows)
        assert tuple(tuple(row["missing"]) for row in rows) == expected_missing
        assert ic.scope(value) == "unknown"
        assert not any(str(number) in str(rows) for number in (10, 20, 110, 160, 500, 502, 524, 530, 7360))
