# t-rex v0.0.1 child C — lib-foundation `_install_rustup` and `_install_cargo_deny` (pinned, checksum-verified)

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); no intents
**Parent:** `docs/plans/t-rex-v0.0.1-live-agent-view.md` (enabling work for t-rex child B; no release slot)
**Repo / branch:** `lib-foundation`, new branch `release/v0.5.16` cut from `main` (`a4a55f8`, = tag v0.5.15) and pushed before dispatch
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --repo ~/src/gitrepo/personal/lib-foundation --branch release/v0.5.16`
**Risk:** medium (downloads and runs an installer on operator machines)

Operator, 2026-12-10: "should we handle cargo install via lib-foundation helper function?" then "yes, please". Standing
rule: tools install through a lib-foundation helper (upstream first, then subtree pull), never a hand install.

## Before You Start

Read `scripts/lib/system.sh` `_promtool_pinned_sha256` (:874) and `_install_promtool` (:886-943): the new helpers copy
that pattern. Read `scripts/tests/lib/system.bats` `promtool_fixture` (:10-50), the promtool tests (:55-130) and
`_install_promtool runs under bash 3.2 with set -u` (:1178).

## Goal

One command per machine installs Rust's toolchain manager and cargo-deny at pinned versions, each checked against a
SHA-256 written in the code, without `curl | sh`, without compiling from source, and without changing shell profiles.

## Change (all in `scripts/lib/system.sh`, after `_install_promtool`)

### 1. `_rustup_pinned_sha256 <version> <target>`

Version `1.29.3` only (else return 1). Targets and values (captured 2026-12-10, `docs/assets/2026-12-10-rustup-cargo-deny-pinned-checksums.txt` in k3d-manager):
- `aarch64-apple-darwin` `63752a1919a3a4793173ec70f8f212621a7ce38ba6a246095984482f4de20f9f`
- `x86_64-apple-darwin` `bc107f1fb0228de7fa32413c89c1b305cea9cd256e94b01150cd054128145429`
- `x86_64-unknown-linux-gnu` `b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55`
- `aarch64-unknown-linux-gnu` `9f608c142e0e38a78957d0661ba1dfaf0b6fb37184cfaa4b9a0aa57af6184282`

### 2. `_install_rustup`

- `version="${RUSTUP_VERSION:-1.29.3}"`; `cargo_home="${CARGO_HOME:-${HOME}/.cargo}"`.
- Skip (return 0, no download) when `"${cargo_home}/bin/rustup" --version` prints `rustup <version> ` at the start of
  its first line.
- Target from `uname -s`/`uname -m`: Darwin+arm64 → `aarch64-apple-darwin`; Darwin+x86_64 → `x86_64-apple-darwin`;
  Linux+x86_64/amd64 → `x86_64-unknown-linux-gnu`; Linux+aarch64/arm64 → `aarch64-unknown-linux-gnu`; else `_warn`
  and return 1.
- No pinned checksum → `_warn "No pinned rustup-init checksum for <version>-<target>"`, return 1.
- URL `${RUSTUP_BASE_URL:-https://static.rust-lang.org/rustup/archive}/<version>/<target>/rustup-init`; download into a
  `mktemp -d` work dir with `_run_command -- curl -fsSL -o`; verify with `shasum -a 256` or `sha256sum` exactly as
  promtool does; mismatch → `_warn` with expected and actual, remove the work dir, return 1, nothing run.
- `chmod 0755` the verified file and run it directly (no shell, no pipe):
  `"<work>/rustup-init" -y --no-modify-path --profile minimal --default-toolchain none`. A non-zero exit → `_warn`,
  remove the work dir, return 1.
- Then `"${cargo_home}/bin/rustup" set auto-self-update disable` (keeps the pinned version; failure → return 1).
- Remove the work dir on every path. Never `sudo`; never edit shell rc files; never install a toolchain (repos pin
  theirs in `rust-toolchain.toml`).

### 3. `_cargo_deny_pinned_sha256 <version> <target>`

Version `0.22.3` only. Targets: `aarch64-apple-darwin` `be9bf38764d7b87998a27cd1897e507161bd6ac18fca12609cb292b6853ba4c9`;
`x86_64-unknown-linux-musl` `f035cdae94653ba549241b4ef9e442b35649e9f7f5c1ee462381571763a9ff8c`;
`aarch64-unknown-linux-musl` `7058ed596d0c395c793f8b9da2a5f9c1701bcf80988bead0e3774b30fc15b68d`. Upstream ships no
`x86_64-apple-darwin` build: that target returns 1.

### 4. `_install_cargo_deny`

- `version="${CARGO_DENY_VERSION:-0.22.3}"`; `target_path="${CARGO_DENY_INSTALL_DIR:-${HOME}/.local/bin}/cargo-deny"`;
  `mkdir -p` its directory.
- Skip when `"$target_path" --version` prints `cargo-deny <version>` at the start of its first line.
- Target: Darwin+arm64 → `aarch64-apple-darwin`; Linux+x86_64/amd64 → `x86_64-unknown-linux-musl`;
  Linux+aarch64/arm64 → `aarch64-unknown-linux-musl`; Darwin+x86_64 → `_warn "cargo-deny has no prebuilt binary for
  x86_64-apple-darwin"`, return 1; else unsupported, return 1.
- Tarball `cargo-deny-<version>-<target>.tar.gz` from
  `${CARGO_DENY_BASE_URL:-https://github.com/EmbarkStudios/cargo-deny/releases/download}/<version>/<tarball>`;
  download, verify, extract only `cargo-deny-<version>-<target>/cargo-deny`, install atomically
  (`cp` to `<target_path>.tmp.$$`, `chmod 0755`, `mv -f`), exactly as promtool. Never `cargo install`; never `sudo`.

## Tests (append to `scripts/tests/lib/system.bats`; names exact)

Fixtures in the style of `promtool_fixture`: scratch `HOME`, stub `curl` (logs URLs, copies a fixture), stub `uname`
(`FIXTURE_UNAME_S`/`FIXTURE_UNAME_M`), logging `mktemp`; the rustup fixture's `rustup-init` is a stub script that
logs its argv and creates `$CARGO_HOME/bin/rustup` (a stub that prints `rustup 1.29.3 (fixture)` and logs its argv).
Each fixture first asserts `HOME` and `CARGO_HOME` are under `BATS_TEST_TMPDIR`.
1. `_rustup_pinned_sha256 returns the four pinned checksums` — four values exact; `9.9.9` and `x86_64-pc-windows-msvc` → 1.
2. `_install_rustup verifies, runs the installer with fixed flags, disables self-update, and skips when current` —
   installer argv exactly `-y --no-modify-path --profile minimal --default-toolchain none`; rustup stub saw
   `set auto-self-update disable`; second run downloads nothing (curl log has one entry) and runs nothing; work dirs gone;
   no sudo; `$HOME/.zshrc`, `.bashrc`, `.profile` absent.
3. `_install_rustup maps the four platforms` — each uname pair requests the matching target URL; `FreeBSD` → 1.
4. `_install_rustup refuses a checksum mismatch without running anything` — corrupted fixture: status 1, message
   contains `checksum mismatch`, installer argv log empty, `$CARGO_HOME/bin/rustup` absent, work dirs gone.
5. `_install_rustup fails when the installer fails` — installer stub exits 7: status 1, work dirs gone.
6. `_cargo_deny_pinned_sha256 returns the three pinned checksums` — three values; `x86_64-apple-darwin` → 1.
7. `_install_cargo_deny installs the verified binary and skips when current` — installed file executable, prints
   `cargo-deny 0.22.3`; second run no download; work dirs gone; no sudo.
8. `_install_cargo_deny maps platforms and refuses Intel macOS` — Linux x86_64 → `x86_64-unknown-linux-musl` URL;
   Linux aarch64 → `aarch64-unknown-linux-musl`; Darwin x86_64 → 1 with `no prebuilt binary`, no download.
9. `_install_cargo_deny refuses a checksum mismatch without leftovers` — status 1, target absent, no `.tmp.` file.
10. `_install_rustup and _install_cargo_deny run under bash 3.2 with set -u` — both under `$BASH32 -c 'set -euo pipefail; ...'`
    with the checksum functions overridden to the fixture SHA: status 0, no `unbound variable`.

## Files

| File | Change |
|---|---|
| `scripts/lib/system.sh` | four new functions after `_install_promtool` |
| `scripts/tests/lib/system.bats` | two fixtures, tests 1-10 |

## Regression tests

`scripts/tests/lib/system.bats` in full, under bash 5 and `/bin/bash` 3.2 (existing tests unchanged, promtool ones
included); `shellcheck -S warning scripts/lib/system.sh`.

## Contract readers

New functions; no existing reader. Consumers after landing: k3d-manager via subtree pull
(`scripts/lib/foundation/scripts/lib/system.sh`); the operator runs them once per machine; t-rex child B Proof owed
records the resulting `rustc` and `cargo deny` versions. Env overrides read only by these functions:
`RUSTUP_VERSION`, `RUSTUP_BASE_URL`, `CARGO_HOME`, `CARGO_DENY_VERSION`, `CARGO_DENY_BASE_URL`, `CARGO_DENY_INSTALL_DIR`.

## Proof owed before dispatch

- Done: checksums and archive layout captured 2026-12-10 on m4 (evidence file above); one file of each downloaded and
  hashed (match), not executed.
- `release/v0.5.16` cut from `main` and pushed in lib-foundation.
- Done (rust-lang/rustup at tag 1.29.3, read via gh api, m4, 2026-12-10): `src/cli/setup_mode.rs` defines `-y/--yes`
  (:38), `--default-toolchain` ("Use 'none' to not install any toolchains at all", :45-47), `--profile` (:50) and
  `--no-modify-path` (:66); `src/cli/rustup_mode.rs:651` `set auto-self-update <mode>` with `SelfUpdateMode`
  `enable|disable|check-only` (`src/cli/self_update.rs:467-472`).

## Rules

- Bash 3.2 compatible; `set -u` safe; all expansions quoted; `_run_command` for curl as promtool does; no `eval`; bats
  non-final `[[ ]]` end with `|| false`; shellcheck clean; LF.

## What NOT to Do

- Do NOT pipe a download into a shell; do NOT use `cargo install`; do NOT call `sudo` or `command sudo`.
- Do NOT edit shell rc or profile files; do NOT install a Rust toolchain; do NOT touch the promtool functions.
- Do NOT run the real installers or reach the network in tests.
- Do NOT update `memory-bank/`; do NOT git add, commit or push; do NOT create a PR; do NOT skip hooks.
- Do NOT modify files outside the Files table.

## Definition of Done

- [ ] Changes 1-4 and tests 1-10; `system.bats` green under bash 5 and 3.2; shellcheck clean.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `feat(system): pinned, checksum-verified _install_rustup and _install_cargo_deny`.)

