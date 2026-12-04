# m2's e2e results stop reaching the hub: the publish-back SSH lands in a login shell, not the forced command

**Status:** OPEN — triaged P0 (operator), fix spec rev 1 below; intents await approval
**Priority:** P0 (operator, 2026-12-04: "P0 and P1 all have to fix before v1.48.0 ship")
**Introduced by:** pre-existing (`_e2e_publish_back_push` never set `IdentitiesOnly`). It became live when the hub's `~/.ssh/authorized_keys` was rewritten on 2026-11-26 07:54 PST with an unrestricted entry for a key that m2's ssh agent holds.
**Should have been caught by:** offline test (the push argv was never asserted to pin its identity)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-04 (intent approval)
**Triage:** P0 → v1.48.0 (operator, 2026-12-04)
**Branch:** k3d-manager-v1.48.0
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
  - `_e2e_publish_back_push` (`scripts/plugins/e2e_remote.sh:883`) runs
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

## Fix spec (rev 1)

**Approval:** operator, 2026-12-04 — "go ahead to write a spec to fix"
**Intent approved:** (pending)
**Risk:** medium (an SSH path that carries data into the hub). Neon blind spec review before dispatch.
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.

### Proof of the external behaviour

- **OpenSSH on m2** (`OpenSSH_10.2p1, LibreSSL 3.3.6`), `ssh -G` (prints the resolved config, opens no connection),
  2026-12-04:
  - today's options (`-i ~/.ssh/e2e-m4-publisher -o AddressFamily=inet`) give `identitiesonly no` and no
    `identityagent` line, so the agent at `SSH_AUTH_SOCK` is used and its keys are offered;
  - adding `-o IdentitiesOnly=yes -o IdentityAgent=none` gives `identitiesonly yes`, `identityagent none` and
    `identityfile …/e2e-m4-publisher`.
- **ssh_config(5):** `IdentitiesOnly yes` means ssh "should only use the configured authentication identity … files",
  even if the agent offers more. `IdentityAgent none` disables the agent.
- **m2 runs the hub's code:** the dispatch checks out the hub's SHA in `$HOME/.k3dm/e2e/runner-src`
  (`scripts/plugins/e2e_remote.sh:523-525`). So the fix reaches m2 at the first dispatch after `make hub-deploy`.

### Change

1. **`scripts/plugins/e2e_remote.sh`, `_e2e_publish_back_push`** (line 883): add `-o IdentitiesOnly=yes -o
   IdentityAgent=none` to the `ssh` argv, before `--` and the host. Keep `-i "$E2E_PUBLISH_BACK_KEY"`,
   `-o AddressFamily=inet` and the shared options. Update the comment above it to say why: the hub must only see the
   dedicated forced-command key.
2. **`scripts/tests/plugins/e2e_remote.bats`**, test `publish_back_push uses the dedicated key and streams the file
   over stdin` (line 1040): also assert `-o IdentitiesOnly=yes` and `-o IdentityAgent=none` in the logged argv, and that
   both come before the host argument.
3. **`scripts/tests/plugins/e2e_remote.bats`**, one new test: with `SSH_AUTH_SOCK` set to a dummy path in the test
   env, the logged argv still has `IdentityAgent=none`, so the agent is never consulted whatever the caller's
   environment holds.

### Contract readers

| Reader / writer | file:line | Change |
|---|---|---|
| `_e2e_publish_back_push` (writer: the SSH call) | `scripts/plugins/e2e_remote.sh:877-884` | changed (1) |
| `e2e_runner_publish_back`, `e2e_runner_publish_replay` (callers) | `scripts/plugins/e2e_remote.sh:897,915` | unchanged |
| `_e2e_remote_ssh_opts` (shared hub-to-m2 options) | `scripts/plugins/e2e_remote.sh:91-96` | unchanged. The hub-to-m2 dispatch uses the `m2jump` ssh config entry, and changing it is out of scope |
| hub forced command (reader of the payload) | hub `~/.ssh/authorized_keys` line 4 → `scripts/k3d-manager e2e_result_publish` | unchanged |
| hub `authorized_keys` writer | `bin/k3dm-machine-setup:554-600` (`install_e2e_publish_back`) | unchanged (it writes line 4 only) |
| tests | `scripts/tests/plugins/e2e_remote.bats:1040-1058` | changed (2, 3) |

### Files

| File | Change |
|---|---|
| `scripts/plugins/e2e_remote.sh` | two ssh options in `_e2e_publish_back_push` and its comment |
| `scripts/tests/plugins/e2e_remote.bats` | assert both options and their order; agent-env test |

### What NOT to do

- Do not change `_e2e_remote_ssh_opts`, the forced command, `authorized_keys`, `bin/k3dm-machine-setup` or the payload
  validator.
- Do not add a replay that runs automatically.
- Do not touch the hub's `authorized_keys` line 2. Whether it stays is the operator's decision, tracked separately.
- Do not commit.

### Worker gate

`bats scripts/tests/plugins/e2e_remote.bats` under bash 5 and `/bin/bash` 3.2 (clean `env -i` PATH with
`/usr/sbin:/sbin`); `shellcheck -S warning scripts/plugins/e2e_remote.sh`.

### After landing (operator)

1. `make hub-deploy REF=<release head>`, so m2's next dispatch checks out the fix.
2. **Replay, with the operator's go:** run `e2e_runner_publish_replay` on m2 for the two retained results, which now go
   through the forced command. Then E2.
3. Separately: decide on the hub's `authorized_keys` line 2 (m2's unrestricted login key, written 2026-11-26) and find
   what wrote it.

## Acceptance

```yaml
must:
  - id: M1
    text: The publish-back ssh call offers only the dedicated publisher key - IdentitiesOnly=yes and IdentityAgent=none are on its argv before the host, alongside -i "$E2E_PUBLISH_BACK_KEY" and AddressFamily=inet.
  - id: M2
    text: After deploy and replay, both retained m2 results (1795860268-19509, 1796205670-25824) are applied by the hub's forced command, and e2e_last_success_timestamp_seconds for m2/vcluster moves to 2026-12-02.
must_not:
  - id: N1
    text: The publish-back ssh never consults an ssh agent, so it can never authenticate as a key without the forced command.   # red on pre-fix: the argv has neither option
interface:
  - publish-back stdin payload and the hub forced command unchanged
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    command: Claude runs e2e_remote.bats outside the sandbox under bash 5 and bash 3.2 - all pass; the new assertions are red on pre-fix e2e_remote.sh; mutants each make a named test red - drop IdentitiesOnly=yes, drop IdentityAgent=none, move them after the host; shellcheck clean
    intent: "Proves before deploy that m2 can only ever log in to the hub with the key that is limited to the result validator, so test results are never again run as shell commands."
  - id: E2
    kind: live
    proves: [M2]
    command: After make hub-deploy and the operator's go, Claude runs the replay on m2; the hub publish-audit.log shows outcome=applied for both run ids, the hub has e2e-result ConfigMaps for them, Prometheus shows m2/vcluster last success 2026-12-02, no new zsh 'command not found' lines appear, and E2EVerificationStale resolves
    intent: "Shows on the hub that the two passing m2 runs are now recorded through the validator and the stale alert clears."
```
