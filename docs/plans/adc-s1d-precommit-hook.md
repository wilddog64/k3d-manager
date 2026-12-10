# adversary-checks — pre-commit secret hook with pinned gitleaks (Luna)

**Status:** LANDED — adversary-checks@d86032dc (auto: land 2026-12-09; verify pending); rev 3 (Fable + Neon blind reviews applied 2026-12-09) — intents approved, dispatched
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "approved" (after the rev 3 intents were shown in full)
**Parent:** `docs/plans/adversary-checks-harness-bootstrap.md` (follow-up from slice 1: a GitHub Free private repo has no secret scanning, so the hook is the main local guard; its limits: `git commit --no-verify`, inline `gitleaks:allow` and a `.gitleaksignore` bypass it, and a linked worktree has no `tools/` so it fails closed there). The parent is not visible to the worker; everything needed is inlined here.
**Project:** OOB — work repo `~/src/gitrepo/personal/adversary-checks` (private), branch `precommit-hook` from `main` `84f4885`
**Goal of the tool:** defensive only — rehearse what an AI attacker would try, only against systems we own; never attack others; never use a found secret.
**Implementer:** Luna (codex). **Verifier:** Claude.

## Proof of external behaviour (Claude, m4-air, 2026-12-09 12:30Z, gitleaks 8.30.1 darwin_arm64, checksum = TOOLS.md, run under `sandbox-exec` with network denied, scratch repo, canary built at runtime and never printed)

`gitleaks git --pre-commit --staged --redact --no-banner --log-level error --exit-code 99 --config <toml> .`:

| Case | Result |
|---|---|
| clean change staged, `[extend] useDefault = true` | rc 0, no stdout, no stderr |
| staged file holding a `ghp_` + 36-char token, `useDefault` config | rc 99, no stdout, no stderr (canary absent) |
| same, `--config /dev/null` | **rc 0** — an empty config has no rules and finds nothing |
| token file present but not staged | rc 0 (only staged content is scanned) |
| as a real hook (`core.hooksPath`), `git commit -a` with the token | hook rc 99, commit refused (git's temporary index is scanned) |
| as a real hook, `git commit leak.py` (path form) | hook rc 99, commit refused |
| as a real hook, clean `git commit -a` | hook rc 0, commit made |
| locate command `--pre-commit --staged --redact -v --config <toml>` with the token staged | rc 1, prints `RuleID`, `File`, `Line`, `Secret: REDACTED`; zero token matches in stdout+stderr |

## Already in the repo (do not change)

`gitleaks.toml` (`[extend]` `useDefault = true`), `TOOLS.md` (pins: `gitleaks_8.30.1_darwin_arm64.tar.gz`
`b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5`; `gitleaks_8.30.1_linux_arm64.tar.gz`
`e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080`; table columns `Tool | Version | Release asset | SHA-256`),
`adversary_checks/`, `bin/adversary-checks`, `tests/`.

## Rules for the worker

- Python 3.11+ standard library and bash only; no pip; **no network** (the installer takes an archive already on disk).
- Never commit a literal secret: canaries are built at runtime from pieces.
- Gate: `python3 -I -m unittest discover -s tests -t .` and `python3 -m unittest discover -s tests -t .` pass;
  `shellcheck .githooks/pre-commit` clean if shellcheck exists; the hook runs under macOS `/bin/bash` 3.2.
- Do not touch files outside the Files table.

## Change

1. **`bin/install-gitleaks`** (Python, 0755, run as `python3 -I bin/install-gitleaks --archive <path>`): repo root from
   `__file__` (resolved). `TOOLS.md` is read with `O_NOFOLLOW`; cells are stripped of whitespace and backticks; exactly
   one matching row with a 64-hex digest, else refuse. The archive is opened **once** (`O_NOFOLLOW`, regular file):
   hash and extraction use that same file object (`seek(0)` between). Reads the SHA-256 pin for the archive's basename from the `TOOLS.md` table (exact basename
   match, row tool `gitleaks`, version `8.30.1`); no row → refuse. Hashes the archive; mismatch → refuse. Opens the archive with `tarfile`; refuses if more than one member is named `gitleaks`; the member named exactly
   `gitleaks` must be a regular file (reject links, absolute or `..` names) no larger than 100 MiB; it is copied with
   `tarfile.extractfile()` stream-to-file into a `tempfile.mkstemp(dir=tools/)` file (`tools/` must be a real directory, not a symlink; never
   `extract()`/`extractall()`), chmod 0755, then renamed to `tools/gitleaks` with `os.replace` **only after** `[tmp, "version"]` (stdout captured, stderr discarded,
   timeout 10 s, `OSError` handled) prints exactly `8.30.1`; on any failure the temp file is removed in `finally` and
   an existing `tools/gitleaks` is left untouched. Finally `git -C <root> config core.hooksPath .githooks`; a non-zero exit refuses. Exit 0 on success, 1 on any
   refusal with one short line on stderr (never file contents). Optional `--root <path>` for tests only.
