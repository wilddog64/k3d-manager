# adversary-checks slice 1b — secret-exposure check (Hydrogen)

**Status:** LANDED — adversary-checks@b1b7818f on slice-1; Claude verified 2026-12-09 (combined suite 28/28 on landed head b1b7818, 11/11 mutants killed after 3 test-only corrections; offline_tested mark); E2 live owed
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

`adversary_checks/checks/secret_exposure.py` with `run(entry: Entry, *, git_bin: str = GIT_BIN, gitleaks_bin: str =
GITLEAKS_BIN) -> CheckResult` (defaults from module constants: `GIT_BIN = "/usr/bin/git"`, `GITLEAKS_BIN` from env
`ADC_GITLEAKS` read once at import, else `/usr/local/bin/gitleaks`; both must be absolute or return outcome error).
The caller has already checked scope; this module never accepts a URL or path from outside: the clone URL is built
only as `f"https://github.com/{entry.owner}/{entry.name}.git"`.

1. **Temp dir:** `tempfile.mkdtemp(prefix="adc-mirror-")` (mode 0700, under the system temp dir), holding the mirror
   and the report; removed with `shutil.rmtree` in `finally`, and on SIGINT/SIGTERM (install handlers for the run,
   restore after). Never under `results/`. Never check out a working tree.
2. **Child env built from scratch** (never inherit): `PATH=/usr/bin:/bin`, `HOME=<empty dir inside the temp dir>`,
   `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_TERMINAL_PROMPT=0`, `GIT_LFS_SKIP_SMUDGE=1`,
   `LC_ALL=C`. Nothing else (no proxy, token, askpass, netrc, `GIT_CONFIG_*`, `GITLEAKS_CONFIG`).
3. **Free disk** check before clone (`shutil.disk_usage`, require 2 GiB free in the temp dir, else outcome error).
4. **Clone:** `[git_bin, "-c", "protocol.allow=never", "-c", "protocol.https.allow=always", "-c",
   "http.followRedirects=false", "-c", "credential.helper=", "-c", "core.hooksPath=/dev/null", "-c",
   "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=30", "clone", "--mirror", "--no-recurse-submodules", "--",
   url, mirror_dir]`, `timeout=300`, stdout/stderr captured and discarded. Non-zero → outcome error.
5. **Version gate:** `[gitleaks_bin, "version"]` must print exactly `8.30.1`, else outcome error (no scan).
6. **Scan:** `[gitleaks_bin, "git", mirror_dir, "--config", <repo root>/gitleaks.toml, "--report-format", "json",
   "--report-path", report, "--redact", "--exit-code", "99", "--no-banner", "--log-level", "error",
   "--max-target-megabytes", "50"]`, `timeout=600`, stdout/stderr captured and **never printed, logged or stored**.
   rc 0 → pass (findings []); rc 99 → parse the report: must be a JSON list of objects, else error; rc anything else or
   timeout → error. `gitleaks.toml` (new, repo root) = `[extend]\nuseDefault = true` plus a title, nothing else.
7. **Findings:** each object → `Finding(rule, file, commit, line)` from `RuleID`, `File`, `Commit`, `StartLine` only.
   Validate: `rule` matches `^[A-Za-z0-9_.-]{1,64}$`, `commit` matches `^[0-9a-f]{40}$`, `line` is an int (not bool) ≥ 0,
   `file` truncated to 300 chars with control characters (`\x00-\x1f\x7f`) replaced by `?`. Any finding failing
   validation → whole result outcome error with no findings. All other keys (Secret, Match, Message, …) are never read
   into the result.
8. Return `CheckResult(outcome, findings, tool_version="8.30.1" or None, error=<fixed short text, never tool output>)`.
   No network call or exec after the scan returns. No print statements.

## Files

| File | Change |
|---|---|
| `adversary_checks/checks/secret_exposure.py`, `gitleaks.toml` | new |
| `tests/test_secret_exposure.py`, `tests/fakes/git`, `tests/fakes/gitleaks` | new (`tests/__init__.py` is created by the parallel task; create it too if absent, empty) |

