# tw-stock-demo v0.0.21 — TAIEX daily K-line with today's candle live (first demo); intraday panels later

**Status:** DRAFT — plan stub, 2026-12-08; host = friend's demo VM (operator, 2026-12-11: "our goal is to running this on his demo site"). Nothing built; not reviewed; no intents. **Waiting on:** a market-hours `SUBINDEX`/`LASTINDEX`
test (source settled: KGI) and the hosting talk; the friend's first request is in Goal. Earlier: the friend's list of
what the demos must show, and where to host them (operator, 2026-12-08: "we just wait until he coolect all his info").
**Engagement (operator, 2026-12-08):** the friend is collecting what he needs to see; a few demos within about a month;
if they satisfy him, a contract follows. He earlier offered a 290 GB-memory Ubuntu node for hosting; the host is not
decided. The quote path may run on that Ubuntu node directly (fact 7); otherwise a Windows VM there runs the collector.
**Host (operator, 2026-12-08):** the friend will build a VM for the demos: x86_64, 2 CPUs, 32 GB memory, 200 GB disk to
start (Mono's real x86_64 test runs there first; 2 CPUs: keep the stack lean, e.g. no ArgoCD at first). To learn: OS, how we reach it
(Tailscale, not a public port), whether it may hold the KGI credential (entered by the friend only). **Admin:** the operator gets root (operator,
2026-12-08); day-to-day use through a personal sudo user with SSH keys, password login off.
**Filed:** 2026-12-08
**Operator decision (2026-12-08):** "yes, do that in tw-stock-demo but keep the orignal non-realtime." (OOB project: plan
stub, no ideas row)
**Intent approved:** (pending)
**Live candle children (2026-12-13):** I `tw-stock-demo-v0.0.21-child-i-kgi-collector.md`, J `tw-stock-demo-v0.0.21-child-j-index-live-writer.md`, K `tw-stock-demo-v0.0.21-child-k-live-kline-dashboard.md`; built in that order
**Repo / branch:** `wilddog64/tw-stock-demo`; branch `v0.0.21` from `main` after v0.0.20 merges
**Parent idea:** Stage 1 of tw-stock-demo `docs/future-broker-integration.md` (broker API as a market-data source,
read-only)

## Goal (first demo, the friend's request 2026-12-08)

The friend (relayed by the operator, 2026-12-08, with a screenshot of a TAIEX daily K-line from his trading software and
the link to the existing public TAIEX dashboard): "之前版本最後一根加上今天的即時資料" — "加權指數日K線圖". That is: the existing
TAIEX daily K-line (about six months of daily candles, MA lines), with **today's candle built live** during the session
(open, high, low, current) and closing into a normal daily candle after 13:30.

Two candidate sources for today's candle (operator to choose):

| | A. TWSE MIS (delayed, unofficial) | B. KGI index feed (real-time) |
|---|---|---|
| Change | add the TAIEX index channel to the existing MIS poller; build today's candle from it | KGI `SubQuotesNewIndex` / `RetriveLastNewIndex` (untested) from the collector |
| Shows on | the public dashboard (like the live price tiles today) | a private copy of the TAIEX dashboard only |
| Effort | small, inside the existing demo | collector (VM or Mono) plus private dashboard |

**Source settled by the friend (relayed by the operator, 2026-12-08, 18:34):** "從即時資料裡的今日開高低收加上的最後一根" —
the last candle is today's open/high/low/close **from the real-time data**, so B (KGI) is the demo source; A stays a
possible fallback for when the KGI connection is down.

KGI fields (sample `quotecomPy.py`, host copy, 2026-12-08): the snapshot reply `QUOTE_LAST_NEWINDEX1/2` (to
`RetriveLastNewIndex`, `:147-155`) carries `IndexID`, `LastIndex`, `RefIndex`, `OpenIndex`, `DayHighIndex`,
`DayLowIndex` (each ÷100) — a whole daily candle per reply. The streaming `QUOTE_STOCK_NEWINDEX1/2` (from
`SubQuotesNewIndex`, `:140-146`) fields are not yet read: if it carries only the current value, seed from one snapshot
and track high/low from the stream, or poll the snapshot. Proving `SUBINDEX`/`LASTINDEX` in market hours is the next
step (KGI's ID for 加權指數 unknown until then).

Later demos (from the earlier screenshot, not requested yet): 分時走勢, 均價, 五檔, 分時明細 for stocks and ETFs.

## Hard boundary: the existing demo does not change

- The public, delayed demo stays exactly as it is: TWSE/TPEx open data, the TWSE MIS delayed poller, the Grafana
  dashboards, the shared TAIEX dashboard. No real-time value ever reaches a public or shared panel, metric or export.
- Real-time data is private to the operator and the friend (TWSE real-time redistribution rules). Separate storage,
  separate dashboard or page, separate access.
- Removing v0.0.21 must leave the delayed demo working unchanged (its own tests prove this).

## Proven facts (operator's friend's KGI account, VM `kgi-tsec-test` on m2, 2026-12-08)

1. Login to KGI QuoteCom works; credentials are typed by their holder (`getpass`), never seen by Claude.
2. `SubQuotesMatch` / `SubQuotesMatchOdd` stream trade ticks: time to the millisecond (e.g. `94715508` = 09:47:15.508),
   price, size, day volume. Board-lot sizes are in **lots**, odd-lot sizes in **shares**.
3. `SubQuotesDepth` / `SubQuotesDepthOdd` stream five-level depth several times a second for 2330.
4. `RetriveLastPriceStock` / `...Odd` return a snapshot (last trade, day volume, open, high, five levels): used to seed
   state on start or reconnect.
5. The library is a .NET DLL called (on the VM) through pythonnet (x64 Python on Windows ARM); enum values must be compared
   with `int()` (pythonnet 3). Unsubscribe, `Logout()`, `Dispose()` on exit, or the next login can fail with code 3.
6. Not yet tried: `SubQuotesNewIndex` / `RetriveLastNewIndex` (index), any futures quote.
7. **The quote path is pure managed .NET, so Linux is plausible, not proven** (Claude, m2 host copy of the KGI DLLs,
   2026-12-08; IL-only .NET Framework 4.0 per the 2026-12-06 check): `QuoteCom.dll`, `PushClient.dll`, `Package.dll`
   and `ICSharpCode.SharpZipLib.dll` contain no `kernel32`/`user32`/`advapi32`/`ws2_32`/`DllImport`/WinForms/Registry
   strings. The one native-backed piece, `Interop.KGICGCAPIATLLib.dll` (COM wrapper for KGI's certificate signing:
   `GetSignRtnContent`, `WriteCertToCSP`), is referenced by none of the three quote DLLs: it serves order signing, not
   quotes. Still to prove on Linux x86_64: the DLLs load under Mono (or modern .NET), login and ticks arrive, and Big5
   text decodes (code-page support). That probe comes before any host decision.
8. **Mono runs the quote library offline** (Claude, m2 OrbStack, `mono:6.12.0.182` `linux/arm64`, `--network none`,
   2026-12-08): the four quote DLLs load and resolve (QuoteCom 46 types, Package 369); cp950 encodes `台積電` as
   `A5-78-BF-6E-B9-71` and round-trips; `new QuoteCom("", 8000, "API", <sample token>)` succeeds (it validates the
   token offline: a dummy throws `token error`); handlers attach; `Connect2Quote` to closed `127.0.0.1:8000` returns and
   the library thread fires `OnGetStatus` `CONNECT_FAIL (1)` then `DISCONNECTED (2)`; `Logout` and `Dispose` exit clean.
   The status `msg` bytes are not Big5 (likely UTF-8; check on a real login). `linux/amd64` under emulation on Apple
   silicon aborts inside Mono's own start-up (`CultureInfo`/console, before any KGI code): x86_64 must be tested on real
   x86_64 hardware. Still to prove: real login and ticks under Mono (needs the network and the friend at the keyboard).
9. **Mono runs it on real x86_64 too** (Claude, Hostinger node `srv1754834`, Ubuntu 24.04 x86_64, operator-requested
   offline test, 2026-12-08T02:55Z; k3s containerd via `ctr` in a throwaway `kgiprobe` namespace, no network, all removed
   afterwards: namespace, image, snapshots, scratch dir; no crash file on the host): same results as fact 8 — cp950
   round-trip, `QuoteCom` ctor, events, `CONNECT_FAIL (1)` then `DISCONNECTED (2)`, `DISPOSE ok`. New on x86_64: after
   `Dispose`, Mono aborts at process exit (`mono_os_mutex_trylock: ... Invalid argument (22)`, core dumped) — shutdown
   only, after all work; a long-running collector meets it only on restart. To check before the spec: exit by returning
   from `Main` instead of `Environment.Exit(0)`, and whether the KGI background threads need stopping first.
10. **Mono runs it on the friend's demo VM** (operator ran `sudo bash ~/kgi-probe/run.sh`, staged by Claude, demo VM
   Ubuntu 26.04.1 x86_64, 2026-12-11 ~12:50Z): `mono:6.12.0.182` in a throwaway containerd namespace, uid 65534, own
   netns with loopback only (`net interfaces: lo`), the four quote DLLs (sha256 equal to the m2 copies; the signing
   Interop DLL not copied): `COMPILE ok`, cp950 round-trip, `CTOR ok`, `CONNECT_FAIL (1)` then `DISCONNECTED (2)`,
   `DISPOSE ok`, **`mono exit=0`** (no exit-time abort, unlike fact 9). Status `msg` bytes decode as UTF-8, not cp950.
   Namespace, image, snapshots and staged files removed. The demo VM kubeconfig is the `stock-demo` deployer service
   account only (no rights in `kgi-collector`); running there needs the operator's sudo or a deploy-time manifest.
   Still to prove: real login and `LASTINDEX`/`SUBINDEX` (friend types credentials; egress to KGI only).
11. **Live login works on the demo VM** (friend's production account, typed at a hidden prompt by its holder;
   `run-login.sh` staged by Claude; 2026-12-11 21:01 Taipei, market closed): Mono on Linux x86_64, host network,
   `CONNECT_READY`, `LOGIN_READY`, subscriptions `TW.INFO` and `TW.NEWINDEX` accepted, `UNSUBINDEX`, `LOGOUT`,
   `DISPOSE` clean, `mono exit=0`; **no CA certificate and no Windows needed for quotes**. Only KGI endpoint seen:
   `210.61.188.21:8000` (collector egress allowlist; re-check on Monday). Off-hours, no reply to `LASTINDEX` for
   `001`, `0001`, `1`, `000`, `0000`, `TAIEX`, and no `SUBINDEX` packets in 20 s: the index ID is still unknown. The probe now runs
   `SUBINDEX` first (60 s) and queries `LASTINDEX` for every `IndexNo` it sees; next run in market hours (Monday
   17:00 Pacific). An account-specific topic appears in the status lines: never recorded.
12. **Python drives QuoteCom on Linux Mono** (Claude, m2 Docker, offline `--network none`, 2026-12-11):
   `debian:bookworm-slim` + `mono-complete` 6.8.0.105 + Python 3.11.2 + `pythonnet==3.0.5` (`load("mono")`):
   the three DLLs load, cp950 round-trip, `QuoteCom` ctor, events attach from Python, enums compare as `int`,
   `CONNECT_FAIL` then `DISCONNECTED`, `Logout`/`Dispose` clean, exit 0. Two traps: the slim `mono-runtime` packages
   abort (`netstandard 2.0` missing: pythonnet needs `mono-complete`, or at least the facades); `clr_loader` warns
   below Mono 6.12. The `mono:6.12` image cannot apt-install (archived buster). Repeated on the demo VM (operator ran
   `run-pynet.sh`, 2026-12-11): x86_64, same versions, same results, `python exit=0`; container had network only for
   the installs, probe as uid 65534 against a closed loopback port; all removed. **The collector can be all Python.**

## Alternative source: KGI SuperPy (`kgisuperpy`), suggested by KGI customer service 2026-12-08

Read by Claude from the KGI guide (https://superpy.kgieworld.com.tw/kgipythonapi/guide/tw/member and linked pages,
2026-12-08); not yet tried:
- PyPI `kgisuperpy`, latest V2.1.4 (2026-11-28); Linux supported since V2.0.7 (2026-05-19); Python 3.14 named
  (V2.1.2). It loads a native bridge (`tradecom_windows_bridge64.dll` on Windows); not .NET, so no Mono. macOS not
  mentioned.
- Login `kgi.login(person_id, person_pwd, simulation=True)`; a KGI CA certificate is part of setup (Linux:
  `libCGCrypt.so` into `/lib/x86_64-linux-gnu/`, `KGI_CGCrypt genDat`). Whether market data alone needs the
  certificate is not stated. API qualification: apply, sign a 風險同意書, run KGI's test software.
- Quotes by callback: `Quote.subscribe_tick(id, odd_lot=False)` (tick carries open/high/low/close, volume, change),
  `Quote.subscribe_bidask` (5 levels), `Data.get_snapshots`. TAIEX index and futures functions not on the pages read.
- Limits by member tier: 3 or 9 connections, 50 or 100 symbols each.
- Terms (使用規範與聲明): no relaying, selling or sending the data to third parties, no building indices or derivatives
  from it, without permission.

Package check (Claude, PyPI wheel `kgisuperpy-2.1.4-py3-none-any.whl`, read without installing or running, 2026-12-08):
bundles Linux ELF **x86_64** libraries (`tradecom_linux_bridge.so`, `libStarWaveCAPI_64.so`, compiled `*.abi3.so`)
beside the Windows `.pyd`/`.dll`; no aarch64 builds. **Index quotes are switched off in the public API:**
`Quote.subscribe_index` (`'001'` TWSE, `'101'` OTC) and `set_cb_index` are commented out in `Quote.py`, while the
compiled layer and `unsubscribe` still know `qtIndex`. `Data.get_snapshots` posts to `/api/stock/match` and parses
stock fields (limit up/down, bid/ask), so it is a stock snapshot, not an index one. Declared deps are heavy (pandas,
matplotlib, dash, numba, plotly 5.9.0, ...).

Compared with QuoteCom via Mono (facts 7-9): SuperPy is KGI's maintained Python path and runs natively on Linux,
but needs a CA certificate on the host and its index coverage is unconfirmed; QuoteCom is proven offline here and its
index snapshot carries the day's OHLC. To check next: SuperPy index/snapshot pages, whether quotes need the
certificate, and whether the friend's account already qualifies.

## Open decisions (Stage 0, before a spec)

1. **KGI account use — answered by the friend (relayed by the operator, 2026-12-08):** "before he open the business we
   can use his accout as this will be running from his machine. if they open for business, they will open different
   account for it". So: the demo runs on the friend's machine with his account; a business would use a separate account.
   Still to confirm: whether the operator may view the output (two viewers) under the API agreement.
2. **Where it runs:** the collector runs on the friend's machine (decision 1); Windows today, possibly Linux (fact 7); the
   m2 VM is the test bed only. What the friend's machine is (Windows version, always on during trading hours) is still to learn. The chart side could be the hub Grafana (private datasource and folder) or a self-contained local web page.
3. **Transport:** collector → a local socket or file → the chart side; no cloud relay.
4. **Storage:** in-memory for the day only, or keep minute bars (not raw ticks) for replay.
5. **Who opens it:** operator only, or operator and friend; how access is enforced (not the public Grafana org).

## Out of scope

Orders of any kind (Stages 2-4 of `docs/future-broker-integration.md`), futures, sharing real-time data outside the
two people, storing credentials anywhere.

## Next step

Answer the Open decisions with the operator, then write the spec (Acceptance with offline tests from captured tick
fixtures: minute-bar building, VWAP, lot/share units, reconnect from a snapshot) and get a blind Neon review.

## KGI customer service reply (2026-12-08, by email to the operator)

Paraphrased from KGI's written answer to the operator's follow-up:

1. **SuperPy has no real-time TAIEX (加權指數) quotes.** The feature is on KGI's evaluation list, with no date.
2. Even quotes-only use needs the **CA certificate installed and enabled**.
3. An account that has signed the API risk disclosure and holds API permission can use SuperPy with no further
   application.
4. Linux setup follows KGI's official SuperPy guide.
5. The simulation environment is for development and function tests only. Its data may differ from production; for
   real-time needs, test against production.
6. **TAIEX futures (台指期) quotes are available through SuperPy** to accounts with securities API permission. No futures
   account or extra API permission is needed.
7. When the account holder runs the program and a developer helps build and maintain it, this is in principle **not**
   distribution or retransmission to third parties.

### Effect on this plan

- **TAIEX candle (the friend's first request):** QuoteCom (.NET via Mono) on the friend's x86_64 VM, with his production
  account; SuperPy cannot supply it (item 1). Still unproven: a live market-hours `SUBINDEX` / `LASTINDEX` run.
- **SuperPy's role:** optional second panel with a TAIEX futures candle (item 6), always labelled as futures. Futures are
  not the index: there is a basis gap, and futures trade in a night session. It also proves SuperPy on Linux.
- **Environment:** demo and tests use the production account on the friend's machine (item 5), never the simulator for
  the demo itself. The friend installs the CA certificate himself (item 2); credentials never pass through Claude.
- **Data boundary confirmed (item 7):** his account, his machine, us as developers is not redistribution. The public
  delayed demo stays unchanged and never carries KGI real-time data.

## Roles (operator, 2026-12-08)

The KGI account belongs to the friend and is used for his own purpose. We are paid to develop and maintain the app for
him. This is the arrangement KGI's reply item 7 describes (holder-run, developer-maintained: not redistribution).

## QuoteCom harness (operator, 2026-12-08: "we may need to build a harness around it")

QuoteCom is treated as an untrusted third-party binary. The reasons are its properties, not its vendor: closed source,
.NET Framework 4.0, holds the account credentials and the network connection in-process, and bundles an old zip parser.

DLL versions (read from the m2 probe copies, 2026-12-08):

| DLL | Version | Note |
|---|---|---|
| `ICSharpCode.SharpZipLib.dll` | 0.86.0.518 (2010) | pre-1.0 line, unmaintained; public path-traversal advisory for pre-1.0 (verify the CVE list before relying on it); likely parses server data |
| `QuoteCom.dll` | 1.4.2.0 | quote API |
| `PushClient.dll` | 1.4.0.0 | network client |
| `Package.dll` | 1.4.3.6 | packet handling |
| `Interop.KGICGCAPIATLLib.dll` | 1.0.0.0 | COM certificate signing, orders only: **not shipped** |

Design, for the friend's single x86_64 VM (2 CPUs, 32 GB, k3s):

1. **Own container.** Mono plus the four quote DLLs only. Non-root, read-only root filesystem, all capabilities dropped,
   default seccomp, CPU and memory limits. Supervised restart, which also absorbs the known Mono abort after `Dispose`.
2. **Egress allowlist.** A NetworkPolicy allows only KGI's quote servers. No general internet, and no access to
   Postgres or Grafana. The hosts and ports are captured during the market-hours test (`ss` / `tcpdump`), not guessed.
3. **Credentials in this pod only.** The KGI ID, password and CA certificate are mounted as a Secret into this pod alone
   and never logged. The friend enters them himself; they never pass through Claude.
4. **One-way data.** Our adapter inside the pod turns QuoteCom callbacks into normalized records (symbol, time, OHLC,
   last, volume) and writes them out. Nothing flows back except the subscription list. Grafana and the API never talk to
   KGI.
5. **Library output is untrusted input.** The adapter validates symbol format, price ranges and trading-hours timestamps
   before storing. A bad record is dropped and counted, never passed downstream.
6. **Pinned binaries.** A sha256 for each DLL, from KGI's download; the pod refuses to start on a mismatch. A decompiled
   API review (`dump.cs`) records each DLL's file and network use.
7. **No orders, by construction.** No signing DLL, no order code, no order permission requested. Any future real trading
   is a separate, staged, human-approved design.
8. **Monitoring.** Counters for connections, reconnects and dropped records; an alert on a reconnect storm or stale data
   during market hours.

This is the same zero-trust pattern as the k3d-manager `/ask` agents: confine the component at the OS and network
level, give it the fewest credentials, and check everything it outputs.

## Market-hours proof (2026-12-13, 17:06, 17:12 and 17:20 PST; three operator runs on the demo VM, Mono x86_64)

1. `SubQuotesNewIndex` streams every index once per 5 seconds: class `PI31021`, type `31021` (TWSE, 183 codes) and `32021` (OTC). Fields `IndexNo`, `IndexTime` (HHMMSS), `LatestIndex` (Int32, x100).
2. 加權指數 is `IX0001`: 37,568.69 at 09:12:05 against 37,574.26 at 09:12:00 on the exchange's public page; 37,623.55 at 09:20:05 against 37,624.75 at 09:20:00. The OTC index is `IX0043` by value.
3. `pkg.DT` prints as a number. Match messages by class or number, and report every type that is not recognised.
4. The `RetriveLastNewIndex` reply (`PI31036`, type `31036`) carries wrong labels with the DLL we have: `RefIndex` 0, `OpenIndex` = the previous close (36,814.39), `DayHighIndex` 0, `DayLowIndex` = today's open
   (37,321.96, also the low at that moment). Only `LastIndex` is right. Do not build the candle from it. Cause not known; a newer DLL from KGI may fix it.
5. The 5-second values are enough for the candle: from the exchange's own 5-second file for 2026-12-11 (3,240 values), open, high, low and close equal the official daily bar exactly, if the 09:00:00 row is
   skipped. That row is the previous close, and keeping it would have set that day's high more than 1,100 points too high.

Consequences for the design: the collector keeps open, high and low itself, skips the 09:00:00 value, stores its state so a restart keeps the day's high and low, and shows a gap honestly when it started late
or lost the connection. What to show in that case is an open decision. Mock-up (public data, replay of 2026-12-11): operator's private page, source in the operator's kept files.

## Mock-up accepted (2026-12-13)

The friend looked at a screenshot of the mock-up with today's candle and confirmed it (relayed by the operator: "my friend confirm everything looks right so we can get started"). What was shown, and is therefore the
target: dark background; the last 60 trading days with today as the last candle; red up, green down; averages of 5, 20, 60 and 120 days; 最高 and 最低 labels with dates; above the chart the current value, the change
in points and percent against the previous close, and 開, 高, 低, 昨收; a status with the time of the last value; a clear "連線中斷" state with the time of the last update. The moving averages include today's value.

**Two logins at once (friend, relayed by the operator, 2026-12-13):** asked whether his own KGI software was logged out during our runs (09:06 to 09:20 Taipei), "he said no". So a short API login beside his own
software is fine; a whole trading day is not yet observed, so the first live day checks it again.

## Reviews of children I, J, K (2026-12-13)

Neon: not ready, 21 findings. Fable: design holds, 4 blocking, 9 should-fix. Rev 2 of all three answers them. Biggest changes: a login that did not succeed blocks further logins across crashes and new pods; the age of the last price decides what may be
called live, in the database; every price is checked against the previous close, so one bad value cannot block the day.