2. **`.githooks/pre-commit`** (bash, 0755, `set -euo pipefail`): `root="$(git rev-parse --show-toplevel)"`;
   `gl="$root/tools/gitleaks"`; `cfg="$root/gitleaks.toml"`; `unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML`. If `gl` is a
   symlink or not an executable regular file, or `cfg` is a symlink, missing or empty, or
   `ver="$("$gl" version 2>/dev/null)" || ver=""` is not exactly `8.30.1`
   → print `pre-commit: pinned gitleaks missing or wrong version; run python3 -I bin/install-gitleaks --archive <file>`
   to stderr, exit 1. Then run exactly
   `"$gl" git --pre-commit --staged --redact --no-banner --log-level error --exit-code 99 --config "$root/gitleaks.toml" "$root"`
   with stdout and stderr to `/dev/null`, its rc captured without tripping `set -e`
   (`rc=0; "$gl" … || rc=$?`). rc 0 → exit 0. rc 99 → print `pre-commit: gitleaks found a secret in
   staged changes (value not shown). Locate it with: tools/gitleaks git --pre-commit --staged --redact -v --config gitleaks.toml .` and exit 1
   (that command is proven value-free above).
   Any other rc → `pre-commit: gitleaks failed (rc N); commit refused`, exit 1. No bypass variable.
3. **`.gitignore`**: add `tools/`.
4. **`README.md`**: a "Setup" line: download the pinned archive for your platform from the gitleaks v8.30.1 release,
   then `python3 -I bin/install-gitleaks --archive <file>` (installs the scanner and enables the hook).

## Files

| File | Change |
|---|---|
| `bin/install-gitleaks`, `.githooks/pre-commit` | new (0755) |
| `tests/test_precommit_hook.py`, `tests/test_install_gitleaks.py` | new |
| `.gitignore`, `README.md` | one line each |

## Tests (new)

Hook tests build a temp git repo under `os.path.realpath(tempdir)` (macOS `/var` → `/private/var`; fixture asserts it
is not this checkout) with repo-local `user.name`, `user.email`, `commit.gpgsign=false` and a scrubbed git env, copy `.githooks/pre-commit` and
`gitleaks.toml`, set `core.hooksPath`, and place a fake `tools/gitleaks` (Python script, comment citing the proof table
above) whose mode is baked in: `clean` (rc 0), `leak` (rc 99, prints a runtime canary on stdout and stderr),
`error` (rc 2, canary on stderr), `badversion`. The fake appends its argv to a ledger file baked into the copy.

- `test_hook_blocks_commit_with_leak` — `git commit` fails, HEAD unchanged, canary absent from the commit's stdout/stderr.
- `test_hook_allows_clean_commit` — commit succeeds (positive control for the block test).
- `test_hook_fails_closed_without_gitleaks` — no `tools/gitleaks`: commit refused, message names `install-gitleaks`.
- `test_hook_fails_closed_on_version_mismatch` — `badversion`: refused, no scan in the ledger.
- `test_hook_tool_error_blocks` — `error`: refused, canary absent.
- `test_hook_scan_args_pinned` — ledger scan argv exactly as in Change 2, `--config` = the repo's `gitleaks.toml`.
- `test_install_verifies_and_enables_hook` — temp root with `TOOLS.md` whose row pins the SHA-256 of a test-built
  `.tar.gz` holding a fake `gitleaks` (prints `8.30.1`): installs `tools/gitleaks` 0755, sets `core.hooksPath`.
