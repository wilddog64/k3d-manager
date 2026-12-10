# tw-stock-demo v0.0.21 child E — one-command install exports KUBECONFIG to the deployer phases

**Status:** LIVE-VERIFIED — tw-stock-demo@3a7c7233 (offline_tested 2026-12-10: docs/assets/2026-12-10-tsd-v0021e-verify.txt; live E2 2026-12-10: docs/assets/2026-12-10-tsd-v0021e-live-e2.txt); rev 2, Neon round 1 folded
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
  `bash` stand-in (`:95-114`) logs each `bootstrap.sh`/`deploy.sh` call to `BASH_LOG` and `BASH_ENV_LOG` and never
  checks `KUBECONFIG`. `Rig.env()` (`:125-135`) starts from `os.environ.copy()` and pops a fixed list of names that does
  **not** include `KUBECONFIG`, so a `KUBECONFIG` in the caller's environment would mask the bug. `Rig.env()` also sets the local `HOME` and the
  remote `SCRATCH_HOME` to the same directory, and the stub `ssh` (`:79`) copies the caller's whole environment, so a
  locally expanded `$HOME` or a local export would pass too. `Rig` does not create `home/tw-stock-demo` (the checkout
  phase clones it).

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

1. `Rig`: add a distinct local home `self.local_home = self.root / "local-home"` (created; assert `!= self.home`).
   `Rig.env()` sets `HOME` to `self.local_home` (remote `SCRATCH_HOME` stays `self.home`), adds `"KUBECONFIG"` to the
   names popped from the copied environment, and asserts `"KUBECONFIG" not in env` unless a caller passes it in `extra`.
2. Stub `ssh` (`:79`): pop `KUBECONFIG` from the environment it builds for the remote command, so only what the command
   string itself exports reaches the remote side.
3. `bash` stand-in, `deploy.sh` branch only, in this order: (a) write the `BASH_LOG` and `BASH_ENV_LOG` entries, with
   `BASH_ENV_LOG` gaining key `kubeconfig` = `os.environ.get('KUBECONFIG')`; (b) if `KUBECONFIG` is not exactly
   `$HOME/.kube/config` (the remote `HOME`, i.e. `SCRATCH_HOME`), print to stderr the verbatim P1 capture
   `error: error loading config file "/etc/rancher/k3s/k3s.yaml": open /etc/rancher/k3s/k3s.yaml: permission denied`
   and exit 25; (c) only then the existing `DEPLOY_FAIL` and verb handling. Comment:
   `# stub from real capture: demo host, deployer, 2026-12-10 (P1)`. The `bootstrap.sh` branch is unchanged.

## New tests (`tests/test_demo_host_install_remote.py`)

1. `test_deployer_phases_receive_kubeconfig(tmp_path, monkeypatch)` — `monkeypatch.setenv("KUBECONFIG", "/x")` first and
   assert `"KUBECONFIG" not in x.env()` (ambient leak guard); then `invoke("--skip-install", "--drills",
   DEMO_HOST_CONFIRM_RESTORE="stockdemo")`; rc 0; every `BASH_ENV_LOG` entry whose argv[0] is `deploy/demo-host/deploy.sh`
   has `kubeconfig == str(x.home / ".kube/config")` (the remote home, not `x.local_home`), and the verbs seen are exactly
   `deploy, status, backup-now, backups, restore`.
2. `test_deploy_fails_like_host_without_kubeconfig` — stand-in control. `x.checkout().mkdir()`, copy
   `deploy/demo-host/deploy.sh` placeholder into it, then run the stub `ssh` directly (`input=""`, `x.env()`) with:
   - `cd -- tw-stock-demo && bash deploy/demo-host/deploy.sh status` (unset) → rc 25 and the P1 message on stderr;
   - `cd -- tw-stock-demo && KUBECONFIG="$HOME/.kube/config" && bash deploy/demo-host/deploy.sh status` (unexported) → rc 25 and the message;
   - `cd -- tw-stock-demo && export KUBECONFIG="$HOME/.kube/other" && bash …` (wrong path) → rc 25 and the message;
   - unset command again, but the stub `ssh` itself started with `KUBECONFIG=<x.home>/.kube/config` in its environment
     (a caller-side export) → rc 25 and the message (the stub must not forward it);
   - `cd -- tw-stock-demo && export KUBECONFIG="$HOME/.kube/config" && bash … status` → rc 0 and `current:` printed.