## Acceptance

```yaml
must:
  - id: M1
    text: _install_rustup installs rustup 1.29.3 from a checksum-verified rustup-init with fixed flags, no toolchain, no profile edits, self-update disabled, and is a no-op when current
  - id: M2
    text: _install_cargo_deny installs cargo-deny 0.22.3 from a checksum-verified prebuilt archive atomically, and is a no-op when current
  - id: M3
    text: unsupported platforms, missing pins, failed downloads, checksum mismatches and installer failures return 1 with nothing run or left behind
must_not:
  - id: N1
    text: a download whose checksum does not match is run or installed
    red_on_prefix: no functions before this change (tests 1-10 fail); mutants M-a (skip the comparison in _install_rustup) red on 4, M-b (same in _install_cargo_deny) red on 9
  - id: N2
    text: the installer changes shell profiles, installs a toolchain, or keeps self-updating
    red_on_prefix: mutants M-c (drop --no-modify-path) red on 2, M-d (drop --default-toolchain none) red on 2, M-e (skip auto-self-update disable) red on 2
  - id: N3
    text: a current install is downloaded again, or work directories are left behind
    red_on_prefix: mutants M-f (no version skip in _install_rustup) red on 2, M-g (no version skip in _install_cargo_deny) red on 7, M-h (no work-dir removal on mismatch) red on 4
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: by Claude - env -i bats scripts/tests/lib/system.bats under bash 5 and /bin/bash 3.2, shellcheck; pre-fix red; mutants M-a..M-h applied (count==1) and each red on its named test
    intent: "Tests show that setting up Rust on any of your machines downloads exactly the pinned versions, refuses anything whose fingerprint does not match, never edits your shell settings or auto-updates itself, and does nothing when the right version is already there."
  - id: E2
    kind: live
    proves: [M1, M2]
    command: by the operator on m4 after k3d-manager subtree-pulls lib-foundation - run _install_rustup then _install_cargo_deny; Claude records rustup --version, cargo deny --version, and that ~/.zshrc is unchanged
    intent: "You run one setup step on your Mac and afterwards Rust's installer and the license-and-advisory checker are present at the pinned versions, with your shell settings untouched."
interface:
  - lib-foundation scripts/lib/system.sh _install_rustup, _install_cargo_deny, _rustup_pinned_sha256, _cargo_deny_pinned_sha256
```
