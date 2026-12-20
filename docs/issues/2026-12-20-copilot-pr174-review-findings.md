# Copilot review of PR #174 (v1.51.0): five findings and one remark

**Date:** 2026-12-20
**Status:** Closed; one follow-up bug captured
**Checked by:** Claude

| Finding | Place | Judgement |
|---|---|---|
| A repair of the hub's name for the Mac that fails still returns success | `scripts/lib/hub_host_ip.sh:40` | Correct, but as specified in v1.50.0 ("Failures warn and return 0") and pinned by a test. Not changed in this PR; captured as `docs/bugs/2026-12-20-hub-host-name-repair-failure-does-not-stop-the-hostinger-refresh.md` with a possible fix. |
| The test snapshot misses a rewrite with the same size and second | `scripts/tests/test_helpers.bash:28` | Valid. Fixed in `fbd1d2fa`: content hash, full mode, time in nanoseconds. Test red on the old code. |
| Overview only, no comment: a path can lead to files outside the checkout | not named | Found by reading every new place that opens a file by a name from data: `bin/k3dm-agent-page` took the source path from `facts.json` without a check and could print a matched part. Fixed in `fbd1d2fa`; tests for `..`, an absolute path and a link, red on the old code. |
| A failed read of `NodeHosts` counts as empty, so the next patch can drop other names (later review) | `scripts/lib/hub_host_ip.sh` | Valid. Fixed in `f47915d9`: a failed read warns and changes nothing. Test red on the old code. |
| A place name starting with `-` would be read as an ssh option (later review) | `scripts/lib/trex_projects.py` | Valid. Fixed in `f47915d9`: a name that is not a plain host name makes the list invalid. Tests red on the old code. |
| A failed TLS handshake leaks a socket (later review) | `scripts/lib/wcb_capture/c8probe.py` | Not confirmed. Measured on m4 with Python 3.13.6: 50 connections with a wrong certificate and 50 without TLS left 0 sockets open; `wrap_socket` closes on a handshake error. No change. |

**Lesson:** read the overview text too. A finding there has no thread, so "all threads resolved" does not cover it.
