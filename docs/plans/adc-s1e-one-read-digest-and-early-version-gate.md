# adversary-checks — allowlist digest from the same read; gitleaks version gate before the clone (Luna)

**Status:** LANDED — adversary-checks@bd34d842 (auto: land 2026-12-09; verify pending); rev 3 (Fable + Neon blind reviews applied 2026-12-09) — intents approved, dispatched
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "approved" (after the rev 3 intents were shown in full)
**Parent:** `docs/plans/adversary-checks-harness-bootstrap.md` (two slice 1 review nits, batched by area). The parent is not visible to the worker; everything needed is inlined here.
**Project:** OOB — work repo `~/src/gitrepo/personal/adversary-checks` (private), branch `one-read-digest` from `main` `84f4885`
**Goal of the tool:** defensive only — only systems we own; never attack others; never use a found secret.
**Implementer:** Luna (codex). **Verifier:** Claude.

## Why

1. `cli.main` calls `load_default_scope()` and then `targets_sha256()`; each calls `scope._read_targets()`, so the
   allowlist is read twice. If the file changes between the reads, the `targets_sha256` written into every result
   describes a different allowlist from the one that was enforced. One read must produce both.
2. `checks/secret_exposure.run` clones the repo and only then checks `gitleaks version`. A wrong scanner should stop
   the run before any network fetch.

## Already in the repo (do not change beyond the Files table)

`adversary_checks/scope.py`: `_read_targets() -> (Scope, bytes)` (opens `targets.toml` with `O_NOFOLLOW`, regular file
only), `load_default_scope()`, `targets_sha256()`. `adversary_checks/cli.py` imports both and calls them in `main`.
`adversary_checks/checks/secret_exposure.py`: `run()` order today is child env → disk check → `_clone_mirror` →
`_check_gitleaks_version` → `_run_scan`. Tests use an exec ledger: one JSON line per fake exec, in order.

## Rules for the worker

- Python 3.11+ standard library; no network; no credentials.
- Gate: `python3 -I -m unittest discover -s tests -t .` and `python3 -m unittest discover -s tests -t .` pass.
- Do not touch files outside the Files table.

## Change

1. `scope.py`: add `load_default_scope_and_digest() -> tuple[Scope, str]` returning the scope and the SHA-256 hex of the
   bytes from **one** `_read_targets()` call. Keep `load_default_scope` and `targets_sha256` unchanged.
2. `cli.py`: `main` calls only `load_default_scope_and_digest()` (import it; stop importing the other two).
3. `secret_exposure.py`: in `run`, call `_check_gitleaks_version` after the disk check and before the clone (order:
   child env → disk check → version → clone → scan; the disk check stays first so `test_insufficient_disk_space_is_error`,
   which asserts an empty exec ledger, is unchanged; the call stays inside the existing `try … finally`, so the temp dir is
   removed on mismatch); on mismatch return `CheckResult(outcome="error", error="gitleaks version mismatch")`
   (tool_version None) with no clone. Every failure of the version check (mismatch, missing binary, non-zero exit,
   timeout, `OSError`) takes that path. `tool_version` on later disk/clone errors is unchanged. Nothing else moves.

   Ledger audit (Claude, `main` 84f4885): 7 tests read the exec ledger. `test_insufficient_disk_space_is_error` and
   `test_relative_binary_path_is_error` return before any exec (ledger stays `[]`); the other five are listed under
   Files. Clone-failure, redirect and cleanup tests do not read the ledger.

## Files

| File | Change |
|---|---|
| `adversary_checks/scope.py`, `adversary_checks/cli.py`, `adversary_checks/checks/secret_exposure.py` | as above |
| `tests/test_scope.py` | new test `test_scope_and_digest_from_one_read` |
| `tests/test_cli.py` | `setUp` and `invoke` patch `load_default_scope_and_digest` (returning `(scope, digest)`) instead of the two old names; new test `test_cli_reads_allowlist_once` |
| `tests/test_secret_exposure.py` | existing tests whose ledger order changes (version first): `test_version_mismatch_is_error_and_no_scan` (ledger is exactly `[[gl, "version"]]`, no git), `test_git_env_and_flags_scrubbed`, `test_gitleaks_args_pinned`, `test_clone_url_built_from_entry_only`, `test_no_exec_or_network_after_scan` (order now version, clone, scan; assertions otherwise unchanged) |

## Tests (new)

- `test_scope_and_digest_from_one_read` — wrap `scope._read_targets` to count calls: one call; digest equals the
  SHA-256 of the bytes that call returned.
- `test_cli_reads_allowlist_once` — does not use `invoke()` (which replaces the loader); run `cli.main(["run", "secret-exposure", "--target", "bad/x"])` (refused, no
  network) with `__file__` pointed at a temp root and `scope._read_targets` wrapped (not replaced): exactly one call,
  and the result file's `targets_sha256` equals the SHA-256 of the bytes from that call. Also run `--all` with
  `secret_exposure.run` stubbed (pass): still exactly one read. `cli.__file__` is patched to a temp root so results are
  written there; assert the real checkout's `results/` gains no file.

## What NOT to Do

- Do NOT change the version string, the scan argv, cleanup, signal handling, or any assertion other than ledger order.
- Do NOT remove `load_default_scope` or `targets_sha256`.

## Definition of Done

- [ ] Gate passes (31 existing, as adjusted, plus 2 new).
- [ ] Leave the change uncommitted; Claude verifies and commits as
      `fix(scope,checks): digest from the enforced allowlist read; version gate before clone`.

## Acceptance

```yaml
must:
  - id: M1
    text: A run reads the allowlist once, and the targets_sha256 in its result is the hash of exactly the bytes whose scope was enforced.
  - id: M2
    text: A gitleaks version mismatch returns outcome error before any clone.
must_not:
  - id: N1
    text: The CLI reads targets.toml more than once per run.   # red on 84f4885 (two reads); mutant: main calls load_default_scope() and targets_sha256()
  - id: N2
    text: git runs when the gitleaks version is wrong.   # red on 84f4885 (clone first); mutant: move the version check back after the clone
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    intent: "Shows, with no network, that the fingerprint of the allowlist saved with each result always matches the allowlist that was actually enforced, and that a wrong scanner version stops the run before anything is downloaded."
interface:
  - adversary_checks.scope.load_default_scope_and_digest() -> (Scope, str)
```

No live evidence: both changes are internal ordering, fully observable offline; the next real scan run (any slice)
exercises them.
