# Blind review brief — wcb-capture c8 API-driven routes fix

**Status:** review brief, 2026-12-18
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-18
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Intent approval words:** "(b)" (operator's policy answer that this spec implements; spec reviews start without a separate go)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

Spec (start here): `docs/bugs/2026-12-17-wcb-capture-sitting-2026-12-17-collect-gap-and-c8-reload.md`, section
"Fix spec (rev 1, 2026-12-18, Claude)", and the two sitting sections above it for the failures it must prevent.

Code: `scripts/lib/wcb_capture/c8c9.py` (`_main_c8_impl`, `reload_prompt`, `_wait_reload`, the `finally` cleanup),
`api.py` (`Api._token`, `_read_terms`, `_curl`, `run`), `stage.py`, `collect.py`, `isolation.py` (`scratch_dirs`),
`filters.py`, `scan.py`; tests `scripts/tests/bin/test_wcb_capture_e2e.py` and the other `test_wcb_capture_*.py`;
operator card `docs/howto/web-console-b-captures-card.md`; parent plan `docs/plans/v1.51.0-web-console-b-captures.md`
(section "Required API token permissions", C8).

## Files

| File | Change |
|---|---|
| the bug doc above | read only |
| `scripts/lib/wcb_capture/*.py`, `bin/k3dm-wcb-capture`, `scripts/tests/bin/test_wcb_capture_*.py` | read only |

## Questions

1. **Safety of writes:** the tunnel `PUT` replaces the whole config. Is "GET, refuse if version moved, change only the
   H2 rule, keep H1 and the catch-all last, PUT" enough? Any path (exception, Ctrl-C, second c8 run) that leaves the
   tunnel without H1, or leaves H2 unprotected or present, without saying so? Is cleanup in `finally` right given the
   existing `requests.submit('down')` and `_delete_tokens` ordering?
2. **Version wait:** is "wait for the connector to log exactly the version the PUT returned" sound? What if the
   connector logs a later version first, or restarts and logs the current version once? Is the connector-running
   pre-check (argv holds `--token-file <scratch>/tunnel-token`, registered connection after the last shutdown line)
   reliable?
3. **Secrets and least privilege:** token only on curl stdin; zone id, AUD and API responses never in capture files or
   output. Is Tunnel Write + DNS Write (no Zone Read, no Access writes) enough for every call the spec makes? Is
   reading the AUD from `GET /access/apps/{app}` within the existing read rights?
4. **Acceptance:** is every `must_not` red on the pre-fix code as tested? Do the 12 named tests prove the claims? Any
   missing contract reader or writer (the `terms` readers, `filters.py`/`scan.py` allow-lists, the new `zone` and
   `rootd-line` files, `collect` reading `browser/*`)? Is the Files table complete?
5. **Scope:** is anything in the spec not needed to make c8 work without hand route steps, or missing from it?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
