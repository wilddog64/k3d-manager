# tw-stock-demo v0.0.21 child E — one-command install exports KUBECONFIG to the deployer phases

**Status:** READY — rev 1, 2026-12-10 (Claude); intents approved; dispatch gated on Neon review (tsd-v0021e-spec-neon) being folded
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; fixes child C (`docs/plans/tw-stock-demo-v0.0.21-child-c-demo-host-one-command-install.md`, landed tw-stock-demo@c2ae1236)
**Bug:** `docs/bugs/2026-12-10-tw-stock-demo-install-remote-kubeconfig-not-exported-deploy-fails.md`
**Approval:** operator 2026-12-10: "yes" (to "write child E (the `export` fix plus a test that every kubectl phase receives `KUBECONFIG`) and dispatch it to Luna")
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "E1 and E2 approved" (as worded in rev 1)
**Repo / branch:** `tw-stock-demo`, `v0.0.21` (base `688ddf2`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** low (one word in a wrapper; test harness change)

## Goal

`make demo-host-install` runs `deploy.sh deploy|status|backup-now|backups|restore` over ssh as the deployer. The wrapper
sets `KUBECONFIG` without exporting it, so `deploy.sh`'s kubectl never sees it and every deploy phase fails. Export it,
and make the offline harness fail the way the real host fails when it is missing.

## Context (tw-stock-demo `v0.0.21` @ `688ddf2`)

- `deploy/demo-host/install-remote.sh:36`:
  `base="cd -- $qdir && KUBECONFIG=\"\$HOME/.kube/config\""`. Used by every deployer phase:
  `:75` deploy, `:77` status, `:85` backup-now, `:86` backups, `:92` restore (`remote "$base && bash deploy/demo-host/deploy.sh <verb>"`).
- `KUBECONFIG=…` as its own `&&` list element is a shell assignment, not exported: the child `bash deploy.sh` does not
  inherit it.
- `deploy/demo-host/deploy.sh` calls bare `kubectl` (no `--kubeconfig`); on the host that is k3s's kubectl, which without
  `KUBECONFIG` reads `/etc/rancher/k3s/k3s.yaml` (root-only) and fails.
- Harness (`tests/test_demo_host_install_remote.py`): the stub `ssh` (`:65-85`) runs the command with `/bin/sh -c`; the
  `bash` stand-in (`:96-117`) logs each `bootstrap.sh`/`deploy.sh` call to `BASH_LOG` and `BASH_ENV_LOG` and never
  checks `KUBECONFIG`. `Rig.env()` (`:126-136`) starts from `os.environ.copy()` and pops a fixed list of names that does
  **not** include `KUBECONFIG`, so a `KUBECONFIG` in the caller's environment would mask the bug.

## Proofs (external behaviour)

| # | Claim | Proof |
|---|---|---|
| P1 | Unexported `VAR=…` in an `&&` list does not reach a child process; `export` does | Demo host (Ubuntu 26.04.1, deployer, 2026-12-10, read-only): `cd ~/tw-stock-demo && KUBECONFIG="$HOME/.kube/config" && bash -c "kubectl -n stock-demo get sts stock-demo-pg --no-headers"` → `error loading config file "/etc/rancher/k3s/k3s.yaml": … permission denied`; same with `export KUBECONFIG=…` → `stock-demo-pg   0/1   92m` |
| P2 | The real failure | Operator run 2026-12-10 01:22Z, `make demo-host-install … REF=688ddf2…`: `checkout: PASS`, `install: PASS`, `deploy: FAIL (rc 1)`; the same `deploy.sh deploy` run by hand with `export KUBECONFIG` applied and rolled out |

## Change

### §1 `deploy/demo-host/install-remote.sh:36`

Old:
```bash
base="cd -- $qdir && KUBECONFIG=\"\$HOME/.kube/config\""
```
New:
```bash
base="cd -- $qdir && export KUBECONFIG=\"\$HOME/.kube/config\""
```

Nothing else in `install-remote.sh` changes.

### §2 Harness (`tests/test_demo_host_install_remote.py`)

1. `Rig.env()`: add `"KUBECONFIG"` to the names popped from the copied environment, and after building `env`
   assert `"KUBECONFIG" not in env` unless a caller passes it explicitly.
2. `bash` stand-in, `deploy.sh` branch only: record `os.environ.get('KUBECONFIG')` in the `BASH_ENV_LOG` entry (key
   `kubeconfig`), and exit 25 with `error loading config file "/etc/rancher/k3s/k3s.yaml": permission denied` on
   stderr when `KUBECONFIG` is not exactly `$HOME/.kube/config` (the stub ssh sets `HOME` to `SCRATCH_HOME`). Comment:
   `# stub from real capture: demo host, deployer, 2026-12-10 (P1)`. The `bootstrap.sh` branch is unchanged.

## New tests (`tests/test_demo_host_install_remote.py`)

1. `test_deployer_phases_receive_kubeconfig` — `rig`, `invoke("--skip-install", "--drills", DEMO_HOST_CONFIRM_RESTORE="stockdemo")`;
   rc 0; every `BASH_ENV_LOG` entry whose argv[0] is `deploy/demo-host/deploy.sh` has `kubeconfig == str(x.home / ".kube/config")`,
   and the verbs seen are exactly `deploy, status, backup-now, backups, restore`.
2. `test_deploy_fails_like_host_without_kubeconfig` — positive control for the stand-in: run the stub `ssh` directly with
   `cd -- tw-stock-demo && bash deploy/demo-host/deploy.sh status` (no KUBECONFIG) → rc 25 and the k3s.yaml message;
   with `export KUBECONFIG="$HOME/.kube/config" && …` → rc 0 and `current:` printed.
3. `test_install_remote_exports_kubeconfig_under_bash_32` — test 1's invocation with `bash="/bin/bash"` when
   `/bin/bash --version` is 3.2, else skip with a reason (as `test_bash_32` does).

Existing tests: grep for `BASH_ENV_LOG` / `envlog` readers (`:258` reads `confirm`) — adding a key does not change
them. `test_deploy_requires_exact_current_line`, `test_drills_restore_newest_dump_drill_only`, `test_stops_at_first_failure`
and `test_skip_install_runs_no_sudo` reach the deploy stand-in and go red on pre-fix code with §2 in place (they need
KUBECONFIG); they are expected to pass after §1 unchanged. No assertion in an existing test changes.

Named mutants (each applied with a count==1 replace; the named test must go red):
- M-a: §1 reverted (`export ` removed) → tests 1, 3.
- M-b: `export KUBECONFIG=\"\$HOME/.kube/config\"` → `export KUBECONFIG=\"\$HOME/.kube/other\"` → test 1.
- M-c: stand-in no longer fails on missing KUBECONFIG → test 2.
- M-d: `"KUBECONFIG"` dropped from the `Rig.env()` pop list, run with `KUBECONFIG=/x` in the outer env → test 1 (the assertion in step 1 fires).

## What NOT to do

- Do not change `deploy.sh`, `bootstrap.sh`, any manifest, the Makefile or README.
- Do not add `--kubeconfig` to `deploy.sh` or set KUBECONFIG anywhere else in the wrapper.
- Do not change the install phase (`:69-70`), which runs `bootstrap.sh` under sudo with its own admin kubeconfig.
- Do not change or remove an assertion in an existing test.
- Do not update `memory-bank/`, create a PR, skip hooks (`--no-verify`), or touch files outside ## Files.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/install-remote.sh` | §1, one line |
| `tests/test_demo_host_install_remote.py` | §2 harness + tests 1–3 |
| `CHANGELOG.md` | one line under `## v0.0.21 (unreleased)`: "Fix the one-command install so deploy phases see the deployer kubeconfig." |

## Contract readers

`KUBECONFIG` for the deployer phases (grep, tw-stock-demo `v0.0.21` @ `688ddf2`, `git grep -n KUBECONFIG`):

- **writer** `deploy/demo-host/install-remote.sh:36` — changes (exported).
- readers: every bare `kubectl` in `deploy/demo-host/deploy.sh` (all verbs) — unchanged, now receive it.
- `deploy/demo-host/README.md:26` documents running `deploy.sh` with `KUBECONFIG=~/.kube/config` — unchanged, consistent.
- `bootstrap.sh` uses `ADMIN_KUBECONFIG` with explicit `--kubeconfig` (`:12` and every call) — not a reader.

## Gate (worker runs, Claude reruns outside the sandbox)

```
python3 -m pytest -q tests/
shellcheck -S warning deploy/demo-host/install-remote.sh
bash -n deploy/demo-host/install-remote.sh
make lint        # pyflakes 3.2.0; if absent in the sandbox, say so (Claude reruns)
```

Report the gate output, each named mutant's result, and the changed files. Do not commit.

## Acceptance

```yaml
must:
  - id: M1
    text: every deployer phase the one command runs over ssh (deploy, status, backup-now, backups, restore) gets KUBECONFIG set to the deployer's ~/.kube/config in its environment
must_not:
  - id: N1
    text: a deployer phase runs without KUBECONFIG in its environment, or with a different path
    red_on_prefix: tests 1 and 3 red on 688ddf2 with the §2 harness (KUBECONFIG not exported); mutants M-a, M-b
  - id: N2
    text: the offline harness passes when the deployer phases would fail on the real host
    red_on_prefix: test 2 (stand-in control) and mutants M-c, M-d
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1, N2]
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR python3 -m pytest -q tests/ on m4 (bash 3.2 test runs), shellcheck v0.9.0 image, pyflakes 3.2.0; pre-fix red (688ddf2 + new harness); each named mutant applied (count==1) and its test red
    intent: "Before anything touches the demo host, tests on a laptop show that the one command hands the demo host's deploy steps the login file they need, and that the tests now fail the same way the real host did when that file is missing."
  - id: E2
    kind: live
    by: operator (runs the command, types the sudo password) and Claude (reads the summary and the host, read-only)
    proves: [M1]
    check: after child E lands, make demo-host-install HOST=kgi-vm REF=<v0.0.21 head 40-hex> outside demo hours; summary shows checkout, install, deploy and status PASS with current = REF; this run also serves as child C's E2
    intent: "You run the same one command on your Mac outside demo time and type your sudo password; this time the deploy and status steps pass, and you send Claude the summary."
interface:
  - bash deploy/demo-host/install-remote.sh <ssh-host> <40-hex-ref> [--skip-install] [--drills] (unchanged)
  - tests only: BASH_ENV_LOG entries gain key kubeconfig
```

## Review history

- rev 1 (Claude, 2026-12-10): written from the live failure; low risk, one-line production change. Neon blind review
  (`tsd-v0021e-spec-neon`, brief `docs/plans/review-tw-stock-demo-v0.0.21-child-e-spec.md`) before dispatch.
