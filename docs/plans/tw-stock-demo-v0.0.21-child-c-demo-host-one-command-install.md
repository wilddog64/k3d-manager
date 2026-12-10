# tw-stock-demo v0.0.21 child C — demo host one-command install from the operator's Mac

**Status:** LANDED — tw-stock-demo@c2ae1236 (offline_tested 2026-12-10: 15/15 new tests incl. bash 3.2, 113 suite, 21/21 mutants, red on pre-fix; verify: docs/assets/2026-12-10-tsd-v0021c-verify.txt); live E2 (operator) and E3 (Claude) wait on child D (Postgres AppArmor fix); rev 2, 2026-12-09 (Claude); Fable (READY WITH FIXES, 6 blocking) and Neon (NEEDS REWORK, 5 blocking) round 1 folded in; proofs P1–P5 captured; intents approved
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; builds on child A (bootstrap, landed `99795c9`) and child B (undo, landed `fdf63aa`, CI fixes `3e06a0b`, `4794e81`)
**Approval:** operator 2026-12-09: "I wonder how can we automate this?"; "this is an out of band project (also potential business contract). we can't do ideas.md. that will be too slow"; "can you have fable/neon review, and send me intents for approval"
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "approved" (E1–E3 as worded in rev 2, including Claude's live E3 run on the demo host)
**Repo / branch:** `tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (drives a root install on a customer-facing host; the wrapper itself never holds root)

## Goal

Today the install is several hand steps over ssh (clone, check the commit, `sudo … install`, `sudo … check`, then
Claude's deploy and drills). One command on the operator's Mac does them in order, stops at the first failure, and
prints one summary. The operator's only manual acts are typing the sudo password (and, on a first install only, the
Grafana admin password) into their own terminal through `ssh -t`.

## Scope and limits (stated)

- Wraps child A's `bootstrap.sh install|check` and child B's `deploy.sh deploy|status|backup-now|backups|restore`
  unchanged. `bootstrap.sh`, `deploy.sh` and every manifest are not modified.
- The rollback drill (child B E2) is not automated: it needs two deployed refs.
- **Accepted limit:** root runs scripts from a directory the operator's user can write. The wrapper proves the tree is
  the named commit and clean immediately before `sudo`; it cannot stop the same user changing files in the instant
  between that check and `sudo` reading them. Anyone able to do that already holds the operator's shell on the VM.
- **Brief outage:** a re-run install stops and starts k3s for child B's datastore copy (`bootstrap.sh:49-58,174-177`)
  and rotates out the oldest of the three kept copies; `deploy` restarts Grafana (`deploy.sh:56`). Not for use during a
  live demo.
- First-boot rebuild (cloud-init / VM template) is out: later, with the off-host backup child after the contract.

## Context (as landed on `v0.0.21` @ `4794e81`; line numbers checked by both reviewers)

- `bootstrap.sh install` requires root via sudo from a non-root user without passwordless sudo (`:68,78`); prompts
  for the Grafana admin password only when Secret `grafana-admin` is absent (`:130-135`); writes the deployer
  kubeconfig to `SUDO_USER`'s `~/.kube/config`. `check` requires sudo (`:316`) and prints PASS/FAIL lines.
- `deploy.sh` (no sudo, `KUBECONFIG=~/.kube/config`): verbs at `:16`; `status` prints `current: <ref>` (`:88`) plus
  history lines that also carry refs; `restore` dump names must match `^stockdemo-[0-9]{8}T[0-9]{6}Z\.dump$` (`:120`);
  without `--to` it drills into `stockdemo_restore_check`.
- `backups` prints `kubectl logs` of the newest backup Job: `du -h` lines `<size>\t/backups/stockdemo-….dump`, newest
  first (`app/pg-backup.yaml:57`), and may include other log lines.
- `tests/test_demo_host.py:927-938` scans every file under `deploy/demo-host/` for host identifiers (covers the new
  script and README); `:940-946` shellchecks only `bootstrap.sh` and `deploy.sh`.
- Live state 2026-12-09: operator's first install used `~/src/gitrepo/bunsiness/tw-stock-demo` (HTTPS origin, HEAD
  `4794e81`, clean); `bootstrap.sh check` all PASS.

## Proofs (external behaviour, before dispatch)

| # | Question | Answer and source (Claude, 2026-12-09) |
|---|---|---|
| P1 | Does `ssh -t host cmd` give the remote command a terminal? | Yes. m4 → kgi-vm (OpenSSH 10.2p1 client): with `-t` from an interactive shell (`-tt` used only to force it in the non-interactive probe), remote `tty` succeeds and `test -t 0` is true; without `-t`, `tty` fails. The wrapper uses `-t` and refuses to start the install phase if its own stdin is not a terminal. |
| P2 | sudo on kgi-vm? | **sudo-rs 0.2.13** (Ubuntu 26.04.1 default; classic `sudo.ws` installed as an alternative). Non-root `sudo -k -n true` → rc 1, "interactive authentication is required" (flags accepted; child A's preflight works). The operator's live install + check ran under it and passed. Whether `check` re-prompts after `install` depends on sudo-rs's cache window; the wrapper does not depend on it (a second prompt is acceptable and stated in the README). |
| P3 | Fetching by SHA from GitHub | Not relied on: the remote step runs `git fetch --prune origin` then `git cat-file -e <ref>^{commit}`. |
| P4 | macOS `nc` exit codes | m4, macOS 26.5.2, `/usr/bin/nc -z -G 3 -w 3`: open → 0; refused → 1; filtered (10.255.255.1) → 1 after 3 s; **unresolvable → 1** ("getaddrinfo: nodename nor servname provided"). So a non-zero exit alone cannot tell closed from a typo: hence the resolve step and the control connect in §2.5. The wrapper calls `/usr/bin/nc` by absolute path (Homebrew GNU netcat 0.7.1 precedes it on `PATH` and differs). The test stub replays these codes. |
| P5 | Existing checkout on the host | `~/src/gitrepo/bunsiness/tw-stock-demo`, origin `https://github.com/wilddog64/tw-stock-demo.git`; E2 passes it as `DEMO_HOST_DIR`. |

## Change

New file `deploy/demo-host/install-remote.sh` (runs on the operator's Mac; `set -euo pipefail`, `set +x`; bash 3.2
compatible: no `mapfile`, no `${v,,}`, no associative arrays, regexes held in variables, no empty-array expansion under
`set -u`), a `Makefile` target and a README section.

### 1. Interface and validation (all before any ssh)

```
bash deploy/demo-host/install-remote.sh <ssh-host> <40-hex-ref> [--skip-install] [--drills]
make demo-host-install HOST=<ssh-host> REF=<40-hex-ref> [ARGS="--skip-install --drills"]
env: PUBLIC_ADDR (optional public probe target), PROBE_CONTROL_ADDR (required with PUBLIC_ADDR: a tailnet address of the host, the positive control),
     DEMO_HOST_DIR (remote checkout, relative to the remote HOME, default tw-stock-demo),
     DEMO_HOST_REPO_URL (default https://github.com/wilddog64/tw-stock-demo.git)
```

| Value | Rule |
|---|---|
| `<ssh-host>` | `^[A-Za-z0-9][A-Za-z0-9._-]*$` (alias; no `@`, no leading `-`); passed as `ssh … -- "$host"` |
| `<ref>` | `^[0-9a-f]{40}$` |
| `DEMO_HOST_DIR` | `^[A-Za-z0-9][A-Za-z0-9._/-]*$`, no `.` or `..` component, no trailing `/`; relative to remote HOME |
| `DEMO_HOST_REPO_URL` | `^https://[A-Za-z0-9][A-Za-z0-9._/:-]*$` or `^/[A-Za-z0-9._/-]+$` (local bare repo, tests) |
| `PUBLIC_ADDR`, `PROBE_CONTROL_ADDR` | `^[A-Za-z0-9][A-Za-z0-9.:-]*$` |
| flags | only `--skip-install`, `--drills`; anything else exit 2 with usage |

Every value placed in a remote command string is additionally POSIX single-quoted by one helper (`'` → `'\''`), even
though validation already excludes metacharacters. Without `--skip-install`, the script exits 2 if its stdin is not a
terminal (seam for tests: `DEMO_HOST_ASSUME_TTY=1`, honoured only for that check). `-tt` is never used.

### 2. Phases (each prints `== phase N: <name>`; every `git` call on the host uses `-c core.hooksPath=/dev/null -c core.fsmonitor=false -c submodule.recurse=false -c protocol.file.allow=always`)

1. **checkout** (`ssh -o ServerAliveInterval=30 -- <host> bash -s -- <ref> <url> <dir>`, script on stdin, no tty, no
   sudo): refuse if `<dir>` or `<dir>/.git` is a symlink; clone `-- <url> <dir>` if absent; else refuse if origin URL
   differs, `git rev-parse --show-toplevel` differs from `pwd -P`, or `git status --porcelain` is non-empty;
   `git fetch --prune origin`; `git cat-file -e <ref>^{commit}`; `git checkout --detach <ref>`; then require HEAD =
   ref and a clean tree again.
2. **install** (skipped with `--skip-install`): one `ssh -t -o ServerAliveInterval=30 -- <host> '<cmd>'` whose command
   is: `cd -- <dir> && [ ! -L . ] && [ "$(git rev-parse --show-toplevel)" = "$(pwd -P)" ] && [ "$(git rev-parse
   HEAD)" = <ref> ] && [ -z "$(git status --porcelain)" ] && sudo bash deploy/demo-host/bootstrap.sh install && sudo
   bash deploy/demo-host/bootstrap.sh check`. Its output goes straight to the operator's terminal: never captured,
   piped, tee'd or logged; the wrapper records only the exit code.
3. **deploy** (no tty, no sudo): `ssh … 'cd -- <dir> && KUBECONFIG="$HOME/.kube/config" bash
   deploy/demo-host/deploy.sh deploy'` streamed to the terminal; then a separate `ssh … '… deploy.sh status'` whose
   output must contain the exact line `current: <ref>` (whole-line match).
4. **drills** (only with `--drills`; no sudo; same `cd --` and `KUBECONFIG` prefix): `deploy.sh backup-now`;
   `deploy.sh backups` captured; the dump name is taken from the first line ending in
   `/backups/stockdemo-<YYYYMMDD>T<HHMMSS>Z.dump` (basename, full-match of the `deploy.sh:120` regex, re-validated);
   none → FAIL; then `env -u DEMO_HOST_CONFIRM_RESTORE … deploy.sh restore <name>` (never `--to`).
5. **public probe** (only if `PUBLIC_ADDR` is set; from the Mac, `/usr/bin/nc` by absolute path): first the control —
   `PUBLIC_ADDR` must resolve (`dscacheutil`/`host` lookup) and `PROBE_CONTROL_ADDR:30300` must connect (proves the Mac
   is online and `nc` works); a failed control is FAIL, never PASS. Then `nc -z -G 3 -w 3` to TCP 22 80 443 3000 5432
   6443 10250 30300 on `PUBLIC_ADDR`; any connect is FAIL; an `nc` exit other than the captured "refused/timeout"
   codes is FAIL.

### 3. Summary

Phases run as `if …; then …; fi` so the summary always prints. One row per phase: `PASS`, `FAIL (rc N)`,
`FAIL (ssh)` (rc 255), `SKIP (<flag or env not set>)` or `NOT RUN (earlier phase failed)`; then the ref. Exit 0 only if
no row is FAIL or NOT RUN.

### 4. Makefile and README

`Makefile`: `demo-host-install` added to `.PHONY`; recipe passes values through the environment
(`HOST="$(HOST)" REF="$(REF)" ARGS="$(ARGS)"` exported by make, the recipe references `"$$HOST" "$$REF" $$ARGS`)
and fails with usage when `HOST` or `REF` is empty. README "One command" section above the manual steps, using
`<ssh-host>`: what it prompts for (sudo, perhaps twice; Grafana password only on a first install), the brief outage,
not during a demo, that repeated installs rotate datastore copies, and that Claude may run `--skip-install --drills`
since it needs no sudo. A drill during market hours can show a row-count difference for rows written after the dump.

## What NOT to do

- No passwordless sudo, no stored or piped sudo password, no `sudo -S`, no `SUDO_ASKPASS`, no `NOPASSWD`, no `sshpass`,
  no `-tt`, no capture of phase 2 output.
- Never pass `--to stockdemo` or set `DEMO_HOST_CONFIRM_RESTORE`; the wrapper only drills.
- No hub link (ArgoCD, hub kubeconfig, k3sup). No persistent agent or service on the VM; nothing written on the VM
  outside the checkout dir.
- No host identifiers in the repo; no `StrictHostKeyChecking=no`.
- Do not modify `bootstrap.sh`, `deploy.sh`, any manifest, `.github/workflows/ci.yml` or existing tests.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/install-remote.sh` | new (§1–3) |
| `Makefile` | `demo-host-install` target and `.PHONY` entry (§4) |
| `deploy/demo-host/README.md` | new "One command" section (§4) |
| `tests/test_demo_host_install_remote.py` | new (tests below) |
| `CHANGELOG.md` | v0.0.21 line |

Nothing else changes; `tests/test_demo_host.py` and every existing test stay green unchanged (its host-identifier
scan at `:927` now also covers the new script and README).

## Contract readers

| Contract | Readers (grep, 2026-12-09, `v0.0.21` @ `4794e81`) | Writers | Change |
|---|---|---|---|
| `bootstrap.sh install|check` CLI, prompts | README.md:5,8,10; child A/B specs | `bootstrap.sh:130-135,314-317` | none (new reader: install-remote.sh) |
| `deploy.sh` verbs, `status` `current:` line | README.md:7,15,17; tests/test_demo_host.py | `deploy.sh:16,86-89` | none (new reader) |
| `backups` output line format | README.md:15 | `app/pg-backup.yaml:57` | none (new reader: dump-name parse) |
| host-identifier scan, shellcheck list | — | `tests/test_demo_host.py:927-938,940-946` | none; new script covered by `:927`, shellchecked by new test 15 |

## New tests (`tests/test_demo_host_install_remote.py`)

Harness: a stub `ssh` (Python, `#!/usr/bin/env python3`) parses options (`-t`, `-o …`, `--`) to find the host,
records argv as one JSON line per call, then **joins every argument after the host with single spaces and runs it
with `/bin/sh -c`** under `HOME`=scratch, stdin passed through — the same re-parse real ssh's remote shell does, so
quoting bugs show. The remote `PATH` puts first a stub `sudo` (records argv, runs the rest unprivileged) and a stub
`bash` (Python) that records calls to `deploy/demo-host/bootstrap.sh` and `deploy/demo-host/deploy.sh` and prints
canned output, exec'ing the real bash by absolute path for anything else; so the scratch checkout stays clean. Canned
output follows the cited formats: `status` per `deploy.sh:88` with a history line carrying another ref; `backups` per
`pg-backup.yaml:57` with a `.dump.partial-x` noise line, then two dump lines newest first. A stub `/usr/bin/nc` cannot
be placed, so the script takes `NC_BIN` (default `/usr/bin/nc`, tests only, same validation as a path) and the stub
replays P4's exit codes. Origin is a local bare repo holding two commits. Each fixture first asserts its target
(scratch HOME, bare repo, stubs first on `PATH`).

1. `test_rejects_bad_values_before_ssh` — host `user@h`, `-oProxyCommand=x`, `h h`; ref short/uppercase; dir `-`,
   `--bare`, `.`, `a/../b`, `/tmp/x`; URL `-u`, `http://x`, `https://a b`, `https://x;id`; `PUBLIC_ADDR=-v`, `a;b`;
   unknown flag → exit 2, ssh never called. Control: valid args call ssh. Mutants (one each): drop the host, ref, dir,
   URL and addr validators.
2. `test_checkout_pins_exact_ref` — fresh dir: HEAD = the older commit (not the tip). Mutant: check out the branch.
3. `test_checkout_refuses_dirty_foreign_symlink_nested` — dirty tree; foreign origin; `<dir>` a symlink; `<dir>` a
   subdirectory of another repo → FAIL, later phases NOT RUN. Control: clean existing checkout proceeds. Mutants: drop
   porcelain; drop the toplevel check.
4. `test_checkout_refuses_unknown_ref` — 40-hex not in the repo → FAIL. Mutant: drop `cat-file -e`.
5. `test_install_phase_rechecks_tree_behaviourally` — after phase 1, the stub ssh (hook between calls) dirties
   `bootstrap.sh` → zero sudo calls, install FAIL; second case moves HEAD → zero sudo calls. Control: untouched tree →
   sudo argv exactly `bash deploy/demo-host/bootstrap.sh install` then `… check`, and that ssh call has `-t`, not
   `-tt`. Mutants: drop the porcelain re-check; drop `-t`.
6. `test_no_password_path` — no ssh/sudo argv or env contains `-S`, `-A`, `ASKPASS`, `NOPASSWD`, `sshpass`,
   `password`, `-tt`; the script source has none of `sudo -S`, `SUDO_ASKPASS`, `sshpass`, `StrictHostKeyChecking=no`,
   and the install-phase ssh call is not inside a pipe or `$(…)` (source scan). Control: a planted `sudo -S` in a copy
   is detected. Mutant: add `| tee` to the install call.
7. `test_stops_at_first_failure` — cases: phase 1 fails; `install` fails; `check` fails; deploy fails with `--drills`
   (no backup-now call); backup-now fails (no restore call); ssh rc 255 → `FAIL (ssh)`. Each: later rows NOT RUN, exit
   non-zero. Mutants: `|| true` after install; ignore rc 255.
8. `test_skip_install_runs_no_sudo` — `--skip-install` with stdin not a tty → zero sudo, zero `-t`, deploy runs.
   Control: without the flag and no tty → exit 2. Mutant: ignore the flag.
9. `test_deploy_requires_exact_current_line` — status with `current: <other>` and a history line holding `<ref>` →
   FAIL. Control: matching line PASS. Mutant: substring match.
10. `test_drills_restore_newest_dump_drill_only` — restore argv exactly `restore <newest>`, env lacks
    `DEMO_HOST_CONFIRM_RESTORE` even when the caller exported `=stockdemo`; the partial line is ignored; no dump name →
    FAIL. Without `--drills`, no backup-now. Mutants: pick the last name; append `--to stockdemo`; drop `env -u`.
11. `test_public_probe` — unset → `SKIP (PUBLIC_ADDR not set)`, exit 0; all 8 ports closed → PASS and the stub saw 8
    calls; one open → FAIL; unresolvable address → FAIL; control address unreachable → FAIL; `PUBLIC_ADDR` without
    `PROBE_CONTROL_ADDR` → exit 2. Mutants: report PASS when unset; skip the control.
12. `test_bash_32` — when `/bin/bash` is 3.2 (macOS), run tests 1, 2, 7 (install-fail case), 10 and 11's PASS case
    under it; skipped elsewhere with a reason (CI is Linux; Claude's verification on m4 runs it).
13. `test_no_host_identifiers` — new script, README section and this test file: no IPv4 literal but `127.0.0.1`, no
    `.ts.net` name, no `kgi-vm`; planted controls are built at run time (not literal in the file).
14. `test_make_target` — stub `bash` first on `PATH`: missing `HOST` → non-zero with usage, script not run; missing
    `REF` likewise; both set plus `ARGS="--drills"` → script argv exactly `deploy/demo-host/install-remote.sh <host>
    <ref> --drills`.
15. `test_install_remote_shellcheck` — `shellcheck -S warning deploy/demo-host/install-remote.sh` clean; skip without
    shellcheck unless `REQUIRE_SHELLCHECK=1` (same contract as `test_demo_host.py:940`).

## Acceptance

```yaml
must:
  - id: M1
    text: one command on the operator's Mac checks out exactly the given commit on the demo host, runs the install and check under sudo in the operator's own terminal, deploys as the deployer, confirms the deployed ref, and prints one summary with a row per step
  - id: M2
    text: with --drills it takes a backup now and runs a restore drill of the newest dump into the scratch database; with PUBLIC_ADDR it checks a control first and fails on any open public port
  - id: M3
    text: with --skip-install it runs without sudo or a terminal, so Claude can run deploy, drills and probes itself
must_not:
  - id: N1
    text: a root step runs on a commit other than the given one, on a modified, foreign, symlinked or nested checkout, or on an unknown ref
    red_on_prefix: invariant (no wrapper on 4794e81); tests 2, 3, 4, 5 with named mutants
  - id: N2
    text: the wrapper passes a password through an argument, environment variable, file, pipe or log, captures the install phase's terminal, or uses any sudo bypass
    red_on_prefix: invariant; test 6 with planted control and mutant
  - id: N3
    text: the wrapper restores the live database, passes the restore confirmation, or continues past a failed step
    red_on_prefix: invariant; tests 7, 10 with named mutants
  - id: N4
    text: an unvalidated host, ref, directory, URL or address reaches an ssh or nc command line, or a host identifier enters the repo
    red_on_prefix: invariant; tests 1, 13 with a mutant per validator
  - id: N5
    text: a skipped or uncontrolled public probe is reported as PASS
    red_on_prefix: invariant; test 11 with named mutants
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR REQUIRE_SHELLCHECK=1 make test-all parts (pytest tests/, make lint) + shellcheck 0.9.0 (CI's version, pinned image) on install-remote.sh + test 12 under /bin/bash 3.2 on m4; each named mutant applied (proven by count) and its test red
    intent: "Before it touches the demo host, tests on a laptop show the one command checks out exactly the commit you name, refuses a modified, unknown or look-alike checkout even if it changes between steps, never stores, passes or records your password and never uses a way around typing it, stops at the first failed step and says which steps did not run, only ever rehearses a restore, and never calls a skipped or unchecked internet test a pass."
  - id: E2
    kind: live
    by: operator (runs the command on their Mac and types the sudo password) and Claude (reads the summary)
    proves: [M1, N1]
    check: DEMO_HOST_DIR=src/gitrepo/bunsiness/tw-stock-demo make demo-host-install HOST=kgi-vm REF=<v0.0.21 head 40-hex> outside demo hours; summary shows checkout, install (re-run; no Grafana prompt since the Secret exists; child B datastore copy taken), check and deploy PASS with current = REF; operator pastes the summary to Claude
    intent: "You run one command on your Mac outside demo time and type your sudo password when asked; it updates the demo host to the exact tested version, re-runs the install and its checks (the dashboard is down for a minute or two while the cluster restarts), deploys, and prints a short pass/fail list you send to Claude."
  - id: E3
    kind: live
    by: claude (from m4, no sudo; operator approves this live run with the intents)
    proves: [M2, M3, N5]
    check: PUBLIC_ADDR=<public name> PROBE_CONTROL_ADDR=<tailnet address> (both given at run time, never recorded) bash deploy/demo-host/install-remote.sh kgi-vm <REF> --skip-install --drills with DEMO_HOST_DIR as E2, outside market hours; summary deploy, drills (restore drill all MATCH) and public probe PASS; then once with --skip-install only and no PUBLIC_ADDR, showing SKIP
    intent: "Claude runs the same command without any password, outside market hours: it redeploys (Grafana restarts briefly), takes a backup, rehearses a restore into a practice copy, and checks from the internet that none of the eight usual service ports on the VM answers, after first proving the check itself can see the VM; run once more without the internet check, the summary says SKIP, not PASS."
interface:
  - bash deploy/demo-host/install-remote.sh <ssh-host> <40-hex-ref> [--skip-install] [--drills]
  - make demo-host-install HOST=<ssh-host> REF=<40-hex-ref> [ARGS="--skip-install --drills"]
  - env PUBLIC_ADDR + PROBE_CONTROL_ADDR (optional pair), DEMO_HOST_DIR, DEMO_HOST_REPO_URL; tests only NC_BIN, DEMO_HOST_ASSUME_TTY
```

## Review history

- Round 1 (rev 1): Fable READY WITH FIXES (blocking: tree re-check, URL validation, leading-hyphen values, ssh stub
  re-parse, probe false PASS, owed proofs); Neon NEEDS REWORK (blocking: URL, dir, tree/symlink/nested/git-config,
  probe false PASS and GNU nc, shellcheck not in CI). All folded into rev 2; Neon's GNU-netcat finding verified on m4.

## Open decisions (operator)

None blocking.
