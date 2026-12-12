# adversary-checks slice 2 follow-up: exact replies, strict gate and safe results folder (rev 3)

**Status:** LANDED — adversary-checks@c9cf29ce (auto: land 2026-12-12; verify pending); rev 3, 2026-12-12 (Claude); Astra reviewed rev 1 (3 blocking / 3 should / 1 nit, all folded) and rechecked rev 2 (2 blocking / 2 should, dispositions below); intents approved
**Waiting on:** dispatch — since 2026-12-12
**Intent approval words:** "approved" (2026-12-12, to "Do you approve E1 (now sixteen sabotaged copies) and E2 for the adversary-checks strict-replies fix?", both intents shown in full)
**Intent approved:** operator, 2026-12-12
**Project:** OOB, private repo `wilddog64/adversary-checks`, branch `slice-2` (base `de9aedd`), PR #5
**Parent:** [`adversary-checks-slice-2-host-posture.md`](adversary-checks-slice-2-host-posture.md)
**Found by:** Astra's blind review of PR #5 ([review](../assets/2026-12-12-adversary-checks-pr5-astra-review.md)), NOT READY
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks`

## Problem

Claude reproduced each finding at `de9aedd` with fake replies, 2026-12-12 (line numbers are `de9aedd`):

| Id | Where | Input | Today | Wanted |
|---|---|---|---|---|
| B1 | `cli.py:102` | listed host name plus byte `0xff`, matching UUID | check runs | `refused` |
| B2 | `host_posture.py:155` | key file named after a hardware UUID | UUID in the result | `<id>` in its place |
| B3 | `host_posture.py:235` | `tcp4 0 0 *.9999 *.* LISTEN extra` | `pass` | `unknown` |
| B3b | `host_posture.py:229-239` | bad counters or foreign address; `0xff` after `LISTEN`; a cut-off last line | `pass` | `unknown` |
| B3c | `host_posture.py:237` | a port of 5,000 digits | whole run fails | `unknown` for that item |
| B4 | `host_posture.py:276` | rc 1, stderr `other file does not exist` | `pass` | `unknown` |
| B5 | `host_posture.py:255-268` | leading space before a known reply; a lone `0xff` | `pass`; whole run fails | `unknown` for that item |
| B6 | `host_posture.py:182` | OpenSSH key cut off after the cipher name | `pass`, encrypted | `error`, `encrypted: null` |
| S1 | `host_posture.py:44-54` | `fstat` fails after the file is opened | descriptor leaks | closed |
| S3 | `cli.py:41-43`, `:71-73` | `results` is a symlink to another folder | that folder is chmodded and written to | refused, untouched |

**S2, no change:** a malformed `[[host]]` row also stops `secret-exposure`. `targets.toml` is the allowlist for both
checks, so a file that does not parse fully is trusted by neither. This fails closed, and valid rows do not affect
`secret-exposure` (parent M4). The parent's "only ever reads" means "takes its authority from": neither check can be
authorised by the other's rows. The parent now says so. Requiring the `[[target]]` array is slice 1 behaviour, kept.

## Proof of external behaviour

Read-only on macOS 26.5, 2026-12-12, output compared as bytes. `fdesetup status`, `csrutil status`, `spctl --status`,
`defaults read` of the update keys and `socketfilterfw` each print one line ending in a single newline, rc 0, empty
stderr. `defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser` with no such key: rc 1, empty stdout,
stderr is a timestamp line, then
`The domain/default pair of (/Library/Preferences/com.apple.loginwindow, autoLoginUser) does not exist` and a newline.

`netstat -an -p tcp` on m4, m2 and m5: all 457 rows after the header match the new row pattern, each `LISTEN` row has
foreign address `*.*`, there is one header per reply, and the reply ends in a newline. The state names are the eleven
of the BSD TCP state table. All three auto-login replies match the new pattern. Only counts were recorded.

## Change

Apply this diff exactly (`patch -p0` from the repo root). Claude ran it against the suite at `de9aedd`: 94 of 95 tests
pass; the one red is the shortened fake auto-login reply corrected by test 11.

```diff
--- adversary_checks/checks/host_posture.py
+++ adversary_checks/checks/host_posture.py
@@ -24,6 +24,26 @@
 _PATTERNS = [("github-token", re.compile(rb"gh[pousr]_[A-Za-z0-9]{36}")), ("github-pat", re.compile(rb"github_pat_[A-Za-z0-9]{22}_[A-Za-z0-9]{59}")), ("aws-key-id", re.compile(rb"AKIA[0-9A-Z]{16}")), ("slack-token", re.compile(rb"xox[abprs]-[A-Za-z0-9-]{10,}")), ("stripe-live", re.compile(rb"sk_live_[A-Za-z0-9]{16,}")), ("private-key-block", re.compile(rb"-----BEGIN [A-Z ]*PRIVATE KEY-----")), ("gh-plaintext-token", re.compile(rb"^\s*oauth_token:", re.M)), ("kube-embedded-cred", re.compile(rb"^\s*(client-key-data|token):\s*\S", re.M)), ("docker-auth", re.compile(rb'"auth"\s*:\s*"[^"]+"'))]
 
 
