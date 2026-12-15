# Hub m5: the power watch LaunchAgent runs a script the promoted checkout does not have, so the hub has no power watch

**Status:** VERIFIED — the promoted hub checkout contains the watcher, and it runs on m5 (read by Claude 2026-12-13)
**Priority:** P2 (proposed; Neon classifies) — the hub, the machine of the 2026-12-10 power-loss incident, gets no
unplug, low-battery or iMessage notice; workaround: promote a ref that contains the watcher
**Introduced by:** 2026-12-10 install on m5 from an unpromoted checkout (power watch E3, ~17:40 PST)
**Should have been caught by:** deploy step
**Introducing change reviewed:** no
**Triage:** fix now → v1.50.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.50.0
**Prior art:** not run (embeddings store unreachable: context `k3d-k3d-cluster` missing); exact-slug glob and a grep of
docs/bugs for deploy/hub + LaunchAgent found no match

## What happened

To install and live-test the power watch on m5, the checkout was moved to `k3d-manager-v1.50.0` (17:31:20, at
`b2309b765`), `make install-power-watch PROFILE=stationary` ran, and the agent exited 0 (E3 evidence,
`docs/assets/2026-12-10-v150-power-watch-e3-live.txt:13`). `bin/k3dm-repo-sync` then reset the checkout to
`origin/deploy/hub` (17:35:45 and again 18:24:27; backup refs `refs/k3dm/repo-sync-backup/20261211T013545Z` and
`...T022427Z`), as it is designed to do on the hub root. `deploy/hub` is `994f71a0`, which predates the power watch, so
`bin/k3dm-power-watch` and `bin/k3dm-imessage-notify` no longer exist in that checkout.

Read-only on m5, 2026-12-10 ~18:50 PST:

```
git reflog: 994f71a0f reset: moving to origin/deploy/hub (18:24:27); ccbefdf42 pull (18:24:01);
            994f71a0f reset: moving to origin/deploy/hub (17:35:45); b2309b765 pull (17:31:20)
launchctl print gui/<uid>/com.k3d-manager.power-watch: state = spawn scheduled, runs = 4,
            last exit code = 78: EX_CONFIG
ls bin/k3dm-power-watch bin/k3dm-imessage-notify: No such file or directory (both)
power-watch.log: empty; state file: plugged=yes ... percent=100 (written while the script existed)
```

`launchd` retries every 60 s and fails silently. Nothing reports it: `install-power-watch` checks only that the plist
loaded, and `make machine-check` counts an agent as `ok` when its plist file exists (`bin/k3dm-machine-setup:703`).

## Cause

The power watch is an operator-run, per-laptop agent that `hub-deploy` deliberately does not install
(`bin/k3dm-hub-deploy` exclusion list), but its plist runs a script from the repo checkout. On the hub that checkout
must stay at `deploy/hub`, so the agent works only once `deploy/hub` contains the script. Installing it from a release
branch on the hub produces an agent that breaks at the next reset to `deploy/hub`.

## Fix direction

- Now (operator): `make hub-deploy REF=<v1.50.0 commit>` once its CI is green, which restores the scripts. Or
  `make uninstall-power-watch` on m5 until the release promotes. The LaunchAgent itself can stay; it starts working
  the moment the script reappears.
- Guard (spec [`v1.50.0-hub-offsite-watch-b-dangling-agent-guard.md`](../plans/v1.50.0-hub-offsite-watch-b-dangling-agent-guard.md)):
  `install-power-watch` refuses when the program it would run is missing; `make machine-check` reports any
  `com.k3d-manager.*` LaunchAgent whose program is missing; the hub alerts on it via repo-sync's metrics push.
- Docs: the howto says to install on the hub only after the commit is on `deploy/hub`.

## Update — 2026-12-13 (Claude, read over ssh on m5)

After `make hub-deploy REF=82c92514`: `launchctl list` shows `com.k3d-manager.power-watch` with last exit 0 (it was 78), profile
`stationary`, state file written at 12:46 PST, log empty. Not tested: an unplug on m5.