3. `test_install_remote_exports_kubeconfig_under_bash_32` — test 1's invocation with `bash="/bin/bash"` when
   `/bin/bash --version` is 3.2, else skip with a reason (as `test_bash_32` does).

Existing tests (Neon round 1 count, Claude rechecks at verify): with §2 on `688ddf2` (pre-fix), the 11 tests that reach
a `deploy.sh` call go red — `test_rejects_bad_values_before_ssh`, `test_checkout_pins_exact_ref`,
`test_checkout_refuses_dirty_foreign_symlink_nested`, `test_install_phase_rechecks_tree_behaviourally`,
`test_no_password_path`, `test_stops_at_first_failure`, `test_skip_install_runs_no_sudo`,
`test_deploy_requires_exact_current_line`, `test_drills_restore_newest_dump_drill_only`, `test_public_probe`,
`test_bash_32`; 4 stay green (`test_checkout_refuses_unknown_ref`, `test_no_host_identifiers`, `test_make_target`,
`test_install_remote_shellcheck`). After §1 all 15 pass with no assertion changed. The `BASH_ENV_LOG` reader at `:258`
(`confirm`) is unaffected by the new key.

Named mutants (each applied with a count==1 replace; the named test must go red):
- M-a: §1 reverted (`export ` removed) → tests 1, 3.
- M-b: `export KUBECONFIG=\"\$HOME/.kube/config\"` → `export KUBECONFIG=\"\$HOME/.kube/other\"` → test 1.
- M-c: stand-in checks only that `KUBECONFIG` is non-empty (not the exact path) → test 2 (wrong-path case).
- M-d: `"KUBECONFIG"` dropped from the `Rig.env()` pop list → test 1 (leak guard, fires under `env -i` via monkeypatch).
- M-e: `\$HOME` → `$HOME` on `install-remote.sh:36` (local expansion) → test 1.
- M-f: stub `ssh` stops popping `KUBECONFIG` → test 2 (caller-side export case).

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
python3 -m pytest -q -rs tests/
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
    command: by Claude - env -i HOME PATH(BSD+Homebrew) TMPDIR python3 -m pytest -q -rs tests/ on m4 (bash 3.2 test runs), shellcheck v0.9.0 image, pyflakes 3.2.0; pre-fix red (688ddf2 + new harness); each named mutant applied (count==1) and its test red
    intent: "Before anything touches the demo host, tests on a laptop show that the one command hands the demo host's deploy steps the login file they need, and that the tests now fail the same way the real host did when that file is missing."
  - id: E2
    kind: live
    by: operator (runs the command, types the sudo password) and Claude (reads the summary and the host, read-only)
    proves: [M1]
    check: after child E lands, make demo-host-install HOST=kgi-vm REF=<v0.0.21 head 40-hex> outside demo hours, default DEMO_HOST_DIR (the host's checkout is ~/tw-stock-demo, used by the 2026-12-10 run; child C's E2 text naming another dir is stale); summary shows checkout, install, deploy and status PASS with current = REF; this run also serves as child C's E2. It live-proves deploy and status; backup-now, backups and restore are covered by E1 and by child C's E3 (--drills)
    intent: "You run the same one command on your Mac outside demo time and type your sudo password; this time the deploy and status steps pass, and you send Claude the summary."
interface:
  - bash deploy/demo-host/install-remote.sh <ssh-host> <40-hex-ref> [--skip-install] [--drills] (unchanged)
  - tests only: BASH_ENV_LOG entries gain key kubeconfig
```

## Review history

- rev 2 (Claude, 2026-12-10): Neon round 1 READY WITH FIXES (2 blocking, 3 should-fix, 2 nit), all folded after
  Claude checked the harness: HOME == SCRATCH_HOME and stub ssh copies the caller env (`:79`) — confirmed; `Rig` never
  creates `home/tw-stock-demo` — confirmed; line ranges `:95`, `:125` — confirmed. Added M-e/M-f, test 2 cases,
  existing-test list, stand-in order, verbatim P1 message, `-rs`, E2 dir and drill coverage. Intents unchanged.
- rev 1 (Claude, 2026-12-10): written from the live failure; low risk, one-line production change. Neon blind review
  (`tsd-v0021e-spec-neon`, brief `docs/plans/review-tw-stock-demo-v0.0.21-child-e-spec.md`) before dispatch.
