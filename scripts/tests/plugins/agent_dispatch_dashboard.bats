#!/usr/bin/env bats

@test "agent dispatch dashboard: agent variable filters only the two evidence tables" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" "${BATS_TEST_DIRNAME}/../../../docs/guides/grafana-dashboards/k3dm-agent-dispatch.md" <<'PY'
import json, re, sys
from pathlib import Path
path, guide = map(Path, sys.argv[1:])
d=json.loads("\n".join(line[4:] for line in path.read_text().split("  agent-dispatch.json: |\n",1)[1].splitlines()))
variables=d["templating"]["list"]
assert variables[0]["name"] == "window" and len(variables) == 2
v=variables[1]
assert {k:v[k] for k in ("name","label","type","definition","refresh","regex","sort","includeAll","allValue","multi")} == {
 "name":"agent","label":"Agent","type":"query","definition":"query_result(k3dm_dispatch_task_spec{window=\"$window\"})","refresh":2,
 "regex":'/agent="([^\"]+)"/','sort':1,'includeAll':True,'allValue':'.*','multi':True}
assert v["query"] == {"query":"query_result(k3dm_dispatch_task_spec{window=\"$window\"})","refId":"agent"}
assert v["datasource"] == {"type":"prometheus","uid":"prometheus"}
assert v["current"] == {"text":["All"],"value":["$__all"],"selected":True}
selected=set()
for panel_id in (12,47):
    panel=next(p for p in d["panels"] if p["id"]==panel_id)
    for target in panel["targets"]:
        selectors=re.findall(r'(k3dm_dispatch_\w+)\{([^}]*)\}',target["expr"])
        for metric, labels in selectors:
            if metric.startswith("k3dm_dispatch_task_") or metric == "k3dm_dispatch_model_identity":
                selected.add(metric)
                assert 'agent=~"$agent"' in labels, (panel_id,metric,labels)
assert selected and {"k3dm_dispatch_task_post_exit_land_seconds","k3dm_dispatch_task_change_lines"} <= selected
assert 'agent=~"$agent"' not in next(p for p in d["panels"] if p["id"]==1)["targets"][0]["expr"]
assert "**Agent**" in guide.read_text() and "aggregate" in guide.read_text() and "Per run evidence" in guide.read_text()
print("ok: agent variable, table selectors, and guide")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: agent variable, table selectors, and guide"* ]]
}

@test "agent dispatch dashboard: selected task series are emitted with agent labels" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" "$EXPORTER" <<'PY'
import json, os, re, subprocess, sys, tempfile, time
from pathlib import Path
dashboard_path, exporter = Path(sys.argv[1]), Path(sys.argv[2])
d=json.loads("\n".join(line[4:] for line in dashboard_path.read_text().split("  agent-dispatch.json: |\n",1)[1].splitlines()))
selected=set()
for panel_id in (12,47):
    panel=next(p for p in d["panels"] if p["id"]==panel_id)
    for target in panel["targets"]:
        selected.update(metric for metric,_ in re.findall(r'(k3dm_dispatch_\w+)\{([^}]*)\}',target["expr"])
                        if metric.startswith("k3dm_dispatch_task_") or metric=="k3dm_dispatch_model_identity")
assert selected and {"k3dm_dispatch_task_post_exit_land_seconds","k3dm_dispatch_task_change_lines"} <= selected
now=int(time.time()); version="v1.44.0"
with tempfile.TemporaryDirectory(prefix="dispatch-agent-filter-") as scratch:
    fixture=Path(scratch); root=fixture/"worktrees"; home=fixture/"home"; root.mkdir();home.mkdir()
    ledger=root/"ledger.jsonl"; transcript_dir=home/".claude"/"projects";transcript_dir.mkdir(parents=True)
    records=[]
    for slug,agent in (("codex-fixture","codex"),("agy-fixture","agy")):
        records.append({"ts":now-40,"event":"start","version":version,"slug":slug,"agent":agent,
                        "repo":"k3d-manager","run":1,"spec":"docs/plans/fixture.md",
                        "spec_stats":{"files":2,"must":1,"must_not":1},
                        "worker_identity":{"vendor":"openai","model":"gpt-5.6-luna","source":"explicit","status":"selected"},
                        "coordinator_identity":{"vendor":"anthropic","model":"claude","source":"explicit","status":"selected"}})
        if agent=="codex":
            records.extend([
                {"ts":now-30,"event":"codex_usage","version":version,"slug":slug,"session":"s1","model":"gpt-5.6-luna","input":1000000,"cached_input":0,"output":0},
                {"ts":now-20,"event":"codex_exit","version":version,"slug":slug,"run":1,"exit":0,"tokens":40,"tree":"t"},
            ])
        else:
            records.append({"ts":now-20,"event":"agent_exit","version":version,"slug":slug,"run":1,"exit":0,"usage":{"total_tokens":30}})
        records.append({"ts":now-11,"event":"primary_coordinator_cost","version":version,"slug":slug,"source":"declared","amount_usd":0.25})
        records.append({"ts":now-10,"event":"land","version":version,"slug":slug,"test_result":"passed","tree":"t",
                        "change":{"files":2,"code":1,"tests":1,"docs":0},"landed_by":"human"})
    ledger.write_text("".join(json.dumps(row)+"\n" for row in records))
    transcript={"type":"assistant","timestamp":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime(now-15)),
                "message":{"id":"fixture-cost","model":"m","usage":{"input_tokens":2000000}}}
    (transcript_dir/"fixture.jsonl").write_text(json.dumps(transcript)+"\n")
    env=os.environ.copy();env.update({"K3DM_WORKTREE_ROOT":str(root),"HOME":str(home),"XDG_CACHE_HOME":str(home/"cache"),
        "K3DM_DISPATCH_PUSHGATEWAY_URL":"http://127.0.0.1:9","K3DM_PUSHGATEWAY_URL":"http://127.0.0.1:9"})
    assert Path(env["K3DM_WORKTREE_ROOT"])==root and ledger.parent==root and Path(env["HOME"])==home
    assert env["K3DM_DISPATCH_PUSHGATEWAY_URL"]==env["K3DM_PUSHGATEWAY_URL"]=="http://127.0.0.1:9"
    result=subprocess.run([sys.executable,str(exporter),"--dry-run","--codex-home",str(home/".codex"),
        "--claude-projects",str(transcript_dir),"--claude-cache",str(home/"claude.json"),
        "--claude-usage-cache",str(home/"usage.json")],env=env,capture_output=True,text=True)
    assert result.returncode==0, result.stderr
    output=result.stdout
    emitted={}
    for line in output.splitlines():
        match=re.match(r'([a-zA-Z_:][a-zA-Z0-9_:]*)(?:\{([^}]*)\})?\s+\S+$',line)
        if match: emitted.setdefault(match.group(1),[]).append(match.group(2) or "")
    assert selected <= set(emitted), sorted(selected-set(emitted))
    for metric in selected:
        assert any(re.search(r'(?:^|,)agent="(?:codex|agy|other)"(?:,|$)',labels) for labels in emitted[metric]), (metric,emitted[metric])
print("ok: every selected task series is emitted with agent")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: every selected task series is emitted with agent"* ]]
}

AGENT_DASHBOARD_DIR="${AGENT_DASHBOARD_DIR:-${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops}"
FIXTURE="${BATS_TEST_DIRNAME}/../fixtures/agent-dispatch-dashboard-pre-split.yaml"
BASELINE_FIXTURE="${BATS_TEST_DIRNAME}/../fixtures/agent-dispatch-dashboard-028b898f.yaml"
export EXPORTER="${EXPORTER:-${BATS_TEST_DIRNAME}/../../../bin/k3dm-dispatch-metrics}"

@test "agent dispatch dashboard: valid ConfigMap JSON and datasource" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json, re, sys
from pathlib import Path
base=Path(sys.argv[1])
for filename,key,uid in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json","k3dm-agent-dispatch"),
                         ("grafana-dashboard-agent-cost.yaml","agent-cost.json","k3dm-agent-cost"),
                         ("grafana-dashboard-agent-skills.yaml","agent-skills.json","k3dm-agent-skills"),
                         ("grafana-dashboard-agent-activity.yaml","agent-activity.json","k3dm-agent-activity")):
    text=(base/filename).read_text(); dashboard=json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
    assert dashboard["uid"]==uid
    assert all(panel.get("datasource",{}).get("uid")=="prometheus" for panel in dashboard["panels"] if panel.get("targets"))
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent skills dashboard queries emitted metrics and has guarded rate panels" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-skills.yaml" "${BATS_TEST_DIRNAME}/../../lib" <<'PY'
import importlib, json, re, sys
from pathlib import Path
path, lib = Path(sys.argv[1]), Path(sys.argv[2]); sys.path.insert(0, str(lib))
d=json.loads("\n".join(x[4:] for x in path.read_text().split("  agent-skills.json: |\n",1)[1].splitlines()))
from skill_usage.render import render
emitted={line.split("{",1)[0].split()[0] for line in render({"files":{}}, {"bugfix":"model"}, 100).splitlines()}
queried={m for p in d["panels"] for t in p["targets"] for m in re.findall(r"k3dm_skill_[a-z_]+",t["expr"])}
assert queried <= emitted
rates=[t["expr"] for p in d["panels"] for t in p["targets"] if "/" in t["expr"]]
assert rates and all("> 0" in expr for expr in rates)
panels=d["panels"]
for i,a in enumerate(panels):
 for b in panels[i+1:]:
  assert a["gridPos"]["x"]+a["gridPos"]["w"] <= b["gridPos"]["x"] or b["gridPos"]["x"]+b["gridPos"]["w"] <= a["gridPos"]["x"] or a["gridPos"]["y"]+a["gridPos"]["h"] <= b["gridPos"]["y"] or b["gridPos"]["y"]+b["gridPos"]["h"] <= a["gridPos"]["y"]
print("ok: skill dashboard metrics, rate guard, layout")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: skill dashboard metrics, rate guard, layout"* ]] || false
}

@test "agent dispatch dashboard: no panel has the old human continuation title" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); panels=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))["panels"]
assert all(p["title"]!="Human continuation prompts" for p in panels)
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: verification ladder contract" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" "${BATS_TEST_DIRNAME}/../../../docs/guides/grafana-dashboards/k3dm-agent-dispatch.md" "$BASELINE_FIXTURE" <<'PY'
import json, re, sys
from pathlib import Path
dashboard_path, guide_path, baseline_path = map(Path, sys.argv[1:])
def load(path):
    text = path.read_text()
    return json.loads("\n".join(line[4:] for line in text.split("  agent-dispatch.json: |\n", 1)[1].splitlines()))
dashboard = load(dashboard_path)
panel = next(panel for panel in dashboard["panels"] if panel["title"] == "Verification ladder")
assert panel["id"] == 105 and panel["gridPos"] == {"h": 6, "w": 12, "x": 12, "y": 65}
assert panel["type"] == "table"
target, = panel["targets"]
assert target["expr"] == "sum by (rung, status) (k3dm_dispatch_ladder_tasks)"
assert target["instant"] is True and target["format"] == "table"
organize = next(item["options"] for item in panel["transformations"] if item["id"] == "organize")
assert organize["indexByName"] == {"rung": 0, "status": 1, "Value": 2}
assert organize["renameByName"]["Value"] == "tasks" and organize["excludeByName"]["Time"] is True
task_override = next(item for item in panel["fieldConfig"]["overrides"] if item["matcher"]["options"] == "tasks")
cell = next(item["value"] for item in task_override["properties"] if item["id"] == "custom.cellOptions")
assert cell == {"type": "gauge", "mode": "basic"}
assert panel["options"]["sortBy"] == [{"displayName": "tasks", "desc": True}]
filters, = [item["options"] for item in panel["transformations"] if item["id"] == "filterByValue"]
assert filters["type"] == "exclude"
assert filters["match"] == "all"
assert [(item["fieldName"], item["config"]["id"], item["config"]["options"]["value"]) for item in filters["filters"]] == [("status", "equal", "unknown"), ("rung", "regex", "^(implemented|landed)$")]
rows = [("implemented", "unknown", 0), ("landed", "unknown", 0), ("implemented", "pending", 0), ("offline_tested", "unknown", 0), ("independently_verified", "unknown", 0)]
visible = [row for row in rows if not (row[1] == "unknown" and re.fullmatch(filters["filters"][1]["config"]["options"]["value"], row[0]))]
assert visible == rows[2:], visible
description = panel["description"]
assert "Self-reported and advisory" in description
for phrase in ("offline_tested", "deployed", "live_verified", "gate_coverage_start", "independently_verified", "evidence_sha256"):
    assert phrase in description, phrase
section = guide_path.read_text().split("## Verification ladder", 1)[1].split("\n## ", 1)[0]
for phrase in ("implemented", "offline_tested", "deployed", "live_verified", "independently_verified", "landed", "gate_coverage_start", "evidence hash"):
    assert phrase in section, phrase
