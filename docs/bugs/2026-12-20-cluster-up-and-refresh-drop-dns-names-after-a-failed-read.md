# `cluster-up` and `cluster-refresh` can drop DNS names after a failed read of CoreDNS

**Status:** OPEN
**Priority:** P3 (proposed; needs a read that fails and a write right after it that works; no case seen)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Defensive error-handling hygiene; requires a failed read immediately followed by a successful write, never observed."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-20
**Found by:** Neon, review of `docs/bugs/2026-12-20-hub-dns-repair-after-a-failed-read-and-unchecked-place-names.md`
**Prior art:** that document (same fault in `scripts/lib/hub_host_ip.sh`)

`bin/cluster-refresh:249`, `bin/cluster-up:360` and `bin/cluster-up:1459` read `NodeHosts` with `|| true` and then write it back with the `host.k3d.internal` line. When the read fails and the write
works, every other name is gone.

**Possible fix:** use `_hub_ensure_host_k3d_internal` of `scripts/lib/hub_host_ip.sh` (after its fix) in all three places, or check the read's exit code there.
