# tw-stock-demo v0.0.1 M1 — loader, live poller, schema, manifests and Grafana dashboard (offline-tested, no hub change)

**Status:** LANDED — tw-stock-demo@1ab8f653 (auto: land 2026-11-30; verify pending); Luna `tsd-m1-app` (2026-11-30)
**Tracked:** tw-stock-demo (OOB repo), not a k3d-manager release.
**Approval:** operator 2026-11-30 — "I would like to write a demo Stock Analysis app, maybe quick k8s little app that show
stock k-line and other on grafana dashboard"; "I would treat this as an out of band project. it's a quick demo"; choices
(AskUserQuestion): repo `tw-stock-demo` private, run on the hub in its own namespace, scope "Daily + live ticker". Layout change after verification (operator 2026-11-30, "Go with A"): the kustomization moves
to the repo root so the code exists once (no `deploy/app/` copy).
**Repo / branch:** `wilddog64/tw-stock-demo` (private), task branch from `v0.0.1` (head `06f3184`, fixtures only)
**Risk:** low (new repo, no hub change in M1; M2 wires it into the hub and is a separate, operator-approved spec)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (TSD-E1 and TSD-E2 as shown)

## Goal

A small demo that shows Taiwan stock K-lines (candlesticks) and related analysis on the hub Grafana:

- **Daily data** (official, end of day): OHLC and volume, valuation (P/E, dividend yield, P/B) and institutional investor
  flows (foreign, investment trust, dealer net buy/sell) for a short ticker list, stored in Postgres.
- **Live ticker** (unofficial MIS endpoint, seconds delayed): last price and change for the same tickers during Taiwan
  trading hours, exposed as Prometheus metrics.
- **Dashboard**: candlestick + volume per ticker with MA5/20/60, institutional flow bars, valuation table, live price
  stat panels.

M1 builds and tests all of it offline and ships Kubernetes manifests that are **not applied anywhere**. M2 (later spec)
adds the hub ArgoCD app, the Postgres password in Vault/ESO, and the Grafana Postgres datasource.

## External behaviour (proof, captured before dispatch)

Captured read-only from m4, 2026-11-30 ~09:20 PST; fixtures in `tests/fixtures/` (see its `README.md`). All endpoints
answered 200 without a key. Facts the code must honour:

| Source | Shape (from the fixture) |
|---|---|
| TWSE `STOCK_DAY_ALL` | JSON list; `Date` ROC `1151127` (= 2026-11-27); `Code`, `Name`, `TradeVolume`, `TradeValue`, `OpeningPrice`, `HighestPrice`, `LowestPrice`, `ClosingPrice`, `Change`, `Transaction`, all strings |
| TWSE `BWIBBU_ALL` | JSON list; `Date`, `Code`, `PEratio`, `DividendYield`, `PBratio` strings; **ETFs (0050) absent**; a value may be empty or `-` |
| TWSE `STOCK_DAY` (month, one stock) | `{"stat":"OK","fields":[...],"data":[["115/11/02","41,165,068","95,950,896,264","2,310.00","2,345.00","2,310.00","2,330.00","-40.00","298,087",""],...]}`: ROC date with slashes, thousands separators; prices may be `--` on a no-trade day |
| TWSE `T86` (`/rwd/zh/fund/T86`) | `fields` (Chinese headers) + `data` rows: `[0]` code, `[1]` name padded with spaces, `[4]` foreign net (excl. foreign dealers), `[10]` investment trust net, `[11]` dealer net, `[18]` three-institution total; numbers with commas, may be negative. The old `/fund/T86` path timed out (20 s) |
| TPEx `tpex_mainboard_daily_close_quotes` | JSON list; `Date` ROC `1151130`, `SecuritiesCompanyCode`, `Open`, `High`, `Low`, `Close`, `TradingShares`, `TransactionAmount`; **5.3 MB, 7.8 s** for the whole board; publishes earlier than TWSE (it had 11-30 while TWSE had 11-27) |
| TWSE MIS `getStockInfo.jsp` | `{"msgArray":[{"c":"2330","ex":"tse","z":"2280.0000","pz":"2280.0000","y":"2180.0000","o":...,"h":...,"l":...,"v":"57447","d":"20261130","t":"13:30:00","tlong":"1796020200000"}]}`; channel `tse_<code>.tw` or `otc_<code>.tw` joined by `\|`; `z` (last trade) can differ from `pz` (2317: 227.5 vs 228.0) and is `-` when there is no trade yet; `y` = previous close |
| FinMind `TaiwanStockPrice` | `{"msg":"success","status":200,"data":[{"date":"2026-11-20","stock_id":"2330","Trading_Volume":88179393,"Trading_money":...,"open":2035.0,"max":2060.0,"min":1970.0,"close":2000.0,...}]}`; numeric values; works without a token at a low hourly limit |

