# tw-stock-demo v0.0.21 — private real-time intraday demo (分時走勢, 均價, 五檔, 分時明細) from KGI QuoteCom

**Status:** DRAFT — plan stub, 2026-12-08. Nothing built; not reviewed; no intents. **Waiting on:** the friend's list of
what the demos must show, and where to host them (operator, 2026-12-08: "we just wait until he coolect all his info").
**Engagement (operator, 2026-12-08):** the friend is collecting what he needs to see; a few demos within about a month;
if they satisfy him, a contract follows. He earlier offered a 290 GB-memory Ubuntu node for hosting; the host is not
decided. The quote path may run on that Ubuntu node directly (fact 7); otherwise a Windows VM there runs the collector.
**Filed:** 2026-12-08
**Operator decision (2026-12-08):** "yes, do that in tw-stock-demo but keep the orignal non-realtime." (OOB project: plan
stub, no ideas row)
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`; branch `v0.0.21` from `main` after v0.0.20 merges
**Parent idea:** Stage 1 of tw-stock-demo `docs/future-broker-integration.md` (broker API as a market-data source,
read-only)

## Goal

A private demo that draws, live during Taipei trading hours, what the friend's screenshot shows:

| Panel | What it shows |
|---|---|
| 分時走勢 | one bar per minute (high to low), red up / green down |
| 均價 | cumulative VWAP since the open (Σ price×size ÷ Σ size), not an N-period MA |
| Tooltip | per minute: open, high, low, close, change, minute volume, day volume |
| 五檔 | five bid and five ask levels with size bars (stocks and ETFs only) |
| 分時明細 | newest trades: time, price, change, size |
| 加權指數 | index line only (an index has no bid/ask or 五檔) |

First symbols: 2330, 0050 and the TAIEX index. 台指期 (futures) is out of scope until a futures quote source is proven.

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
