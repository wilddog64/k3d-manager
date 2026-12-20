# Blind review brief: failed DNS read and unchecked place names

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews; no separate go was asked for this one)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/` or `docs/reviews/`

## What to review

The spec `docs/bugs/2026-12-20-hub-dns-repair-after-a-failed-read-and-unchecked-place-names.md` against the code it names. Change nothing, contact no cluster and no host.

1. Are the facts right, with line numbers? Does anything else write `NodeHosts`, or read `project-places.list`?
2. Does the change work under `set -e` and bash 3.2, and is an empty value that was read still patched?
3. Is the name pattern right for both present rows, and does it stop every option and every control character?
4. Would each test fail on the present code or on its named break? Which existing tests need a change that the spec does not name?

Answer: READY, READY WITH FIXES or NOT READY, then findings, blocking ones first, each with file:line and a concrete failing case.

## Files

- `docs/bugs/2026-12-20-hub-dns-repair-after-a-failed-read-and-unchecked-place-names.md`
- `scripts/lib/hub_host_ip.sh`
- `scripts/lib/trex_projects.py`
- `scripts/tests/lib/hub_host_ip.bats`
- `scripts/tests/bin/test_trex_projects.py`
