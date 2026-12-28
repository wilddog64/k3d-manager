#!/usr/bin/env bats
# The three password jobs and notify.sh, run as they are against a Vault, a Keycloak and a cluster that keep their state.

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  platform_ops_dir="${SCRIPT_DIR}/etc/argocd/platform-ops"
  box="${BATS_TEST_TMPDIR}/box"
  [[ "$box" == "${BATS_TEST_TMPDIR}"/* ]]
  mkdir -p "$box/stubs"
  for name in grafana argocd keycloak; do
    yq -r 'select(.kind == "CronJob") | .spec.jobTemplate.spec.template.spec.containers[0].args[0]' \
      "$platform_ops_dir/$name-credential-rotator.yaml" > "$box/$name.sh"
    [ "$(wc -l < "$box/$name.sh")" -gt 30 ]
  done
  write_stand_in > "$box/stubs/curl"
  chmod +x "$box/stubs/curl"
  for name in kubectl cat head jq grep base64; do ln -s curl "$box/stubs/$name"; done
  # The mktemp of macOS ignores TMPDIR, and the check for files left behind looks there.
  printf '%s\n' '#!/bin/sh' 'PATH="$RT_REAL_PATH" exec mktemp -d "$TMPDIR/work.XXXXXX"' > "$box/stubs/mktemp"
  chmod +x "$box/stubs/mktemp"
  write_driver > "$box/drive.py"
}

drive() {
  run python3 "$box/drive.py" "$@"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the checks of this file see a leak, a loose mode and a file left behind" {
  drive control -
}

@test "a good run ends with the new password everywhere and no secret in arguments, environment or output" {
  drive good grafana
  drive good argocd
  drive good keycloak
}

@test "grafana: each call fails once, and the end is all new or all old" {
  drive each_failure grafana
}

@test "argocd: each call fails once, and the end is all new or all old" {
  drive each_failure argocd
}

@test "keycloak: each call fails once, and the end is all new or all old" {
  drive each_failure keycloak
}

@test "a Slack error or a file that cannot be written never undoes a finished rotation" {
  drive slack grafana
  drive slack argocd
  drive slack keycloak
}

@test "no work folder or an empty password stops or restores, without a half change" {
  drive stops grafana
  drive stops argocd
  drive stops keycloak
}

@test "keycloak: a failed rollback says so, exits 1 and removes its files" {
  drive rollback_fails keycloak
}

@test "notify.sh sends both messages with the keys in no argument, and says when curl is missing" {
  drive notify "$platform_ops_dir/notify.sh"
}

write_stand_in() {
  command cat <<'STANDIN'
#!/usr/bin/env python3
"""Stands in for curl, kubectl, cat, head, jq, grep and base64. Logs arguments, environment and file modes;
Vault, Keycloak, Argo CD, Grafana and Slack are one state file, so a test can compare how things ended."""
import base64, json, os, shutil, stat, sys, urllib.parse
state_dir, name, args = os.environ["RT_STATE"], os.path.basename(sys.argv[0]), sys.argv[1:]
files = [a[1:] for a in args if a.startswith("@") and a != "@-"]
files += [args[i + 1] for i, a in enumerate(args[:-1]) if a in ("--config", "--patch-file", "-Fqf") or (a == "-o" and name == "curl")]
modes = [[os.path.basename(f), stat.S_IMODE(os.stat(f).st_mode), stat.S_IMODE(os.stat(os.path.dirname(f)).st_mode)]
         for f in files if f != "/dev/null" and os.path.exists(f)]
with open(state_dir + "/log", "a") as log:
    log.write(json.dumps({"n": name, "a": args, "m": modes, "e": {k: v for k, v in os.environ.items() if not k.startswith("RT_")}}) + "\n")
if name == "cat" and args and args[0].startswith("/var/run/secrets"):
    sys.stdout.write("JWT-secret-1"); sys.exit()
if name == "head" and "/dev/urandom" in args:
    sys.stdout.buffer.write(bytes(range(24))); sys.exit()
if name not in ("curl", "kubectl"):
    real = shutil.which(name, path=os.environ["RT_REAL_PATH"]); os.execv(real, [name] + args)
s = json.load(open(state_dir + "/state"))
s["calls"] += 1
fails = str(s["calls"]) in os.environ.get("RT_FAIL", "").split(",")
def done(text="", code=0):
    json.dump(s, open(state_dir + "/state", "w")); sys.stdout.write(text); sys.exit(code)
def changed(): s["writes"].append(s["calls"])
if name == "kubectl":
    line, fed = " ".join(args), sys.stdin.read() if "-i" in args else ""
    if "platform-ops-notifications" in line and os.environ.get("RT_LOCK"):
        os.mkdir(os.path.join(os.environ["TMPDIR"], os.listdir(os.environ["TMPDIR"])[0], "slack_cfg"), 0o700)
    if fails: done(code=1)
    if "platform-ops-notifications" in line: done(base64.b64encode(s["slack"].encode()).decode())
    if "passwordMtime}" in line: done(base64.b64encode(s["mtime"].encode()).decode())
    if "admin\\.password}" in line: done(base64.b64encode(s["service"].encode()).decode())
    if "bcrypt" in args: done("Password: HASH(" + fed.rstrip("\n") + ")\n")
    if "patch" in args:
        text = open(args[args.index("--patch-file") + 1]).read() if "--patch-file" in args else args[args.index("-p") + 1]
        s["bodies"].append(text.rstrip("\n")); s["service"] = json.loads(text)["stringData"]["admin.password"]; changed()
    if "reset-admin-password" in args: s["service"] = fed; changed()
    done()
url = out = write = method = None; data = None; headers = []; i = 0
while i < len(args):
    a, v = args[i], args[i + 1] if i + 1 < len(args) else ""
    i += 2
    if a == "-X": method = v
    elif a in ("-H", "--header"): headers += open(v[1:]).read().splitlines() if v.startswith("@") else [v]
    elif a in ("-d", "--data", "--data-binary"):
        body = v.encode() if not v.startswith("@") else sys.stdin.buffer.read() if v == "@-" else open(v[1:], "rb").read()
        if a != "--data-binary" and v.startswith("@"): body = body.replace(b"\n", b"").replace(b"\r", b"")
        data = body if data is None else data + b"&" + body
    elif a == "--config": url = open(v).read().split('"')[1]
    elif a == "-o": out = v
    elif a == "-w": write = v
    elif a == "--max-time": pass
    else:
        i -= 1
        if not a.startswith("-"): url = a
method = method or ("GET" if data is None else "POST")
text, code, body = "", 200, (data or b"").decode()
if "hooks.example" in url:
    s["notices"].append(json.loads(body)["text"])
    if fails: done(code=28)
    code, text = s["slack_code"], "no such hook: " + s["slack"]
elif "sendgrid" in url or "pagerduty" in url: code = 202; s["sent"].append([url, headers, body])
elif fails: code = 500
elif url.endswith("/kubernetes/login"):
    code, text = (200, json.dumps({"auth": {"client_token": "VTOK-secret-2"}})) if json.loads(body)["jwt"] == "JWT-secret-1" else (403, "")
elif "/v1/secret/data/" in url:
    if "X-Vault-Token: VTOK-secret-2" not in headers: code = 403
    elif method == "GET": text = json.dumps({"data": {"data": s["vault"]}})
    else: s["bodies"].append(body); s["vault"] = json.loads(body)["data"]; changed()
elif url.endswith("/token"):
    form = urllib.parse.parse_qs(body, keep_blank_values=True)
    if form["password"] == [s["service"]] and form["username"] == ["admin"] and form["client_id"] == ["admin-cli"]:
        s["bearers"].append("BEARER-secret-%d" % s["calls"]); text = json.dumps({"access_token": s["bearers"][-1]})
    else: code = 401
elif "/users" in url:
    if not any("Authorization: Bearer " + b in headers for b in s["bearers"]): code = 401
    elif method == "GET": text = '[{"id":"u1"}]'
    else: s["bodies"].append(body); s["service"] = json.loads(body)["value"]; changed()
if code >= 400 and "-fsS" in args: sys.stderr.write("curl: (22) error: %d\n" % code); done(code=22)
if out: open(out, "w").write(text); text = ""
done(text + (str(code) if write else ""))
STANDIN
}

write_driver() {
  command cat <<'DRIVER'
#!/usr/bin/env python3
import concurrent.futures, json, os, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
NEW, SLACK = "".join("%02x" % n for n in range(24)), "https://hooks.example/T/SLACK-secret-3"
ODD = 'odd-SECRET "q" \\ & + % = ä\nsecond line'
WORDS = ("JWT-secret", "VTOK-secret", "SLACK-secret", "BEARER-secret", "odd-SECRET", "DB-SECRET", "HASH(", "SG-secret", "PD-secret", NEW)

def runs_stand_ins(shell):
    """The shell of Ubuntu's busybox-static runs its own cat before the one in PATH; the job's image does not."""
    box = tempfile.mkdtemp(dir=here)
    with open(box + "/cat", "w") as f: f.write("#!/bin/sh\necho stand-in\n")
    os.chmod(box + "/cat", 0o755)
    p = subprocess.run([shutil.which(shell[0]), *shell[1:], "-c", "cat /dev/null"], env={"PATH": box}, capture_output=True, text=True)
    return p.stdout == "stand-in\n"

shell = ["busybox", "sh"] if shutil.which("busybox") and runs_stand_ins(["busybox", "sh"]) else ["/bin/sh"]
if os.environ.get("ROTATOR_SHELL"): shell = os.environ["ROTATOR_SHELL"].split()
real = os.pathsep.join(p for p in os.environ["PATH"].split(os.pathsep) if p != here + "/stubs")

def run(script, vault=None, service=None, fail=(), slack=200, more=None, args=(), path=None, **extra):
    box = tempfile.mkdtemp(dir=here); os.mkdir(box + "/tmp")
    json.dump(dict(calls=0, writes=[], bodies=[], notices=[], sent=[], bearers=[], vault=vault, service=service, mtime="2026-01-01T00:00:00Z",
                   slack=SLACK, slack_code=slack), open(box + "/state", "w"))
    open(box + "/log", "w").close()
    os.chmod(box + "/tmp", extra.get("tmp_mode", 0o755))
    env = {"PATH": path or here + "/stubs" + os.pathsep + real, "HOME": box, "TMPDIR": box + "/tmp", "RT_STATE": box, "RT_REAL_PATH": real,
           "RT_FAIL": ",".join(map(str, fail)), **(more or {})}
    if extra.get("lock"): env["RT_LOCK"] = "1"
    p = subprocess.run([*shell, script, *args], env=env, capture_output=True, text=True, timeout=60, preexec_fn=lambda: os.umask(0o022))
    os.chmod(box + "/tmp", 0o755)
    r = json.load(open(box + "/state")); r.update(rc=p.returncode, out=p.stdout + p.stderr, left=os.listdir(box + "/tmp"))
    r["log"] = [json.loads(line) for line in open(box + "/log")]
    for left in r["left"]: os.chmod(box + "/tmp/" + left, 0o700)
    shutil.rmtree(box)
    return r

def safe(r, where):
    seen = {(call["n"], w) for call in r["log"] for w in WORDS for v in [*call["a"], *call["e"].values()] if w in v}
    assert not seen, (where, "secret in arguments or environment", sorted(seen))
    assert not [w for w in WORDS if w in r["out"]], (where, "secret in the output")
    assert all(m[1:] == [0o600, 0o700] for call in r["log"] for m in call["m"]), (where, "modes", [c["m"] for c in r["log"] if c["m"]])
    assert not r["left"], (where, "left behind", r["left"])
    for body in r["bodies"]:
        assert body == json.dumps(json.loads(body), separators=(",", ":"), ensure_ascii=False), (where, "not the bytes of jq -c", body)

def job(name, old=ODD, **how):
    vault = {"admin_password": old, "db_password": "DB-SECRET" + ODD} if name == "keycloak" else {"username": "admin", "password": old}
    service = "HASH(old)" if name == "argocd" else old
    r = run(here + "/" + name + ".sh", vault, service, **how)
    key = "admin_password" if name == "keycloak" else "password"
    r["is_old"] = r["vault"] == vault and r["service"] == service
    r["is_new"] = r["vault"] == {**vault, key: NEW} and r["service"] == ("HASH(" + NEW + ")" if name == "argocd" else NEW)
    return r

def good(name):
    r = job(name); safe(r, name)
    assert r["rc"] == 0 and r["is_new"], (name, r["rc"], r["out"], r["vault"], r["service"])
    assert len(r["notices"]) == 1 and "rotation completed" in r["notices"][0] and "WARN" not in r["out"], r["out"]
    assert {"curl", "jq", "kubectl", "cat", "head"} <= {c["n"] for c in r["log"]} and any(c["m"] for c in r["log"]), "the stand-ins were not used"
    return r

def each_failure(name):
    """Each call fails once: everything new and exit 0, or everything old and an error."""
    whole = good(name); first, last = whole["writes"][0], whole["writes"][-1]
    assert first >= 3 and len(whole["writes"]) >= 2
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda n: job(name, fail=[n]), range(1, whole["calls"] + 1)))
    ends = []
    for n, r in enumerate(results, 1):
        where = f"{name}, call {n} fails"; safe(r, where)
        assert r["is_new"] and r["rc"] == 0 or r["is_old"] and r["rc"] != 0, (where, r["rc"], r["vault"], r["service"], r["out"])
        assert n >= first or r["is_new"] or not r["writes"], (where, "wrote before it had read everything")
        ends.append(r["is_new"])
    assert ends[-1] and not ends[0] and not any(ends[n - 1] for n in whole["writes"]), ends

def slack(name):
    for r in (job(name, slack=500), job(name, slack=404)):
        safe(r, name + ", Slack refuses")
        assert r["rc"] == 0 and r["is_new"] and "WARN slack notice not delivered: HTTP " in r["out"], r["out"]
        assert "[response redacted]" in r["out"] and "grep" in {c["n"] for c in r["log"]}, r["out"]
    r = job(name, lock=True); safe(r, name + ", file cannot be written")
    assert r["rc"] == 0 and r["is_new"] and "WARN slack notice not delivered: HTTP 000" in r["out"], (r["rc"], r["out"])

def stops(name):
    r = job(name, tmp_mode=0o500)
    assert r["rc"] != 0 and r["is_old"] and not r["writes"] and not r["log"], (r["rc"], r["log"])
    if name == "keycloak":
        r = job(name, old=""); safe(r, name + ", empty password")
        assert r["rc"] != 0 and r["is_old"] and not r["writes"], r["rc"]
    else:
        r = job(name, old="", fail=[good(name)["writes"][-1]]); safe(r, name + ", empty password")
        assert r["rc"] != 0 and r["is_old"] and len(r["writes"]) >= 2, (r["rc"], r["vault"])
    if name == "argocd":  # without the old hash a later failure would restore an empty one
        r = job(name, fail=[3]); safe(r, name + ", old hash not read")
        assert r["rc"] != 0 and r["is_old"] and not r["writes"], (r["rc"], r["writes"])

def rollback_fails(name):
    whole = good(name)
    verify = max(n for n, c in enumerate([c for c in whole["log"] if c["n"] in ("curl", "kubectl")], 1) if any("/token" in a for a in c["a"]))
    r = job(name, fail=[verify, verify + 1], slack=500); safe(r, name + ", rollback fails")
    assert r["rc"] == 1 and len(r["notices"]) == 1 and "rollback failed" in r["notices"][0], (r["rc"], r["notices"])
    assert "[response redacted]" in r["out"], r["out"]

def notify(script):
    keys = {"SENDGRID_API_KEY": "SG-secret-7", "PAGERDUTY_ROUTING_KEY": "PD-secret-8", "NOTIFICATION_EMAIL": "ops@example.invalid"}
    title, message = 'a "title" \\ x', 'line "one"\nline two & more'
    r = run(script, more=keys, args=["critical", title, message]); safe(r, "notify")
    assert r["rc"] == 0 and len(r["sent"]) == 2, r["out"]
    (_, headers, mail), (_, _, page) = r["sent"]
    mail, page = json.loads(mail), json.loads(page)
    assert "Authorization: Bearer SG-secret-7" in headers and mail["content"][0]["value"] == message
    assert mail["subject"] == "[k3d-manager] " + title and mail["personalizations"][0]["to"][0]["email"] == "ops@example.invalid"
    assert page["routing_key"] == "PD-secret-8" and page["payload"]["summary"] == title and page["payload"]["custom_details"]["message"] == message
    assert page["payload"]["severity"] == "critical" and {"curl", "jq"} <= {c["n"] for c in r["log"]}
    r = run(script, more=keys, args=["info", "t", "m"]); safe(r, "notify info")
    assert r["rc"] == 0 and ["sendgrid" in x[0] for x in r["sent"]] == [True], r["sent"]
    r = run(script, args=["warning", "t", "m"])
    assert r["rc"] == 0 and not r["sent"] and "Email skipped" in r["out"] and "PagerDuty skipped" in r["out"], r["out"]
    bare = here + "/bare"; os.makedirs(bare, exist_ok=True)
    if not os.path.lexists(bare + "/mktemp"): os.symlink(here + "/stubs/mktemp", bare + "/mktemp")
    for tool in ("rm", "sh", "busybox"):
        if shutil.which(tool, path=real) and not os.path.lexists(bare + "/" + tool): os.symlink(shutil.which(tool, path=real), bare + "/" + tool)
    r = run(script, more=keys, args=["critical", "t", "m"], path=bare); safe(r, "notify without curl")
    assert r["rc"] == 0 and not r["log"] and not r["sent"], r["out"]
    assert "Email" in r["out"] and "PagerDuty" in r["out"] and r["out"].count("curl") >= 2, r["out"]

def control(_):
    """A leak, a loose mode and a changed body are really seen."""
    for text, word in (('curl -s -H "X-Vault-Token: VTOK-secret-2" http://v:8200/v1/secret/data/x', "arguments"),
                       ('export T=VTOK-secret-2; jq -n 1', "arguments"), ("echo VTOK-secret-2", "output"),
                       ('mkdir "$TMPDIR/w"; echo x > "$TMPDIR/w/f"; curl -s --header "@$TMPDIR/w/f" http://v:8200/v1/secret/data/x; rm -r "$TMPDIR/w"', "modes"),
                       ('echo x > "$TMPDIR/f"', "left behind")):
        open(here + "/control.sh", "w").write(text + "\n")
        try: safe(run(here + "/control.sh"), "control")
        except AssertionError as error: assert word in str(error), (text, error)
        else: raise AssertionError("not seen: " + text)

globals()[sys.argv[1]](sys.argv[2])
DRIVER
}