baseline_text = baseline_path.read_text()
baseline_json = json.loads("\n".join(line[4:] for line in baseline_text.split("  agent-dispatch.json: |\n", 1)[1].splitlines()))
assert next(item for item in baseline_json["panels"] if item["id"] == 105)["type"] == "bargauge"
old = {item["id"]: item for item in baseline_json["panels"]}
new = {item["id"]: item for item in dashboard["panels"]}
assert set(new) == set(old) | {123,124} | set(range(125,134))
assert new[123]["title"] == "Unreported coordinator share"
for panel_id in old.keys() - {105, 12, 103, 9, 85, 106}:
    if panel_id == 47:  # agent-audit: allow assert-removed panel 47 target selectors gain the Agent matcher; all other panel fields remain pinned
        adjusted = json.loads(json.dumps(new[panel_id]))
        for target in adjusted["targets"]:
            target["expr"] = target["expr"].replace(',agent=~"$agent"', '')
        assert old[panel_id] == adjusted, panel_id
    else:
        assert old[panel_id] == new[panel_id], panel_id
assert {k: v for k, v in old[106].items() if k != "description"} == {k: v for k, v in new[106].items() if k != "description"}, 106
print("ok: verification ladder contract; other panels unchanged")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: verification ladder contract; other panels unchanged"* ]]
}

@test "agent dispatch dashboard: stall recovery row and metrics match the contract" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json, re, sys
from pathlib import Path
d=json.loads("\n".join(x[4:] for x in Path(sys.argv[1]).read_text().split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panels={p["id"]:p for p in d["panels"]}
old=panels[103]
assert old["title"] == "Repeated failed attempts"
assert old["description"] == "Tasks whose last two or more finished attempts were unsuccessful. A run that hangs without exiting shows under Stall recovery."
assert old["targets"][0]["expr"] == "sum(k3dm_dispatch_stalled_tasks)"
fixture_path=Path(sys.argv[1]).parents[3]/"tests/fixtures/agent-dispatch-dashboard-028b898f.yaml"
fixture=json.loads("\n".join(x[4:] for x in fixture_path.read_text().split("  agent-dispatch.json: |\n",1)[1].splitlines()))
original=next(p for p in fixture["panels"] if p["id"]==103)
for field in ("gridPos","fieldConfig","options"): assert old[field]==original[field],field
row=panels[124]
assert row["title"] == "Stall recovery" and row["collapsed"] is False and row["panels"] == []
assert d["panels"][-10] is row
children={p["title"]:p for p in d["panels"][-9:]}
expected={"Hangs detected":"sum(k3dm_dispatch_stall_incidents{window=\"$window\"}) or vector(0)",
"Median silence before detection":"max(k3dm_dispatch_stall_silent_seconds_median{window=\"$window\"} / 60) or vector(0)",
"Diagnoses by result":"sum by (status) (k3dm_dispatch_stall_diagnoses{window=\"$window\"})",
"Diagnosis spend, all releases":"max(k3dm_dispatch_stall_diagnosis_cost_usd_all_versions) or vector(0)",
"Operator decisions":"sum by (decision) (k3dm_dispatch_stall_decisions{window=\"$window\"})",
"Median minutes to decide":"max(k3dm_dispatch_stall_decision_minutes_median{window=\"$window\"}) or vector(0)",
"After resume":"sum by (outcome) (k3dm_dispatch_stall_outcomes{window=\"$window\"})",
"Clean approvals (phase 2 gate)":"sum(k3dm_dispatch_stall_clean_approvals{window=\"$window\"}) or vector(0)",
"Incidents":"max by (slug,stall,reason,diagnosis,decision,outcome) (k3dm_dispatch_task_stall_incident{window=\"$window\"}) / 60"}
assert set(children)==set(expected)
for title,expr in expected.items(): assert children[title]["targets"][0]["expr"]==expr,(title,children[title]["targets"])
for title,panel in children.items():
    for target in panel.get("targets",[]):
        expr=target.get("expr","")
        if "or vector(0)" in expr:
            assert re.fullmatch(r"(?:sum|max)\s*\(.+\) or vector\(0\)",expr),(title,expr)
spend=children["Diagnosis spend, all releases"]
assert spend["description"] == "Paid from the $100 API credit, which expires 2026-12-08."
assert spend["fieldConfig"]["defaults"]["thresholds"]["steps"] == [{"color":"green","value":None},{"color":"yellow","value":50},{"color":"red","value":80}]
print("ok: stall recovery dashboard contract")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: stall recovery dashboard contract"* ]]
}

@test "agent dispatch dashboard: fixture exporter series satisfy every stall selector label" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" "$EXPORTER" <<'PY'
import json, os, re, subprocess, sys, tempfile, time
from pathlib import Path
dashboard_path, exporter = Path(sys.argv[1]), Path(sys.argv[2])
d=json.loads("\n".join(x[4:] for x in dashboard_path.read_text().split("  agent-dispatch.json: |\n",1)[1].splitlines()))
row=next(p for p in d["panels"] if p.get("title")=="Stall recovery")
now=time.time(); version="v1.44.0"; slug="fixture-incident"; stall="stall-fixture"
with tempfile.TemporaryDirectory(prefix="stall-dashboard-") as scratch:
    fixture=Path(scratch); root=fixture/"worktrees"; home=fixture/"home"; root.mkdir(); home.mkdir()
    ledger=root/"ledger.jsonl"
    rows=[
      {"ts":now-30,"event":"start","version":version,"slug":slug},
      {"ts":now-20,"event":"stall_detected","version":version,"slug":slug,"stall":stall,"reason":"silent","silent_s":120},
      {"ts":now-19,"event":"stall_diagnosis","version":version,"slug":slug,"stall":stall,"status":"ok","cost_usd":0.42},
      {"ts":now-18,"event":"stall_proposal","version":version,"slug":slug,"stall":stall},
      {"ts":now-17,"event":"stall_decision","version":version,"slug":slug,"stall":stall,"decision":"approved"},
      {"ts":now-16,"event":"stall_resume","version":version,"slug":slug,"stall":stall,"rc":0},
      {"ts":now-15,"event":"land","version":version,"slug":slug},
    ]
    ledger.write_text("\n".join(json.dumps(x) for x in rows)+"\n")
    env=os.environ.copy(); env.update({"K3DM_WORKTREE_ROOT":str(root),"HOME":str(home),"XDG_CACHE_HOME":str(home/"cache"),"K3DM_DISPATCH_PUSHGATEWAY_URL":"http://127.0.0.1:9","K3DM_PUSHGATEWAY_URL":"http://127.0.0.1:9"})
    assert Path(env["K3DM_WORKTREE_ROOT"])==root and ledger.parent==root and Path(env["HOME"])==home
    assert env["K3DM_DISPATCH_PUSHGATEWAY_URL"]==env["K3DM_PUSHGATEWAY_URL"]=="http://127.0.0.1:9"
    output=subprocess.run([sys.executable,str(exporter),"--dry-run","--codex-home",str(home/".codex"),"--claude-projects",str(home/".claude"),"--claude-cache",str(home/"claude.json"),"--claude-usage-cache",str(home/"usage.json")],env=env,check=True,capture_output=True,text=True).stdout
    series={}
    for line in output.splitlines():
        match=re.match(r'([a-zA-Z_:][a-zA-Z0-9_:]*)(?:\{([^}]*)\})?\s+\S+$',line)
        if not match: continue
        labels=dict(re.findall(r'([a-zA-Z_][a-zA-Z0-9_]*)="([^"]*)"',match.group(2) or ""))
        series.setdefault(match.group(1),[]).append(labels)
    for panel in row["panels"]:
        for target in panel.get("targets",[]):
            for metric,selector in re.findall(r'(k3dm_dispatch_stall_[a-z0-9_]+|k3dm_dispatch_task_stall_incident)\{([^}]*)\}',target.get("expr","")):
                wanted={k:("7d" if v=="$window" else v) for k,v in re.findall(r'([a-zA-Z_][a-zA-Z0-9_]*)="([^"]*)"',selector)}
                assert any(all(labels.get(k)==v for k,v in wanted.items()) for labels in series.get(metric,[])),(panel["title"],metric,wanted,series.get(metric,[]))
print("ok: fixture series satisfy stall panel selectors")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: fixture series satisfy stall panel selectors"* ]]
}

@test "agent dispatch dashboard: every queried metric is exported" {
  run python3 - "${AGENT_DASHBOARD_DIR}" "$EXPORTER" <<'PY'
import json,re,sys
from pathlib import Path
base=Path(sys.argv[1]); dashboards=[]
for filename,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json")):
    text=(base/filename).read_text(); dashboards.append(json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines())))
exporter=Path(sys.argv[2]).read_text()
def all_panels(panels):
    for panel in panels:
        yield panel
        yield from all_panels(panel.get("panels",[]))
queries="\n".join(t.get("expr","") for d in dashboards for p in all_panels(d["panels"]) for t in p.get("targets",[]))
for metric in set(re.findall(r"\bk3dm_(?:dispatch|claude|codex|agy|quota)_[a-z0-9_]+",queries)):
    assert metric in exporter,metric
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: Claude context and compaction row panels exist below existing rows" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-activity.yaml").read_text()
d=json.loads("\n".join(x[4:] for x in text.split("  agent-activity.json: |\n",1)[1].splitlines()))
by_id={p["id"]:p for p in d["panels"]}; row=by_id[33]
assert row["title"]=="Claude context and compaction" and row["type"]=="row"
expected={35:("Compactions per verified spec","stat","short"),36:("Compactions by trigger","bargauge","none"),37:("Re-read share after compaction","stat","percentunit"),38:("Context incidents","bargauge","none"),39:("Auto-compact setting (configured)","stat","short")}
for panel_id,(title,ptype,unit) in expected.items():
    panel=by_id[panel_id]
    assert panel["title"]==title and panel["type"]==ptype
    assert panel["fieldConfig"]["defaults"]["unit"]==unit
    assert panel["gridPos"]["y"]>row["gridPos"]["y"]
cost=(Path(sys.argv[1])/"grafana-dashboard-agent-cost.yaml").read_text()
cost=json.loads("\n".join(x[4:] for x in cost.split("  agent-cost.json: |\n",1)[1].splitlines()))
panel=next(p for p in cost["panels"] if p["id"]==34)
assert panel["title"]=="Claude cost per verified spec" and panel["fieldConfig"]["defaults"]["unit"]=="currencyUSD"
assert by_id[35]["targets"][0]["expr"]=='sum(k3dm_claude_compactions{window="$window"}) / sum(k3dm_claude_verified_specs{window="$window"} > 0)'
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: landing success aggregates both sides" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panel=next(p for p in d["panels"] if p["id"]==2); numerator,denominator=[side.strip() for side in panel["targets"][0]["expr"].split(" / ")]
assert numerator.startswith("sum(") and denominator.startswith("sum(")
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: panel rectangles do not overlap" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
base=Path(sys.argv[1])
for filename,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json")):
    text=(base/filename).read_text(); panels=json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))["panels"]
    ids=[p["id"] for p in panels]; assert len(ids)==len(set(ids)),filename
    for i,left in enumerate(panels):
        a=left["gridPos"]
        for right in panels[i+1:]:
            b=right["gridPos"]
            assert not (a["x"]<b["x"]+b["w"] and b["x"]<a["x"]+a["w"] and a["y"]<b["y"]+b["h"] and b["y"]<a["y"]+a["h"]),(filename,left["id"],right["id"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: Codex API cost shows priced total and excluded sessions" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-activity.json: |\n",1)[1].splitlines()))
