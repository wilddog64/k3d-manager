# adversary-checks: listen-ports reports loopback-only listeners as open ports

**Status:** LANDED — adversary-checks `b68007c` (private repo, branch `slice-2`, 2026-12-12); live evidence is kept in the private repo
**Fix commit:** adversary-checks `b68007cb7743c64338ba98b785c24b30c6e1723f`
**Priority:** P2 (proposed; unclassified until triage) — the item cannot pass on a working Mac, and real exposure is buried
**Introduced by:** `docs/plans/adversary-checks-slice-2-host-posture.md` rev 2 (the `listen-ports` row never mentions the bind address)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Neon)
**Waiting on:** live check — since 2026-12-12
**Project:** OOB, `wilddog64/adversary-checks` (private), branch `slice-2`
**Prior art:** not run (grep for `host_posture` and `listen-ports` in docs/bugs and docs/issues: no match)

## What happened

First live run on m4, 2026-12-12, adversary-checks@f8c41ec, macOS 26.5.2. `listen-ports` listed 35 ports. `netstat -an -p
tcp` on the same Mac shows 25 of them bound to loopback only; 10 listen on all interfaces. `_listen`
(`adversary_checks/checks/host_posture.py`) takes the port after the last `.` of the local address and drops the address.
Several loopback ports are ephemeral, so an allowlist cannot settle them.

## Fix options (for triage)

Ignore rows whose local address is loopback (`127.*`, `::1`, `fe80::1%lo0`); report all other rows. Tests: loopback-only
passes, wildcard and specific addresses fail, the same port on both fails, an unparsable address stays `unknown`.