+_REPLIES = {
+    "filevault": {b"FileVault is On.\n": "pass", b"FileVault is Off.\n": "fail"},
+    "firewall": {b"Firewall is enabled. (State = 1)\n": "pass", b"Firewall is disabled. (State = 0)\n": "fail"},
+    "firewall-stealth": {b"Firewall stealth mode is off\n": "fail"},
+    "sip": {b"System Integrity Protection status: enabled.\n": "pass", b"System Integrity Protection status: disabled.\n": "fail"},
+    "gatekeeper": {b"assessments enabled\n": "pass", b"assessments disabled\n": "fail"},
+    "auto-update": {b"1\n": "pass", b"0\n": "fail"},
+}
+_NO_AUTO_LOGIN = re.compile(rb"[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3} defaults\[[0-9]+:[0-9]+\] \nThe domain/default pair of \(/Library/Preferences/com\.apple\.loginwindow, autoLoginUser\) does not exist\n")
+_NETSTAT_HEADER = re.compile(rb"Proto Recv-Q Send-Q +Local Address +Foreign Address +\(state\) *")
+_NETSTAT_ROW = re.compile(rb"tcp(?:4|6|46) +[0-9]+ +[0-9]+ +([!-~]+) +([!-~]+) +(CLOSED|LISTEN|SYN_SENT|SYN_RCVD|ESTABLISHED|CLOSE_WAIT|FIN_WAIT_1|CLOSING|LAST_ACK|FIN_WAIT_2|TIME_WAIT) *")
+_LISTEN_ADDR = re.compile(r"(.+)\.([0-9]{1,5})")
+_UUID_SHAPE = re.compile(r"[0-9A-Fa-f]{8}(?:-?[0-9A-Fa-f]{4}){3}-?[0-9A-Fa-f]{12}")
+
+
+def _classify(key: str, reply: tuple[int, bytes, bytes]) -> str:
+    rc, out, err = reply
+    return "unknown" if rc != 0 or err else _REPLIES[key].get(out, "unknown")
+
+
 def _run(path: str, args: list[str]) -> tuple[int, bytes, bytes]:
     try:
         p = subprocess.run([path, *args], env=dict(ENV), stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10, check=False)
@@ -34,23 +54,16 @@
 
 def _fd_open(homefd: int, rel: str, directory: bool = False) -> int:
     parts = rel.split("/")
+    if not directory:
+        return _walk_open(homefd, parts)
     fd = os.dup(homefd)
     try:
-        for part in parts[:-1] if not directory else parts:
-            nxt = os.open(part, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0), dir_fd=fd)
+        for part in parts:
+            nxt = os.open(part, _DIR_FLAGS, dir_fd=fd)
             os.close(fd); fd = nxt
-        if directory:
-            return fd
-        nxt = os.open(parts[-1], os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0), dir_fd=fd)
-        os.close(fd)
-        st = os.fstat(nxt)
-        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
-            os.close(nxt)
-            raise OSError("unsafe file")
-        return nxt
+        return fd
     except BaseException:
-        try: os.close(fd)
-        except OSError: pass
+        os.close(fd)
         raise
 
 
@@ -154,7 +167,9 @@
 
 def _safe_name(name: str) -> str:
     name = re.sub(r"[\x00-\x1f\x7f]", "?", name)
-    return name[:64]
+    user = pwd.getpwuid(os.getuid()).pw_name
+    name = _UUID_SHAPE.sub("<id>", name)
+    return re.sub(re.escape(user), "<user>", name, flags=re.IGNORECASE)[:64]
 
 
 def _ssh_item(homefd: int, entry: HostEntry) -> HostItem:
@@ -179,7 +194,7 @@
                 try:
                     body = b"".join(lines[1:]).replace(b"\r", b"")
                     raw = base64.b64decode(body[:64], validate=True)
-                    if len(raw) < 32 or not raw.startswith(b"openssh-key-v1\0"): raise ValueError
+                    if len(raw) != 48 or not raw.startswith(b"openssh-key-v1\0"): raise ValueError
                     size = int.from_bytes(raw[15:19], "big")
                     if size > 48 or 19 + size > len(raw): raise ValueError
                     cipher = raw[19:19+size]
@@ -226,15 +241,18 @@
 
 def _listen(entry: HostEntry, bins: dict[str, str]) -> HostItem:
     rc, out, err = _run(bins["netstat"], ["-an", "-p", "tcp"])
-    lines = out.decode("ascii", "replace").splitlines()
-    header = next((x for x in lines if x.startswith("Proto Recv-Q Send-Q  Local Address")), None)
-    if rc != 0 or err or not header: return HostItem("listen-ports", "medium", "unknown", [])
-    unexpected, malformed = set(), False
-    for line in lines[lines.index(header)+1:]:
-        fields = line.split()
-        if len(fields) < 6 or fields[0] not in {"tcp4","tcp6","tcp46"} or fields[-1] != "LISTEN": continue
-        host, _, port = fields[3].rpartition(".")
-        if not port.isdecimal() or not 1 <= int(port) <= 65535: malformed = True; continue
+    lines = out.split(b"\n")
+    headers = [i for i, line in enumerate(lines) if _NETSTAT_HEADER.fullmatch(line)]
+    if rc != 0 or err or len(headers) != 1: return HostItem("listen-ports", "medium", "unknown", [])
+    unexpected, malformed = set(), lines[-1] != b"" or any(line.startswith(b"tcp") for line in lines[:headers[0]])
+    for line in lines[headers[0]+1:]:
+        if not line: continue
+        row = _NETSTAT_ROW.fullmatch(line)
+        if row is None: malformed = True; continue
+        if row[3] != b"LISTEN": continue
+        local = _LISTEN_ADDR.fullmatch(row[1].decode("ascii"))
+        if row[2] != b"*.*" or local is None or not 1 <= int(local[2]) <= 65535: malformed = True; continue
+        host, port = local[1], local[2]
         kind = _bind_kind(host)
         if kind == "unparsed": malformed = True
         elif kind == "exposed" and int(port) not in entry.listen_ports_allowed: unexpected.add(int(port))
@@ -252,28 +270,13 @@
         def item(id, sev, status, detail=None): items.append(HostItem(id, sev, status, detail or []))
         def command(key,args): return _run(paths[key], args)
         rc,out,err=command("sw_vers",["-productVersion"]); version=out.decode("ascii","ignore").strip() if rc==0 and not err and re.fullmatch(rb"[0-9]+\.[0-9]+(?:\.[0-9]+)?\n?",out) else None