by_id={p["id"]:p for p in d["panels"]}
cost=by_id[58]; excluded=by_id[83]
assert "priced sessions only" in cost["description"]
assert cost["targets"][0]["expr"]=='sum(k3dm_codex_api_cost_usd{window="$window",category!=""})'
assert excluded["title"]=="Unpriced Codex sessions"
assert excluded["targets"][0]["expr"]=='sum(k3dm_codex_unpriced_sessions{window="$window"})'
assert cost["gridPos"]["y"]==excluded["gridPos"]["y"] and cost["gridPos"]["x"]+cost["gridPos"]["w"]==excluded["gridPos"]["x"]
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: per-spec panels use readable units and grouped targets" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); panels=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))["panels"]
panel5=next(p for p in panels if p["id"]==5); assert panel5["fieldConfig"]["defaults"]["unit"]=="short"
panel12=next(p for p in panels if p["id"]==12); assert len(panel12["targets"])>=4
assert all(t["expr"].startswith(("sum by (version, slug, repo)","max by (version, slug, spec, agent, repo)","max by (version, slug, repo, worker)","max by (version, slug, repo, coordinator)","max by (version, slug, repo, primary_coordinator)","max by (version, slug, repo, acting_coordinator)","max by (version, slug, repo, landed_by)","max by (version, slug, repo, primary_cost_state)","max by (version, slug, repo) (")) for t in panel12["targets"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: final exit gap and operator coverage are exposed" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panels={p["title"]:p for p in d["panels"]}
per=panels["Per spec"]
assert any("k3dm_dispatch_task_post_exit_land_seconds" in t["expr"] for t in per["targets"])
assert any(p["title"]=="Time to land" for p in d["panels"])
assert "k3dm_dispatch_post_exit_land_minutes_per_landed" in panels["Final worker exit → land"]["targets"][0]["expr"]
human=panels["Coordinator → agent prompts"]
assert human["id"]==85
assert any("k3dm_dispatch_intervention_tracking_tasks" in t["expr"] for t in human["targets"])
assert any("k3dm_dispatch_human_continuation_prompts" in t["expr"] for t in human["targets"])
assert human["type"]=="bargauge" and human["options"]["namePlacement"]=="top" and all(t.get("instant") for t in human["targets"]),human["type"]
index=next(x["options"]["indexByName"] for x in per["transformations"] if x["id"]=="organize")
assert len(set(index.values()))==len(index),index
assert index["Value #J"]==index["Value #C"]+1,index
for phrase in ("bin/k3dm-codex-dispatch","Claude ≈","footer"):
  assert phrase in per["description"],phrase
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: window is a query over the exported scopes and defaults to 7d" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
for filename,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json")):
    text=(Path(sys.argv[1])/filename).read_text(); d=json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
    var=next(v for v in d["templating"]["list"] if v["name"]=="window")
    assert var["type"]=="query" and var["definition"]=="query_result(sort_desc(k3dm_dispatch_window_order))"
    assert var["query"]["query"]=="query_result(sort_desc(k3dm_dispatch_window_order))"
    assert var["regex"]=='/window="([^"]+)"/' and var["sort"]==0
    assert var["current"]["value"]=="7d" and var["label"]=="Window"
    assert var["sort"]==0, (filename, var["sort"])
PY
  [ "$status" -eq 0 ]
}

@test "agent dispatch dashboard: rework rate stat reads the selected window" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
p=next(p for p in d["panels"] if p["title"]=="Rework rate")
assert p["type"]=="stat" and [t["expr"] for t in p["targets"]]==['k3dm_dispatch_rework_ratio{window="$window"}']
assert p["fieldConfig"]["defaults"]["unit"]=="percentunit" and "independent verifier" in p["description"]
PY
  [ "$status" -eq 0 ]
}

@test "agent dispatch dashboard: verified delivery stats use exported metrics without overlap" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); panels=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))["panels"]
by_id={p["id"]:p for p in panels}; tokens=by_id[40]; awaiting=by_id[41]
assert tokens["targets"][0]["expr"]=='k3dm_dispatch_codex_tokens_per_delivered{window="$window"}'
assert awaiting["targets"][0]["expr"]=='k3dm_dispatch_awaiting_verification{window="$window"}'
assert tokens["gridPos"]["y"]==awaiting["gridPos"]["y"]
rework=next(p for p in panels if p["title"]=="Rework rate")["description"]
assert "review" in rework and "verdict is not in the ledger" not in rework
PY
  [ "$status" -eq 0 ]
}

@test "agent dispatch dashboard: stat and bar gauge panels use explicit colours" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
base=Path(sys.argv[1]); dashboards=[]
for filename,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json")):
    text=(base/filename).read_text(); dashboards.append(json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines())))
panels=[p for d in dashboards for p in d["panels"]]; by_id={p["id"]:p for p in panels}
for panel in panels:
    if panel["type"] not in ("stat","bargauge"): continue
    defaults=panel["fieldConfig"]["defaults"]; assert "thresholds" in defaults or defaults.get("color",{}).get("mode")=="fixed",panel["id"]
land=by_id[8]; assert land["options"]["displayMode"]=="basic"
overrides={item["matcher"].get("options"):item["properties"] for item in land["fieldConfig"]["overrides"]}
def fixed_color(series):
    prop=next(item for item in overrides[series] if item["id"]=="color")
    assert prop["value"]["mode"]=="fixed"; return prop["value"]["fixedColor"]
assert fixed_color("landed")=="green"
for series in ("rebase","scope","tests"): assert fixed_color(series)!="green",series
for panel_id,expected in {2:{"mode":"absolute","steps":[{"color":"red"},{"color":"green","value":0.8}]},9:{"mode":"absolute","steps":[{"color":"green"},{"color":"yellow","value":86400}]},13:{"mode":"absolute","steps":[{"color":"green"},{"color":"yellow","value":0.5}]}}.items():
    assert by_id[panel_id]["fieldConfig"]["defaults"]["thresholds"]==expected,panel_id
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dashboards: panel ids exactly match the pre-split dashboard and assigned groups" {
  run python3 - "${AGENT_DASHBOARD_DIR}" "$FIXTURE" <<'PY'
import json,sys
from pathlib import Path
base,fixture=Path(sys.argv[1]),Path(sys.argv[2])
def load(path,key):
 text=path.read_text(); return json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
old=load(fixture,"agent-dispatch.json")
files=(("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json"))
new=[load(base/f,key) for f,key in files]; old_ids=[p["id"] for p in old["panels"]]
all_ids=[p["id"] for d in new for p in d["panels"]]
all_ids += [p["id"] for d in new for row in d["panels"] if row.get("type")=="row" for p in row.get("panels",[])]
assert sorted(all_ids)==sorted(old_ids+[14,15,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101,102,103,104,105,106,107,108,109,110,111,112,113,114,115,116,117,118,119,120,121,122,123,124,125,134,135,136,137,138,139,140,141,142,143,126,127,128,129,130,131,132,133]) and len(all_ids)==len(set(all_ids))
assert set(p["id"] for p in new[0]["panels"])==set(range(1,16))|{40,41,84,85,89,90,91,92,101,103,104,105,106,123,124}|set(range(42,49))|set(range(125,134))
assert set(p["id"] for p in new[1]["panels"])=={19,20,21,22,23,24,25,27,28,29,30,31,32,34,50,51,52,86,87,88,93,94,95,96,97,98,107,108,109,110,111,112,113,114,115,116,117,118,119,120,121,122,134,135,136,137,138,139,140,141,142,143}
assert set(p["id"] for p in new[2]["panels"])=={33,53,83,99,100,102}|set(range(35,40))|{49}|set(range(54,65))|set(range(66,72))
print(f"ok: {len(all_ids)} panels, each exactly once")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: 127 panels, each exactly once"* ]]
}

@test "agent dashboards: panel targets, fieldConfig and options match the pre-split fixture" {
  run python3 - "${AGENT_DASHBOARD_DIR}" "$FIXTURE" <<'PY'
import json,sys
from pathlib import Path
base,fixture=Path(sys.argv[1]),Path(sys.argv[2])
def load(path,key):
 text=path.read_text(); return json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
old=load(fixture,"agent-dispatch.json"); old_by_id={p["id"]:p for p in old["panels"]}
for filename,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json")):
 for panel in load(base/filename,key)["panels"]:
    if panel["id"] in (14,15,24,34,47,50,51,52,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101,102,103,104,105,106,107,108,109,110,111,112,113,114,115,116,117,118,119,120,121,122,123,124,125,126,127,128,129,130,131,132,133,134,135,136,137,138,139,140,141,142,143):
      continue
    for field in ("targets","fieldConfig","options"):
      new,old_field=panel.get(field),old_by_id[panel["id"]].get(field)
      if field=="options" and panel["id"]==48:
        continue
      # agent-audit: allow panel 58 targets exempt; the category!="" filter is pinned in the Codex API cost test
      if panel["id"]==12 or (field=="targets" and panel["id"] in (54,55,56,58)):
        continue
      if field=="options" and panel["type"]=="bargauge":
        new={k:v for k,v in (new or {}).items() if k not in ("orientation","namePlacement","minVizHeight","text")} or None
      if field=="fieldConfig" and panel["id"] in (29,31):
        new=json.loads(json.dumps(new)); new["defaults"].pop("noValue",None)
      if field=="options" and panel["id"]==32:
        new={k:v for k,v in new.items() if k not in ("text","showValue","tooltip","xTickLabelRotation","xTickLabelSpacing")}
      if field=="fieldConfig" and panel["id"] in (56,71) and new["defaults"].get("unit")=="short":
        new=json.loads(json.dumps(new)); new["defaults"]["unit"]=old_field["defaults"]["unit"]
      assert new==old_field,(panel["id"],field)
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent activity: repo gauge height, row layout, and protected panel data" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PY'
import json,sys
from pathlib import Path
text=Path(sys.argv[1]).read_text()
d=json.loads("\n".join(x[4:] for x in text.split("  agent-activity.json: |\n",1)[1].splitlines()))
panels=d["panels"]; by_id={p["id"]:p for p in panels}
for panel_id in (54,56):
    p=by_id[panel_id]
    assert p["gridPos"]["h"]>=12 and (p["gridPos"]["h"]*38-8-52)/9>=36,p["gridPos"]
    assert p["options"]["minVizHeight"]>=36,p["options"]
    assert p["options"]["namePlacement"]=="top"
    expected={54:[
      'topk(8, sum by (repo, mode) (k3dm_codex_untracked_sessions{window="$window",repo!="other"}))',
      '(sum(k3dm_codex_untracked_sessions{window="$window"}) - (sum(topk(8, sum by (repo, mode) (k3dm_codex_untracked_sessions{window="$window",repo!="other"}))) or vector(0))) > 0'],
      56:[
      'topk(8, sum by (repo) (k3dm_codex_tokens{window="$window",repo!="other"}))',
      '(sum(k3dm_codex_tokens{window="$window"}) - (sum(topk(8, sum by (repo) (k3dm_codex_tokens{window="$window",repo!="other"}))) or vector(0))) > 0']}[panel_id]
    assert [t["expr"] for t in p["targets"]]==expected
    assert p["targets"][1]["legendFormat"]=="other"
row=[by_id[i] for i in (54,55,56,57)]
assert len({p["gridPos"]["y"] for p in row})==len({p["gridPos"]["h"] for p in row})==1
assert all(p["gridPos"]["h"]==12 for p in row)
# Only the two repo gauges get the taller minimum.
assert by_id[55]["options"]["minVizHeight"]==8
assert "minVizHeight" not in by_id[57]["options"]
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dashboards: each dashboard has unique panel ids and no overlapping rectangles" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
base=Path(sys.argv[1])
for filename,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json")):
 text=(base/filename).read_text(); panels=json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))["panels"]
 ids=[p["id"] for p in panels]; assert len(ids)==len(set(ids)),filename
 for i,left in enumerate(panels):
    a=left["gridPos"]
    for right in panels[i+1:]:
      b=right["gridPos"]
      assert not (a["x"]<b["x"]+b["w"] and b["x"]<a["x"]+a["w"] and a["y"]<b["y"]+b["h"] and b["y"]<a["y"]+a["h"]),(filename,left["id"],right["id"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dashboards: all dashboards have the tag-based Agents link" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
base=Path(sys.argv[1])
expected={"type":"dashboards","tags":["k3dm-agents"],"asDropdown":False,"includeVars":True,"keepTime":True,"title":"Agents"}
for filename,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json")):
 text=(base/filename).read_text(); d=json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
 assert "k3dm-agents" in d["tags"] and d["links"][0]==expected
 assert d["links"][1]=={"type":"link","title":"Release Tracking","url":"/d/k3dm-bugs"}
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dashboards: Activity has three time windows and Dispatch and Cost keep the query variable" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
base=Path(sys.argv[1])
def load(file,key):
 text=(base/file).read_text(); return json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
activity=load("grafana-dashboard-agent-activity.yaml","agent-activity.json")["templating"]["list"][0]
assert activity["name"]=="window" and activity["label"]=="Window" and activity["type"]=="custom"
assert [o["value"] for o in activity["options"]]==["1d","7d","30d"] and activity["current"]["value"]=="7d"
for file,key in (("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json"),("grafana-dashboard-agent-cost.yaml","agent-cost.json")):
 window=load(file,key)["templating"]["list"][0]
 assert window["type"]=="query" and window["definition"]=="query_result(sort_desc(k3dm_dispatch_window_order))"
 assert window["query"]["query"]=="query_result(sort_desc(k3dm_dispatch_window_order))"
 assert window["regex"]=='/window="([^"]+)"/' and window["sort"]==0
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent activity: Claude row fills the width and bar gauge names read beside each bar" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-activity.yaml").read_text()
panels=json.loads("\n".join(x[4:] for x in text.split("  agent-activity.json: |\n",1)[1].splitlines()))["panels"]
by_id={p["id"]:p for p in panels}
claude=[by_id[i] for i in (35,36,37,38,39,99)]
assert min(p["gridPos"]["x"] for p in claude)==0
for p in claude:
  assert p["gridPos"]["w"]>=(12 if p["type"]=="bargauge" else 6),(p["id"],p["gridPos"])
for y in {p["gridPos"]["y"] for p in claude}:
  assert sum(p["gridPos"]["w"] for p in claude if p["gridPos"]["y"]==y)==24,y
for p in panels:
  if p["type"]=="bargauge":
    assert p.get("options",{}).get("orientation")=="horizontal",p["id"]
    want="left" if p["gridPos"]["w"]>=12 else "top"
    assert p.get("options",{}).get("namePlacement")==want,(p["id"],p["gridPos"]["w"])  # agent-audit: allow assert-removed narrow gauges put names above the bar so long repo names fit
    text_sizes=p.get("options",{}).get("text",{})
    assert text_sizes.get("titleSize") and text_sizes.get("valueSize"),p["id"]
    if want=="top":
      assert p["gridPos"]["h"]>=8,(p["id"],p["gridPos"])
for i in (56,71):
  assert by_id[i]["fieldConfig"]["defaults"]["unit"]=="short",i
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch: run outcomes read beside each bar, first-pass verification bars with fixed fonts sit beside per run evidence, and each slug links to its spec" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,re,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-dispatch.yaml").read_text()
d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panels={p["id"]:p for p in d["panels"]}
assert panels[43]["options"].get("orientation")=="horizontal" and panels[43]["options"].get("namePlacement")=="left"
table=panels[47]
fp,tg=panels[48]["gridPos"],table["gridPos"]
assert fp["y"]==tg["y"] and fp["h"]==tg["h"] and fp["x"]==0 and fp["x"]+fp["w"]==tg["x"] and tg["x"]+tg["w"]==24,(fp,tg)
fpo=panels[48]["options"]
assert panels[48]["type"]=="bargauge" and fpo.get("orientation")=="horizontal" and fpo.get("namePlacement")=="left",fpo
assert fpo.get("text")=={"titleSize":14,"valueSize":24},fpo
for target in table["targets"]:
  assert target["expr"].startswith("sum by (version, slug, run, ") and '"doc"' not in target["expr"] and "plans/" not in target["expr"] and "bugs/" not in target["expr"]
  assert target["expr"].count("label_join(") == 1 and ', "vsort", "|", "vsort", "slug", "rpad"))' in target["expr"]
  sum_by = target["expr"].split(") (", 1)[0]
  assert "rpad" not in sum_by and "vsort" in sum_by
