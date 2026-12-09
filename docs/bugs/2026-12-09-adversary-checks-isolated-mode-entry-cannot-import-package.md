# adversary-checks: the documented `python3 -I -m adversary_checks` cannot import the package

**Status:** OPEN — captured 2026-12-09 during slice 1 E2 (live)
**Priority:** P2 — the CLI does not start as documented; workaround: run through `runpy` with the repo root inserted
**Introduced by:** docs/plans/adversary-checks-harness-bootstrap.md slice 1 rev 2 (mandated `python3 -I -m adversary_checks`)
**Should have been caught by:** spec (and an offline test that runs the real entry point as a subprocess)
**Introducing change reviewed:** yes (both) — Fable and Neon reviewed rev 1; rev 2 added `-I` from their findings and was not re-reviewed
**Waiting on:** dispatch — since 2026-12-09
**Project:** OOB, `wilddog64/adversary-checks` (private), landed head b1b7818 on `slice-1`
**Prior art:** none above threshold (not run: new repo, new symptom)

## What happened

E2 on m4-air, 2026-12-09: `cd <checkout> && python3 -I -m adversary_checks run secret-exposure --all` printed
`No module named adversary_checks`, rc 1. `-I` implies `-P` (no current directory on `sys.path`) and `-E` (ignores
`PYTHONPATH`), so a package run from its checkout is never importable. The offline suite passed because
`unittest discover -t .` inserts the top-level directory itself; no test ran the real entry point in a subprocess.

## Fix (to spec)

Add `bin/adversary-checks`: a small Python script run as `python3 -I bin/adversary-checks …` that inserts its own repo
root (from `__file__`, resolved, symlinks refused) at `sys.path[0]` and calls `adversary_checks.cli.main()`, so
isolation is kept and only this repo's package can load. Update README, CHARTER usage and the parent spec interface.
New test `test_entry_point_runs_isolated` runs the script in a subprocess with `-I` from an unrelated cwd (refusal
path, so nothing executes) and asserts exit 3; red on b1b7818.