-        def exact(key,args,yes,no,sev):
-            rc,o,e=command(key,args); val=o.decode("ascii","ignore").strip()
-            status = "pass" if rc==0 and not e and val==yes else "fail" if no is not None and rc==0 and not e and val==no else "unknown"
-            item(key,sev,status)
-        rc,o,e=command("fdesetup",["status"]); v=o.decode().strip(); item("filevault","high","pass" if rc==0 and not e and v=="FileVault is On." else "fail" if rc==0 and not e and v=="FileVault is Off." else "unknown")
-        rc,o,e=command("socketfilterfw",["--getglobalstate"])
-        item("firewall","high","unknown" if rc!=0 or e else {b"Firewall is disabled. (State = 0)\n":"fail",b"Firewall is enabled. (State = 1)\n":"pass"}.get(o,"unknown"))
-        rc,o,e=command("socketfilterfw",["--getstealthmode"]); val=o.decode().strip()
-        item("firewall-stealth","low","fail" if rc==0 and not e and val=="Firewall stealth mode is off" else "unknown")
-        rc,o,e=command("csrutil",["status"]); v=o.decode().strip(); item("sip","high","pass" if rc==0 and not e and v=="System Integrity Protection status: enabled." else "fail" if rc==0 and not e and v=="System Integrity Protection status: disabled." else "unknown")
-        rc,o,e=command("spctl",["--status"]); v=o.decode().strip(); item("gatekeeper","medium","pass" if rc==0 and not e and v=="assessments enabled" else "fail" if rc==0 and not e and v=="assessments disabled" else "unknown")
-        for key,label in (("AutomaticallyInstallMacOSUpdates","auto-update-os"),("CriticalUpdateInstall","auto-update-security"),("ConfigDataInstall","auto-update-security")):
-            rc,o,e=command("defaults",["read","/Library/Preferences/com.apple.SoftwareUpdate",key]); value=o.decode().strip()
-            if label=="auto-update-os": item(label,"medium","pass" if rc==0 and not e and value=="1" else "fail" if rc==0 and not e and value=="0" else "unknown")
-            else:
-                prev=next((x for x in reversed(items) if x.id==label),None)
-                status="pass" if rc==0 and not e and value=="1" else "fail" if rc==0 and not e and value=="0" else "unknown"
-                if prev is None: item(label,"medium",status)
-                elif status=="fail": prev.status="fail"
-                elif status!="pass" and prev.status!="fail": prev.status="unknown"
+        for key,sev,tool,args in (("filevault","high","fdesetup",["status"]),("firewall","high","socketfilterfw",["--getglobalstate"]),("firewall-stealth","low","socketfilterfw",["--getstealthmode"]),("sip","high","csrutil",["status"]),("gatekeeper","medium","spctl",["--status"])):
+            item(key,sev,_classify(key,command(tool,args)))
+        updates=[_classify("auto-update",command("defaults",["read","/Library/Preferences/com.apple.SoftwareUpdate",key])) for key in ("AutomaticallyInstallMacOSUpdates","CriticalUpdateInstall","ConfigDataInstall")]
+        item("auto-update-os","medium",updates[0])
+        item("auto-update-security","medium","fail" if "fail" in updates[1:] else "unknown" if "unknown" in updates[1:] else "pass")
         rc,o,e=command("defaults",["read","/Library/Preferences/com.apple.loginwindow","autoLoginUser"])
-        item("auto-login","high","pass" if rc==1 and not o and b"does not exist" in e else "fail" if rc==0 and o.strip() else "unknown")
+        item("auto-login","high","pass" if rc==1 and not o and _NO_AUTO_LOGIN.fullmatch(e) else "fail" if rc==0 and o.strip() else "unknown")
         items.append(_listen(entry,paths)); items.append(_secret_item(homefd, os.path.realpath(home))); items.append(_ssh_item(homefd,entry))
         outcome="findings" if any(x.status=="fail" for x in items) else "error" if any(x.status in {"unknown","error"} for x in items) else "pass"
         return CheckResult(outcome, tool_version="macos-builtin", items=items, os_version=version)
--- adversary_checks/cli.py
+++ adversary_checks/cli.py
@@ -35,12 +35,21 @@
         return None
 
 
+def _results_dir(root: Path) -> Path:
+    directory = root / "results"
+    directory.mkdir(mode=0o700, exist_ok=True)
+    fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
+    try:
+        os.fchmod(fd, 0o700)
+    finally:
+        os.close(fd)
+    return directory
+
+
 def _write_result(root: Path, check: str, target: str, start: str, end: str,
                   outcome: str, findings: list[dict], version: str | None, digest: str,
                   commit: str | None) -> None:
