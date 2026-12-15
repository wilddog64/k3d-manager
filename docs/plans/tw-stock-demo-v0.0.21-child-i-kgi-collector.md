# tw-stock-demo v0.0.21 child I — KGI collector on the demo host

**Status:** LANDED — tw-stock-demo@17575485 (auto: land 2026-12-13; verify pending); rev 2, 2026-12-13 (Claude); Neon and Fable blind reviews of rev 1 folded in; intents approved
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` (market-hours proof, harness design, accepted mock-up); siblings: child J (writer and gap filling), child K (chart)
**Approval:** the friend accepted the mock-up and asked to start (relayed by the operator, 2026-12-13: "my friend confirm everything looks right so we can get started")
**Intent approval words:** "yes" (2026-12-13, to: "Do you approve those three checks so Luna can start building the KGI program?", with KC-E1, KC-E2 and KC-E3 listed in plain words; server and security part, the operator's to approve)
**Intent approved:** operator, 2026-12-13
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** high (holds the customer's broker login; security track)

## Goal

A small program on the friend's VM logs in to KGI before the market opens, receives 加權指數 every 5 seconds, and offers the day's values to one reader inside the VM. It is the only thing that ever sees the KGI login.

## Policy answers

1. **Storing the login (operator, 2026-12-13, "sounds good"):** typed once by the operator at a hidden prompt on the VM and kept as a Kubernetes Secret (`secrets-encryption: true`), mounted as files into this pod only. The friend's own
   Vault comes with the product stack after a contract; the program reads files, so only their source changes then. Never our hub's Vault. **The friend's OK (2026-12-14): "可以".** KGI password, once the same as the VM's, stays: the friend, 2026-12-14, "凱基密碼不好改, 可以改 VM 登入密碼嗎?" (hard to change). The VM account's password is changed instead, before the live step, so the two differ.
2. **Refused login (operator, same answer):** stop after one refusal and wait for a person. A lost network keeps reconnecting.
3. **Gaps (friend, 2026-12-13, "補資料"):** filled from the exchange's public page, with a note (child J).

## Design

```
KGI 210.61.188.21:8000  <--  collector pod (ns kgi-collector: login, KGI library)  <--GET /state--  writer pod (ns stock-demo, child J)  -->  Postgres  -->  Grafana (child K)
```

The writer asks; the collector only answers. The pod with the KGI library has no route to the database, the charts, DNS or the internet, and the pod with the database password never sees the KGI login.

### Contract: `GET /state` on port 8080 (children I and J)

```json
{"v":1,"code":"IX0001","date":"2026-12-14","state":"live","unknown_types":0,"dropped":0,"ticks":[[90005,3732196],[90010,3740112]]}
```

- `date`: today in Taipei (+08:00), by the collector's clock. The tick list is emptied at 00:00 Taipei, so `ticks` always belong to `date`, in every state.
- `state`: `off` (outside the session) · `connecting` · `live` (logged in) · `lost` (network, reconnecting) · `stopped` (no more logins today) · `refused` (waiting for a person) · `no_library`.
- `ticks`: `[HHMMSS, value x100]`, strictly increasing time, at most 4,000. Nothing else from the KGI library appears: no account name, topic or status text.

## Proofs

| # | Claim | Proof |
|---|---|---|
| P1 | Login, `SubQuotesNewIndex`, `UnSubQuotesNewIndex`, `Logout`, `Dispose` work under `mono:6.12.0.182` on this VM, exit 0 | parent, three runs 2026-12-13 |
| P2 | TAIEX is `PI31021`, `DT` 31021, `IndexNo` `IX0001`; `IndexTime`, `LatestIndex` Int32; exactly one value per 5 s (12 in 60 s) | same |
| P3 | Codes also arrive under `DT` 32021 (OTC), so the type is checked too | run 2: `IX0103`, `IX0108` in both groups |
| P4 | Only endpoint seen: `210.61.188.21:8000` | parent fact 11 and the three runs |
| P5 | Image index `mono:6.12.0.182@sha256:34d816779b1248b5cfd095770b64ecbaf1798e2aca693a91c11a018dce9c7ad5`, contains `mcs`; amd64 aborts under emulation on Apple silicon, arm64 works | m4, 2026-12-13 |
| P6 | DLL sizes 196,608 + 515,808 + 41,856 + 124,128 bytes; a Secret holds at most 1 MiB; `kubectl apply` adds the whole object as an annotation, capped at 262,144 bytes, so it cannot carry them | sizes on the VM; Kubernetes `TotalAnnotationSizeLimitB` (Neon) |
| P7 | KGI's trading software allows one login at a time; the API "should not" count (應該不影響: expected, not certain). The friend was not logged out during our runs | friend, who asked KGI, 2026-12-13 17:39 PST |
| P8 | Status names (`Intelligence.COM_STATUS`): `CONNECT_READY=0 CONNECT_FAIL=1 DISCONNECTED=2 LOGIN_READY=3 LOGIN_FAIL=4 LOGIN_UNKNOW=5 SUBSCRIBE=6 UNSUBSCRIBE=7 HEART_BEAT=8 ACK_REQUESTID=9 RECOVER_DATA=10 LOGIN_FROM_CLOSE=11 AS400_CONNECTED=12 AS400_CONNECTFAIL=13 AS400_DISCONNECTED=14 QUEUE_WARNING=15 ACCTCNT_NOMATCH=16 NOVALIDCERT=17 NOCGCSPIAPI=18`. A wrong login was seen as `LOGIN_FAIL` with code 78 (2026-12-07); code 3 after an unclean end (2026-12-08) | DLL metadata read offline, m4, 2026-12-13 18:06 PST |
| P9 | API used, exact: `new Intelligence.QuoteCom(string host, int port, string SourceId, string token)` called with `("", 8000, "API", token)`; `Connect2Quote(string, int, string id, string pwd, char center, string)` with center `' '` and last `""`; events `OnGetStatus(object, COM_STATUS, byte[])`, `OnRcvMessage(object, Package.PackageBase)`, `OnRcvServerTime(object, System.DateTime)`; `SubQuotesNewIndex()`, `UnSubQuotesNewIndex()`, `Logout()`, `Dispose()`; `PackageBase.DT` compares as int | `login.cs` compiled and run on the VM; metadata, m4 |
| P10 | DLL sha256: `QuoteCom.dll` 25edaeb4143509ee3b78d320e11faf44abe933d09e6fdfd353ffa67d23a506e6 · `Package.dll` 5b0d107e8390a0638ae4abd02db18c0a781d43750f65b46ea4721d4fd7cc40fc · `PushClient.dll` 24e99648d8da9929a1d2cd7a91d7e261af9a96e03a92b080359a8c618feb3242 · `ICSharpCode.SharpZipLib.dll` 70d58f268a1a3fee3e88c77da7bd3b5130d0f63cf0dc4ce3aad16b0f9fbe8bb1 | copies from the VM, m4, 2026-12-13 |
| P11 | Mono can abort with a core dump | parent fact 9 |

## Change

### §1 Program: `collector/Core.cs` and `collector/Kgi.cs`

`Core.cs` names no KGI type, so it compiles and is tested without the library; clock, waiting and the KGI side are passed in. `Kgi.cs` is the thin adapter (P9).

**Session.** Weekdays in Taipei, fixed +08:00: from 08:45:00 to 13:40:00. Started inside it: log in at once. Outside: `off`, no connection.

**One login, one answer.** The Secret holds a random, non-secret `generation`. `/run/kgi` is a small persistent volume.

1. If `/run/kgi/blocked` contains the current generation: `refused`, never connect.
2. Before every `Connect2Quote`: write the generation to `/run/kgi/blocked` (write, flush to disk, rename). So a crash, kill or power cut in the middle of a login counts as a refusal.
3. `LOGIN_READY`: remove the file. State `live`.
4. `CONNECT_FAIL`, or 30 s without `CONNECT_READY`: the login was never sent. Remove the file; network rule below.
5. Anything else after `CONNECT_READY` and before `LOGIN_READY` (any other P8 status except `SUBSCRIBE`, `HEART_BEAT`, `ACK_REQUESTID`, `AS400_CONNECTED`, `QUEUE_WARNING`; `DISCONNECTED`; 30 s of silence): **refused**. The file stays. Later
   callbacks of that connection change nothing. `Logout`, `Dispose`, keep answering `/state`.

**Network.** A connection that failed before the login was sent is retried after 5, 10, 20, 40, then every 60 s, without a limit. After a good login was lost, the first retry waits 30 s (an old session may linger, P8 code 3), then the same waits.

**Stop for the day** (`stopped`, cleared at 00:00, kept in `/run/kgi/day` so a restart does not reset it): the 11th good login of a day; or three times in a row disconnected within 60 s of a good login, because another login is probably
taking the place and the owner's own software must not be pushed out again and again.

**No values.** From 09:01:00 (or 60 s after the login, whichever is later) to 13:25:00, 60 s without an accepted tick: if ticks had arrived today, reconnect (counts above). If none has arrived today, reconnect once; after that stay connected
and `live` (a market holiday looks like this).

**Ticks.** Accept only class `PI31021`, `DT` 31021, trimmed `IndexNo` `IX0001`, `IndexTime` 090005 to 133500 with valid minutes and seconds and later than the last accepted one, value 100,000 to 20,000,000 (1,000.00 to 200,000.00).
090000 is the previous close and is skipped. The finer price check is child J's, which knows the previous close. Others are counted in `dropped`; a class not in the known list is counted in `unknown_types` and its class name logged once.

**Ending.** SIGTERM through `Mono.Unix.UnixSignal` (reference `Mono.Posix`; Mono does not raise `ProcessExit` for it): unsubscribe, `Logout`, `Dispose`, exit 0 within 10 s.

**HTTP.** `GET /state`, `GET /healthz` on 8080; other paths 404, other methods 405.

**Silence.** The program opens its own log stream first, then sets `Console.Out` and `Console.Error` to `TextWriter.Null`, so nothing the library prints is kept. One log line per state change; of a library exception only its class name.
The login is read from files just before each login; references are dropped after the call. It is in no argument, environment variable or log.

### §2 Start: `collector/start.sh`

`ulimit -c 0` (P11: a core dump would hold the password). Checks the four DLLs in `/kgi` against `collector/dlls.sha256` (P10); on a mismatch or missing file it names the file and runs `Core` alone, which answers `no_library`. Copies sources and
DLLs to `/tmp/app`, compiles with `mcs`, then `exec mono … 2>/dev/null` (the runtime prints unhandled exceptions there; the program's own log is on stdout). Needs `HOME=/tmp`.

### §3 Platform

`deploy/demo-host/platform/kgi-collector.yaml`, applied by `write_platform` only when all three Secrets exist (other lookup errors fail, as for cloudflared):

- PVC `kgi-run`, 1Mi, `local-path`, `ReadWriteOnce`, mounted at `/run/kgi`.
- Deployment `kgi-collector`: 1 replica, `Recreate`, image P5 by digest, no service account token; pod: uid, gid, fsGroup 65534, `runAsNonRoot`, seccomp `RuntimeDefault`, AppArmor `stock-demo-default`, `dnsPolicy: None` with nameserver
  `127.0.0.1`, `enableServiceLinks: false`, `terminationGracePeriodSeconds: 20`; container: read-only root, no privilege escalation, drop ALL, `HOME=/tmp`, requests 50m/64Mi, limits 500m/256Mi, `startupProbe` on `/healthz` up to
  120 s, then readiness and liveness. Mounts: `/login` (Secret `kgi-login`, 0440), `/kgi` (projected from `kgi-library-a` and `kgi-library-b`, 0440), `/src` (ConfigMap `kgi-collector-src`), `/tmp` (emptyDir 128Mi).
- Service `kgi-collector`, port 8080. ConfigMap `kgi-collector-src` is created by `write_platform` from `collector/` (client dry-run, then apply).
- `kgi-collector-netpol.yaml`: `allow-dns` now selects pods whose `app` is **not** `kgi-collector`; egress from `app: kgi-collector` to `210.61.188.21/32` TCP 8000 only; ingress to it on 8080 only from namespace `stock-demo` AND pod
  `app: stock-demo-index-live`. The KGI address is passed to the program as a plain setting in the manifest.

### §4 Operator commands in `bootstrap.sh` (sudo, terminal)

None of them uses `kubectl apply` for a Secret (P6). The Secret's YAML is built in memory with shell built-ins and `base64`, and piped to `kubectl create -f -`, or `replace -f -` when it exists. No temporary file, `--from-literal`, here-string
or environment variable.

- `kgi-library <dir>`: exactly the four files of P10 with the right hashes and `sample-token`, nothing else; stores `Package.dll` in `kgi-library-a`, the rest and the token in `kgi-library-b`.
- `kgi-login`: hidden prompts for the ID, and the password twice; an empty ID, empty password or different passwords stop it before any `kubectl` call. Writes `id`, `password` and a new random `generation`. Then applies §3 if the library is
  there and restarts the Deployment. The new generation is what lifts a refusal; nothing else does.
- `kgi-logout`: after a typed confirmation scales to 0, deletes Secret `kgi-login`, and deletes the `k3s-*Z` datastore copies in `$BACKUP_DIR`, which hold the Secret together with its key. Says that the next install makes a fresh copy.
- `check`: `SKIP: KGI collector (no login)` without the Secrets; else `PASS|FAIL` for: ready; from inside the collector pod `1.1.1.1:443`, the database service address `:5432` and the API server are blocked; a plain `stock-demo` probe pod cannot open
  the collector's 8080.

### §5 Docs

README section "KGI live index" (what is stored where, the commands, what `refused` means: a person checks the account first, then `kgi-login`; no IP address and no unbroken string of 40 characters or more, existing tests refuse both),
`docs/architecture.md`, CHANGELOG line.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `GET /state` | writer: §1; reader: child J |
| Secrets `kgi-login`, `kgi-library-a`, `kgi-library-b` | writer: `bootstrap.sh`; reader: the collector pod only |
| `app: stock-demo-index-live` label | set by child J; read by the ingress rule here |
| `$BACKUP_DIR/k3s-*Z` | writer: `backup_k3s_datastore`; new remover: `kgi-logout` |

## Reference (read-only, on m4)

`/Users/cliang/.local/share/k3d-manager/keep/2026-12-13/tw-index/twse5s.json`: the exchange's public 5-second file of 2026-12-11 (`data` rows: time, then 加權指數 in the second column, with thousands commas). The fixture keeps only those two columns, all 3,241
rows. Not readable: stop and report; never invent values. If Docker is not reachable from the worker's sandbox, say so plainly and list which C# tests did not run; Claude runs them before landing.

## Files

| File | Change |
|---|---|
| `collector/Core.cs`, `collector/Kgi.cs`, `collector/start.sh`, `collector/dlls.sha256` | new |
| `tests/collector/Stub.cs`, `tests/collector/CoreTest.cs`, `tests/fixtures/taiex_5s_20261211.json`, `tests/fixtures/README.md` | new stand-in with exactly the names and signatures of P8 and P9, driver, public data |
| `tests/test_kgi_collector.py` | new |
| `deploy/demo-host/platform/kgi-collector.yaml`, `deploy/demo-host/platform/kgi-collector-netpol.yaml` | new, changed |
| `deploy/demo-host/bootstrap.sh`, `deploy/demo-host/README.md`, `docs/architecture.md`, `CHANGELOG.md` | §3 to §5 |
| `Makefile`, `.github/workflows/ci.yml`, `tests/test_ci_workflow.py` | target `test-collector` (C# tests in the P5 image, `--network none`) as a step in `test-all`'s job; `EXPECTED_WORKFLOW` gets the same step |
| `tests/test_demo_host.py` | only: `allowed_ips` gains `210.61.188.21/32`, `210.61.188.21` and `6.12.0.182` (the image tag); the file-name endings gain `.cs`, `.dll`, `.exe`; `test_kgi_collector_netpol` for the new rules; stubs answer `NotFound` for the new Secrets |
| `tests/test_demo_host_edge.py`, `tests/test_demo_host_https.py`, `tests/test_demo_host_apparmor.py` | stubs only: `NotFound` for the new Secrets and the ConfigMap call |

`tests/test_demo_host_install_remote.py` must pass unchanged. Any other existing test that needs a change: stop and report.

## Tests (each by this name)

C#, through `make test-collector`:
1 `a tick is accepted only for 31021 IX0001` (refused: 32021 with the same code, another code, 090000, 133501, 096000, value 0, 99,999, 20,000,001, the same time twice, an earlier time; controls accepted) ·
2 `the official day is rebuilt from ticks` (2026-12-11: 37758.85, 37758.85, 36743.82, 36814.39) ·
3 `every answer but LOGIN_READY stops all later logins` (one case per P8 status, `DISCONNECTED`, silence for 30 s, `LOGIN_FAIL` followed by `DISCONNECTED`; each also after a new process with the same `/run/kgi`; control: a new generation logs in) ·
4 `a crash during login counts as refused` · 5 `a network that never connects is retried without limit and never refused` (two simulated hours) · 6 `a lost connection reconnects with the stated waits and keeps the ticks` ·
7 `the eleventh login or three quick disconnects stop the day` (also after a restart; control: next day logs in) · 8 `a silent holiday makes two logins` · 9 `outside the session there is no connection` (Saturday, 08:44:59, 13:40:00) ·
10 `the list is emptied at midnight in every state` · 11 `SIGTERM logs out` · 12 `nothing secret is printed or served` (marker ID, password, topic and status text printed by the stub on both console streams, thrown on its thread and passed
to callbacks; searched in the log, `/state`, arguments and environment; control: the search finds a planted marker) · 13 `a normal day makes one login`.

Python:
14 `test_start_does_not_run_a_wrong_library` (runs `start.sh`) · 15 `test_collector_manifest_is_locked_down` · 16 `test_collector_network_policy` (exact peers, AND not OR, no DNS for the collector, DNS for a plain pod) ·
17 `test_kgi_login_never_puts_values_in_arguments_files_or_environment` (recording stubs, positive control) · 18 `test_kgi_login_refuses_bad_input_before_kubectl` (empty ID, empty password, different passwords) ·
19 `test_kgi_login_first_time_applies_the_manifest` · 20 `test_kgi_login_changes_the_generation` · 21 `test_kgi_library_refuses_wrong_hash_or_extra_file` · 22 `test_kgi_secrets_are_not_applied` (create or replace only) ·
23 `test_kgi_logout_removes_login_and_copies` (asserts its fake root first) · 24 `test_check_reports_open_paths` (each opened path alone gives FAIL; all closed gives PASS) · 25 `test_no_kgi_binary_or_token_in_repo`.

## What NOT to do

- No order, certificate or signing code; never reference `KGICGCAPIATLLib`. No DLL, sample token, account name, hostname or topic in the repo.
- No database address or password in this pod. No retry after a refusal. No use of `RetriveLastNewIndex` (its labels are wrong, parent proof 4).
- Never run the hand probe (`run-login.sh`) while the collector is logged in.
- No live login, no `kubectl` against a real cluster, no change to the public demo. Do not guess a KGI name that is not in P8 or P9: stop and report.

Claude compiles `Kgi.cs` against the real DLLs, offline, before landing.

## Acceptance

```yaml
must:
  - id: KC-1
    text: Inside the session the collector logs in once and serves every accepted IX0001 tick of the day in order.
  - id: KC-2
    text: After one login that did not succeed, for any reason but a missing network, no further login happens until kgi-login is run again, also after a crash, a restart or a new pod.
  - id: KC-3
    text: A lost connection is retried with growing waits and the ticks already received are kept.
  - id: KC-4
    text: kgi-logout removes the stored login and the datastore copies that hold it.