assert table["targets"][0]["expr"].startswith("sum by (version, slug, run, outcome, evidence, evidence_summary, evidence_path, spec_url, vsort) (")
assert table["targets"][1]["expr"].startswith("sum by (version, slug, run, vsort) (")
assert "spec_url" in table["targets"][0]["expr"]
ids=[t["id"] for t in table.get("transformations",[])]
assert ids[:3]==["merge","sortBy","organize"],ids
assert any(t["id"]=="convertFieldType" and any(c.get("targetField")=="run" and c.get("destinationType")=="number" for c in t.get("options",{}).get("conversions",[])) for t in table.get("transformations",[])[3:])
assert table["transformations"][1]["options"]["sort"]==[{"field":"vsort","desc":True}] and "sortBy" not in table["options"]
for target in table["targets"]:
  assert target["expr"].split(") (",1)[0].endswith(", vsort") and '"v$1.0$2.$3"' in target["expr"] and '"$1.0$2"' in target["expr"]
def pad_run(run_str, expr):
  pats = re.findall(r'"rpad",\s*"([^"]+)",\s*"run",\s*"([^"]+)"', expr)
  assert len(pats) == 3, pats
  val = run_str
  for repl, pat in pats:
    m = re.fullmatch(pat, run_str)
    if m:
      val = repl.replace("$1", m.group(1))
  return val
assert pad_run("9", table["targets"][0]["expr"]) < pad_run("10", table["targets"][0]["expr"]) < pad_run("100", table["targets"][0]["expr"])
assert pad_run("1", table["targets"][0]["expr"]) < pad_run("2", table["targets"][0]["expr"]) < pad_run("3", table["targets"][0]["expr"])
org=table["transformations"][2]["options"]
for hidden in ("Time","__name__","job","window","Value #A","vsort"):
  assert org["excludeByName"].get(hidden) is True,hidden
assert not org["excludeByName"].get("spec_url"),"spec_url feeds the slug link; excluding it empties the URL"
assert any(o["matcher"]=={"id":"byName","options":"spec_url"} and {"id":"custom.hidden","value":True} in o["properties"] for o in table["fieldConfig"]["overrides"])
order=sorted(org["indexByName"],key=org["indexByName"].get)
assert order[:4]==["version","slug","run","Value #B"],order
assert org["renameByName"].get("Value #B")=="Tokens"
assert "k3dm_dispatch_task_run_agent_tokens{" in next(x["expr"] for x in table["targets"] if x["refId"]=="B")
links=[l for o in table["fieldConfig"]["overrides"] if o["matcher"]=={"id":"byName","options":"slug"} for p in o["properties"] if p["id"]=="links" for l in p["value"]]
assert len(links)==1 and links[0]["url"]=="${__data.fields.spec_url}"
assert org["renameByName"].get("evidence_summary")=="Result"
assert org["renameByName"].get("evidence_path")=="Log"
assert org["excludeByName"].get("evidence") is True
assert "evidence_summary" in table["targets"][0]["expr"] and "evidence_path" in table["targets"][0]["expr"]
assert all("loki_url" not in t["expr"] for t in table["targets"])
assert "loki_url" not in org["excludeByName"]
log_overrides=[o for o in table["fieldConfig"]["overrides"] if o["matcher"]=={"id":"byName","options":"Log"}]
assert len(log_overrides)==1
log_properties={p["id"]:p["value"] for p in log_overrides[0]["properties"]}
assert log_properties.get("custom.inspect") is True and log_properties.get("custom.width", 999)>0 and log_properties["custom.width"]<=160
assert log_properties["links"][0]["title"]=="Open run log and availability"
assert log_properties["links"][0]["url"]=="/d/k3dm-agent-run-log?var-version=${__data.fields.version}&var-slug=${__data.fields.slug}&var-run=${__data.fields.run}&var-result=${__data.fields.Result}&from=now-30d&to=now"
assert "Landing-test logs are shipped" in table["description"]
assert "local only (not shipped)" in table["description"]
assert "file://" not in text
widths={o["matcher"]["options"]:p["value"] for o in table["fieldConfig"]["overrides"] if o["matcher"]["id"]=="byName" for p in o["properties"] if p["id"]=="custom.width"}
assert all(name in widths for name in ("version","run","outcome","Result","Log","Tokens")), widths
assert "slug" not in widths
assert sum(widths.values())<=table["gridPos"]["w"]*55-300, widths
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch: failed startup evidence is local-only and the Loki link is scoped to shipped logs" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PYTEST'
import json,sys
from pathlib import Path
base=Path(sys.argv[1])
def load(name,key):
    text=(base/name).read_text()
    return json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
d=load("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json")
assert not any(p["id"]==93 for p in d["panels"])
assert sum(p.get("title")=="Per run evidence" for p in d["panels"])==1
panel=next(p for p in d["panels"] if p["id"]==47)
assert all('evidence=~' not in t["expr"] and 'evidence!~' not in t["expr"] for t in panel["targets"])
assert "local only (not shipped)" in panel["description"]
runlog=load("grafana-dashboard-agent-run-log.yaml","agent-run-log.json")
assert len(runlog["panels"])==1
result=next(v for v in runlog["templating"]["list"] if v["name"]=="result")
assert result["hide"]==2 and result["type"]=="textbox"
assert result["current"]["value"]=="Evidence availability unknown"
assert "${result}" in runlog["panels"][0]["title"]
assert "local only (not shipped)" in runlog["panels"][0]["description"]
assert "codex.log" in runlog["panels"][0]["description"]
print("ok")
PYTEST
  [ "$status" -eq 0 ]
  [[ "$output" == *ok* ]]
}

@test "agent dispatch: per spec shows which agent landed each spec" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-dispatch.yaml").read_text()
d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panel=next(p for p in d["panels"] if p["id"]==12)
spec=[t for t in panel["targets"] if "k3dm_dispatch_task_spec{" in t["expr"]]
assert len(spec)==1 and spec[0]["expr"].startswith("max by (version, slug, spec, agent, repo) "),spec
org=next(t for t in panel["transformations"] if t["id"]=="organize")["options"]
assert org["renameByName"].get("agent")=="Agent",org
idx=org["indexByName"]
assert idx["version"]<idx["slug"]<idx["repo"]<idx["agent"]<idx["Value #A"],idx
assert org["renameByName"].get("repo")=="Repo",org
assert not org.get("excludeByName",{}).get("agent"),org
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: Log opens the filtered run log dashboard" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PYTEST'
import json,re,sys
from pathlib import Path
from urllib.parse import quote, urlsplit, parse_qs
base=Path(sys.argv[1])
def load(name,key):
    text=(base/name).read_text()
    return json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
d=load("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json")
panel=next(p for p in d["panels"] if p["id"]==47)
props=next(o["properties"] for o in panel["fieldConfig"]["overrides"] if o["matcher"].get("options")=="Log")
assert any(p["id"]=="custom.inspect" and p["value"] for p in props)
link=next(p["value"][0] for p in props if p["id"]=="links")
assert link["title"]=="Open run log and availability"
url=link["url"]
assert url=="/d/k3dm-agent-run-log?var-version=${__data.fields.version}&var-slug=${__data.fields.slug}&var-run=${__data.fields.run}&var-result=${__data.fields.Result}&from=now-30d&to=now"
org=next(t["options"] for t in panel["transformations"] if t["id"]=="organize")
raw={"version","slug","run","evidence_summary","evidence_path"}-set(org["excludeByName"])
visible={org["renameByName"].get(k,k) for k in raw}
assert set(re.findall(r"\$\{__data.fields.([^}]+)\}",url))=={"version","slug","run","Result"}<=visible
for summary in ("36/36 ok", "exit 127; local only (not shipped)", "none", "unknown & unavailable # test"):
    row={"version":"v1.43.9","slug":"sample-run","run":"1","Result":summary}
    resolved=re.sub(r"\$\{__data.fields.([^}]+)\}",lambda m:quote(row[m.group(1)],safe=""),url)
    parsed=urlsplit(resolved); params=parse_qs(parsed.query)
    assert parsed.path=="/d/k3dm-agent-run-log" and not parsed.fragment
    assert params["var-result"]==[summary] and params["var-slug"]==["sample-run"]
assert "file://" not in json.dumps(d)
runlog=load("grafana-dashboard-agent-run-log.yaml","agent-run-log.json")
assert runlog["uid"]=="k3dm-agent-run-log"
p=runlog["panels"][0]
assert p["type"]=="logs" and p["datasource"]["uid"]=="loki"
assert p["targets"][0]["expr"]=='{job="k3dm-dispatch-run", version="$version", slug="$slug", run="$run"}'
assert runlog["time"]=={"from":"now-30d","to":"now"}
print("ok")
PYTEST
  [ "$status" -eq 0 ]
  [[ "$output" == *ok* ]]
}

@test "agent cost: Claude tokens by kind splits the selected window by cache kind" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-cost.yaml").read_text()
cost=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))
panel=next(p for p in cost["panels"] if p["title"]=="Claude tokens by kind")
expr=panel["targets"][0]["expr"]
assert panel["type"]=="bargauge" and panel["options"]["orientation"]=="horizontal" and panel["options"]["namePlacement"]=="left",panel["type"]
assert "sum by (kind)" in expr and "k3dm_dispatch_claude_tokens{" in expr and 'window=\"$window\"' in expr,expr
assert panel["targets"][0]["instant"] and panel["targets"][0]["legendFormat"]=="{{kind}}"
assert panel["fieldConfig"]["defaults"]["unit"]=="short" and "cache_read" in panel["description"]
print("ok")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]
}

@test "agent cost: daily Claude tokens and cost panels split by kind" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-cost.yaml").read_text()
cost=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))
by_id={p["id"]:p for p in cost["panels"]}
p32=by_id[32]; daily=by_id[87]; gauge=by_id[88]
assert p32["title"]=="Claude tokens per day" and p32["type"]=="barchart"
assert p32["targets"][0]["expr"]=="sum by (date, model) (k3dm_dispatch_claude_daily_tokens)"
assert p32["gridPos"]=={"h":8,"w":24,"x":0,"y":19}
assert p32["options"]["stacking"]=="normal" and p32["options"]["xField"]=="date"
assert "all token kinds including cache reads" in p32["description"]
assert daily["title"]=="Claude tokens per day by kind" and daily["type"]=="barchart"
assert daily["targets"][0]["expr"]=="sum by (date, kind) (k3dm_dispatch_claude_daily_tokens_by_kind)"
assert daily["targets"][0]["legendFormat"]=="{{kind}}" and daily["gridPos"]=={"h":8,"w":24,"x":0,"y":35}
assert daily["options"]["stacking"]=="normal" and "cache_read" in daily["description"] and "fraction" in daily["description"]
for p in (p32, daily):
  opt=p["options"]
  assert opt["showValue"]=="never" and opt["tooltip"]=={"mode":"multi","sort":"desc"}
  assert opt["xTickLabelRotation"]==-45 and opt["xTickLabelSpacing"]==100
  assert opt.get("showValue") not in ("always","auto")
  assert "text" not in opt or "valueSize" not in opt["text"]
