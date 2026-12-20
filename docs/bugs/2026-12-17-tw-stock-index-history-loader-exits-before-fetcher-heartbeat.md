# tw-stock-demo: the index history loader exits "fetcher gone" one second after start, before the fetcher's first heartbeat

**Status:** LIVE-VERIFIED — tw-stock-demo@69df877 deployed in 11fd63ec (2026-12-17); first import Complete in 27 min, loader up, 326 months ok back to 1999-01 (evidence ~/.local/share/k3d-manager/evidence/2026-12-17-child-l2-live-import.txt)
**Fix commit:** 69df877537b90df6c49a62a63e560e834b37a546 (tw-stock-demo, v0.0.21 child L2)
**Live evidence:** 2026-12-17 · run tsd-v0021l2-live-e2-20261217T162900Z · env demo-host-k3s-kgi-vm · scenario index-history-first-after-deploy-11fd63ec-326-months-ok · commit 69df8775 · proves E2
**Priority:** P1 (proposed) — child L's history import cannot load anything; the nightly run fails the same way; no workaround
**Introduced by:** tw-stock-demo `8e34ede7` (v0.0.21 child L, index history backfill)
**Should have been caught by:** offline test (no test starts the loader before the fetcher has written `alive`); spec (no startup grace defined for the loader)
**Introducing change reviewed:** yes (Neon, spec only)
**Prior art:** none (exact slug and `fetcher gone` grep: no match; similarity search not run)

## What happened

Operator approved starting the first import after deploy `e4b5b118` (2026-12-17). Claude ran
`kubectl -n stock-demo create job --from=cronjob/stock-demo-index-history index-history-first` on kgi-vm at 15:26:40Z.

- Both containers started at 15:26:40Z. `load` terminated at 15:26:41Z, exit 1, log `fetcher gone`.
- `fetch` kept running and fetched months (`2026-02: ok`, `2026-01: ok`, … 8 log lines) that nothing would load.
- Claude deleted the job at about 15:27:30Z. The loader died before any insert, so `index_bar` is unchanged.

Cause (read from `stockdemo/index_history_load.sh:61-66` at `8e34ede7`): when no month file is found yet, the loader
reads `$WORK/alive`; an empty or missing file exits at once with `fetcher gone`. The fetcher writes `alive` only once
its Python process is up (`stockdemo/index_history.py:63`), so the loader, which reaches that check right after writing
`have.csv`, can look first. There is no startup grace.

## Fix direction (for the spec)

The loader treats a missing `alive` as "not started yet" for a bounded startup window (for example the fetcher's own
120 s `have.csv` wait), and only then as "fetcher gone". Test: start the loader with no `alive` file and write it after
a delay; the loader must keep waiting and then load. Positive control: no `alive` ever, the loader exits after the window.
