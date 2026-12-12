# tunnel.bats bind tests fail in CI: they call `_tunnel_write_plist` without stubbing autossh

**Status:** OPEN — captured; fix spec written
**Priority:** P2 (proposed; release-branch CI red on shard 3, test-only, no runtime effect)
**Introduced by:** `4f6dae0f` (c1, tunnel loopback)
**Should have been caught by:** offline test (Claude's verification ran only on m4 with Homebrew autossh on PATH)
**Introducing change reviewed:** yes (Astra review of the c1 implementation; Claude verify)
**Waiting on:** fix running — since 2026-12-12
**Prior art:** grep `_tunnel_autossh_path` docs/bugs — none above threshold
**Fix spec:** [`v1.50.0-bugfix-tunnel-bats-stub-autossh.md`](../plans/v1.50.0-bugfix-tunnel-bats-stub-autossh.md)

## What happened

CI run 48969084547 on `6770b003` (2026-12-12): `test (3)` failed with `not ok 1 default bind is loopback via vars.sh`,
`2 … without vars.sh`, `3 explicit TUNNEL_BIND_ADDR still wins`, `5 empty TUNNEL_BIND_ADDR falls back to loopback`,
each at `_tunnel_write_forward_agent` (`scripts/plugins/tunnel.sh:125`, `autossh_bin="$(_tunnel_autossh_path)"`).
`_tunnel_autossh_path` is `command -v autossh`; the Ubuntu runner has no autossh, so the substitution fails under
bats' `set -e`. The other tunnel tests stub `_tunnel_autossh_path`; these four call `_tunnel_write_plist` directly
without it, and tests 1-2 re-source `tunnel.sh`, which would replace a stub set earlier.

Reproduced on m4 2026-12-12: `tunnel.bats` with a PATH holding no autossh → exactly those 4 `not ok`; with Homebrew
autossh on PATH → 32/32.
