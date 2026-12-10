# adversary-checks slice 1a — scope guard and CLI (Luna)

**Status:** LANDED — adversary-checks@12f0ba50 on slice-1; Claude verified 2026-12-09 (combined suite 28/28 on landed head b1b7818, 11/11 mutants killed after 3 test-only corrections; offline_tested mark); E2 live owed
**Parent:** `docs/plans/adversary-checks-harness-bootstrap.md` (slice 1 rev 2; Fable + Neon reviewed). The parent is not visible to the worker; everything needed is inlined here.
**Project:** OOB — work repo `~/src/gitrepo/personal/adversary-checks` (private), branch `slice-1`, base commit `2712570`
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "E1 and W2 approved, and you can dispatch to hydrogen and luna" (W2 = E2)
**Goal of the tool:** defensive only — rehearse what an AI attacker would try, only against systems we own; never attack others; never use a found secret.

## Already in the repo (do not change)

- `adversary_checks/model.py` — shared interface: `ScopeRefused(Exception)`; frozen dataclass `Entry(owner, name, kind)` with
  property `slug` = `owner/name`; frozen dataclass `Finding(rule: str, file: str, commit: str, line: int)`; dataclass
  `CheckResult(outcome: str, findings: list[Finding] = [], tool_version: str | None = None, error: str | None = None)`,
  outcome in `pass | findings | error`.
- `targets.toml` — `[[target]]` tables with `owner`, `name`, `kind` (11 entries, all `kind = "own"`).
- `tests/captures/gitleaks-8.30.1.md` — real gitleaks behaviour (exit codes, report keys, redaction). `CHARTER.md`, `TOOLS.md`.

## Rules for the worker

- Python 3.11+ standard library only; no pip installs; no network; no credentials of any kind anywhere.
- Never commit a literal secret: test canaries are built at runtime from pieces (e.g. `"ghp_" + 36 generated chars`).
- Run gates before finishing: `python3 -I -m unittest discover -s tests -t .` must pass.
- Do not touch files outside the Files table.

## Change

1. `adversary_checks/scope.py`:
   - `TARGET_RE = re.compile(r"^[a-z0-9](?:[a-z0-9-]{0,37}[a-z0-9])?/[a-z0-9._-]+$")` (ASCII only; also reject any
     input containing `..`). **No normalisation** of input: no lower-casing, no stripping `.git` or `/`, no URL parsing.
   - `class Scope`: `Scope.from_toml_text(text: str) -> Scope` (pure; parses with `tomllib`; validates every entry
     with `TARGET_RE` on `owner/name`; duplicate slugs or malformed entries raise `ValueError`);
     `Scope.require(target: str) -> Entry` returns the matching entry only if `target` matches `TARGET_RE`, equals an
     entry's slug byte for byte, and the entry's `kind == "own"`; otherwise raises `ScopeRefused` (any other kind,
     including `customer`, is refused in slice 1). `Scope.own_entries() -> list[Entry]` in file order.
   - `load_default_scope() -> Scope`: reads only `<package parent>/targets.toml` (the repo root next to the package),
     opened with `os.open(path, os.O_RDONLY | os.O_NOFOLLOW)`; refuses (raise `ValueError`) a symlink, a non-regular
     file, or a realpath outside the repo root. No CLI flag, env var or alternative file is ever read. Also exposes
     `targets_sha256()` (hex of the bytes read).
