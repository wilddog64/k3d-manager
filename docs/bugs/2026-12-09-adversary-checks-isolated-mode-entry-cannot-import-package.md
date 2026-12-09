# adversary-checks: the documented `python3 -I -m adversary_checks` cannot import the package

**Status:** LIVE-VERIFIED — fix 89bfd81 on `fix-launcher` (Luna `adc-launcher-fix`; Claude verified 2026-12-09: 31/31 plain and under -I, 3 new tests red on 330105a, mutants cwd-first / no-insert / cli root=cwd killed; offline_tested + live_verified marks); merged to main 84f4885 (PR #2, 2026-12-09)
**Live evidence:** 2026-12-09 · run E2 · env m4-air.local · scenario launcher-from-k3d-manager-cwd-refuse-linux-scan-k3d-manager · commit 89bfd81 · proves E2
**Live evidence detail:** env m4-air.local (12:20Z), Python 3.13.6, gitleaks 8.30.1 (archive sha256 b40ab0ae… = TOOLS.md, binary = archive member) · scenario `python3 -I <checkout>/bin/adversary-checks run secret-exposure --target …` from the k3d-manager folder: torvalds/linux refused rc 3; wilddog64/k3d-manager findings 224 rc 1 (same count and rule classes as slice 1 E2 on b1b7818, already triaged as placeholders/fixtures); both results in the checkout's results/ at 0600; no mirror left; nothing new in cwd · commit 89bfd81 · proves E2
**Fix commit:** 89bfd81
**Priority:** P2 — the CLI does not start as documented; workaround: run through `runpy` with the repo root inserted
**Introduced by:** docs/plans/adversary-checks-harness-bootstrap.md slice 1 rev 2 (mandated `python3 -I -m adversary_checks`)
**Should have been caught by:** spec (and an offline test that runs the real entry point as a subprocess)
**Introducing change reviewed:** yes (both) — Fable and Neon reviewed rev 1; rev 2 added `-I` from their findings and was not re-reviewed
**Project:** OOB, `wilddog64/adversary-checks` (private), slice 1 merged to `main` 330105a (PR #1)
**Prior art:** none above threshold (not run: new repo, new symptom)
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "E1, and E2 approved" (after both intents were shown in full)
**Repo / branch:** `wilddog64/adversary-checks` (private), branch `fix-launcher` from `main` `330105a` (slice 1 merged as PR #1, 12:12Z); worker sees only this doc
**Implementer:** Luna (codex). **Verifier:** Claude.

## What happened

E2 on m4-air, 2026-12-09: `cd <checkout> && python3 -I -m adversary_checks run secret-exposure --all` printed
`No module named adversary_checks`, rc 1. `-I` implies `-P` (no current directory on `sys.path`) and `-E` (ignores
`PYTHONPATH`), so a package run from its checkout is never importable. The offline suite passed because
`unittest discover -t .` inserts the top-level directory itself; no test ran the real entry point in a subprocess.

## Change

Defensive tool, own repos only; Python 3.11+ standard library; no network; no credentials anywhere.

**Proof (Claude, m4-air, 2026-12-09 12:06Z, Python 3.13.6, scratch copy of b1b7818 plus the launcher below):** from an
unrelated cwd with decoy packages in cwd and on `PYTHONPATH`, `python3 -I <copy>/bin/adversary-checks run
secret-exposure --target torvalds/linux` printed `torvalds/linux refused 0`, rc 3, one result file in
`<copy>/results/`, no decoy marker, nothing new in cwd. Same cwd, `python3 -I -m adversary_checks …` → `No module named
adversary_checks`, rc 1 (the bug). Control: `python3 -c "import adversary_checks"` in that cwd wrote the decoy marker.

1. New `bin/adversary-checks`, mode 0755, exactly:

```python
#!/usr/bin/env python3
"""Run adversary-checks from its own checkout under python3 -I."""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from adversary_checks.cli import main  # noqa: E402

raise SystemExit(main())
```

   `-I` keeps the current directory and `PYTHONPATH` off `sys.path`; the launcher adds only its own checkout, in
   front, so a same-named package elsewhere can never load first.
2. `README.md`: the run line becomes `python3 -I bin/adversary-checks run secret-exposure --all` (also show
   `--target <owner/name>`); no line may still give `-m adversary_checks` as the way to run.

## Files

| File | Change |
|---|---|
| `bin/adversary-checks` | new (0755) |
| `tests/test_entry_point.py` | new |
| `README.md` | run line |

## Tests (new, `tests/test_entry_point.py`)

Each test builds a copy of the checkout in a temp dir (`adversary_checks/`, `bin/`, `targets.toml`) and runs the
copy's launcher as `[sys.executable, "-I", <copy>/bin/adversary-checks, "run", "secret-exposure", "--target",
"torvalds/linux"]` with `cwd` = a second, unrelated temp dir. `torvalds/linux` is not in the allowlist, so the run
refuses before any check code is imported: nothing touches the network. Each test first asserts its fixture (the copy
has `targets.toml`; cwd is not the copy).

- `test_entry_point_runs_isolated` — rc 3; exactly one result file in `<copy>/results/` with `outcome` `refused`;
  nothing created in cwd.
- `test_entry_point_ignores_cwd_and_pythonpath_package` — a decoy `adversary_checks/__init__.py` in cwd and in a
  third temp dir, each writing a marker file when imported; run the launcher with `PYTHONPATH=<third dir>`: rc 3 and
  no marker. Positive control in the same test: `[sys.executable, "-c", "import adversary_checks"]` with cwd = the
  decoy dir and no `-I` does write the marker.
- `test_readme_documents_launcher` — README contains `python3 -I bin/adversary-checks run secret-exposure --all` and
  not `-m adversary_checks`.

## What NOT to Do

- Do NOT change `adversary_checks/` (cli, scope, model, checks) or delete `__main__.py`.
- Do NOT read `PYTHONPATH` or the current directory, re-exec without `-I`, or add `site`/`.pth` tricks.
- Do NOT touch `results/`, `targets.toml` or any file outside the Files table; no network; no PR; no hook skipping.

## Definition of Done

- [ ] `python3 -I bin/adversary-checks run secret-exposure --target torvalds/linux` from another directory exits 3.
- [ ] `cd <repo> && python3 -m unittest discover -s tests -t .` passes (all 28 old tests plus the 3 new).
- [ ] Leave the change uncommitted; Claude verifies and commits as
      `fix(cli): bin/adversary-checks launcher so the isolated run imports this checkout`.

## Acceptance

```yaml
must:
  - id: M1
    text: python3 -I bin/adversary-checks run secret-exposure --target <slug>, run from any directory, starts the CLI from this checkout; a refused target exits 3 and writes its refused result under the checkout's results/.
  - id: M2
    text: README gives the launcher command as the way to run, and no longer gives -m adversary_checks.
must_not:
  - id: N1
    text: A package named adversary_checks in the current directory or on PYTHONPATH is imported instead of the checkout's.   # red on b1b7818 (no launcher); mutant sys.path.insert(0, os.getcwd())
  - id: N2
    text: The launcher run writes anything outside the checkout's results/.   # red on b1b7818 (no launcher); mutant ROOT = Path.cwd()
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    intent: "Shows, with no network, that the documented command starts the tool from its own folder wherever you run it from, still refuses a repo we do not own, writes its result only in the tool's own results folder, and never picks up a look-alike copy of the tool planted in the current folder or on the Python path."
  - id: E2
    kind: live
    proves: [M1]
    intent: "On the m4, Claude runs the documented command from the k3d-manager folder: it refuses torvalds/linux (exit 3) and scans wilddog64/k3d-manager (pass or findings, never error), with both results in the tool's own results folder and no copy of the repo left behind."
interface:
  - bin/adversary-checks (run as python3 -I bin/adversary-checks run secret-exposure --target <slug> | --all)
```