- `test_install_refuses_bad_checksum` — one byte changed: exit 1, no `tools/gitleaks`, `core.hooksPath` unset.
- `test_install_refuses_unsafe_member` — archive whose `gitleaks` member is a symlink, `../gitleaks`, or appears twice: exit 1, nothing installed.
- `test_install_refuses_unpinned_basename` — archive basename with no `TOOLS.md` row: exit 1, nothing installed.
- `test_install_removes_binary_on_version_mismatch` — pinned archive whose fake prints `8.30.0`: exit 1, no `tools/gitleaks`, `core.hooksPath` unset.
- `test_hook_refuses_missing_empty_or_symlinked_config` — `gitleaks.toml` absent, empty, or a symlink: commit refused, no scan in the ledger.
- `test_hook_ignores_gitleaks_config_env` — `GITLEAKS_CONFIG=/dev/null` in the commit's env: the scan argv still names the repo config and the leak is still refused.
- `test_install_keeps_existing_binary_on_failure` — a valid `tools/gitleaks` exists; installing a bad-checksum or wrong-version archive leaves it byte-identical.
- `test_install_failing_binary_prints_nothing` — the archived fake prints a canary on stderr and exits 1: installer exit 1, canary absent from its output.
- `test_hook_blocks_commit_all_and_path_forms` — with the `leak` fake, `git commit -a` and `git commit <file>` are both refused.

## What NOT to Do

- Do NOT download anything, add a bypass env var, or let any failure path exit 0.
- Do NOT print, log or store gitleaks output in the hook; do NOT read secret values anywhere.
- Do NOT change `adversary_checks/`, `gitleaks.toml`, `TOOLS.md` or existing tests.

## Definition of Done

- [ ] Gate passes (all existing tests plus the 16 new).
- [ ] Leave the change uncommitted; Claude verifies and commits as
      `feat(hooks): pre-commit gitleaks hook with checksum-pinned installer`.

## Acceptance

```yaml
must:
  - id: M1
    text: With the pinned scanner installed, a commit whose staged changes hold a secret is refused, and a clean commit succeeds.
  - id: M2
    text: install-gitleaks installs tools/gitleaks only from an archive whose SHA-256 matches its TOOLS.md row and that reports 8.30.1, and enables .githooks.
must_not:
  - id: N1
    text: A commit with a staged secret succeeds.   # red on 84f4885 (no hook); mutant rc 99 → exit 0
  - id: N2
    text: The hook or installer prints a secret value.   # invariant (no hook on 84f4885 prints nothing); mutant drop >/dev/null on the scan
  - id: N3
    text: A commit succeeds when the scanner is missing, the wrong version, or fails.   # red on 84f4885; mutant `|| exit 0` on the version check
  - id: N4
    text: The scan runs with any config other than the repo's gitleaks.toml, or with an empty, missing or symlinked one (an empty config finds nothing, per the proof).   # invariant (no hook on 84f4885); mutants --config /dev/null; drop the non-empty check
  - id: N5
    text: The installer installs a binary from an archive whose checksum does not match the pin, from an unsafe archive member, or that fails the version check.   # red on 84f4885 (no installer); mutants skip the compare; allow symlink members; os.replace before the version check
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4, N5]
    intent: "Shows, with no network, that a commit holding a secret is stopped before it is made and the secret is never shown, that nothing gets through when the scanner or its rules file is missing, empty, swapped for a link, the wrong version or broken, and that the installer only installs the exact scanner whose checksum we pinned and never breaks a working one."
  - id: E2
    kind: live
    proves: [M1, M2]
    intent: "On the m4, Claude makes a scratch clone of the private repo, runs the installer there with the real release archive, then tries to commit a made-up token three ways (staged, commit -a, commit with a path): each is refused with the 'found a secret' message and the token never shown, and a normal commit goes through."
interface:
  - python3 -I bin/install-gitleaks --archive <path>
  - .githooks/pre-commit (core.hooksPath .githooks)
```