must_not:
  - id: KC-N1
    text: The KGI ID, password, account topic or status text appears in an argument, environment variable, temporary file, log, core dump or /state.
  - id: KC-N2
    text: The collector pod can reach anything but KGI's server, or be reached by anything but the writer.
  - id: KC-N3
    text: The previous close sent at 09:00:00, an OTC message, an old day's value or an impossible value is in the day's ticks.
  - id: KC-N4
    text: A KGI library file that differs from the recorded one is executed.
  - id: KC-N5
    text: The collector keeps logging in when another login takes its place.
evidence:
  - id: KC-E1
    proves: [KC-1, KC-2, KC-3, KC-4, KC-N1, KC-N3, KC-N4, KC-N5]
    kind: offline
    intent: Show with a stand-in for KGI that the program collects a day correctly, logs in again after no refusal of any kind, and never reveals the login.
    command: make test-collector && python3 -m pytest -q tests/test_kgi_collector.py
  - id: KC-E2
    proves: [KC-N2]
    kind: live
    intent: Show on your friend's VM that the KGI program can reach only KGI, and that only our own writer can reach it.
    command: sudo bash deploy/demo-host/bootstrap.sh check
  - id: KC-E3
    proves: [KC-1]
    kind: live
    intent: With the market open, show live index values arriving from KGI after you typed the login once.
    command: sudo k3s kubectl -n kgi-collector logs deploy/kgi-collector --tail=5
interface:
  - GET /state on port 8080, version 1, as written under Design
```