## Design

Zero third-party Python dependencies (stdlib only); Postgres access by `psql` from the official Postgres image. This keeps
the app free of a custom image and a registry credential: M1 ships the code as a kustomize `configMapGenerator`.

```
stockdemo/__init__.py
stockdemo/parse.py      # pure parsers: fixture JSON -> normalized rows (no network)
stockdemo/fetch.py      # urllib GET with timeout, User-Agent, one retry; returns parsed JSON
stockdemo/export.py     # CLI: python -m stockdemo.export daily|backfill --out DIR -> CSV files
stockdemo/live.py       # MIS poller + /metrics HTTP server (http.server)
stockdemo/config.py     # ticker list and market from env STOCKDEMO_TICKERS (default "2330:tse,2317:tse,2454:tse,0050:tse,6488:otc")
sql/schema.sql          # CREATE TABLE IF NOT EXISTS ...
sql/load.sql            # \copy CSVs into temp staging tables, INSERT ... ON CONFLICT DO UPDATE
kustomization.yaml      # kustomize root: resources deploy/*.yaml, configMapGenerator from stockdemo/ and sql/
deploy/                 # manifests only (namespace stock-demo)
dashboards/tw-stock-demo.json
tests/                  # pytest, offline only
Makefile, README.md
```

### Normalized rows and tables

- `daily_bar(code text, trade_date date, open numeric, high numeric, low numeric, close numeric, volume bigint,
  value bigint, trades bigint, source text, PRIMARY KEY (code, trade_date))`
- `valuation(code, trade_date, pe numeric NULL, dividend_yield numeric NULL, pb numeric NULL, PK (code, trade_date))`
- `inst_flow(code, trade_date, foreign_net bigint, trust_net bigint, dealer_net bigint, total_net bigint, PK (code, trade_date))`
- `ticker(code text PRIMARY KEY, name text, market text)` — names trimmed.

Parsing rules (all in `parse.py`, one function per source):

1. ROC dates: `1151127` and `115/11/02` both → `date(2026, 11, 27)` / `date(2026, 11, 2)` (year + 1911).
2. Numbers: strip `,` and surrounding spaces; `"--"`, `"-"`, `""`, `"X"`-prefixed or non-numeric → `None`. Prices as
   `Decimal`, volumes as `int`. Never float.
3. A bar with any of open/high/low/close `None` is **dropped** (no-trade day), not stored with nulls.
4. Only codes in the configured ticker list are returned.
5. MIS price: `z` if numeric, else `None` (do not substitute `pz`); change % = `(z - y) / y * 100` when both numeric.

### Export and load (daily CronJob, backfill Job)

- `export daily`: TWSE `STOCK_DAY_ALL`, `BWIBBU_ALL`, `T86` for the latest trade date found in `STOCK_DAY_ALL`, and TPEx
  daily close for `otc` tickers. Writes `bars.csv`, `valuation.csv`, `flows.csv`, `tickers.csv` (header row, ISO dates).
  A source that fails is logged to stderr and its CSV written with the header only; exit 0 if at least `bars.csv` has
  rows, else exit 2.
- `export backfill --months N` (default 6): per `tse` ticker, TWSE `STOCK_DAY` month by month with **≥ 3 s sleep between
  calls** (TWSE blocks rapid calls); `otc` tickers and any month that fails fall back to FinMind for that range. Only
  `bars.csv` and `tickers.csv`.
- `sql/load.sql` runs with `psql -v ON_ERROR_STOP=1 -f sql/schema.sql -f sql/load.sql` from the CSV directory; upserts
  are idempotent (running twice gives the same rows).
- CronJob: initContainer `python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7` runs
  export into an `emptyDir`; main container `postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73`
  runs psql. Schedule `30 7 * * 1-5` UTC (15:30 Taipei, after both exchanges publish), `concurrencyPolicy: Forbid`,
  `timeZone: Etc/UTC`. Backfill is a Job with the same shape.

### Live poller (`live.py`, Deployment)

- One MIS request per cycle for all tickers (`ex_ch` joined by `|`), every `STOCKDEMO_POLL_SECONDS` (default 10, minimum
  5), **only during trading hours**: Asia/Taipei Mon–Fri 09:00–13:35 (via `zoneinfo`). Outside hours it does not call
  MIS and keeps serving the last values.