## Test design

Fakes are executable Python scripts (`#!/usr/bin/env python3`, comment citing `tests/captures/gitleaks-8.30.1.md`) passed as
`git_bin`/`gitleaks_bin`. Each appends one JSON line `{"argv": [...], "env_keys": [...]}` to an exec ledger file named by
`ADC_TEST_LEDGER` — since the child env is scrubbed, pass the ledger path by baking it into a per-test copy of the fake
(write the fake into the test temp dir with the path substituted). Fake git creates the mirror dir. Fake gitleaks modes
(baked in the same way): `clean` (rc 0, report []), `leak` (rc 99, one finding, Secret/Match "REDACTED"), `leaky`
(ignores --redact: puts a runtime-built canary in Secret, Match, Message, an extra key, and stderr and stdout; File is
normal), `error` (rc 1 with the canary on stderr), `badjson`, `badversion`, `badfield` (commit not hex). An
`sys.addaudithook` fails the test on `socket.connect`, `socket.bind`, `socket.getaddrinfo`, `socket.sendto`.

Tests by name: `test_clean_repo_passes`; `test_finding_reported_redacted` (exact Finding fields);
`test_canary_never_in_any_output` (leaky mode: canary absent from the CheckResult repr, captured stdout/stderr of the test
process, and any file left in the temp root); `test_tool_error_with_canary_on_stderr` (outcome error, canary absent);
`test_malformed_report_is_error`; `test_finding_fields_validated` (badfield → error, no findings);
`test_version_mismatch_is_error_and_no_scan`; `test_git_env_and_flags_scrubbed` (ledger: exact git argv incl.
`http.followRedirects=false` and `--` before the URL; env keys exactly the allowed set even when the test process env has
`GH_TOKEN`, `GIT_CONFIG_PARAMETERS`, `HTTPS_PROXY`, `GITLEAKS_CONFIG` set); `test_gitleaks_args_pinned` (exact scan argv
incl. `--redact`, `--report-path`, `--config`); `test_clone_url_built_from_entry_only`;
`test_no_exec_or_network_after_scan` (ledger ends with the scan; audit hook silent); `test_mirror_removed_on_success_error_and_signal`
(no `adc-mirror-*` left after pass, error, and a SIGTERM delivered from the fake during the scan);
`test_relative_binary_path_is_error`.

## Acceptance

```yaml
must:
  - id: M2
    text: On a repo whose history holds a secret, run returns outcome findings with exactly rule, file, commit (40 hex) and line (int).
  - id: M3
    text: On a clean repo, run returns outcome pass with no findings.
  - id: M5
    text: A gitleaks exit other than 0 or 99, a timeout, a malformed report, a failing field, or a version mismatch gives outcome error, never pass.
must_not:
  - id: N1
    text: A secret value appears in the result, the process output or any file left behind, even when gitleaks ignores --redact or writes the secret to stdout or stderr.   # mutants: read Secret into the finding; print child stderr
  - id: N2
    text: Any exec or in-process network call happens after the scan returns.   # mutants: urllib validation request; subprocess git ls-remote after scan
  - id: N3b
    text: The clone runs with an inherited env, follows redirects, or uses a URL not built from the entry.   # mutants: keep os.environ; drop http.followRedirects=false
  - id: N7
    text: A mirror or report remains on disk after a run that passed, errored or was interrupted.   # mutant: drop the finally cleanup
evidence:
  - id: E1b
    kind: offline
    proves: [M2, M3, M5, N1, N2, N3b, N7]
    intent: "Shows, with no network, that the check finds a planted secret in a repo's history and reports only where it is, never shows the secret even when the scanner misbehaves, treats any scanner failure as an error rather than a pass, never uses what it finds, cannot be redirected or pick up stray credentials, and cleans up its copy of the repo every time."
interface:
  - adversary_checks.checks.secret_exposure.run(entry) -> CheckResult
  - gitleaks.toml (useDefault)
```