-    directory = root / "results"
-    directory.mkdir(mode=0o700, exist_ok=True)
-    os.chmod(directory, 0o700)
+    directory = _results_dir(root)
     stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
     safe_target = re.sub(r"[^A-Za-z0-9._-]", "_", target.replace("/", "__"))
     name = f"{stamp}-{check}-{safe_target}-{secrets.token_hex(4)}.json"
@@ -68,9 +77,7 @@
 def _write_host_result(root: Path, target: str | None, start: str, end: str, outcome: str,
                        items: list[dict], os_version: str | None, digest: str,
                        commit: str | None) -> None:
-    directory = root / "results"
-    directory.mkdir(mode=0o700, exist_ok=True)
-    os.chmod(directory, 0o700)
+    directory = _results_dir(root)
     stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
     name = f"{stamp}-host-posture-{target or 'refused'}-{secrets.token_hex(4)}.json"
     document = {"check": "host-posture", "target": target, "start": start, "end": end,
@@ -99,11 +106,11 @@
             raise ScopeRefused("invalid tool path")
         rc, name_out, name_err = host_posture._run(paths["scutil"], ["--get", "LocalHostName"])
         rc2, uuid_out, uuid_err = host_posture._run(paths["ioreg"], ["-rd1", "-c", "IOPlatformExpertDevice"])
-        name = name_out.decode("ascii", "ignore").strip()
+        name_match = re.fullmatch(rb"([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)\n", name_out)
         matches = re.findall(rb'^\s*"IOPlatformUUID"\s*=\s*"([0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12})"\s*$', uuid_out, re.M)
-        if rc != 0 or rc2 != 0 or name_err or uuid_err or not re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", name) or len(matches) != 1:
+        if rc != 0 or rc2 != 0 or name_err or uuid_err or name_match is None or len(matches) != 1:
             raise ScopeRefused("host identity unavailable")
-        entry = scope.require_host(name, matches[0].decode("ascii"))
+        entry = scope.require_host(name_match.group(1).decode("ascii"), matches[0].decode("ascii"))
         target = entry.name
         commit = _repo_commit(root, paths["git"], host_posture.ENV)
         result = host_posture.run(entry)
```

`README.md`: after the `Run:` paragraph add: "`host-posture` exits 0 when every item passes, 1 when any item fails, 2
when an item could not be read (`unknown` or `error`), and 3 when the Mac is not on the allowlist. Stealth mode reports
only `fail` or `unknown`: its `on` reply has not been captured."

## Tests (`tests/test_host_posture.py`, except 8 and 9 in `tests/test_cli.py`)

1. `test_gate_refuses_name_with_undecodable_or_padded_bytes` (B1) - name with `0xff`, a leading space, no newline, two
   newlines: exit 3, only two commands in the ledger. Control: the exact name runs the check.
2. `test_key_file_name_hides_uuid_and_user` (B2) - key files named `a-`, `b-` and `c-` plus a synthetic UUID (dashed,
   undashed, lower case; distinct prefixes because the Mac's file system ignores case) and with the current user name in upper case: neither text appears in the results file; `<id>` and `<user>` do.
   Control: `id_ed25519` is reported unchanged.
3. `test_listen_row_with_unexpected_shape_is_unknown` (B3, B3b, B3c) - subtests, each `unknown` with the other items
   still reported: `tcp4 0 0 *.9999 *.* LISTEN extra`; a missing field; protocol `tcp9`;
   `tcp4 bad 0 127.0.0.1.22 garbage LISTEN`; good counters with foreign address `garbage`; `0xff` after `LISTEN`; `0xff`
   inside `LISTEN`; a port of 5,000 digits; port 0; a loopback row cut off before its newline; a second header line;
   port `0000009999` (too long, though its value is in range); an exposed row placed before the header.
   Controls: `*.9999` well formed, with trailing spaces, is `fail`; a loopback row plus an `ESTABLISHED` row is `pass`; a
   malformed row beside an exposed one is `fail`.
4. `test_auto_login_pass_needs_the_exact_missing_key_reply` (B4) - `other file does not exist`; the reply for another
   domain; a line after it; no timestamp line; `0xff` as the first line; the real reply with rc 0: each not `pass`.
   Control: the real two-line reply is `pass`.
5. `test_padded_or_undecodable_replies_are_unknown_per_item` (B5) - for `fdesetup`, `csrutil`, `spctl`, stealth mode and
   each of the three update keys: the captured reply with a leading space, without its newline, and the byte `0xff` give
   `unknown` for that item, and the other items still appear. Control: each exact reply keeps its status.
6. `test_truncated_openssh_key_is_not_encrypted_pass` (B6) - 44 base64 characters ending after `aes256-ctr`: item
   `error`, `encrypted` null. Control: a 64-character prefix with the same cipher is `pass`.
7. `test_fd_open_closes_leaf_when_fstat_fails` (S1) - `fstat` raises `EIO`: every descriptor opened is closed. Control:
   without the failure the returned descriptor is open.
8. `test_host_result_refuses_symlinked_results_dir` (S3) - `results` links to a 0755 folder: raises, the folder keeps
   0755 and stays empty. Control: a real folder becomes 0700 and gets one file.
9. `test_secret_result_refuses_symlinked_results_dir` (S3) - the same for `_write_result`.
10. `test_update_security_combines_both_keys` - fail+pass, pass+fail, unknown+fail, fail+unknown give `fail`;
    pass+unknown, unknown+pass give `unknown`; pass+pass gives `pass`; the item appears once. Green on `de9aedd`: it
    guards the rewritten loop.
11. Existing fixtures: the default auto-login reply (`:92`) and the `pass` variant in
    `test_each_item_pass_fail_unknown_forms` (`:238`) become the real two-line reply. In `_invoke_cli` (`:168`) the fake `getpwuid` result gains `pw_name="fixture-user"`,
    which test 2 uses as the current user. Nothing else in existing tests changes.

Tests 1-9 are red at `de9aedd`. Total: 95 existing + 10 new = 105.

## Mutants (each restored after its red run)

| Id | Change | Red test |
|---|---|---|
| a | gate decodes with `errors="ignore"` and strips | 1 |
| b | `_safe_name` skips the UUID substitution | 2 |
| c | `_safe_name` skips the user substitution | 2 |
| d | a row that does not match `_NETSTAT_ROW` is skipped, not `malformed` | 3 |
| d2 | the foreign address check `row[2] != b"*.*"` is dropped | 3 |
| d3 | `_LISTEN_ADDR` takes any number of digits | 3 |
| d4 | `malformed` ignores the missing final newline | 3 |
| d5 | `malformed` ignores rows before the header | 3 |
| e | auto-login uses `b"does not exist" in e` | 4 |
| e2 | the first line of `_NO_AUTO_LOGIN` is `[^\n]*\n` | 4 |
| f | `_classify` strips `out` | 5 |
| g | `_classify` ignores rc and stderr | the rc and stderr cases in test 5 |
| h | key check back to `len(raw) < 32` | 6 |
| i | `_fd_open` opens the leaf itself without closing it on `fstat` failure | 7 |
| j | `_results_dir` drops `O_NOFOLLOW` | 8 and 9 |
| k | `auto-update-security` looks at `updates[1]` only | 10 |

For g, test 5 also gives each tool one exact captured reply (the `off` reply for stealth mode, which has no passing
reply) with rc 1, and with text on stderr: `unknown`.

## Review dispositions (Astra, rev 1, [review](../assets/2026-12-12-adversary-checks-strict-replies-r1-astra-review.md))

| Finding | Disposition |
|---|---|
| B1 loose listener rows | fixed: the whole line must match; mutants d, d2, d4 |
| B2 huge port crashes the run | fixed: at most five digits; mutant d3 |
| B3 any bytes accepted as the timestamp | fixed: exact timestamp shape; mutant e2 |
| S1 independent readers | no code change; reasoning added, parent wording clarified |
| S2 test 2 fixture | fixed: `pw_name` added to the fake user |
| S3 mutant g and stealth mode | fixed: uses the `off` reply |
| NIT case-insensitive names | fixed: distinct prefixes |

Recheck of rev 2 ([review](../assets/2026-12-12-adversary-checks-strict-replies-r2-astra-review.md)); rev 1 findings confirmed closed:

| Finding | Disposition |
|---|---|
| B1a `tcp` row before the header | fixed; mutant d5 |
| B1b `tcp4` row with an IPv6 address | declined: the verdict depends on the address, and `::1` is loopback whatever the protocol column says; existing tests use such rows |
| B2 results folder swapped for a link between check and write | declined: it needs write access to the repo as the same user, who could edit the checker itself. N4 now says what is covered: a folder that is a link when the write starts |
| S1 impossible date in the timestamp line | declined: the date carries no evidence; the exact diagnostic and rc 1 do |
| S2 mutant d3 depends on a Python setting | fixed: an overlong port whose value is in range |

## Files

| File | Change |
|---|---|
| `adversary_checks/checks/host_posture.py` | the diff |
| `adversary_checks/cli.py` | the diff |
| `README.md` | the sentence above |
| `tests/test_host_posture.py` | tests 1-7, 10, 11 |
| `tests/test_cli.py` | tests 8, 9 |

## Contract readers (grep at de9aedd)

- Result JSON: same keys, item ids and order. Changed values: `file` in the SSH item may contain `<id>` or `<user>`.
  `ssh_keys_unattended` is still compared with the real file name (`host_posture.py:200`), not the reported one.
- `_fd_open`: callers `_read_limited`, `_read_key_limited`, `_ssh_item`; errors and flags are unchanged.
- `results/`: writers are `_write_result` and `_write_host_result` only; both now use `_results_dir`.
- Nothing in k3d-manager reads any of these.

## Rules

- `python3 -I -m unittest` from the repo root: 105 tests OK; paste the last lines. Run every mutant; paste each red test.
- Build key headers and token-shaped text from split pieces so the gitleaks hook stays quiet. Synthetic UUIDs only.

## What NOT to do

- Do not run `host-posture` or the real system tools, read real dotfiles or `~/.ssh`, or use sudo or the network.
- Do not change existing tests beyond item 11, `scope.py`, `targets.toml` or the captures file.
- Do not update `memory-bank/`, commit, push, open a PR or use `--no-verify`. Do not touch files outside Files.

## Definition of Done

- [ ] The diff, the README sentence and tests 1-11 present; 105 tests OK; all sixteen mutants red, then restored.
- [ ] Changes left uncommitted; Claude verifies, commits and lands
      (`fix(host-posture): match exact replies, refuse odd host names, protect the results folder`).

## Acceptance

```yaml
must:
  - id: M1
    text: Every exact captured reply keeps the status it has at de9aedd, and a listed Mac still runs the check.
  - id: M2
    text: An unrecognised or undecodable reply makes only its own item unknown; the other items are still reported.
must_not:
  - id: N1
    text: A host name that is not byte-equal to a listed name plus one newline passes the gate.   # mutant a
  - id: N2
    text: A hardware UUID or the current user name appears in the results through a key file name.   # mutants b, c
  - id: N3
    text: A malformed LISTEN row, a different missing-key message, a padded reply, a failing command or a truncated key gives pass.   # mutants d, d2, d3, d4, d5, e, e2, f, g, h
  - id: N4
    text: A file descriptor stays open after a failed open, or a results folder that is a symlink when the write starts is chmodded or written to.   # mutants i, j
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4]
    intent: "With fake system replies, shows that the check says pass only when a reply matches exactly what macOS prints, marks just that one line unknown when it does not, refuses a Mac whose name is even one byte off, hides a hardware ID or your user name if a key file is named after it, and will not write results through a link to another folder. Each of sixteen sabotaged copies must be caught by a test."
  - id: E2
    kind: live
    proves: [M1, N2]
    intent: "Claude reruns the read-only check on m2, m4 and m5. Every line gives the same answer as today's run, and the results still contain no token, key, user name or hardware ID."
interface:
  - python3 -I bin/adversary-checks run host-posture; exit 0/1/2/3 unchanged
```
