# m2's e2e results stop reaching the hub: the publish-back SSH lands in a login shell, not the forced command

**Status:** LIVE-VERIFIED — 2026-12-04 17:25Z: fix a0d3ed27 on deploy/hub 0e256c33; m2 canary rejected by the forced command, both retained runs applied by replay, m2/vcluster last success 2026-12-02, E2EVerificationStale cleared before the 2026-12-05 10:00Z run
**Fix commit:** a0d3ed27
**Priority:** P0 (operator, 2026-12-04: "P0 and P1 all have to fix before v1.48.0 ship")
**Introduced by:** pre-existing (`_e2e_publish_back_push` never set `IdentitiesOnly`). It became live when the hub's `~/.ssh/authorized_keys` was rewritten on 2026-11-26 07:54 PST with an unrestricted entry for a key that m2's ssh agent holds.
**Should have been caught by:** offline test (the push argv was never asserted to pin its identity)
**Introducing change reviewed:** unknown
**Live evidence:** 2026-12-04 · run hub-promote/20261204T171739Z · env hub-m5+m2-runner · scenario m2-canary-rejected-then-replay-applied-2-runs · commit a0d3ed27 · proves E2
**Line 2 hardened:** 2026-12-04 17:45Z, operator go ("Yes") — see Follow-up below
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
  Then replay the two pending results (`make e2e-replay RUNNER=m2`; operator's go).
- Find what wrote the hub's `authorized_keys` on 2026-11-26 (hub cutover or machine setup?). Decide whether line 2 (an
  unrestricted laptop key that m2's agent also holds) should stay.
- Audit the other runner-to-hub SSH paths for the same missing `IdentitiesOnly`.

## Fix spec (rev 3)

**Approval:** operator, 2026-12-04 — "go ahead to write a spec to fix"
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (rev 3 intents as sent 2026-12-04; third Neon round skipped as proposed)
**Risk:** medium (an SSH path that carries data into the hub). Neon blind spec review `e2e-pb-spec-neon` on rev 1:
NEEDS FIXES, with 3 blockers, 1 high, 1 medium and 1 low finding, all taken. Round 2 `e2e-pb-spec-neon-r2` on rev 2:
NEEDS FIXES (2 high, 2 medium, 1 low: test precision and replay safety; it confirmed the ssh options close the hole),
all taken below.
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.

### Proof of the external behaviour

- **OpenSSH on m2** (`OpenSSH_10.2p1, LibreSSL 3.3.6`), `ssh -G` (prints the resolved config, opens no connection),
  2026-12-04:
  - today's options (`-i ~/.ssh/e2e-m4-publisher -o AddressFamily=inet`) give `identitiesonly no` and no
    `identityagent` line, so the agent at `SSH_AUTH_SOCK` is used and its keys are offered;
  - `-F /dev/null -i ~/.ssh/e2e-m4-publisher -o AddressFamily=inet -o IdentitiesOnly=yes -o IdentityAgent=none -o
    BatchMode=yes` gives `identitiesonly yes`, `identityagent none`, **one** `identityfile` line (the publisher key),
    `userknownhostsfile ~/.ssh/known_hosts ~/.ssh/known_hosts2` (`m5-air` has 3 lines there) and `batchmode yes`.
- **ssh_config(5), `IdentitiesOnly`:** ssh uses only the configured identity files, "either the default files, or
  those explicitly configured in the ssh_config files or passed on the ssh(1) command-line". So `IdentityFile` entries
  in `~/.ssh/config` (m2 has 6) still apply unless `-F /dev/null`, and a missing `-i` file falls back to the default
  `~/.ssh/id_*` files (Neon finding 2). Hence `-F /dev/null` and a readable-key guard.
- **A remote command as a second guard:** with `command="..."` in `authorized_keys`, sshd runs the forced command and
  ignores the client's command (`e2e_result_publish` ignores `SSH_ORIGINAL_COMMAND`, `scripts/plugins/e2e_remote.sh:754`).
  An unrestricted key runs the client's command instead of a login shell. Passing `false` means an accidental match
  exits 1 without reading stdin as a script.
- **m2 runs the hub's code only at dispatch:** `e2e_runner_dispatch` checks out the hub's pushed `HEAD` in
  `$HOME/.k3dm/e2e/runner-src` (`scripts/plugins/e2e_remote.sh:459-463,523-526`). `e2e_runner_replay` (`:929-942`)
  does **not**, so a replay after `hub-deploy` would still run the pre-fix push (Neon finding 1).
- **bash 3.2:** `mapfile` does not exist in macOS `/bin/bash` 3.2. `_e2e_publish_back_push` uses it at `:881`
  (also `:103`, `:517`, `:1013`), and 13 tests in `e2e_remote.bats` fail under 3.2 on pre-fix code (Neon finding 3).

### Change

1. **`scripts/plugins/e2e_remote.sh`, `_e2e_publish_back_push`** (`:877-884`):
   - Return 1, without calling `ssh`, unless `E2E_PUBLISH_BACK_KEY` is non-empty, a regular file and readable
     (`-n`, `-f`, `-r`; `-r` alone passes a directory).
   - Replace the `mapfile` at `:881` with a bash-3.2-safe `while IFS= read -r` loop over `_e2e_remote_ssh_opts`.
   - The call becomes `ssh -F /dev/null -i "$E2E_PUBLISH_BACK_KEY" -o AddressFamily=inet -o IdentitiesOnly=yes -o
     IdentityAgent=none "${opts[@]}" -- "$E2E_PUBLISH_BACK_HOST" false < "$file"`. Every option comes before `--`.
   - Update the comment: the hub must only ever see the dedicated forced-command key, and `false` makes any other key
     harmless.
2. **`scripts/plugins/e2e_remote.sh`, `e2e_runner_replay`** (`:929-942`): before running the replay on m2, resolve the
   hub's pushed `HEAD` and check out that SHA in `${E2E_M2_REPO}`, as `e2e_runner_dispatch` does
   (`:455-463,503-505,523-526`). Order, matching dispatch, with every refusal before any SSH: allowlist,
   `_e2e_valid_repo_url "$E2E_M2_REPO_URL"`, pushed `HEAD` (refuse an unpushed one), then reachability. Quote the URL
   and SHA with `printf -v ... '%q'` and escape the inner quotes (`\"${E2E_M2_REPO}\"`) so ShellCheck is clean with no
   new disable. The remote command first refuses if a run is active:
   `[ ! -e "${E2E_M2_LOCK}" ] || { echo "[e2e-remote] runner lock held; refusing replay" >&2; exit 1; }`, then
   clones if needed, `git fetch`, `git checkout --force --detach <sha>`, and prints the SHA before
   `e2e_runner_publish_replay`. A checkout under a running job would change its code mid-run.
3. **`scripts/tests/plugins/e2e_remote.bats`:**
   - `publish_back_push uses the dedicated key…` (`:1040`): use a readable key file in `$BATS_TEST_TMPDIR`, log argv
     one token per line, and assert that `-F /dev/null`, `-i <key>`, `-o AddressFamily=inet`, `-o IdentitiesOnly=yes`
     and `-o IdentityAgent=none` all come before `--`, the host comes right after `--`, and `false` comes after the host.
   - New: with `E2E_PUBLISH_BACK_KEY` empty, pointing at a missing file, at a directory, and at a `chmod 000` file
     (skip that case when running as root), the push returns non-zero and the `ssh` stub is never called.
   - New, real `command ssh -G` (offline, allowed by `scripts/tests/tripwire.sh:87`): run `ssh -G` on the captured
     argv with `SSH_AUTH_SOCK` set to a dummy path. Assert `identitiesonly yes`, `identityagent none` and exactly one
     `identityfile` line, the dummy key. Read the logged argv with a bash-3.2-safe loop (or `read_lines` from
     `scripts/tests/test_helpers.bash`), never `mapfile`. Positive control: the argv without the new options, plus
     `-F "$BATS_TEST_TMPDIR/ssh_config"` (keep `-G` as the first argument for the tripwire), where that scratch config
     has `Host *` with a second readable dummy `IdentityFile`. It gives `identitiesonly no`, no `identityagent none`,
     and **two** `identityfile` lines. The control never reads the real `~/.ssh/config`.
   - `_e2e_remote_ssh_opts` test (`:279-284`): assert it emits none of `IdentitiesOnly`, `IdentityAgent` or `-F`, so
     the hub-to-m2 `m2jump` path keeps its ssh config.
   - New: `e2e_runner_replay` sends the remote command with the lock check, then the fetch and checkout of the hub's
     `HEAD`, before `e2e_runner_publish_replay` (stub `_e2e_remote_ssh` and `git`, as the dispatch tests do); it
     refuses an unpushed `HEAD` and a bad repo URL without calling `_e2e_remote_ssh`.
   - The existing replay tests (`:1102-1111`, `:1113-1120`) stub `git()` the way the dispatch tests do, so they keep
     testing the allowlist and reachability rather than failing on an unpushed worktree `HEAD`.
   - Every new `@test` title contains `publish_back` or `replay`, so the bash 3.2 gate runs it.

### Contract readers

| Reader / writer | file:line | Change |
|---|---|---|
| `_e2e_publish_back_push` (writer: the SSH call) | `scripts/plugins/e2e_remote.sh:877-884` | changed (1) |
| `e2e_runner_publish_back`, `e2e_runner_publish_replay` (callers on m2) | `scripts/plugins/e2e_remote.sh:892-925` | unchanged |
| `e2e_runner_replay` (hub → m2 replay) and `make e2e-replay RUNNER=m2` | `scripts/plugins/e2e_remote.sh:929-942`, `Makefile:2384-2386` | changed (2) / unchanged |
| `e2e_runner_dispatch` (injects `E2E_PUBLISH_BACK_HOST`/`_KEY`, syncs `runner-src`) | `scripts/plugins/e2e_remote.sh:455-463,492-495,503-505,523-528` | unchanged (pattern copied by 2) |
| runner lock `E2E_M2_LOCK` (read by replay's new guard) | `scripts/plugins/e2e_remote.sh:22,180` | unchanged |
| `_e2e_remote_ssh_opts` (shared hub → m2 options) | `scripts/plugins/e2e_remote.sh:91-96` | unchanged; test added |
| hub forced command (only reader of the payload) | hub `~/.ssh/authorized_keys` line 4 → `e2e_result_publish` (`:754`) | unchanged |
| hub `authorized_keys` writers | `bin/k3dm-machine-setup:554-661` (`install_e2e_publish_back`, write at `:639-660`); `scripts/plugins/e2e_remote.sh:801-830` (`e2e_result_publisher_install`) | unchanged |
| tests | `scripts/tests/plugins/e2e_remote.bats:279-284,1033-1120` | changed (3) |

Neon's grep confirms `_e2e_publish_back_push` is the only runner-to-hub SSH call that sends data, and the only SSH
user of `E2E_PUBLISH_BACK_KEY`. For the follow-up audit (not this fix): `bin/k3dm-cni-ipam-metrics:22` and
`bin/k3dm-disk-metrics:25` set `IdentitiesOnly=yes` without `IdentityAgent=none` or `-F /dev/null`;
`scripts/libexec/k3dm-promote-daemon.py:134` has no `IdentityAgent=none`.

## Files

| File | Change |
|---|---|
| `scripts/plugins/e2e_remote.sh` | `_e2e_publish_back_push` (guard, read loop, options, `false`, comment); `e2e_runner_replay` (sync `runner-src`) |
| `scripts/tests/plugins/e2e_remote.bats` | argv order; missing-key; real `ssh -G` with positive control; shared-opts exclusion; replay sync |

## What NOT to do

- Do not change `_e2e_remote_ssh_opts`, the forced command, `authorized_keys`, `bin/k3dm-machine-setup` or the payload
  validator. Do not replace the other `mapfile` calls (`:103`, `:517`, `:1013`).
- Do not add a replay that runs automatically.
- Do not touch the hub's `authorized_keys` line 2. Whether it stays is the operator's decision, tracked separately.
- Do not commit.

## Worker gate

`bats scripts/tests/plugins/e2e_remote.bats` under bash 5 (the whole file), and `bats --filter
'publish_back|replay|SSH options' scripts/tests/plugins/e2e_remote.bats` under `/bin/bash` 3.2. The other 3.2 failures
come from the pre-existing `mapfile` at `:103`, `:517` and `:1013`; list them. Use a clean `env -i` PATH with
`/usr/sbin:/sbin`. Also `shellcheck -S warning scripts/plugins/e2e_remote.sh`.

## After landing (operator)

1. `make hub-deploy REF=<release head>`.
2. With the operator's go, Claude runs E2: the canary from m2, then `make e2e-replay RUNNER=m2` on the hub. Run it before
   **2026-12-05 ~10:00Z**. The stale alert reads the payload's own timestamp (2026-12-02 ~10:01Z), so a later replay
   still records the runs (M2) but the alert waits for the next passing run. The scheduled Saturday run at 02:00 PST
   (10:00Z) also picks up the fix.
3. Separately: decide on the hub's `authorized_keys` line 2 (m2's unrestricted login key, written 2026-11-26) and find
   what wrote it.

## Acceptance

```yaml
must:
  - id: M1
    text: The publish-back ssh call uses -F /dev/null, -i the readable dedicated key, AddressFamily=inet, IdentitiesOnly=yes and IdentityAgent=none, all before --, with the host after -- and the remote command false; ssh -G on that argv resolves exactly one identity file and no agent.
  - id: M2
    text: After deploy and replay, both retained m2 results (1795860268-19509, 1796205670-25824) are applied by the hub's forced command, and e2e_last_success_timestamp_seconds for m2/vcluster moves to 2026-12-02.
  - id: M3
    text: e2e_runner_replay checks out the hub's pushed HEAD in m2's runner-src before replaying, so a replay never runs code older than the hub's.
must_not:
  - id: N1
    text: The publish-back ssh never consults an ssh agent, ssh config file identities or default key files, so it can never authenticate as a key without the forced command.   # red on pre-fix: argv lacks the options; ssh -G shows identitiesonly no
  - id: N2
    text: With a missing or unreadable publisher key, the push never calls ssh.   # red on pre-fix: ssh is called with the missing -i
  - id: N3
    text: If any key other than the forced-command key is ever accepted, the payload is never read by a shell.   # red on pre-fix: no remote command, so stdin goes to a login shell
interface:
  - publish-back stdin payload and the hub forced command unchanged; _e2e_remote_ssh_opts unchanged
evidence:
  - id: E1
    kind: offline
    proves: [M1, M3, N1, N2, N3]
    command: Claude runs e2e_remote.bats outside the sandbox (bash 5 whole file; bash 3.2 filtered as in the worker gate) - all pass; the new tests are red on pre-fix e2e_remote.sh; mutants each make a named test red - drop -F /dev/null, drop IdentitiesOnly=yes, drop IdentityAgent=none, move the options after --, drop the -r key guard, drop the false remote command, add the options to _e2e_remote_ssh_opts, drop the runner-src checkout from e2e_runner_replay; shellcheck clean
    intent: "Proves before deploy that m2 can only ever log in to the hub with the key that is limited to the result validator, and that even a wrong key could not run test results as shell commands."
  - id: E2
    kind: live
    proves: [M2]
    command: After make hub-deploy and the operator's go. On m2 - ssh-add -l (fingerprints only) shows the agent key 4SMep... loaded; ls shows only the two expected publication_pending files and no runner lock; a canary push with the fixed argv and empty stdin prints no zsh 'command not found' and the hub publish-audit.log appends outcome=rejected. On the hub (m5) - make e2e-replay RUNNER=m2 prints the hub HEAD SHA it checked out on m2; publish-audit.log shows outcome=applied for both run ids; the hub has e2e-result ConfigMaps for them; Prometheus shows m2/vcluster last success 2026-12-02; E2EVerificationStale resolves if the replay ran before 2026-12-05 10:00Z, otherwise after the next passing run
    intent: "Shows on the hub that the two passing m2 runs are now recorded through the validator, with m2's agent key loaded and ignored, and the stale alert clears."
```

## Follow-up: source limit on hub `authorized_keys` line 2 (operator approved 2026-12-04)

**Approval:** operator, 2026-12-04 — "Go with your recommendation" (keep line 2, add a source limit). Applying it on
the hub needs the operator's go (live change).

Line 2 is m2's login key (`ssh-ed25519`, `SHA256:4SMepILvRO5w/RRrTPvXXkT73sQLwmyQcvbct56TYBo`,
`cliang@chengkais-MacBook-Air.local`), no options: an unrestricted shell from anywhere the key is held. The P0 fix
stops the publish path offering it; this limits where the key works at all.

