# tw-stock-demo v0.0.21 child O — deploy-key tool says what it did; no stray terminal warning

**Status:** LIVE-VERIFIED — tw-stock-demo@6f2d1150 (2026-12-17); OE2 PASS: operator setup run from a terminal on m4 printed the six step lines, `setup: PASS` with the next command, key 173515135, no pseudo-terminal warning (evidence ~/.local/share/k3d-manager/evidence/2026-12-17-child-o-oe2-live.txt)
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-child-m-private-repo-deploy-key.md` (enabling work found in child M's live run)
**Approval:** operator, 2026-12-16: "we need to fix these confusing" (after the first live setup run)
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (OE1 and OE2 as written below, sent in chat verbatim)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** low (messages and one ssh flag; key handling unchanged)

## Goal

The operator can tell from the output alone whether setup, rotate or recover worked, what to run next, and on which
machine; and no misleading terminal warning appears.

## Facts (2026-12-16, Claude)

| # | Fact | Evidence |
|---|---|---|
| F1 | The live setup run (operator, m4, 2026-12-16 ~19:25 PST, tw-stock-demo@9f9f576a) printed only `Pseudo-terminal will not be allocated because stdin is not a terminal.` and nothing else; it had succeeded (Claude read the VM afterwards: config written, fetch works, push refused read-only) | operator screenshot; read-only ssh to the VM |
| F2 | The warning comes from `ssh -G` (print config, never connects) when stdin is not a terminal and stderr is one: OpenSSH with no remote command assumes an interactive login. Reproduced under a pseudo-terminal on the VM (OpenSSH_10.2p1 Ubuntu-2ubuntu3.8) between markers around `ssh -G -F ~/.ssh/tw_stock_deploy.ssh_config github-tw-stock`, and on m4 (OpenSSH_10.2p1, macOS) with `ssh -G -F /dev/null github.com </dev/null` | Claude, Python `pty.fork`, 2026-12-16 |
| F3 | `ssh -G -T …` prints no warning; its output equals the plain `-G` output except `requesttty false`; still exactly one `identityfile` | same probe, VM and m4 |
| F4 | `deploy-key.sh` calls `ssh -G` on the VM at `:76` (setup/alias config check) and `:141` (rotate new-key check); the local `remote()` ssh (`:15`) does not warn (probed under a pty) | read at 9f9f576a; pty probe |
| F5 | On success, `setup` prints nothing (`finish_setup` `:52-86` sends every result to `/dev/null`); `rotate` prints its final three lines (`:216`) **and**, uncaptured, the new public key line from the keygen step (`:114-120`, `printf` at `:119`; the same body is read again at `:121-125`); `recover` prints nothing but orphan lines | read at 9f9f576a |
| F6 | `install-remote.sh:50` hint says `HOST=<ssh-host>` literally; the remote checkout script gets `ref url dir` (`:45`, `:47`); the test asserts that text (`tests/test_demo_host_install_remote.py:407`) | read at 9f9f576a |
| F7 | The README "Deploy key" section (`deploy/demo-host/README.md:3-5`) says setup comes before the first install, but not where to run the commands, the full order, or what success looks like; the operator ran install before setup and asked where to run them | chat, 2026-12-16 |

## Change

1. **`deploy/demo-host/deploy-key.sh`:**
   - Add `-T` to both `ssh -G` calls (`:76`, `:141`). Nothing else about them changes.
   - Each action prints progress lines to **stdout**, one per step, and a last line `<action>: PASS`:
     - setup: `GitHub host key pinned: ok`, `VM key is GitHub deploy key <id> (read-only): ok`,
       `deploy-key ssh config written: ok`, `checkout uses the deploy key: ok` (or `checkout not present yet: skipped`),
       `fetch with the deploy key: ok`, `push refused (read-only): ok`, then
       `setup: PASS — next: make demo-host-install HOST=<host> REF=<40-hex> [ARGS=...]` with `<host>` the validated
       argument.
     - rotate: a line per numbered step of child M section 1 (`rotate` 1-8), then the existing three lines, then
       `rotate: PASS`.
     - recover: which case it found (`state: stopped before swap` / `stopped after swap` / `clean`), what it did, then
       setup's lines and `recover: PASS`.
   - Any failure ends with one stderr line `<action>: FAIL — <the existing reason>` and the existing exit code.
   - Lines never contain key material, a key body, or a fingerprint other than the rotate summary's existing one. The
     keygen step's remote script stops printing the public key line (`:119`): its output is discarded or the line
     removed; `new_pub` is still read at `:121-125` as today.
   - Usage errors (`:5`, `:7`, exit 2, `usage:` text asserted at `tests/test_deploy_key.py:293`) stay exactly as they
     are, with no FAIL line. Every other failure, local or inside a remote script, ends with the local
     `<action>: FAIL — <reason>` line (the remote script's own message stays above it).
2. **`deploy/demo-host/install-remote.sh`:** pass the validated `<ssh-host>` as a 4th argument to the checkout
   remote script (`:45`, `:47`, quoted as the others); the hint becomes
   `missing deploy-key setup: run make demo-host-deploy-key HOST=<that host> ACTION=setup on this Mac first`. Still
   one checkout ssh call (4 in total).
3. **`deploy/demo-host/README.md` "Deploy key":** run every command on the operator's Mac, from the tw-stock-demo
   checkout, where `gh` is signed in with admin on the repo and the VM's ssh alias exists; order: setup → (optional,
   once) rotate → `make demo-host-install`; what PASS looks like. No machine names.
4. **`CHANGELOG.md`:** one line.

## What NOT to do

- Do not change key handling, the proofs, the order of rotate's steps, or any exit code.
- Do not hide stderr of `ssh -G` (`2>/dev/null`): real errors must still show. `-T` only.
- Do not print key bodies, private key content, or tokens; do not write machine names in files.
- Do not add an ssh call to `install-remote.sh`.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/deploy-key.sh` | Change 1 |
| `deploy/demo-host/install-remote.sh` | Change 2 |
| `deploy/demo-host/README.md` | Change 3 |
| `CHANGELOG.md` | Change 4 |
| `tests/test_deploy_key.py` | tests 1-4 |
| `tests/test_demo_host_install_remote.py` | test 5; the hint assertion at `:407` updated to the new text; any assertion on the checkout remote args updated for the 4th arg |