2. `adversary_checks/cli.py` and `adversary_checks/__main__.py` (`python3 -I -m adversary_checks`):
   - `run secret-exposure --target owner/name` or `run secret-exposure --all` (mutually exclusive, one required).
   - For each target: `scope.require()` first; on `ScopeRefused` write a `refused` result and do nothing else for that
     target (no import-time side effects, no exec). Otherwise call
     `adversary_checks.checks.secret_exposure.run(entry) -> CheckResult` (implemented by a parallel task; your tests
     replace it with a fake via `unittest.mock.patch`).
   - `--all` iterates `own_entries()` serially with `time.sleep(2)` between targets (patchable).
   - One results file per target in `results/` (created mode 0700), written atomically (temp file mode 0600 in the same
     dir, then `os.replace`), named `<YYYYMMDDTHHMMSSZ>-secret-exposure-<owner>__<name>-<8 hex>.json` (UTC; random id),
     JSON keys exactly `check, target, start, end, tool_version, targets_sha256, repo_commit, outcome, findings`;
     `outcome` in `pass|findings|error|refused`; findings as a list of `{rule, file, commit, line}`; `repo_commit` from
     `git rev-parse HEAD` of this repo if available else `null` (run with a scrubbed env, output never printed).
   - Exit codes: single target 0 pass, 1 findings, 2 error, 3 refused. `--all`: 1 if any findings, else 2 if any error,
     else 0. stdout: one line per target `<slug> <outcome> <n findings>`. Any unexpected exception: print only
     `error: <ExceptionClassName>` to stderr, exit 2; never a traceback or exception text.
   - No server, no socket listener.

## Files

| File | Change |
|---|---|
| `adversary_checks/scope.py`, `adversary_checks/cli.py`, `adversary_checks/__main__.py` | new |
| `tests/__init__.py`, `tests/test_scope.py`, `tests/test_cli.py` | new |

## Tests (by name)

`test_refuses_unlisted_target`; `test_refuses_lookalike_names` (each of: `WildDog64/k3d-manager`, `wilddog64/k3d-manager.git`,
`wilddog64/k3d-manager/`, `https://github.com/wilddog64/k3d-manager`, `git@github.com:wilddog64/k3d-manager`,
`user@wilddog64/k3d-manager`, `wilddog64%2fk3d-manager`, ` wilddog64/k3d-manager`, `wilddog64/../k3d-manager`,
`-wilddog64/k3d-manager`, a U+212A KELVIN SIGN in place of `k`, another owner); `test_listed_target_allowed` (positive control);
`test_non_own_kind_refused` (`customer` and an unknown kind, via `from_toml_text`); `test_malformed_or_duplicate_entries_rejected`;
`test_allowlist_not_overridable` (env vars, a different cwd with its own `targets.toml`, `PYTHONPATH`; positive control: the real
list still applies); `test_symlinked_allowlist_refused`; `test_refusal_calls_no_check` (the patched check is never called; no
`subprocess` call); `test_result_file_schema_and_name` (keys, 0600 mode, name pattern, atomic: no temp file left);
`test_refused_writes_refused_result`; `test_all_exit_precedence_and_serial`; `test_unexpected_exception_prints_class_only`;
`test_no_listening_socket` (`sys.addaudithook` failing on `socket.bind`, `socket.connect`, `socket.getaddrinfo` during a run).

## Acceptance

```yaml
must:
  - id: M1
    text: A target not byte-equal to an own entry (case, .git, slash, URL, user@, percent-encoded, whitespace, .., leading dash, non-ASCII look-alike, other owner) is refused with exit 3 and a refused result, and the check is never called.
  - id: M4
    text: Every run, refusals included, writes one results file per target, atomically and mode 0600, with the exact keys and name pattern; --all exits 1 if any findings, else 2 if any error, else 0.
must_not:
  - id: N3
    text: A target outside the allowlist runs through a CLI argument, env var, cwd or PYTHONPATH shadowing, or a symlinked targets.toml.   # mutant: read targets.local.toml if present
  - id: N4
    text: An entry whose kind is not own is run.   # mutant: accept customer
  - id: N5
    text: The process opens a listening socket or prints a traceback.   # mutant: print the exception text
evidence:
  - id: E1a
    kind: offline
    proves: [M1, M4, N3, N4, N5]
    intent: "Shows, with no network, that the tool refuses every target we have not listed (including near-miss and look-alike spellings) before running anything, cannot be pointed at a different list, refuses any customer target in this slice, never opens a port, and writes one tidy result file per target."
interface:
  - python3 -I -m adversary_checks run secret-exposure (--target owner/name | --all); exit 0/1/2/3
  - results/<YYYYMMDDTHHMMSSZ>-secret-exposure-<owner>__<name>-<8hex>.json
```