- `GET /metrics` (port 8000, Prometheus text format):
  `tw_stock_last_price{code,market}`, `tw_stock_prev_close{code,market}`, `tw_stock_change_percent{code,market}`,
  `tw_stock_quote_timestamp_seconds{code,market}` (from `tlong`/1000), `tw_stock_poll_errors_total`,
  `tw_stock_market_open` (0/1). A ticker with no numeric `z` has no `last_price`/`change_percent` sample.
  `GET /healthz` → 200.
- A failed poll increments the error counter, keeps the old values, and the next cycle backs off (double the interval,
  cap 120 s, reset on success).

### Manifests (root `kustomization.yaml` + `deploy/*.yaml`, not applied in M1)

Namespace `stock-demo`; Postgres StatefulSet (1 replica, PVC 2Gi, the pinned `postgres:17-alpine`), Service; CronJob,
backfill Job, live Deployment + Service + `ServiceMonitor` (label `release: kube-prometheus-stack`); `configMapGenerator`
in the root `kustomization.yaml`, reading `stockdemo/*.py` and `sql/*.sql` directly (kustomize only reads files under
the kustomization's folder, so the kustomization lives at the repo root; never copy the code). The Postgres pod sets
`fsGroup: 70` so it can write its volume. The Postgres password comes from Secret `stock-demo-pg` key `password` that M1
**does not create** (M2 adds an ExternalSecret). Every container: `runAsNonRoot: true` (Postgres uid 70),
`allowPrivilegeEscalation: false`, requests and limits set. No ClusterRole, no ServiceAccount token mount.

### Dashboard (`dashboards/tw-stock-demo.json`)

Grafana 12 JSON; datasources referenced by uid: Postgres `tw-stock-pg`, Prometheus `prometheus`. Variable `code` (query
`SELECT code FROM ticker ORDER BY code`). Panels: candlestick (`time, open, high, low, close, volume`, plus `ma5`, `ma20`,
`ma60` from `avg(close) OVER (ORDER BY trade_date ROWS BETWEEN n-1 PRECEDING AND CURRENT ROW)`); institutional net
flows (bars, three series); valuation table (latest row per code); live stat panels from `tw_stock_last_price` and
`tw_stock_change_percent` with a "market open" indicator. The title says data is delayed and for demonstration.

## Tests (pytest, offline; `make test` = `python3 -m pytest -q tests`)

Network is forbidden in tests: a fixture in `tests/conftest.py` replaces `urllib.request.urlopen` with a function that
raises, and each test that needs data loads a file from `tests/fixtures/` through a stub.

| ID | Test |
|---|---|
| T1 | `STOCK_DAY_ALL` fixture → 4 bars for 0050/2317/2330/2454, `trade_date == 2026-11-27`, 2330 close equals the fixture's `ClosingPrice` as `Decimal` |
| T2 | `STOCK_DAY` month fixture → 21 rows, first `2026-11-02` open `Decimal("2310.00")` volume `41165068`; a synthetic row with `--` prices is dropped (positive control: the same row with prices is kept) |
| T3 | `BWIBBU_ALL` → 3 rows, none for 0050; an empty or `-` value → `None` |
| T4 | `T86` → foreign/trust/dealer/total net for 0050 equal `11484011, 2150000, -2763984, 10870027`; names trimmed |
| T5 | TPEx → 6488 bar with ROC `1151130` → 2026-11-30 |
| T6 | FinMind → 20 bars, numeric values converted to `Decimal`/`int` exactly |
| T7 | MIS → 2317 last price `Decimal("227.5")` (from `z`, not `pz`); change % from `y`; a synthetic `z: "-"` → no price sample (positive control: numeric `z` → sample present) |
| T8 | `/metrics` text from a parsed MIS snapshot: exact lines for 2330, valid exposition format (`# TYPE` lines, no NaN) |
| T9 | Trading-hours gate: Mon 09:00 Taipei open, 13:35 open, 13:36 closed, Sat 10:00 closed; poller does not call the fetch stub when closed (positive control: called when open) |
| T10 | Backoff: 10 → 20 → 40 → … cap 120, reset to 10 after a success |
| T11 | `export daily` with stubbed sources writes the four CSVs with the documented headers; with `T86` stub raising, `flows.csv` has the header only and exit code is 0; with `STOCK_DAY_ALL` raising, exit 2 |
| T12 | `export backfill` sleeps ≥ 3 s between TWSE calls (sleep stub records calls) and falls back to FinMind for an `otc` ticker |
| T13 | `kustomize build .` (or `kubectl kustomize .`, skipped with a reason if neither is installed) renders; the rendered YAML is parsed (PyYAML through `pytest.importorskip("yaml")`, skipped with a reason if absent) and asserts: namespace `stock-demo` on every namespaced object, every image has `@sha256:`, every container has `runAsNonRoot` and limits, no `Secret` object, no `ClusterRole`; the ConfigMap keys equal the bytes of `stockdemo/*.py` and `sql/*.sql`; no `deploy/app/` directory exists |
| T14 | Dashboard JSON loads; uses only datasource uids `tw-stock-pg` and `prometheus`; has a `candlestick` panel and a `code` variable |

SQL (`schema.sql`, `load.sql`) is checked in T15 only if `psql`/`pg_ctl` exist locally (skip with a reason otherwise):
start a throwaway cluster in a temp dir, load fixtures' CSVs twice, assert row counts unchanged on the second load. The
test must exist in `tests/test_sql.py` and skip with that reason when the tools are absent.

## Files

| File | Change |
|---|---|
| `stockdemo/{__init__,config,parse,fetch,export,live}.py` | new |
| `sql/schema.sql`, `sql/load.sql` | new |
| `kustomization.yaml` (repo root), `deploy/*.yaml` | new (no `deploy/kustomization.yaml`, no `deploy/app/`) |
| `dashboards/tw-stock-demo.json` | new |
| `tests/conftest.py`, `tests/test_*.py` | new |
| `Makefile` (`test`, `lint` = `python3 -m pyflakes stockdemo tests` if available, else `python3 -m py_compile`) | new |
| `README.md` | replace the stub: what it is, data sources and their terms (TWSE/TPEx open data; MIS and FinMind unofficial or rate-limited, demo use), local run, M2 note |
| `.gitignore` | new (`__pycache__/`, `.pytest_cache/`, `out/`) |
| `tests/fixtures/*` | **read-only** — do not edit |

## Contract readers

New repo; no existing readers. Contracts this spec creates, read by M2: namespace `stock-demo`; Secret `stock-demo-pg`
key `password`; Postgres Service `stock-demo-pg:5432`, database `stockdemo`, user `stockdemo`; datasource uid
`tw-stock-pg`; metric names above; ServiceMonitor label `release: kube-prometheus-stack`.

## What NOT to Do

- No network calls in tests; no third-party Python packages (no requests, pandas, psycopg, yfinance).
- No hub or cluster commands (`kubectl apply`, `helm`, `argocd`); M1 applies nothing.
- No Secret objects or passwords in the repo; no `latest` or unpinned images; no ClusterRole.
- Do not edit `tests/fixtures/`; do not substitute `pz` for a missing `z`; do not store bars with null prices.
- Do not poll MIS outside trading hours or faster than every 5 s.

## Acceptance

```yaml
must:
  - id: TSD-M1
    text: parsers turn each captured source into normalized rows exactly (ROC dates, commas, Decimal prices, trimmed names)
  - id: TSD-M2
    text: export daily writes the four CSVs; a failing secondary source degrades to a header-only CSV, a failing STOCK_DAY_ALL exits 2
  - id: TSD-M3
    text: the live poller serves the documented metrics from z only, polls only in Taipei trading hours, and backs off on errors
  - id: TSD-M4
    text: manifests render, all in namespace stock-demo, images digest-pinned, non-root with limits, no Secret or ClusterRole
  - id: TSD-M5
    text: the dashboard uses only datasource uids tw-stock-pg and prometheus and has a candlestick panel driven by a code variable
must_not:
  - id: TSD-N1
    text: a no-trade day (-- prices) stored as a bar
  - id: TSD-N2
    text: pz reported as the last price when z is -
  - id: TSD-N3
    text: MIS called outside trading hours
  - id: TSD-N4
    text: backfill calls TWSE with less than 3 s between requests
  - id: TSD-N5
    text: any test reaching the network
evidence:
  - id: TSD-E1
    proves: [TSD-M1, TSD-M2, TSD-M3, TSD-M4, TSD-M5, TSD-N1, TSD-N2, TSD-N3, TSD-N4, TSD-N5]
    kind: offline
    command: make test
    intent: >-
      Every parser, the exporter, the live poller, the manifests and the dashboard are checked against today's real
      responses without touching the internet, and each "must not" has a test that goes red if the rule is broken.
  - id: TSD-E2
    proves: [TSD-N1, TSD-N2, TSD-N3, TSD-N4]
    kind: offline
    command: Claude mutants (a) keep null-price bars, (b) fall back to pz, (c) drop the trading-hours gate, (d) sleep 0 in backfill
    intent: >-
      I break each rule on purpose in the code and confirm a test catches it, so the tests are known to bite.
interface:
  - python3 -m stockdemo.export daily|backfill --out DIR [--months N]
  - python3 -m stockdemo.live  (env STOCKDEMO_TICKERS, STOCKDEMO_POLL_SECONDS, port 8000)
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean, one commit on the task branch with
the files above only, last message lists the commit SHA and the test summary.