## Contract readers

- Hint text: written `install-remote.sh:50`; read `tests/test_demo_host_install_remote.py:407`.
- Checkout remote script args: written `install-remote.sh:45`; read `:47`; tests that inspect `x.calls()[…]["command"]` in `tests/test_demo_host_install_remote.py` (e.g. `:409`).
- deploy-key stdout: new; read by the operator and by tests 1-3 only. No script parses it.

## Tests (each by this name)

1. `test_setup_prints_each_step_and_pass` — fake GitHub/VM rig (child M): stdout has the six setup lines in order and ends `setup: PASS — next: make demo-host-install HOST=<host>`; neither the private key body nor the VM `.pub` body appears in stdout/stderr.
2. `test_rotate_and_recover_print_pass` — rotate happy path ends `rotate: PASS`; each recover case names its state and ends `recover: PASS`; no private key body and no `.pub` body (old or new) in stdout/stderr. Red on pre-fix (rotate prints the new `.pub` line, F5).
3. `test_failure_prints_action_fail_line` — setup with a wrong meta fingerprint: last stderr line starts `setup: FAIL — `, exit code unchanged (non-zero).
4. `test_no_pseudo_terminal_warning` — run setup and rotate under a pseudo-terminal (`pty.fork`; the child's fd 0 redirected to `/dev/null`, fds 1-2 on the pty, because the Rig's `gh` stub reads stdin to EOF, `tests/test_deploy_key.py:20`) with the rig's real `ssh -G`: the output never contains `Pseudo-terminal will not be allocated`. Red on pre-fix. Positive control in the same test: `ssh -G -F /dev/null github.com </dev/null` under the same pty **does** print it (skip with a reason if the local ssh does not, so the test can't pass vacuously).
5. `test_install_remote_hint_names_the_host` — default URL, no deploy-key config: stderr contains `HOST=<the rig's host> ACTION=setup on this Mac first`, not `<ssh-host>`; still one checkout ssh call.

## Acceptance

```yaml
must:
  - id: O1
    text: Each deploy-key action ends with one clear PASS or FAIL line, PASS for setup naming the next command with the real host.
  - id: O2
    text: No "Pseudo-terminal will not be allocated" warning appears when run from a terminal.
must_not:
  - id: ON1
    text: The deploy-key tool prints the stray pseudo-terminal warning.   # test 4 red on pre-fix; mutant: drop -T at :76
  - id: ON2
    text: Output contains key material.   # tests 1-2 (2 red on pre-fix); mutant: print the VM .pub body in a progress line
  - id: ON3
    text: The install hint shows a placeholder instead of the host.   # test 5 red on pre-fix
evidence:
  - id: OE1
    kind: offline
    proves: [O1, O2, ON1, ON2, ON3]
    command: by Claude on m4 - tests/test_deploy_key.py and tests/test_demo_host_install_remote.py (and tests/test_demo_host.py), shellcheck, pre-fix red, the named mutants
    intent: "On my Mac, Claude shows the deploy-key tool now says what each step did and ends with PASS or FAIL, never prints a key, never shows the terminal warning, and the install hint names your real host."
  - id: OE2
    kind: live
    proves: [O1, O2]
    command: operator runs make demo-host-deploy-key HOST=<demo VM alias> ACTION=setup (idempotent) from a terminal on m4; screenshot
    intent: "You run setup once more (it changes nothing the second time): the output lists each step with ok, ends with 'setup: PASS' and the next command, and shows no terminal warning."
interface:
  - make demo-host-deploy-key HOST=<ssh-host> ACTION=setup|rotate|recover (stdout progress lines, final PASS/FAIL line)
  - install-remote.sh missing-setup hint text
```
