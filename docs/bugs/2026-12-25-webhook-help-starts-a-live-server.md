# Bug: `bin/k3dm-webhook --help` starts a live server and marks old jobs as lost

**Status:** LANDED — `02683337` (2026-12-29), offline tested on macOS; not on the hub yet
**Priority:** P2 (operator, 2026-12-27; was P3)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — differs from P3: "Running --help mutates live job state before port bind and pushes metrics to live Pushgateway; workaround is avoiding --help."
**Introduced by:** pre-existing (`eeee5c46` has the start code)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Triage:** carry → v1.52.0 — operator, 2026-12-27 ("yes for both")
**Branch:** `k3d-manager-v1.52.0`
**Waiting on:** hub deploy — since 2026-12-29
**Prior art:** exact-slug search of `docs/bugs/` and `docs/issues/`: none; similarity search not available on the m4 (login keychain locked for this session)

## Symptom

Claude ran `bin/k3dm-webhook --help` on the m4 on 2026-12-25 at 16:15 PST to read the usage. The program reads no arguments. It started the server on `127.0.0.1:7443` and did not end.

## Effect

- `_clear_stale_jobs()` ran at the start: 29 old job records of the m4 got the status `lost`. No message was delivered (`delivered: false`, route `none`, in all of them).
- Claude stopped the process; port 7443 is free again.
- On the hub the port is in use, but `_clear_stale_jobs()` runs before the server takes the port (`bin/k3dm-webhook:3630`). By reading the code, not tried: a second start there would mark running jobs of the live webhook as lost.

## Fix idea

Read the arguments first: `--help` prints the usage and ends, an unknown argument ends with code 2. Take the port before `_clear_stale_jobs()`.

## Same mistake in another program, 2026-12-27

`bin/k3dm-vectordb-metrics --help` reads no arguments either (`main()`, line 1414). Claude ran it on the m4 at 19:16 PST to read the usage. It ran for real, and an open tunnel on port 19094 took its numbers to the live Pushgateway of the hub: the group `k3dm-bug-docs` has the time 19:17:22 of this run. Claude stopped it after less than two minutes. The numbers were those of the current release branch; the next normal update replaces them.

The fix is the same: `--help` prints the usage and ends, an unknown argument ends with code 2, and nothing is sent. A test with a stand-in Pushgateway proves that `--help` sends nothing, and that a normal run does.
