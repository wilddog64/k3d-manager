# Blind review brief — t-rex v0.0.1 child C (lib-foundation Rust tool installers)

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only (spec here); lib-foundation read only at `~/src/gitrepo/personal/lib-foundation`
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "should we handle cargo install via lib-foundation helper function?" then "yes, please" (blind review of the child C spec before intents)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/t-rex-v0.0.1-child-c-lib-foundation-install-rust-tools.md`, checked against lib-foundation
`scripts/lib/system.sh` (`_promtool_pinned_sha256` :874, `_install_promtool` :886-943) and
`scripts/tests/lib/system.bats` (`promtool_fixture` :10-50, promtool tests, bash 3.2 test :1178), and the evidence
`docs/assets/2026-12-10-rustup-cargo-deny-pinned-checksums.txt`.

## Check especially

- Supply chain: is checksum pinning in code enough here; anything that runs before verification; temp-dir handling
  and races; whether rustup-init, once run, fetches anything unpinned (it should install no toolchain).
- The skip-when-current checks: can they be fooled or skip wrongly (version string formats of rustup 1.29.3 and
  cargo-deny 0.22.3).
- Whether each `must_not` is red on its named mutant, and tests 1-10 can fail; bash 3.2 and `set -u`; BSD vs GNU tools.
- Gaps in Files, Contract readers, Proof owed, What NOT to Do; anything Luna cannot do from the spec alone.

## Output

Verdict READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with file:line evidence.

## Files

Read only: the spec, the evidence file, lib-foundation `scripts/lib/system.sh`, `scripts/tests/lib/system.bats`.
