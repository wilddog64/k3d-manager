# Scheduled Hermes cannot read the tunnel's health: `lsof` is not in its path

**Status:** LIVE-VERIFIED — `82da7647`; live check passed 2026-12-15 01:19Z, hub at deploy/hub `cc6f1f7a`. Earlier: LANDED 82da7647 (2026-12-14); offline checks done, one capture on the hub owed after its next update
**Fix commit:** `82da7647`
**Live evidence:** 2026-12-15 · run cap-20261215T011946Z · env hub-m5-deploy-cc6f1f7a · scenario scheduled-path-capture-six-sources-ok · commit 82da7647 · proves E2
**Live evidence notes:** Claude, 2026-12-15 01:19Z, hub at deploy/hub `cc6f1f7a`: one manual capture with the scheduled Hermes' PATH (from its LaunchAgent) read all six original sources ok, tunnel_launchd included (capture cap-20261215T011946Z; labels only).
**Priority:** P2
**Introduced by:** e04a6aac
**Should have been caught by:** spec
**Introducing change reviewed:** yes (both)
**Branch:** `k3d-manager-v1.50.0`
**Intent approved:** operator, 2026-12-14
**Intent approval words:** "approved both", to: the tunnel reading works with the path scheduled Hermes has (no hub touched), and one more capture after the next hub update
**Prior art:** `docs/bugs/2026-12-06-component-inventory-cloudflared-running-reads-upgraded-binary.md` (by grep) — read, different root cause; that code already calls `/usr/sbin/lsof`

## Symptom

Live check of the incident evidence capture on the hub, 2026-12-14 04:52 PST, run with the path the Hermes LaunchAgent uses: source `tunnel_ready` is `unavailable`, the other five are `ok`. The capture of 2026-12-13, made from a terminal, has it `ok`. The tunnel was
healthy: `/ready` answered 200 with 4 connections, 10 of 10 times.

## Cause (proven on the hub, 2026-12-14, commit `2fc359c6`)

`scripts/lib/host_status/probes.py:86` runs `lsof` by name. macOS keeps it in `/usr/sbin`. `com.k3d-manager.hermes.plist` sets `PATH` to `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin`, so the call ends with "not found", and `_connector` answers `(None, None, None)`.

| Path | `_connector()` |
|---|---|
| the Hermes LaunchAgent's | `(None, None, None)` |
| the same plus `/usr/sbin` | `('ready', 200, 4)` |

So every capture that Hermes starts by itself lacks the tunnel's health, the reading that matters most when the public site is down. Only Hermes' capture and a hand-run `bin/k3dm-host-status` use this code; from a terminal it works.

## Change

`scripts/lib/host_status/probes.py`: the command becomes `/usr/sbin/lsof`, in the allowlist in `_run` and in `_connector`, from one constant. No change to a LaunchAgent, so nothing has to be installed again.

## Files

| File | Change |
|---|---|
| `scripts/lib/host_status/probes.py` | above |
| `scripts/tests/bin/test_host_status.py` | the expected command, one new test |

The changelog line is added by Claude after landing, because paper-cut A holds that file. Do not edit it.

## Tests

1 `test_connector_works_with_the_hermes_agent_path`: reads `PATH` from `scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl`; every command `_run` allows is either an absolute path or a tool macOS keeps in one of those folders (`launchctl` in `/bin`). Red with `lsof` by name.

## What NOT to do

- No change to the other sources, the capture format or any LaunchAgent template. No search through several folders.

## Acceptance

```yaml
must:
  - id: HL-1
    text: Hermes reads the tunnel's health with the path its LaunchAgent sets.
must_not:
  - id: HL-N1
    text: The reading depends on a folder that is missing from that path.
evidence:
  - id: HL-E1
    proves: [HL-1, HL-N1]
    kind: offline
    intent: Show that the tunnel reading finds its tool with exactly the path the scheduled Hermes has. No hub is touched.
    command: python3 -m pytest -q scripts/tests/bin/test_host_status.py
  - id: HL-E2
    proves: [HL-1]
    kind: live
    intent: After the next hub update, one manual capture with the scheduled Hermes' path shows all six readings as working. We look only at the labels.
    command: by Claude on the hub, bin/k3dm-hermes incident-capture with the LaunchAgent's PATH
interface:
  - host_status.probes._connector
```
