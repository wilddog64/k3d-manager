# tw-stock-demo v0.0.21 child I — KGI collector on the demo host

**Status:** DRAFT — rev 1, 2026-12-13 (Claude); not reviewed; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` (market-hours proof, harness design, accepted mock-up); siblings: child J (writer and gap filling), child K (chart)
**Approval:** the friend accepted the mock-up and asked to start (relayed by the operator, 2026-12-13: "my friend confirm everything looks right so we can get started")
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** high (holds the customer's broker login; security track)

## Goal

A small program on the friend's VM logs in to KGI before the market opens, receives 加權指數 every 5 seconds, and offers the day's values to one reader inside the VM. It is the only thing that ever sees the KGI login.

## Policy answers (operator, 2026-12-13)

The questions were sent with a recommendation each; the answer was "sounds good".

1. **Storing the login:** typed once by the operator at a hidden prompt on the VM and kept as a Kubernetes Secret (`secrets-encryption: true`), mounted as files into this pod only. Not `secret-tool` (needs a desktop
   session). Asked "could this store in the Vault?": the friend's own Vault comes with the product stack after a contract; the program reads files, so only the source of the files changes then. Never our hub's Vault.
   **The friend's OK to store it is still owed and gates the live step, not the build.**
2. **Refused login:** stop after one refusal, show it as a lost connection, wait for a person. A lost network keeps reconnecting.
3. **Gaps:** may be filled from the exchange's public page, with a note on the chart (child J).

## Design

```
KGI 210.61.188.21:8000  <--  collector pod (ns kgi-collector: login, KGI library)  <--GET /state--  writer pod (ns stock-demo, child J)  -->  Postgres  -->  Grafana (child K)
```

The writer asks; the collector only answers. So the pod with the KGI library has no route to the database, the charts or the internet, and the pod with the database password never sees the KGI login.

### Contract: `GET /state` on port 8080 (children I and J)

```json
{"v":1,"code":"IX0001","date":"2026-12-14","state":"live","since":"2026-12-14T08:45:03+08:00","last_message":"2026-12-14T09:20:15+08:00","unknown_types":0,"dropped":0,"ticks":[[90005,3732196],[90010,3740112]]}
```

- `state`: `off` (outside the session), `connecting`, `live`, `lost` (reconnecting), `refused` (login refused, waiting for a person), `no_library`.
- `ticks`: `[HHMMSS, value x100]` for today in arrival order, at most 4,000 entries; empty when none. No other field may come from the KGI library. Account names, topics and status text never appear in it.

## Proofs

| # | Claim | Proof |
|---|---|---|
| P1 | Login, `SubQuotesNewIndex`, `UnSubQuotesNewIndex`, `Logout`, `Dispose` work under `mono:6.12.0.182` on this VM, exit 0 | parent, Market-hours proof, three runs 2026-12-13 |
| P2 | TAIEX is `PI31021` with `DT` 31021, `IndexNo` `IX0001`; `IndexTime` and `LatestIndex` are Int32 | same; property types printed offline on m4, 2026-12-13 17:09 PST |
| P3 | The same index codes also arrive under `DT` 32021 (OTC), so the type must be checked too | run 2: `IX0103`, `IX0108` and others in both groups |
| P4 | Only endpoint seen: `210.61.188.21:8000` | parent fact 11 and the three runs |
| P5 | The public image index is `mono:6.12.0.182@sha256:34d816779b1248b5cfd095770b64ecbaf1798e2aca693a91c11a018dce9c7ad5`; it contains `mcs`; `linux/amd64` aborts under emulation on Apple silicon, `linux/arm64` works | m4, 2026-12-13 17:09 PST |
| P6 | The four DLLs are 879 KB together; a ConfigMap holds at most 1 MiB, and they are not ours to publish | sizes on the VM 2026-12-13 (196,608 + 515,808 + 41,856 + 124,128) |
| P7 | The friend's own KGI software was not logged out during our runs. KGI's trading software allows one login at a time; the API "should not" count against it (應該不影響: expected, not certain) | friend, who asked KGI, screenshot relayed 2026-12-13 17:39 PST |

## Change

### §1 Program: `collector/Core.cs` and `collector/Kgi.cs`

`Core.cs` has no reference to a KGI type, so it compiles and is tested without the library. `Kgi.cs` is the thin adapter, as small as possible.

- **Session:** weekdays, Asia/Taipei (fixed +08:00, no tz database needed): log in at 08:45:00, log out at 13:40:00. Started inside the session: log in at once. Outside: `off`, no connection at all.
- **Login:** read `/login/id` and `/login/password` just before each login and drop the references after the call. Wait up to 30 s for `LOGIN_READY`. Any status whose name contains `LOGIN_FAIL` = refused.
- **Refused:** write the marker `/run/kgi/refused` (an `emptyDir`, so it survives a container restart), log out, set `refused`, never log in again while the marker exists. The process stays up and answers `/state`.
- **Crash guard:** before each login append a line to `/run/kgi/attempts-<date>`. More than 20 logins in one day = treat as refused. This also limits a crash loop.
- **Lost:** `DISCONNECTED`, `CONNECT_FAIL`, or no accepted tick for 60 s between 09:01 and 13:25: `lost`, then `Logout`, `Dispose`, and a new connection after 5, 10, 20, 40, then every 60 s. Ticks already held stay.
  A silent market holiday also looks like this; after 3 reconnects with no tick at all that day, wait 15 minutes between tries.
- **Pushed out:** three times in a row disconnected within 60 s of a good login: another login is probably taking the place. Wait 15 minutes between tries instead of fighting it, so the owner's own software is never
  logged out again and again by us. `/state` stays `lost`.
- **Ticks:** accept only class `PI31021` with `(int)DT == 31021`, trimmed `IndexNo == "IX0001"`, time from 090005 to 133500 (090000 is the previous close and is skipped) with valid minutes and seconds, value above 0 and within
  15% of the previous accepted value when there is one. Others of a known type are counted in `dropped`; a class never seen in our runs is counted in `unknown_types` and its class name logged once.
- **New day:** at login on a new date the list is emptied.
- **SIGTERM:** unsubscribe, `Logout`, `Dispose`, exit 0 within 10 s (an unclean end can make the next login fail with code 3).
- **HTTP:** `GET /state` and `GET /healthz` only, on 8080; other paths 404, other methods 405.
- **Log:** one line per state change. Never the ID, the password, the status message text, a topic or an exception message from the KGI library (class name only).

### §2 Start: `collector/start.sh`

Checks the sha256 of each DLL in `/kgi` against `collector/dlls.sha256` (four names, written by the operator's copy step in §4 and reviewed in the repo: hashes only). On a mismatch or a missing file: print the file name and stay up
answering `no_library` (Core only). Then copies sources and DLLs to `/tmp/app`, compiles with `mcs`, and `exec`s `mono`.

### §3 Platform: `deploy/demo-host/platform/kgi-collector.yaml` (applied only when both Secrets exist) and the network policies

- Deployment `kgi-collector/kgi-collector`: 1 replica, `Recreate`, image P5 by digest, no service account token, uid/gid/fsGroup 65534, `runAsNonRoot`, read-only root, all capabilities dropped, no privilege escalation, seccomp
  `RuntimeDefault`, AppArmor `stock-demo-default`, `terminationGracePeriodSeconds: 20`, requests 50m/64Mi, limits 500m/256Mi, readiness and liveness on `/healthz`. Mounts: `/login` (Secret `kgi-login`, 0440), `/kgi` (two
  Secrets `kgi-library-a` and `kgi-library-b`, projected), `/src` (ConfigMap `kgi-collector-src`), `/tmp` (emptyDir 64Mi), `/run/kgi` (emptyDir 1Mi). `hostAliases` is not used.
- Service `kgi-collector` port 8080.
- NetworkPolicy additions to `kgi-collector-netpol.yaml`: egress from `app: kgi-collector` to `210.61.188.21/32` TCP 8000 only; ingress to it on 8080 only from namespace `stock-demo` AND pod `app: stock-demo-index-live`.

### §4 Operator commands in `bootstrap.sh` (sudo, terminal, pattern of `tunnel_token`)

- `kgi-library <dir>`: checks the four files in `<dir>` against `collector/dlls.sha256`, refuses any other file name, then stores them as the two Secrets, plus the library's sample token from `<dir>/sample-token` as key `token`.
- `kgi-login`: needs a terminal; hidden prompts for the ID and for the password twice; refuses an empty or different password before any `kubectl` call; pipes both on stdin into Secret `kgi-login`; restarts the Deployment
  with a new pod, which also clears the refused marker. Neither value appears in an argument, environment variable, temporary file, output or log.
- `kgi-logout`: scales to 0 and deletes Secret `kgi-login`.
- `check`: `PASS|FAIL|SKIP: KGI collector` (SKIP without Secrets), and the existing egress probe must still pass for a pod without the label.

### §5 Docs

README section "KGI live index" (what is stored where, the three commands, what `refused` means and that the fix is a person checking the account, then `kgi-login`), `docs/architecture.md`, CHANGELOG line.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `GET /state` | writer: §1; reader: child J |
| Secrets `kgi-login`, `kgi-library-a/b` | writer: `bootstrap.sh`; reader: the collector pod only |
| `app: stock-demo-index-live` label | set by child J; read by the ingress policy here |

## Files

| File | Change |
|---|---|
| `collector/Core.cs`, `collector/Kgi.cs`, `collector/start.sh`, `collector/dlls.sha256` | new |
| `tests/collector/Stub.cs`, `tests/collector/CoreTest.cs` | new: a stand-in with the KGI names used by `Kgi.cs`, and a driver |
| `tests/test_kgi_collector.py` | new: the tests below |
| `deploy/demo-host/platform/kgi-collector.yaml`, `deploy/demo-host/platform/kgi-collector-netpol.yaml` | new, extended |
| `deploy/demo-host/bootstrap.sh`, `deploy/demo-host/README.md`, `docs/architecture.md`, `CHANGELOG.md`, `Makefile`, `.github/workflows/ci.yml` | §4, §5; target `test-collector` (runs the C# tests in the P5 image, `--network none`) |
| `tests/test_demo_host.py`, `tests/test_demo_host_edge.py`, `tests/test_demo_host_https.py`, `tests/test_demo_host_apparmor.py` | only: allow `210.61.188.21` in the address scan; `kgi-collector-netpol.yaml` now has four documents; stubs answer `NotFound` for the new Secrets |

Any other existing test that needs a change: stop and report.

## Tests (each by this name)

C# through `make test-collector`: 1 `a tick is accepted only for 31021 IX0001` (32021 with the same code, another code, 090000, 133501, 96000, 0 and a 16% jump are refused; controls accepted) · 2 `the official day is rebuilt from ticks`
(fixture: the exchange's 5-second file for 2026-12-11; open, high, low, last equal 37758.85, 37758.85, 36743.82, 36814.39) · 3 `one refusal stops every later login` (also after a restart with the same `/run/kgi`; control: with an empty
one it logs in) · 4 `a lost connection reconnects with the stated waits and keeps the ticks` · 5 `twenty-one logins in a day count as refused` · 6 `outside the session there is no connection` (Saturday, 08:44:59, 13:40:00) ·
7 `SIGTERM logs out` · 8 `nothing secret is printed or served` (marker ID, password, topic and status text in every stub callback and exception; searched in the log, `/state` and the process arguments; control: the search finds a
planted marker) · 9 `a wrong library hash is not run` · 16 `three quick disconnects after a good login wait fifteen minutes` (control: a disconnect 61 s after login uses the normal waits).
Python: 10 `test_collector_manifest_is_locked_down` · 11 `test_collector_network_policy` (exact peers; AND, not OR) · 12 `test_kgi_login_never_puts_values_in_arguments` (recording stubs, positive control) · 13
`test_kgi_login_refuses_bad_input_before_kubectl` · 14 `test_kgi_library_refuses_wrong_hash_or_extra_file` · 15 `test_no_kgi_binary_or_token_in_repo`.

## What NOT to do

- No order, certificate or signing code; never reference `KGICGCAPIATLLib`. No DLL, sample token, account name, hostname or topic in the repo.
- No database address or password in this pod. No retry after a refusal. No use of `RetriveLastNewIndex` (its labels are wrong, parent proof 4).
- Never run the hand probe (`run-login.sh`) while the collector is logged in: two API logins at once are untested.
- No live login, no `kubectl` against a real cluster, no change to the public demo.

## Acceptance

```yaml
must:
  - id: KC-1
    text: Inside the session the collector logs in once and serves every accepted IX0001 tick of the day in order.
  - id: KC-2
    text: After one refused login no further login happens until kgi-login is run again, also after a container restart.
  - id: KC-3
    text: A lost connection is retried with growing waits, and ticks already received are kept.
must_not:
  - id: KC-N1
    text: The KGI ID, password, account topic or status text appears in an argument, environment variable, log or /state.
  - id: KC-N2
    text: The collector pod can reach anything but KGI's server and cluster DNS, or be reached by anything but the writer.
  - id: KC-N3
    text: The previous close sent at 09:00:00, an OTC message or an impossible value enters the day's ticks.
  - id: KC-N4
    text: A KGI library file that differs from the recorded one is executed.
evidence:
  - id: KC-E1
    proves: [KC-1, KC-2, KC-3, KC-N1, KC-N3, KC-N4]
    kind: offline
    intent: Show with a stand-in for KGI that the program collects the day correctly, stops after one refused login, and never reveals the login.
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
    command: kubectl -n stock-demo logs deploy/stock-demo-index-live --tail=5
interface:
  - GET /state on port 8080, version 1, as written under Design
```
