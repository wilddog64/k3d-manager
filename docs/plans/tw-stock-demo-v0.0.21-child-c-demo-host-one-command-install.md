# tw-stock-demo v0.0.21 child C — demo host one-command install from the operator's Mac

**Status:** DRAFT — rev 1, 2026-12-09 (Claude); for Fable + Neon blind review, then intents
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on child A (bootstrap, landed `99795c9`) and child B (undo, landed `fdf63aa`, CI fixes `3e06a0b`, `4794e81`)
**Approval:** operator 2026-12-09: "I wonder how can we automate this?"; "this is an out of band project (also potential business contract). we can't do ideas.md. that will be too slow"; "can you have fable/neon review, and send me intents for approval"
**Repo / branch:** `tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (drives a root install on a customer-facing host; the wrapper itself never holds root)

## Goal

Today the install is five hand steps over ssh (clone, check the commit, `sudo … install`, `sudo … check`, then Claude's
deploy and drills). One command on the operator's Mac does all of it, in order, stopping at the first failure, and
prints one summary. The operator's only manual acts are the sudo password and the Grafana admin password, both typed
into their own terminal through `ssh -t`, never through a file, argument, log or Claude.

## Scope and limits (stated)

- Wraps child A's `bootstrap.sh install|check` and child B's `deploy.sh deploy|status|backup-now|backups|restore`
  unchanged. `bootstrap.sh` and `deploy.sh` are not modified.
- The rollback drill (child B E2) is not automated: it needs two deployed refs; a fresh host has one.
- The public exposure probe is optional (`PUBLIC_ADDR` given at run time); without it the summary says `SKIP`, never
  `PASS`.
- First-boot rebuild (cloud-init / VM template) is out: later, with the off-host backup child after the contract.

## Context (as landed on `v0.0.21` @ `4794e81`)

- `bootstrap.sh install` requires root via sudo from a non-root user without passwordless sudo
  (`deploy/demo-host/bootstrap.sh:68,78`), prompts for the Grafana admin password at a hidden prompt (README), writes
  the deployer kubeconfig to `~/.kube/config` of `SUDO_USER`. `check` requires sudo (`:316`) and prints PASS/FAIL.
- `deploy.sh` (no sudo, `KUBECONFIG=~/.kube/config`) verbs: `deploy|rollback|status|backup-now|backups|restore <dump>
  [--to …]` (`deploy/demo-host/deploy.sh:16`). `backups` prints `du -h` lines for kept dumps, newest first
  (`app/pg-backup.yaml:57`); dump names match `^stockdemo-[0-9]{8}T[0-9]{6}Z\.dump$` (`deploy.sh:120`). `restore`
  without `--to` drills into `stockdemo_restore_check` and removes it.
- Host identifiers (IP, user, domain, tailnet name) never enter the repo; `kgi-vm` is the operator's ssh alias.

## Proofs (external behaviour, before dispatch)

| # | Question | Answer and source |
|---|---|---|
| P1 | Does `ssh -t host "cmd"` give `sudo` a terminal for its password prompt and `read -s`? | Owed (Claude, m4 → kgi-vm, read-only: `ssh -t kgi-vm 'tty; test -t 0 && echo tty0'` before dispatch). Without `-t`, `sudo` fails "a terminal is required"; this is why the install phase uses `-t`. |
| P2 | Does a fresh sudo prompt appear once per remote command run under one `ssh -t` (install then check in the same command)? | sudo's default `timestamp_type=tty` caches per tty for 5 min (sudoers(5)); owed: confirm on kgi-vm's Ubuntu sudo version with `sudo -V` (version only, no secrets). |
| P3 | Can GitHub serve `git fetch origin <40-hex>` for a public repo? | Not relied on: the remote step fetches all refs then checks `git cat-file -e <sha>^{commit}`. |

## Change

New file `deploy/demo-host/install-remote.sh` (runs on the operator's Mac; `set -euo pipefail`; bash 3.2 compatible
because macOS `/bin/bash` may run it) and a `Makefile` target.

### 1. Interface

```
bash deploy/demo-host/install-remote.sh <ssh-host> <40-hex-ref> [--skip-install] [--drills]
make demo-host-install HOST=<ssh-host> REF=<40-hex-ref> [ARGS="--drills"]
env: PUBLIC_ADDR (optional, public probe target), DEMO_HOST_REPO_URL (default https://github.com/wilddog64/tw-stock-demo.git; tests only), DEMO_HOST_DIR (remote checkout dir, default tw-stock-demo under the remote HOME)
```

Argument checks, before any ssh: `<ssh-host>` matches `^[A-Za-z0-9][A-Za-z0-9._-]*$` (an alias; no `@`, no leading
`-`, no spaces); `<ref>` matches `^[0-9a-f]{40}$`; `PUBLIC_ADDR`, if set, matches `^[A-Za-z0-9.:-]+$`; unknown flags
exit 2 with usage. `DEMO_HOST_DIR` matches `^[A-Za-z0-9._/-]+$` and is not absolute-root (`/`) or containing `..`.

### 2. Phases (stop at the first failure; each prints `== phase N: <name>`)

1. **checkout** (`ssh <host> bash -s -- <ref> <url> <dir>`, script on stdin, no tty, no sudo): clone if the dir is
   absent; else refuse if `git remote get-url origin` differs from `<url>` or `git status --porcelain` is non-empty;
   `git fetch --tags origin`; `git cat-file -e <ref>^{commit}`; `git checkout --detach <ref>`; print and compare
   `git rev-parse HEAD` to `<ref>` (refuse on mismatch).
2. **install** (skipped with `--skip-install`): `ssh -t <host> "cd <dir> && test \"\$(git rev-parse HEAD)\" = <ref> &&
   sudo bash deploy/demo-host/bootstrap.sh install && sudo bash deploy/demo-host/bootstrap.sh check"`. The HEAD
   re-check closes the gap between phase 1 and the root step. `<ref>` and `<dir>` are already validated, so the
   command string holds no unvalidated text.
3. **deploy** (no tty, no sudo): `ssh <host> "cd <dir> && KUBECONFIG=\$HOME/.kube/config bash
   deploy/demo-host/deploy.sh deploy && KUBECONFIG=\$HOME/.kube/config bash deploy/demo-host/deploy.sh status"`; the
   wrapper then requires `current: <ref>` in the status output.
4. **drills** (only with `--drills`; no sudo): `deploy.sh backup-now`; `deploy.sh backups`; the wrapper takes the first
   name matching the dump regex from that output (refuse if none); `deploy.sh restore <name>` (drill target only; the
   wrapper never passes `--to` and never sets `DEMO_HOST_CONFIRM_RESTORE`).
5. **public probe** (only if `PUBLIC_ADDR` is set; from the Mac): `nc -z -w 3` to TCP 22 80 443 3000 5432 6443 10250
   30300 on `PUBLIC_ADDR`; any connect is FAIL.

### 3. Summary

Last lines: one row per phase, `PASS | FAIL | SKIP`, and the ref. Exit 0 only if no row is FAIL; a skipped public probe
prints `SKIP (PUBLIC_ADDR not set)`.

### 4. Makefile and README

`Makefile`: `demo-host-install:` runs `bash deploy/demo-host/install-remote.sh "$(HOST)" "$(REF)" $(ARGS)`; fails with
usage if `HOST` or `REF` is empty. README: a "One command" section above the manual steps (operator runs it; what it
prompts for; Claude may run `--skip-install --drills` itself since it needs no sudo).

## What NOT to do

- No passwordless sudo, no stored or piped sudo password, no `sudo -S`, no `NOPASSWD` drop-in, no `SUDO_ASKPASS`.
- Never pass `--to stockdemo` or set `DEMO_HOST_CONFIRM_RESTORE`; the wrapper only drills.
- No hub link: no ArgoCD registration, no hub kubeconfig, no k3sup.
- No persistent agent or service on the VM; no file written on the VM outside the checkout dir.
- No host identifiers in the repo (tests use `fakehost` and local paths); no `StrictHostKeyChecking=no`.
- Do not modify `bootstrap.sh`, `deploy.sh`, any manifest, `.github/workflows/ci.yml` or existing tests.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/install-remote.sh` | new (§1–3) |
| `Makefile` | new `demo-host-install` target (§4) |
| `deploy/demo-host/README.md` | new "One command" section (§4) |
| `tests/test_demo_host_install_remote.py` | new (tests below) |
| `CHANGELOG.md` | v0.0.21 line |

Nothing else changes; `tests/test_demo_host.py` and every existing test stay green unchanged.

## Contract readers

| Contract | Readers (grep, 2026-12-09, `v0.0.21` @ `4794e81`) | Writers | Change |
|---|---|---|---|
| `bootstrap.sh install|check` CLI | README.md:5,8; child A/B specs | `bootstrap.sh:314-317` | none (new reader: install-remote.sh) |
| `deploy.sh` verbs and `status` output `current: <ref>` | README.md:7,13-15; tests/test_demo_host.py | `deploy.sh:16,86-89` | none (new reader) |
| `backups` output line format (`du -h` path) | README.md:13 | `app/pg-backup.yaml:57` | none (new reader: dump-name parse) |

## New tests (`tests/test_demo_host_install_remote.py`)

Harness: a stub `ssh` on `PATH` records argv (one JSON line per call, `-t` included) and runs the remote command
locally with `HOME` set to a scratch dir (`bash -s` scripts read from stdin). The remote `PATH` puts first a stub `sudo`
(records argv, runs the rest unprivileged) and a stub `bash` that records calls to `deploy/demo-host/bootstrap.sh` and
`deploy/demo-host/deploy.sh` and prints canned output, passing every other call to the real bash; so the scratch
checkout stays clean (the dirty-tree check stays meaningful). Canned output follows the landed formats cited above:
`status` prints `current: <ref>` lines as `deploy.sh:88`; `backups` prints two `du -h` dump lines newest first as
`pg-backup.yaml:57`. Origin is a local bare repo (`DEMO_HOST_REPO_URL`) holding two commits. Each fixture first
asserts its target (scratch HOME, bare repo path, stubs first on `PATH`) before running.

1. `test_rejects_bad_host_and_ref_before_ssh` — `user@h`, `-oProxyCommand=x`, `h h`, short ref, uppercase ref,
   `PUBLIC_ADDR='a;b'`, `DEMO_HOST_DIR=../x` → exit 2, ssh stub never called. Control: valid args call ssh. Mutant:
   drop the ref regex.
2. `test_checkout_pins_exact_ref` — fresh dir: cloned, HEAD equals ref (older of the two commits, not the branch tip).
   Mutant: `git checkout <branch>` instead of the ref.
3. `test_checkout_refuses_dirty_or_foreign_origin` — dirty tree → FAIL, no later phase runs; origin URL differs → FAIL.
   Control: clean existing checkout proceeds. Mutant: drop the porcelain check.
4. `test_checkout_refuses_unknown_ref` — 40-hex not in the repo → FAIL before install. Mutant: drop `cat-file -e`.
5. `test_install_uses_tty_and_rechecks_head` — the install ssh call has `-t`, its command contains the HEAD equality
   test before `sudo`, and `sudo` argv are exactly `bash deploy/demo-host/bootstrap.sh install` then `… check`. Mutant:
   drop `-t`; drop the HEAD re-check.
6. `test_no_password_path` — no ssh/sudo argv or env contains `-S`, `-A`, `ASKPASS`, `NOPASSWD`, `password`; the
   script source has no `sudo -S`/`SUDO_ASKPASS`/`StrictHostKeyChecking=no`. Control: the scan finds a planted `sudo
   -S` in a copy. Mutant: add `sudo -S`.
7. `test_install_failure_stops_before_deploy` — sudo stub exits 1 on `install` → summary install FAIL, deploy never
   called, exit non-zero. Mutant: `|| true` after install.
8. `test_skip_install_runs_no_sudo` — `--skip-install` → zero sudo calls, zero `-t`; deploy still runs. Mutant:
   ignore the flag.
9. `test_deploy_requires_current_ref` — status prints another ref → deploy FAIL. Control: matching ref PASS. Mutant:
   skip the `current:` check.
10. `test_drills_restore_newest_dump_drill_only` — `--drills`: restore called with the first matching name from
    backups output, with no `--to` and no `DEMO_HOST_CONFIRM_RESTORE` in env; no dump name → FAIL. Without
    `--drills` no backup-now call. Mutant: pick the last name; append `--to stockdemo`.
11. `test_public_probe_skip_and_fail` — unset → `SKIP (PUBLIC_ADDR not set)`, exit 0; a local listener on one probed
    port (stub `nc` returning 0 for it) → FAIL, exit non-zero. Mutant: report PASS when unset.
12. `test_runs_under_bash_32` — when `/bin/bash` is 3.2 (macOS), run test 2's scenario under it. Skip elsewhere with a
    reason. Mutant: n/a (portability guard).
13. `test_no_host_identifiers` — the new script, README section and tests contain no IPv4 literal other than
    127.0.0.1, no tailnet `.ts.net` name, no `kgi-vm` outside README prose. Control: planted IPv4 detected.
14. `test_make_target_requires_host_and_ref` — `make demo-host-install` without HOST → non-zero with usage, script not
    run. Control: with both → script argv correct (script stubbed via `PATH`).

## Acceptance

```yaml
must:
  - id: M1
    text: one command on the operator's Mac checks out exactly the given commit on the demo host, runs the install and check under sudo in the operator's own terminal, deploys as the deployer, confirms the deployed ref, and prints one PASS/FAIL/SKIP summary
  - id: M2
    text: with --drills it takes a backup now and runs a restore drill of the newest dump into the scratch database; with PUBLIC_ADDR it probes the public address and fails on any open port
  - id: M3
    text: with --skip-install it runs without sudo or a terminal, so Claude can run deploy, drills and probes itself
must_not:
  - id: N1
    text: any root step runs on a commit other than the given one, from a dirty or foreign checkout, or from an unknown ref
    red_on_prefix: invariant (no wrapper on 4794e81); tests 2, 3, 4, 5 with named mutants
  - id: N2
    text: a sudo or Grafana password passes through an argument, environment variable, file, pipe or log, or any sudo bypass (-S, askpass, NOPASSWD) is used
    red_on_prefix: invariant; test 6 with planted control
  - id: N3
    text: the wrapper restores the live database, sets the restore confirmation, or continues past a failed phase
    red_on_prefix: invariant; tests 7, 10 with named mutants
  - id: N4
    text: an unvalidated host, ref, address or directory reaches an ssh command line, or a host identifier enters the repo
    red_on_prefix: invariant; tests 1, 13
  - id: N5
    text: a skipped public probe is reported as PASS
    red_on_prefix: invariant; test 11
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR REQUIRE_SHELLCHECK=1 pytest tests/ + shellcheck 0.9.0 (CI's version, pinned image) on install-remote.sh + bash 3.2 run; each named mutant applied (proven by count) and its test red
    intent: "Before it touches the demo host, tests on a laptop show the one command checks out exactly the commit you name and refuses a modified or unknown checkout, asks for passwords only in your own terminal and never stores or passes them, stops at the first failed step, only ever rehearses a restore and never touches the real database, and never reports a skipped safety check as passed."
  - id: E2
    kind: live
    by: operator (runs the command on their Mac, types the sudo and Grafana admin passwords) and Claude (reads the summary)
    proves: [M1, N1]
    check: make demo-host-install HOST=kgi-vm REF=<v0.0.21 head 40-hex> on the installed host (child A install already done); summary shows checkout, install (re-run; child B datastore copy taken), deploy PASS with current = REF; operator pastes the summary to Claude
    intent: "You run one command on your Mac and type your passwords when asked; it updates the demo host to the exact tested version, re-runs the install and its checks, deploys, and prints a short pass/fail list you send to Claude."
  - id: E3
    kind: live
    by: claude (from m4, no sudo)
    proves: [M2, M3, N5]
    check: PUBLIC_ADDR=<public name, given at run time, not recorded> bash deploy/demo-host/install-remote.sh kgi-vm <REF> --skip-install --drills; summary deploy PASS, drills PASS (restore drill all MATCH), public probe PASS; then once without PUBLIC_ADDR showing SKIP
    intent: "Claude runs the same command without any password: it redeploys, takes a backup, rehearses a restore into a practice copy, and checks from the internet that nothing on the VM answers; run once more without the internet check, the summary says SKIP, not PASS."
interface:
  - bash deploy/demo-host/install-remote.sh <ssh-host> <40-hex-ref> [--skip-install] [--drills]
  - make demo-host-install HOST=<ssh-host> REF=<40-hex-ref> [ARGS="--skip-install --drills"]
  - env PUBLIC_ADDR (optional), DEMO_HOST_DIR (optional), DEMO_HOST_REPO_URL (tests)
```

## Open decisions (operator)

None blocking. E2 re-runs the install on the already-installed host (child B's datastore copy makes that safe); if you
prefer E2 to be the first install itself, say so and the manual child A steps are skipped tonight.