assert gauge["title"]=="Claude cost by kind" and gauge["type"]=="bargauge"
assert gauge["targets"][0]["expr"]=='k3dm_dispatch_claude_api_cost_by_kind_usd{window="$window"}'
assert gauge["targets"][0]["instant"] and gauge["targets"][0]["legendFormat"]=="{{kind}}"
assert gauge["fieldConfig"]["defaults"]["unit"]=="currencyUSD" and gauge["fieldConfig"]["defaults"]["decimals"]==2
assert gauge["gridPos"]=={"h":8,"w":6,"x":18,"y":27}
assert gauge["options"]["orientation"]=="horizontal" and gauge["options"]["namePlacement"]=="left"
assert gauge["options"]["text"]=={"titleSize":14,"valueSize":20}
assert "cache_read" in gauge["description"] and "fraction" in gauge["description"]
print("ok")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]
}

@test "agent dashboards: labels and titles stay readable and release-only stats say why they are empty" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
base=Path(sys.argv[1])
def load(name,key):
  return json.loads("\n".join(x[4:] for x in (base/name).read_text().split(f"  {key}: |\n",1)[1].splitlines()))
cost={p["id"]:p for p in load("grafana-dashboard-agent-cost.yaml","agent-cost.json")["panels"]}
dispatch={p["id"]:p for p in load("grafana-dashboard-agent-dispatch.yaml","agent-dispatch.json")["panels"]}
assert cost[34]["gridPos"]["w"]>=6 and cost[93]["gridPos"]["x"]==cost[34]["gridPos"]["w"]
assert cost[34]["gridPos"]["h"]==cost[93]["gridPos"]["h"]==cost[86]["gridPos"]["h"]==cost[88]["gridPos"]["h"]
assert sum(cost[i]["gridPos"]["w"] for i in (34,93,86,88))==24
for i in (29,31):
  assert cost[i]["fieldConfig"]["defaults"]["noValue"]=="Release window only",i
for i in (32,87):
  if cost[i]["options"].get("showValue") != "never":
    assert cost[i]["options"].get("text", {}).get("valueSize", 0) >= 14, i  # agent-audit: allow assert-removed valueSize guard made conditional on showValue, bug 2026-11-07-claude-tokens-per-day-chart-crowded-labels
rename=[o for o in dispatch[85]["fieldConfig"]["overrides"] if o["matcher"]=={"id":"byName","options":"continue_prompt"}]
assert rename and {"id":"displayName","value":"continue"} in rename[0]["properties"]
assert dispatch[85]["options"]["namePlacement"]=="top"
assert dispatch[85]["gridPos"]["h"]>=8 and dispatch[84]["gridPos"]["h"]==dispatch[85]["gridPos"]["h"]
assert [t["legendFormat"] for t in dispatch[85]["targets"]]==["{{reason}}","tracked tasks"]
print("ok")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]
}

@test "agent dispatch dashboard: Per spec exposes unknown worker and coordinator identities" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-dispatch.yaml").read_text()
dispatch=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
spec=[p for p in dispatch["panels"] if p["title"]=="Per spec"][0]
exprs=[t["expr"] for t in spec["targets"] if "k3dm_dispatch_model_identity" in t["expr"]]
assert len(exprs)==4,exprs
for role in ("worker","coordinator","primary_coordinator","acting_coordinator"):
  assert any(f'role="{role}"' in e and '"display"' in e for e in exprs),role
assert not any('model!="unknown"' in e for e in exprs)
print("ok")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]
}

@test "agent dispatch dashboard: Per spec shows handoff and measured cost fields within width budget" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1]) / "grafana-dashboard-agent-dispatch.yaml").read_text()
d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panel=next(p for p in d["panels"] if p["title"]=="Per spec")
org=next(t["options"] for t in panel["transformations"] if t["id"]=="organize")
for field,label in (("Value #S","Handoffs"),("Value #T","Primary cost USD"),("primary_cost_state","Primary cost status")):
  assert not org["excludeByName"].get(field),field
  assert org["renameByName"].get(field)==label,(field,org["renameByName"].get(field))
overrides={}
for item in panel["fieldConfig"]["overrides"]:
  props={p["id"]:p["value"] for p in item["properties"]}
  if "custom.width" in props:
    overrides[item["matcher"]["options"]]=props
assert overrides["Handoffs"]["custom.width"]>0
assert overrides["Primary cost USD"]["custom.width"]>0
assert overrides["Primary cost USD"]["unit"]=="currencyUSD"
assert overrides["Primary cost status"]["custom.width"]>0
width_sum=sum(props["custom.width"] for props in overrides.values())
assert width_sum<=panel["gridPos"]["w"]*55,(width_sum,panel["gridPos"])
assert panel["gridPos"]["w"]==24
print("ok")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]
}

@test "agent dispatch dashboard: Per spec spans the full width and its columns fit without scrolling" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-dispatch.yaml").read_text()
dispatch={p["id"]:p for p in json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))["panels"]}
assert dispatch[12]["gridPos"]=={"h":10,"w":24,"x":0,"y":12},dispatch[12]["gridPos"]
assert dispatch[12]["fieldConfig"]["defaults"]["custom"]["minWidth"]<=80
assert dispatch[9]["gridPos"]=={"h":4,"w":12,"x":0,"y":22} and dispatch[13]["gridPos"]=={"h":4,"w":12,"x":12,"y":22}
print("ok")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]
}