**Change:** prefix line 2 with
`from="192.168.39.0/24,100.64.0.0/10,fe80::/10,fd7a:115c:a1e0::/48"` (home LAN IPv4, Tailscale IPv4, IPv6
link-local, Tailscale IPv6). IPv6 is required: a 2026-12-04 hub login came from `fe80::…%en0` (`m5-air.local`
resolves over IPv6 on the LAN), and an IPv4-only limit would refuse it.

**Procedure (Claude, after the operator's go):**
1. Keep an existing m2→m5 session open and confirm break-glass line 5 is present (recovery path).
2. On m2, record the source address sshd sees for each path: LAN by name, LAN by IPv4, Tailscale (`m5-air` MagicDNS).
3. Back up `~/.ssh/authorized_keys` on the hub (`authorized_keys.bak-20261204`), edit line 2 only with an exact
   one-match replacement, keep mode 600, and show a diff of options only (no key text).
4. From m2, new sessions must succeed by name, by IPv4 and over Tailscale; the publisher canary still prints
   `empty payload on stdin` (line 4 unchanged). Any failure: restore the backup from the open session.

**Not in scope (operator decision):** line 1 (`cliang@MacBook-Air`) and line 5 (`operator-ipad-break-glass`) are also
unrestricted. Line 5 must keep working from anywhere if it is the travel break-glass key.

**Applied 2026-12-04 ~17:45Z (Claude, operator go "Yes"):** backup `~/.ssh/authorized_keys.bak-20261204` on the hub;
line 2 now starts `from="192.168.39.0/24,100.64.0.0/10,fe80:*,fd7a:115c:a1e0::/48"`, the other 4 lines unchanged, mode 600.
- `fe80::/10` did **not** work: sshd sees link-local sources with the zone (`fe80::3d:29d:1e65:44a8%en0`) and the CIDR
  entry refused the by-name login (`Permission denied (publickey)`). The text pattern `fe80:*` matches it.
- After: from m2, by name (source `fe80::…%en0`), by IPv4 (`192.168.39.164`) and over Tailscale (`100.103.207.47`
  to `100.107.1.57`) all log in; publisher canary still `empty payload on stdin`, audit `outcome=rejected` 17:43:27Z.
- Negative control: m2's key alone (forwarded agent, `IdentityFile=/dev/null`) from `127.0.0.1` on the hub is refused.
- Line 1 is m4's `id_ed25519` (`SHA256:PT5hg…`; comment is the pre-rename hostname) and is the m4→m5 login; line 5 is the
  iPad break-glass key. Both remain unrestricted (operator decision).
