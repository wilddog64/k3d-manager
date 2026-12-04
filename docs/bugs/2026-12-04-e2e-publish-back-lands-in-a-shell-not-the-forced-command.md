# m2's e2e results stop reaching the hub: the publish-back SSH lands in a login shell, not the forced command

**Status:** OPEN — captured, not triaged
**Priority:** P1 (proposed; Neon classifies)
**Introduced by:** pre-existing (`_e2e_publish_back_push` never set `IdentitiesOnly`). It became live when the hub's `~/.ssh/authorized_keys` was rewritten on 2026-11-26 07:54 PST with an unrestricted entry for a key that m2's ssh agent holds.
**Should have been caught by:** offline test (the push argv was never asserted to pin its identity)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-04
**Prior art:** `docs/bugs/2026-08-24-e2e-publish-back-source-pin-durability.md` (exact-slug pass 2 by name) — read, different root cause (the `from=` source pin, not the key choice). `make find-similar-docs` not run (no embeddings credential this session).
**Classified:** P0 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — live command execution of test-output payloads in an unrestricted hub shell; Claude proposed P1. Higher stands until the operator decides. Hub line 2 (`4SMep…`) is m2's own login key (m2 agent), line 1 is m4's; removing line 2 would cut the operator's m2-to-hub login. Next scheduled m2 run: Sat 2026-12-05 02:00 PST.
**Detected by:** operator, `E2EVerificationStale` alert email 2026-12-04 (product-catalog / vcluster / api+flows)

## What happened

The alert is correct: no vcluster pass has reached the hub since local-m4's run at 2026-11-30 03:36Z. The scheduled m2
runs **did** pass, but their results never arrived.

Evidence, Claude, read-only over SSH, 2026-12-04 ~13:00Z:
- **Hub Prometheus:** `e2e_last_success_timestamp_seconds` for vcluster is m2 2026-11-21 10:08Z and local-m4
  2026-11-30 03:36Z. Alert rule `scripts/etc/argocd/platform-ops/prometheusrule.yaml:184-185`, threshold 3 days.
- **Hermes claims** `~/.k3dm/hermes/e2e/`: 2026-11-28 pass 87/102 (run `1795860268-19509`); 2026-12-02 pass 99/102
  (run `1796205670-25824`). 2026-11-25 was `runner-unavailable`.
- **Hub publish audit** `~/.k3dm/e2e/publish-audit.log`: the last `outcome=applied` for m2 is 2026-11-21 10:08Z.
  There is no line, not even a reject, for the 11-28 and 12-02 runs.
- **m2** `~/.k3dm/e2e/`: `1795860268-19509.publication_pending.json` and `1796205670-25824.publication_pending.json`
  exist; `e2e_runner_publish_back` retained both after the push failed.
- **Dispatch transcript** `~/.k3dm/e2e/dispatch/m2-20261202T100107Z.log:84-93`: the payload's fields were run as shell
  commands on the hub: `zsh: command not found: phase:`, `… project:`, `… result:`, `… run_id:` and so on, then
  `WARN: [e2e-remote] M4 publication unavailable; retained … for replay`.
- **Network is fine:** m2 is 192.168.39.164, inside `from="192.168.39.0/24"`. From m2, `m5-air.local` resolves to
  192.168.39.176 over IPv4, and port 22 is open.
- **The publisher key matches:** m2 `~/.ssh/e2e-m4-publisher.pub` and the hub's line 4 are both
  `SHA256:WwhGtx7C5KUtkF8b/ACAdOWGxyKZ0/WZPMJko6Brclk`. Line 4 carries
  `command=".../scripts/k3d-manager e2e_result_publish",restrict,…`.
- **The cause:**
  - m2's ssh agent holds `SHA256:4SMepILvRO5w/RRrTPvXXkT73sQLwmyQcvbct56TYBo`.
  - The hub's `authorized_keys` line 2 authorizes that same key with **no options**. The file's mtime is 2026-11-26
    07:54 PST.
  - `_e2e_publish_back_push` (`scripts/plugins/e2e_remote.sh:896`) runs
    `ssh -i "$E2E_PUBLISH_BACK_KEY" -o AddressFamily=inet` plus `BatchMode`, `ConnectTimeout` and `LogLevel=ERROR`
    (`:91-96`), without `IdentitiesOnly=yes`. So ssh offers the agent's key before the `-i` key, the hub accepts it on
    line 2, and the session is an ordinary login shell that reads the payload on stdin as commands.

## Why it matters

- **The verification signal has been blind since 2026-11-28.** Passing scheduled runs don't count, so the alert will
  keep firing whatever m2 does.
- **Security:** a result payload from m2 runs as shell commands as the hub user, outside the forced-command
  validator. The payload includes `failure_details` text taken from test output (redacted, but not shell-quoted). The
  validator in `_e2e_publish_build` was meant to be the only thing that ever reads that payload on the hub.
- **Replay is unsafe until fixed:** `e2e_runner_publish_replay` uses the same push, so it would feed the two pending
  payloads to a shell again.

## Fix options (for triage)

- Add `-o IdentitiesOnly=yes -o IdentityAgent=none` to `_e2e_publish_back_push` (the pattern at
  `bin/hub-cutover:318`, `bin/k3dm-disk-metrics:25`). Add a bats test asserting the argv pins the identity.
  Then replay the two pending results (`make e2e-runner-replay RUNNER=m2` or the equivalent; operator's go).
- Find what wrote the hub's `authorized_keys` on 2026-11-26 (hub cutover or machine setup?). Decide whether line 2 (an
  unrestricted laptop key that m2's agent also holds) should stay.
- Audit the other runner-to-hub SSH paths for the same missing `IdentitiesOnly`.