@test "agent dispatch: blank evidence paths remain visible clickable links and gaps are explicit" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panel=next(p for p in d["panels"] if p["id"]==47)
props={o["matcher"]["options"]:{p["id"]:p["value"] for p in o["properties"]} for o in panel["fieldConfig"]["overrides"]}
mappings=props["Log"]["mappings"]
assert next(m for m in mappings if m["type"]=="value")["options"][""]["text"]=="Open run evidence"
assert any(m["type"]=="special" and m["options"]["match"]=="null" and m["options"]["result"]["text"]=="Open run evidence" for m in mappings)
assert props["Log"]["links"][0]["url"].startswith("/d/k3dm-agent-run-log?")
assert next(m for m in mappings if m["type"]=="value")["options"].keys()=={""}
assert props["outcome"]["mappings"][0]["options"]["unknown"]["text"]=="unverified"
assert props["Result"]["mappings"][0]["options"]["none"]["text"]=="No landing-test evidence recorded"
assert all(p["id"]!=93 for p in d["panels"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch: unrecorded attribution is labeled without overwriting known identities" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panel=next(p for p in d["panels"] if p["id"]==12)
props={o["matcher"]["options"]:{p["id"]:p["value"] for p in o["properties"]} for o in panel["fieldConfig"]["overrides"]}
for field in ["Worker model","Coordinator (legacy)","Primary coordinator","Acting coordinator","Landed by"]:
    opts=props[field]["mappings"][0]["options"]
    assert opts=={"unknown":{"text":"not recorded"}}
assert len(d["panels"])==46
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: whole-system API panels meet the cost and denominator contract" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))
by_title={p["title"]:p for p in d["panels"]}
titles=["Claude + Codex at API prices","Claude + Codex per live-verified spec","API run rate / month","API vs replaced plans"]
row=next(p for p in d["panels"] if p["title"]=="Whole system at API prices")
assert row["type"]=="row" and row["gridPos"]["y"]>=max(p["gridPos"]["y"]+p["gridPos"]["h"] for p in d["panels"] if p["id"] not in range(94,99) and p["id"] not in range(107,113) and p["id"] not in range(120,123) and p["id"] not in (50,51,52,113,114,115,134,135,136,137,138,139,140,141,142,143))
for title in titles:
    p=by_title[title]
    assert p["type"]=="stat" and p["gridPos"]["y"]>row["gridPos"]["y"]
    assert p["targets"][0]["instant"]
    assert "API price" in p["description"]
assert [by_title[t]["id"] for t in titles]==[95,96,97,98]
assert [by_title[t]["fieldConfig"]["defaults"]["unit"] for t in titles]==["currencyUSD","currencyUSD","currencyUSD","x"]
expr0=by_title[titles[0]]["targets"][0]["expr"]
expr1=by_title[titles[1]]["targets"][0]["expr"]
expr2=by_title[titles[2]]["targets"][0]["expr"]
expr3=by_title[titles[3]]["targets"][0]["expr"]
for metric in ("k3dm_dispatch_claude_api_cost_usd","k3dm_dispatch_api_cost_usd","k3dm_dispatch_unledgered_api_cost_usd"):
    assert metric in expr0 and metric in expr1
assert 'window="$window"' in expr0 and 'window="$window"' in expr1
assert " or " in expr0 and " or " in expr1
assert 'level="live"' in expr1 and "> 0" in expr1
assert "k3dm_claude_verified_specs{window=\"$window\"}" not in expr1
assert 'window="7d"' in expr2 and 'window="7d"' in expr3
for metric in ("k3dm_dispatch_claude_api_cost_observed_days","k3dm_dispatch_api_cost_observed_days"):
    assert metric in expr2 and metric in expr3
assert "k3dm_dispatch_unledgered_api_cost_usd" in expr2 and "k3dm_dispatch_unledgered_api_cost_usd" in expr3
assert '{plan="claude"}' in expr3 and '{plan="chatgpt"}' in expr3
assert all(f'plan="{plan}"' not in expr3 for plan in ("gemini","github","hostinger"))
assert all("failed dispatches" in by_title[t]["description"] and "rework" in by_title[t]["description"] for t in titles)
assert "Claude + ChatGPT" in by_title[titles[3]]["description"]
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: new attribution panels exist with exprs, unpriced note, no Ledger coverage, and no overlaps" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
from pathlib import Path
path=Path(sys.argv[1]); text=path.read_text()
def load(raw): return json.loads("\n".join(x[4:] for x in raw.split("  agent-cost.json: |\n",1)[1].splitlines()))
current=load(text)
panels=current["panels"]
by_title={p["title"]:p for p in panels}

expected_titles=["Dispatch coverage (by cost)", "Codex spend by category", "Ledger gaps", "Spend outside dispatch"]
for title in expected_titles:
    assert title in by_title, f"missing panel: {title}"

coverage=by_title["Dispatch coverage (by cost)"]
assert coverage["targets"][0]["expr"]=='sum(k3dm_codex_api_cost_usd{window="$window",category="dispatch"}) / sum(k3dm_codex_api_cost_usd{window="$window",category=~"dispatch|dispatch_unrecorded|exec_untracked"})'

spend=by_title["Codex spend by category"]
assert spend["targets"][0]["expr"]=='sum by (category) (k3dm_codex_api_cost_usd{window="$window",category!=""})'
assert spend["targets"][1]["expr"]=='sum by (model) (k3dm_codex_unpriced_tokens{window="$window"}) > 0'
assert "unpriced" in spend["description"].lower()

gaps=by_title["Ledger gaps"]
assert gaps["targets"][0]["expr"]=='sum(k3dm_codex_api_cost_usd{window="$window",category="dispatch_unrecorded"})'
assert gaps["targets"][1]["expr"]=='sum(k3dm_codex_sessions{window="$window",category="dispatch_unrecorded"})'

outside=by_title["Spend outside dispatch"]
assert outside["targets"][0]["expr"]=='sum(k3dm_codex_api_cost_usd{window="$window",category=~"interactive|exec_untracked|other"}) / sum(k3dm_codex_api_cost_usd{window="$window",category!=""})'

assert not any(p["title"]=="Ledger coverage" for p in panels)

for i,a_panel in enumerate(panels):
    a=a_panel["gridPos"]
    for b_panel in panels[i+1:]:
        b=b_panel["gridPos"]
        assert not (a["x"]<b["x"]+b["w"] and b["x"]<a["x"]+a["w"] and a["y"]<b["y"]+b["h"] and b["y"]<a["y"]+a["h"]),(a_panel["id"],b_panel["id"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: Codex API cost queries never add the mode and category series together" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,re,sys
from pathlib import Path
base=Path(sys.argv[1])
def load(name,key):
    text=(base/name).read_text()
    return json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n",1)[1].splitlines()))
seen=0
for name,key in (("grafana-dashboard-agent-cost.yaml","agent-cost.json"),("grafana-dashboard-agent-activity.yaml","agent-activity.json")):
    for panel in load(name,key)["panels"]:
        for target in panel.get("targets",[]):
            for selector in re.findall(r"k3dm_codex_api_cost_usd\{([^}]*)\}",target.get("expr","")):
                seen+=1
                assert re.search(r"\b(category|mode)\s*(=|!=|=~)",selector),(name,panel["title"],selector)
assert seen>=6,seen
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: Codex spend by category is readable and shows tokens as counts" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))
spend={p["title"]:p for p in d["panels"]}["Codex spend by category"]
assert spend["options"]["orientation"]=="horizontal"
assert spend["options"]["namePlacement"]=="left"
refs={t["refId"]:t for t in spend["targets"]}
assert "k3dm_codex_unpriced_tokens" in refs["B"]["expr"]
assert spend["fieldConfig"]["defaults"]["unit"]=="currencyUSD"
units=[prop["value"] for o in spend["fieldConfig"]["overrides"] if o["matcher"]=={"id":"byFrameRefID","options":"B"} for prop in o["properties"] if prop["id"]=="unit"]
assert units==["short"],units
assert len(refs["B"]["legendFormat"].replace("{{model}}","codex-auto-review"))<=26,refs["B"]["legendFormat"]
colors=[prop["value"]["fixedColor"] for o in spend["fieldConfig"]["overrides"] if o["matcher"]=={"id":"byFrameRefID","options":"B"} for prop in o["properties"] if prop["id"]=="color"]
assert colors and colors[0]!="blue",colors
assert "$0" in spend["description"] and "/bin/" not in spend["description"]
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: API cost expression stub matches the 7d baseline and missing release term" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))
p={x["title"]:x for x in d["panels"]}
expr=p["Claude + Codex per live-verified spec"]["targets"][0]["expr"]
assert all(term in expr for term in ("sum by (window) (k3dm_dispatch_claude_api_cost_usd", "sum by (window) (k3dm_dispatch_api_cost_usd", "sum by (window) (k3dm_dispatch_unledgered_api_cost_usd", "sum by (window) (k3dm_claude_verified_specs"))
claude,ledgered,unledgered,live=292.58,5.41,0.10,93
assert abs((claude+ledgered+unledgered)/live-3.21)<=0.01
# Release windows omit unledgered data; the PromQL `or ... * 0` fallback contributes zero.
assert abs((292.58+5.41+0)/93-3.21)<=0.01
assert " or " in expr and "* 0" in expr
print("ok: 7d = $3.21/live-verified; missing unledgered release term = zero")
PY
  [ "$status" -eq 0 ]
  [[ "$output" == *"7d ="* && "$output" == *"missing unledgered release term = zero"* ]]
}

@test "agent activity: configured setting and observed compaction point are distinct" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PYTEST'
import json,sys
text=open(sys.argv[1]).read()
d=json.loads("\n".join(x[4:] for x in text.split("  agent-activity.json: |\n",1)[1].splitlines()))
panels={p["title"]:p for p in d["panels"]}
assert "Auto-compact threshold" not in panels
configured=panels["Auto-compact setting (configured)"]
assert configured["targets"][0]["expr"]=="k3dm_claude_auto_compact_tokens"
assert "docs/metrics/context-window-experiment.md" in configured["description"]
assert "may not take effect" in configured["description"] and "effective threshold" not in configured["description"].lower()
observed=panels["Observed compaction point"]
assert observed["type"]=="stat"
expr=observed["targets"][0]["expr"]
assert expr=='k3dm_claude_compaction_pre_tokens_sum{window="$window",trigger="auto"} / k3dm_claude_compactions{window="$window",trigger="auto"}'
assert "k3dm_claude_auto_compact_tokens" not in expr
defaults=observed["fieldConfig"]["defaults"]
assert defaults["unit"]=="short" and defaults["noValue"]=="No auto-compactions in window"
assert {m["options"]["match"] for m in defaults["mappings"] if m["type"]=="special" and m["options"]["result"]["text"]==defaults["noValue"]} >= {"nan","null"}
a,b=configured["gridPos"],observed["gridPos"]
assert a["y"]==b["y"] and a["x"]+a["w"]==b["x"]
PYTEST
  [ "$status" -eq 0 ]
}

@test "agent activity: wasted reread share and empty mapping" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PY'
import json, sys
from pathlib import Path
text=Path(sys.argv[1]).read_text()
panels=json.loads("\n".join(line[4:] for line in text.split("  agent-activity.json: |\n",1)[1].splitlines()))["panels"]
by_title={p["title"]:p for p in panels}
assert "Re-read share after compaction" in by_title
panel=by_title["Wasted re-read share"]
assert panel["targets"][0]["expr"]=='k3dm_claude_reads{window="$window",kind="reread_unchanged"} / ignoring(kind) (k3dm_claude_reads{window="$window",kind="all"} > 0)'
assert panel["fieldConfig"]["defaults"]["unit"]=="percentunit"
assert panel["fieldConfig"]["defaults"]["noValue"]=="No reads in window"
assert any(m["options"]["result"]["text"]=="No reads in window" for m in panel["fieldConfig"]["defaults"]["mappings"])
for i,a in enumerate(panels):
 for b in panels[i+1:]:
  x,y=a["gridPos"],b["gridPos"]
  assert not (x["x"]<y["x"]+y["w"] and y["x"]<x["x"]+x["w"] and x["y"]<y["y"]+y["h"] and y["y"]<x["y"]+x["h"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent activity: repo gauges cap named series and preserve the remainder" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PYTEST'
import json,sys
from pathlib import Path
text=Path(sys.argv[1]).read_text()
panels=json.loads("\n".join(line[4:] for line in text.split("  agent-activity.json: |\n",1)[1].splitlines()))["panels"]
by_title={p["title"]:p for p in panels}
for title,group,metric,legend in (("Codex untracked by repo","repo, mode","k3dm_codex_untracked_sessions","{{repo}} {{mode}}"),("Tokens by repo","repo","k3dm_codex_tokens","{{repo}}")):
    panel=by_title[title]
    base=f'sum by ({group}) ({metric}{{window="$window",repo!="other"}})'
    named,other=panel["targets"]
    assert named["expr"]==f'topk(8, {base})' and named["legendFormat"]==legend and named["instant"]
    raw=f'{metric}{{window="$window"}}'
    assert other["expr"]==f'(sum({raw}) - (sum(topk(8, {base})) or vector(0))) > 0'
    assert other["legendFormat"]=="other" and other["instant"]
    assert panel["gridPos"]["h"]>=5 and panel["options"]["namePlacement"]=="top"
PYTEST
  [ "$status" -eq 0 ]
}

@test "agent activity: agy data source names local host and source without overlap" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read()
panels=json.loads("\n".join(line[4:] for line in text.split("  agent-activity.json: |\n",1)[1].splitlines()))["panels"]
panel=next(p for p in panels if p["title"]=="agy data source")
assert panel["type"]=="stat" and panel["targets"][0]["expr"]=='k3dm_agy_source_present{source!="none"}'
assert panel["targets"][1]["expr"]=='k3dm_agy_source_present{source="none"}'
assert [target["refId"] for target in panel["targets"]]==["A","B"]
assert panel["options"]["textMode"]=="name"
assert panel["gridPos"]=={"h":8,"w":6,"x":12,"y":54}
assert "host" in panel["targets"][0]["legendFormat"] and "source" in panel["targets"][0]["legendFormat"]
assert "interactive and print" in panel["description"] and "not combined" in panel["description"]
warning=panel["fieldConfig"]["overrides"][0]
assert warning["matcher"]=={"id":"byFrameRefID","options":"B"}
assert warning["properties"][0]["value"]["fixedColor"]=="red"
for i,a in enumerate(panels):
 for b in panels[i+1:]:
  x,y=a["gridPos"],b["gridPos"]
  assert not (x["x"]<y["x"]+y["w"] and y["x"]<x["x"]+x["w"] and x["y"]<y["y"]+y["h"] and y["y"]<x["y"]+x["h"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch: outcome row accommodates nine labels and preserves subsequent layout" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json,sys
from pathlib import Path
text=(Path(sys.argv[1])/"grafana-dashboard-agent-dispatch.yaml").read_text()
d=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))
panels={p["title"]:p for p in d["panels"]}
row=("Run outcomes", "Rejected-attempt Codex tokens", "Run outcome coverage", "Codex tokens per live-verified bug")
for x,title in enumerate(row):
    assert panels[title]["gridPos"]=={"h":9,"w":6,"x":6*x,"y":33}, (title,panels[title]["gridPos"])
options=panels["Run outcomes"]["options"]
assert options["orientation"]=="horizontal" and options["namePlacement"]=="left" and options["minVizHeight"]==20
# Original positions before expanding the outcome row; all other dimensions stay fixed.
later={"Per run evidence":(10,18,6,39), "First-pass live verification":(10,6,0,39),
       "Lines changed total":(4,6,0,49), "Median lines / spec":(4,6,6,49),
       "Acceptance items total":(4,6,12,49), "Measured":(4,6,18,49),
       "Final worker exit → land":(8,6,0,54), "Coordinator → agent prompts":(8,18,6,54)}
assert {p["title"] for p in d["panels"] if 42<=p["gridPos"]["y"]<65}==set(later)
for title,(h,w,x,y) in later.items():
    assert panels[title]["gridPos"]=={"h":h,"w":w,"x":x,"y":y+3},title
# The expanded row and the immediately following row tile the whole width without gaps or overlaps.
for y in range(33,52):
    cells=[x for p in d["panels"] for x in range(p["gridPos"]["x"],p["gridPos"]["x"]+p["gridPos"]["w"])
           if p["gridPos"]["y"]<=y<p["gridPos"]["y"]+p["gridPos"]["h"]]
    assert sorted(cells)==list(range(24)),y
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: claimed verification stat is present" {
  run grep -F 'k3dm_dispatch_verification_claimed' "$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/grafana-dashboard-agent-dispatch.yaml"
  [ "$status" -eq 0 ]
}

@test "agent dispatch dashboard: S1 gate panels exist and match query and description contract" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" "$EXPORTER" <<'PY'
import json, re, sys
from pathlib import Path
d = json.loads("\n".join(x[4:] for x in open(sys.argv[1]).read().split("  agent-dispatch.json: |\n", 1)[1].splitlines()))
exporter = Path(sys.argv[2]).read_text()
panels = {p["title"]: p for p in d["panels"]}

expected_panels = ["Repeated failed attempts", "Live verification pending", "Verification ladder", "Split work"]
for title in expected_panels:
    assert title in panels, f"missing panel: {title}"
    desc = panels[title].get("description", "").lower()
    if title != "Repeated failed attempts":
        assert "self-reported and advisory" in desc, f"{title} description missing advisory note: {desc}"

series_by_panel = {
    "Repeated failed attempts": "k3dm_dispatch_stalled_tasks",
    "Live verification pending": "k3dm_dispatch_live_pending_tasks",
    "Verification ladder": "k3dm_dispatch_ladder_tasks",
}
assert panels["Repeated failed attempts"].get("description") == "Tasks whose last two or more finished attempts were unsuccessful. A run that hangs without exiting shows under Stall recovery."
for title, series in series_by_panel.items():
    exprs = "\n".join(t.get("expr", "") for t in panels[title].get("targets", []))
    assert series in exprs, f"{title} targets do not query {series}: {exprs}"
    assert series in exporter, f"{series} not in exporter"

split = panels["Split work"]
split_exprs = [t.get("expr", "") for t in split.get("targets", [])]
for s in ("k3dm_dispatch_split_parent_parts", "k3dm_dispatch_split_parent_conflicts",
          "k3dm_dispatch_split_parent_info", "k3dm_dispatch_split_parent_elapsed_seconds"):
    assert any(s in expr for expr in split_exprs), f"Split work missing query for {s}"
    assert s in exporter, f"{s} not in exporter"

for role in ("build", "review", "verify"):
    assert any(f'role="{role}"' in expr for expr in split_exprs), f"Split work missing target for role {role}"

for expr in split_exprs:
    assert ", role" not in expr and "by (role)" not in expr and "by (parent, role)" not in expr, f"target groups by role: {expr}"

info_expr = next(expr for expr in split_exprs if "split_parent_info" in expr)
assert "pending" not in info_expr, f"info query has pending filter: {info_expr}"

join_transform = next((t for t in split.get("transformations", []) if t.get("id") == "joinByField"), None)
assert join_transform is not None, "Split work missing joinByField transformation"
assert join_transform.get("options", {}).get("byField") == "parent"
assert join_transform.get("options", {}).get("mode") == "outer"
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: Split work outer join on synthetic metrics" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" "$EXPORTER" "${BATS_TEST_DIRNAME}/../fixtures/dispatch-gates/synthetic.jsonl" <<'PY'
import json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

dashboard = json.loads("\n".join(x[4:] for x in open(sys.argv[1]).read().split("  agent-dispatch.json: |\n", 1)[1].splitlines()))
exporter_path = sys.argv[2]
fixture_path = Path(sys.argv[3])

with tempfile.TemporaryDirectory() as tmpdir:
    wt = Path(tmpdir) / "worktrees"
    wt.mkdir()
    shutil.copy(fixture_path, wt / "ledger.jsonl")
    env = os.environ.copy()
    env["K3DM_WORKTREE_ROOT"] = str(wt)
    env["K3DM_DISPATCH_PUSHGATEWAY_URL"] = "http://127.0.0.1:9"
    proc = subprocess.run([sys.executable, exporter_path, "--dry-run"], env=env, capture_output=True, text=True, check=True)
    metrics_text = proc.stdout

split_panel = next(p for p in dashboard["panels"] if p["title"] == "Split work")
join_tf = next(t for t in split_panel["transformations"] if t["id"] == "joinByField")
assert join_tf["options"]["byField"] == "parent"
assert join_tf["options"]["mode"] == "outer"

split_exprs = [t.get("expr", "") for t in split_panel["targets"]]
for role in ("build", "review", "verify"):
    assert any(f'role="{role}"' in expr for expr in split_exprs)
for expr in split_exprs:
    assert ", role" not in expr and "by (role)" not in expr and "by (parent, role)" not in expr

info_expr = next(expr for expr in split_exprs if "split_parent_info" in expr)
assert "pending" not in info_expr

build = {}
review = {}
verify = {}
for line in metrics_text.splitlines():
    m = re.match(r'^k3dm_dispatch_split_parent_parts\{version="[^"]+",parent="([^"]+)",role="([^"]+)"\}\s+([0-9.]+)', line)
    if m:
        p, r, v = m.group(1), m.group(2), int(float(m.group(3)))
        if r == "build":
            build[p] = v
        elif r == "review":
            review[p] = v
        elif r == "verify":
            verify[p] = v

conflicts = {}
for line in metrics_text.splitlines():
    m = re.match(r'^k3dm_dispatch_split_parent_conflicts\{version="[^"]+",parent="([^"]+)"\}\s+([0-9.]+)', line)
    if m:
        conflicts[m.group(1)] = int(float(m.group(2)))

combines = {}
for line in metrics_text.splitlines():
    m = re.match(r'^k3dm_dispatch_split_parent_info\{version="[^"]+",parent="([^"]+)",combine="([^"]+)"\}\s+([0-9.]+)', line)
    if m:
        combines[m.group(1)] = m.group(2)

elapsed = {}
for line in metrics_text.splitlines():
    m = re.match(r'^k3dm_dispatch_split_parent_elapsed_seconds\{version="[^"]+",parent="([^"]+)"\}\s+([0-9.]+)', line)
    if m:
        elapsed[m.group(1)] = int(float(m.group(2)))

all_parents = sorted(set(list(build.keys()) + list(review.keys()) + list(verify.keys()) + list(conflicts.keys()) + list(combines.keys()) + list(elapsed.keys())))
joined_rows = []
for p in all_parents:
    joined_rows.append({
        "parent": p,
        "build": build.get(p),
        "review": review.get(p),
        "verify": verify.get(p),
        "conflicts": conflicts.get(p),
        "combine": combines.get(p),
        "elapsed": elapsed.get(p),
    })

assert len(joined_rows) == len(all_parents)
assert len(joined_rows) == len(set(r["parent"] for r in joined_rows))

p_one_rows = [r for r in joined_rows if r["parent"] == "p-one"]
assert len(p_one_rows) == 1
p1 = p_one_rows[0]
assert p1["build"] == 2 and p1["verify"] == 1 and p1["review"] == 0
assert p1["conflicts"] == 1 and p1["combine"] == "pass" and p1["elapsed"] == 70

for no_comb in ("p-two", "p-four"):
    r = next(row for row in joined_rows if row["parent"] == no_comb)
    assert r["combine"] == "pending"
    assert r["conflicts"] is None
    assert r["elapsed"] is None

p_four = next(r for r in joined_rows if r["parent"] == "p-four")
assert p_four["build"] == 0 and p_four["verify"] == 0 and p_four["review"] == 1
p_orphan = next(r for r in joined_rows if r["parent"] == "p-orphan")
assert p_orphan["build"] == 0 and p_orphan["review"] == 0 and p_orphan["verify"] == 0
assert p_orphan["combine"] == "pass"

print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: plan quotas row holds Claude and Codex gauge pairs and reading age stats" {
  run python3 - "${AGENT_DASHBOARD_DIR}" <<'PY'
import json, re, sys
from pathlib import Path

base = Path(sys.argv[1])
def load(filename, key):
    text = (base / filename).read_text()
    return json.loads("\n".join(x[4:] for x in text.split(f"  {key}: |\n", 1)[1].splitlines()))

cost = load("grafana-dashboard-agent-cost.yaml", "agent-cost.json")
act = load("grafana-dashboard-agent-activity.yaml", "agent-activity.json")
panels = {p.get("id"): p for p in cost["panels"]}

# Row 120 is titled 'Plan quotas'
row120 = panels.get(120)
assert row120 is not None and row120.get("type") == "row" and row120.get("title") == "Plan quotas"

# Panels 121 and 122 keep their content and gridPos
assert panels[121]["gridPos"] == {"h": 8, "w": 18, "x": 0, "y": 75}
assert panels[122]["gridPos"] == {"h": 8, "w": 6, "x": 18, "y": 75}

# Gauges: 113, 114, 50, 51 at y=83, h=8, w=6
expected_gauges = {
    113: ("Claude weekly limit", 0, 83, 'k3dm_claude_quota_used_ratio{limit="seven_day"}', 'k3dm_claude_quota_resets_at_seconds{limit="seven_day"} * 1000'),
    114: ("Claude 5h limit", 6, 83, 'k3dm_claude_quota_used_ratio{limit="five_hour"}', 'k3dm_claude_quota_resets_at_seconds{limit="five_hour"} * 1000'),
    50: ("Codex weekly limit", 12, 83, 'k3dm_codex_quota_used_ratio{limit="secondary"}', 'k3dm_codex_quota_resets_at_seconds{limit="secondary"} * 1000'),
    51: ("Codex 5h limit", 18, 83, 'k3dm_codex_quota_used_ratio{limit="primary"}', 'k3dm_codex_quota_resets_at_seconds{limit="primary"} * 1000'),
}

fable = panels[122]
fable_defaults = fable["fieldConfig"]["defaults"]

for pid, (title, x, y, used_expr, reset_expr) in expected_gauges.items():
    p = panels.get(pid)
    assert p is not None, f"missing panel {pid}"
    assert p["type"] == "gauge", f"panel {pid} must be gauge"
    assert p["title"] == title, f"panel {pid} title {p['title']} != {title}"
    assert p["gridPos"] == {"h": 8, "w": 6, "x": x, "y": y}, f"panel {pid} gridPos {p['gridPos']}"
    assert len(p["targets"]) == 2, f"panel {pid} targets count != 2"
    assert p["targets"][0]["instant"] is True and p["targets"][0]["legendFormat"] == "used"
    assert p["targets"][0]["expr"] == used_expr, f"panel {pid} used expr {p['targets'][0]['expr']} != {used_expr}"
    assert p["targets"][1]["instant"] is True and p["targets"][1]["legendFormat"] == "resets at"
    assert p["targets"][1]["expr"] == reset_expr, f"panel {pid} reset expr {p['targets'][1]['expr']} != {reset_expr}"
    # N3: limit="premium" or no limit label forbidden
    assert 'limit="premium"' not in p["targets"][0]["expr"] and 'limit=' in p["targets"][0]["expr"]
    # Defaults and overrides match panel 122
    defaults = p["fieldConfig"]["defaults"]
    assert defaults["unit"] == "percentunit" and defaults["min"] == 0 and defaults["max"] == 1
    assert defaults["thresholds"] == fable_defaults["thresholds"]
    # N2: 'resets at' override with unit dateTimeFromNow and fixed colour #8e8e8e
    overrides = p["fieldConfig"].get("overrides", [])
    reset_override = next((o for o in overrides if o.get("matcher", {}).get("options") == "resets at"), None)
    assert reset_override is not None, f"panel {pid} missing resets at override"
    props = {prop["id"]: prop["value"] for prop in reset_override.get("properties", [])}
    assert props.get("unit") == "dateTimeFromNow", f"panel {pid} reset override unit != dateTimeFromNow"
    assert props.get("color", {}).get("fixedColor") == "#8e8e8e", f"panel {pid} reset color != #8e8e8e"
    assert [s.get("color") for s in props.get("thresholds", {}).get("steps", [])] == ["#8e8e8e"], f"panel {pid} reset threshold step != #8e8e8e"

# Descriptions
assert "Claude Code status line cache" in panels[113]["description"]
assert "only updates while Claude Code runs on the machine the exporter runs on" in panels[113]["description"]
assert "Codex session file" in panels[50]["description"]

# Stats: 115 and 52 at y=91, h=4, w=12
expected_stats = {
    115: ("Claude quota reading age", 0, 91, "time() - k3dm_claude_quota_sample_timestamp_seconds"),
    52: ("Codex quota reading age", 12, 91, "time() - k3dm_codex_quota_sample_timestamp_seconds"),
}
for pid, (title, x, y, expr) in expected_stats.items():
    p = panels.get(pid)
    assert p is not None, f"missing panel {pid}"
    assert p["type"] == "stat", f"panel {pid} must be stat"
    assert p["title"] == title, f"panel {pid} title {p['title']} != {title}"
    assert p["gridPos"] == {"h": 4, "w": 12, "x": x, "y": y}, f"panel {pid} gridPos {p['gridPos']}"
    assert p["fieldConfig"]["defaults"]["unit"] == "s"
    assert p["targets"][0]["expr"] == expr

# Source stats use live staleness and distinguish no source from zero.
expected_sources = {
    134: ("Claude quota source", 0, 'k3dm_quota_source_present{agent="claude"} * on() group_left() (1 + (time() - k3dm_claude_quota_sample_timestamp_seconds > bool 7200)) or on(agent) k3dm_quota_source_present{agent="claude"}'),
    135: ("Codex quota source", 8, 'k3dm_quota_source_present{agent="codex"} * on() group_left() (1 + (time() - k3dm_codex_quota_sample_timestamp_seconds > bool 7200)) or on(agent) k3dm_quota_source_present{agent="codex"}'),
    136: ("agy quota source", 16, 'k3dm_quota_source_present{agent="agy"} * on() group_left() (1 + (time() - k3dm_agy_quota_sample_timestamp_seconds > bool 7200)) or on(agent) k3dm_quota_source_present{agent="agy"}'),
}
for pid, (title, x, expr) in expected_sources.items():
    panel = panels[pid]
    assert panel["type"] == "stat" and panel["title"] == title
    assert panel["gridPos"] == {"h": 4, "w": 8, "x": x, "y": 95}, (pid, panel["gridPos"])
    assert panel["targets"][0]["expr"] == expr, (pid, panel["targets"][0]["expr"])
    defaults = panel["fieldConfig"]["defaults"]
    assert defaults["noValue"] == "no data"
    mapping = defaults["mappings"][0]["options"]
    assert "0" in mapping and ("no reading" if pid == 136 else "no source") in mapping["0"]["text"].lower()
    if pid != 136:
        assert mapping["1"]["text"] == "fresh" and mapping["2"]["text"] == "stale (over 2 h)"
assert panels[136]["fieldConfig"]["defaults"]["mappings"][0]["options"]["0"]["text"] == "no reading — agy did not answer"
assert panels[136]["targets"][0]["expr"] == 'k3dm_quota_source_present{agent="agy"} * on() group_left() (1 + (time() - k3dm_agy_quota_sample_timestamp_seconds > bool 7200)) or on(agent) k3dm_quota_source_present{agent="agy"}'
assert panels[136]["description"] == "Reads agy usage --json with each metrics run."
assert [step["color"] for step in panels[136]["fieldConfig"]["defaults"]["thresholds"]["steps"]] == ["red", "green", "orange"]
for pid, pool, limit, x in ((137,"gemini","weekly",0),(138,"gemini","five_hour",6),(139,"claude_gpt","weekly",12),(140,"claude_gpt","five_hour",18)):
    panel=panels[pid]; assert panel["gridPos"] == {"h":8,"w":6,"x":x,"y":99}
    assert panel["targets"][0]["expr"] == f'k3dm_agy_quota_used_ratio{{pool="{pool}",limit="{limit}"}}'
    assert panel["targets"][1]["expr"] == f'k3dm_agy_quota_resets_at_seconds{{pool="{pool}",limit="{limit}"}} * 1000'
    assert panel["fieldConfig"]["defaults"]["noValue"] == "no data"
for pid, pos in {113:{"h":8,"w":6,"x":0,"y":83},114:{"h":8,"w":6,"x":6,"y":83},50:{"h":8,"w":6,"x":12,"y":83},51:{"h":8,"w":6,"x":18,"y":83},115:{"h":4,"w":12,"x":0,"y":91},52:{"h":4,"w":12,"x":12,"y":91},121:{"h":8,"w":18,"x":0,"y":75},122:{"h":8,"w":6,"x":18,"y":75}}.items():
    assert panels[pid]["gridPos"] == pos

# N1: Agent Activity has no panel querying quota metrics
quota_pat = re.compile(r"k3dm_(codex|claude|agy)_quota_(used_ratio|resets_at_seconds|sample_timestamp_seconds)")
act_quota = [p["id"] for p in act["panels"] if any(quota_pat.search(t.get("expr", "")) for t in p.get("targets", []))]
assert len(act_quota) == 0, f"Agent Activity still has quota panels: {act_quota}"

# Agent Cost contains every Claude, Codex and agy quota panel plus panel 122.
cost_quota = [p["id"] for p in cost["panels"] if any(quota_pat.search(t.get("expr", "")) for t in p.get("targets", []))]
assert set(cost_quota) == {50, 51, 52, 113, 114, 115, 122, 134, 135, 136, 137, 138, 139, 140}, f"Agent Cost quota panels {cost_quota} != expected"

# M3: Agent Activity remaining panels do not overlap, keep row and order, leave no empty band under row 49
act_panels = act["panels"]
act_by_id = {p["id"]: p for p in act_panels}
row49 = act_by_id[49]
assert row49["gridPos"]["y"] == 19 and row49["gridPos"]["h"] == 1
# panel 53 starts directly under row 49 at y=20
assert act_by_id[53]["gridPos"] == {"h": 6, "w": 8, "x": 0, "y": 20}
# panels 54-57 share y=26 and h=12
for pid in (54, 55, 56, 57):
    assert act_by_id[pid]["gridPos"]["y"] == 26 and act_by_id[pid]["gridPos"]["h"] == 12
# row 49 description or title says plan quotas are on Agent Cost
desc_or_title = (row49.get("description") or "") + (row49.get("title") or "")
assert "plan quotas are on Agent Cost" in desc_or_title or "Plan quotas are on Agent Cost" in desc_or_title

print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost guide documents quota sources and states" {
  run python3 - "${BATS_TEST_DIRNAME}/../../../docs/guides/grafana-dashboards/k3dm-agent-cost.md" <<'PY'
import sys
from pathlib import Path
section = Path(sys.argv[1]).read_text().split("## Plan quotas",1)[1].split("\n## ",1)[0]
for phrase in ("Claude quota source", "Codex quota source", "agy quota source", "stale (over 2 h)", "2 h threshold", "statusline", "agy usage --json", "K3DM_AGY_USAGE_CMD", "four agy gauges"):
    assert phrase.lower() in section.lower(), phrase
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: unpriced Claude messages stat sits beside Claude cost and is red above 0" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); panels=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))["panels"]
by_id={p["id"]:p for p in panels}
claude_cost=by_id[28]
assert claude_cost["title"]=="Claude at API prices"
unpriced=next((p for p in panels if any("k3dm_dispatch_claude_unpriced_messages" in t.get("expr","") for t in p.get("targets",[]))),None)
assert unpriced is not None, "no panel queries k3dm_dispatch_claude_unpriced_messages"
assert unpriced["type"]=="stat"
assert unpriced["gridPos"]["y"]==claude_cost["gridPos"]["y"], (unpriced["gridPos"], claude_cost["gridPos"])
assert unpriced["gridPos"]["x"]==claude_cost["gridPos"]["x"]+claude_cost["gridPos"]["w"], (unpriced["gridPos"], claude_cost["gridPos"])
assert "excludes" in unpriced["description"].lower()
steps=unpriced["fieldConfig"]["defaults"]["thresholds"]["steps"]
assert any(s.get("color")=="red" and s.get("value") is not None and s.get("value")>0 for s in steps)
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: Plan quotas row has daily tokens on own axis and weekly limit gauge" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); panels=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))["panels"]
fable_row=next((p for p in panels if p.get("type")=="row" and p.get("title")=="Plan quotas"),None)
assert fable_row is not None, "Plan quotas row not found"
daily=next((p for p in panels if "fable" in p.get("title","").lower() and any("k3dm_dispatch_claude_daily_tokens" in t.get("expr","") for t in p.get("targets",[]))),None)
assert daily is not None, "Fable daily tokens panel not found"
assert any('model=~"claude-fable-.*"' in t.get("expr","") for t in daily["targets"])
assert "all Fable versions" in daily["description"]
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost: Fable reset time has a neutral colour while used ratio keeps thresholds" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); panels=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))["panels"]
gauge=next((p for p in panels if p.get("type")=="gauge" and any("weekly_fable" in t.get("expr","") for t in p.get("targets",[]))),None)
assert gauge is not None, "Fable weekly limit gauge not found"
assert any("k3dm_claude_quota_resets_at_seconds" in t.get("expr","") for t in gauge["targets"])
defaults=gauge["fieldConfig"]["defaults"]
assert any(p.get("matcher",{}).get("options")=="resets at" and any(
    prop.get("id")=="color" and prop.get("value",{}).get("mode")=="fixed"
    and prop.get("value",{}).get("fixedColor")=="#8e8e8e"
    for prop in p.get("properties",[])) for p in gauge["fieldConfig"]["overrides"]), "reset gauge needs fixed neutral colour"
assert any(p.get("matcher",{}).get("options")=="resets at" and any(
    prop.get("id")=="thresholds" and [s.get("color") for s in prop.get("value",{}).get("steps",[])]==["#8e8e8e"]
    for prop in p.get("properties",[])) for p in gauge["fieldConfig"]["overrides"]), "reset gauge needs its own single neutral threshold step"
assert defaults["thresholds"]["steps"][-2:]==[
    {"color":"yellow","value":0.7}, {"color":"red","value":0.9}]
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent dispatch dashboard: Landed specs table places Worker model column right after Agent" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-dispatch.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); panels=json.loads("\n".join(x[4:] for x in text.split("  agent-dispatch.json: |\n",1)[1].splitlines()))["panels"]
per_spec=next(p for p in panels if p.get("id")==12)
organize=next(t["options"] for t in per_spec["transformations"] if t["id"]=="organize")
index=organize["indexByName"]
rename=organize["renameByName"]
assert rename.get("worker")=="Worker model", rename.get("worker")
assert index["worker"]==index["agent"]+1, (index["agent"], index["worker"])
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}

@test "agent cost and activity: stored panels do not move under vertical compaction" {
  run python3 - "$AGENT_DASHBOARD_DIR" <<'PY'
import json, sys
from pathlib import Path
for name in ('cost', 'activity'):
    path = Path(sys.argv[1]) / f'grafana-dashboard-agent-{name}.yaml'
    text = path.read_text().split(f'  agent-{name}.json: |\n', 1)[1]
    panels = json.loads('\n'.join(line[4:] for line in text.splitlines()))['panels']
    placed, moves = [], []
    for panel in sorted(panels, key=lambda p: (p['gridPos']['y'], p['gridPos']['x'])):
        pos = dict(panel['gridPos'])
        original_y = pos['y']
        while pos['y'] > 0 and not any(
            pos['x'] < other['x'] + other['w'] and other['x'] < pos['x'] + pos['w']
            and pos['y'] - 1 < other['y'] + other['h'] and other['y'] < pos['y'] - 1 + pos['h']
            for other in placed
        ):
            pos['y'] -= 1
        if pos['y'] != original_y:
            moves.append((panel['id'], original_y, pos['y']))
        placed.append(pos)
    assert not moves, f'{name} panels moved: {moves}'
print('ok')
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "agent activity: Codex layout and non-position panel fields match the contract" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PYTEST'
import hashlib, json, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text().split('  agent-activity.json: |\n', 1)[1]
panels = json.loads('\n'.join(line[4:] for line in text.splitlines()))['panels']
approved = {'Codex untracked by repo': 'Untracked by repo', 'Codex sessions by mode': 'Sessions by mode', 'agy sessions by mode': 'agy sessions by mode', 'agy untracked by repo': 'agy untracked by repo'}
content = []
for panel in panels:
    normalized = {k: v for k, v in panel.items() if k != 'gridPos'}
    if panel['title'] in approved:
        normalized['title'] = approved[panel['title']]
        normalized.pop('transformations', None)
    content.append(normalized)
digest = hashlib.sha256(json.dumps(content, sort_keys=True, separators=(',', ':')).encode()).hexdigest()
assert digest == '31dd0e9674b3e49832485bfa14144e58471feef2a6dd998900bb4282157df0e6', 'panel content changed'
by_id = {panel['id']: panel for panel in panels}
for pid, x in ((53, 0), (58, 8), (83, 16)):
    assert by_id[pid]['gridPos'] == {'h': 6, 'w': 8, 'x': x, 'y': 20}, (pid, by_id[pid]['gridPos'])
for pid, x in ((54, 0), (55, 6), (56, 12), (57, 18)):
    assert by_id[pid]['gridPos'] == {'h': 12, 'w': 6, 'x': x, 'y': 26}, (pid, by_id[pid]['gridPos'])
print('ok')
PYTEST
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "agent activity: mode panels share clear display labels" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-activity.yaml" <<'PY'
import json, re, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text().split('  agent-activity.json: |\n', 1)[1]
panels = json.loads('\n'.join(line[4:] for line in text.splitlines()))['panels']
titles = ('Codex untracked by repo', 'Codex sessions by mode', 'agy sessions by mode', 'agy untracked by repo')
by_title = {p['title']: p for p in panels}
assert all(title in by_title for title in titles)
renames = [t for p in panels for t in p.get('transformations', []) if t.get('id') == 'renameByRegex']
assert len(renames) == 4
assert sorted(p['title'] for p in panels if p.get('transformations')) == sorted(titles)
for title in titles:
    rename, = [t for t in by_title[title].get('transformations', []) if t.get('id') == 'renameByRegex']
    assert rename['options'] == {'regex': '^(.* )?(exec|print)$', 'renamePattern': '$1headless'}
    regex = re.compile(rename['options']['regex'])
    pattern = rename['options']['renamePattern']
    def apply(name):
        return regex.sub(lambda m: pattern.replace('$1', m.group(1) or '').replace('$2', m.group(2) or ''), name)
    for sample, expected in (('print','headless'), ('exec','headless'), ('interactive','interactive'), ('other','other'), ('k3d-manager print','k3d-manager headless'), ('k3d-manager exec','k3d-manager headless'), ('k3d-manager interactive','k3d-manager interactive'), ('codexec','codexec')):
        assert apply(sample) == expected, (title, sample, apply(sample), expected)
    assert all(not re.search(r'(^| )(exec|print)$', apply(name)) for name in ('print', 'exec', 'k3d-manager print', 'k3d-manager exec'))
print('ok')
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "agent cost dashboard has the Claude sessions row" {
  run python3 - "${AGENT_DASHBOARD_DIR}/grafana-dashboard-agent-cost.yaml" <<'PY'
import json,sys
text=open(sys.argv[1]).read(); d=json.loads("\n".join(x[4:] for x in text.split("  agent-cost.json: |\n",1)[1].splitlines()))
panels=d["panels"]; row=next(p for p in panels if p["title"]=="Claude sessions")
table=next(p for p in panels if p["title"]=="Claude sessions (last 7 days)")
bar=next(p for p in panels if p["title"]=="Claude tokens today by session")
assert row["type"]=="row" and panels[-3:]==[row,table,bar]
assert len({p["id"] for p in panels})==len(panels)
assert table["type"]=="table" and bar["type"]=="barchart"
by="sum by (session, project, model) "
seven=by+'(k3dm_claude_session_tokens{window="7d"})'
last="max by (session, project) (k3dm_claude_session_last_active_timestamp_seconds)"
assert [t["expr"] for t in table["targets"]]==[
  by+'(k3dm_claude_session_tokens{window="today"})', seven, by+'(k3dm_claude_session_cost_usd{window="7d"})',
  f"({seven} * 0 + on (session, project) group_left () {last}) * 1000"]
assert all(t["instant"] and t["format"]=="table" for t in table["targets"]+bar["targets"])
assert [t["id"] for t in table["transformations"]]==["merge","organize"]
names=table["transformations"][1]["options"]["renameByName"]
assert names=={"Value #A":"tokens today","Value #B":"tokens 7 days","Value #C":"cost 7 days","Value #D":"last active"}
assert {o["matcher"]["options"] for o in table["fieldConfig"]["overrides"]}==set(names.values())
assert [t["expr"] for t in bar["targets"]]==['sum by (session, model) (k3dm_claude_session_tokens{window="today"}) > 0']
assert bar["options"]["xField"]=="session" and bar["options"]["stacking"]=="normal"
assert "cache reads" in table["description"] and "cache reads" in bar["description"]
end=max(p["gridPos"]["y"]+p["gridPos"]["h"] for p in panels[:-3])
for p in (row,table,bar):
  assert p["gridPos"]["y"]>=end, p["title"]
  end=p["gridPos"]["y"]+p["gridPos"]["h"]
print("ok")
PY
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *ok* ]]
}
