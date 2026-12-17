# tw-stock-demo v0.0.21 child M — deploy from the private repo with a read-only deploy key

**Status:** LANDED — tw-stock-demo@9f9f576a (auto: land 2026-12-16; verify pending); (intents approved 2026-12-16; rev 4 2026-12-16: Files adds the `core.sshcommand` allow-list entry, found by Luna's first run) — rev 3, 2026-12-16 (Claude); rev 2 folded Fable and Neon (`docs/reviews/2026-12-16-tw-stock-child-l-m-rev1-fable-neon.md`); rev 3 folds Duet's rev 2 review (`docs/reviews/2026-12-16-tw-stock-child-m-rev2-duet.md`, 1 blocker confirmed on m4); intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` (enabling work: no deploy reaches kgi-vm since the repo went private on 2026-12-15)
**Track:** security (zero-trust standing track)
**Scope exception:** operator, 2026-12-16: "yes" to land with `tests/test_demo_host.py` out of scope (frozen run spec was rev 3; rev 4 added the file after dispatch). Allow-list gained `core.sshcommand`, `user.name`, `user.email`, `core.hookspath` (same git-config false-positive class).
**Approval:** operator, 2026-12-16: "readonly deploy key is fine"; key generation location answered by Claude (on the VM, never leaves it), operator generated it; registration "yes"; "so the at leas there a make <target> to execute rotation and registration"
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (all evidence intents as listed in chat, verbatim from this spec)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (changes how the VM fetches code; a mistake blocks deploys, never widens access)

## Goal

`make demo-host-install` works again from the private repo, and one operator-run make target sets up and rotates the VM's
read-only deploy key. No unattended credential with more than read access to this one repo exists anywhere.

## Facts (2026-12-16, Claude, read-only)

| # | Fact | Evidence |
|---|---|---|
| F1 | The repo is private; the VM checkout `~/tw-stock-demo` fetches `https://github.com/wilddog64/tw-stock-demo.git` anonymously, so fetch fails | `git -C ~/tw-stock-demo remote -v` on kgi-vm; `install-remote.sh:24` default URL |
| F2 | `install-remote.sh` accepts only `^https://…` or an absolute local path for the repo URL; an SSH URL is refused with exit 2 | `deploy/demo-host/install-remote.sh:19-20,25` |
| F3 | Key pair on kgi-vm as `mike`: `~/.ssh/tw_stock_deploy` (0600), `.pub` fingerprint `SHA256:w4Dr/kxWNfKbWml4XwI9fDozM40e1Mj/WVCusfBvJZI`; the `.pub` comment spans two lines (line 1 is the full key) | `ls -l`, `ssh-keygen -l` on kgi-vm |
| F4 | Registered as deploy key id `173434264`, `read_only: true`, title `kgi-vm tw-stock-demo deploy (read-only)` | `gh api repos/wilddog64/tw-stock-demo/keys` |
| F5 | With that key: `git ls-remote` of `v0.0.21` returns `960e1d5c…`; `git push --dry-run` is refused with `ERROR: The key you are authenticating with has been marked as read only.` | run on kgi-vm with a temporary known_hosts, removed after |
| F6 | GitHub's ed25519 host key from `gh api meta` has fingerprint `SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU`, equal to GitHub's published value | `ssh-keygen -l` on m4 |
| F7 | VM `~/.ssh` holds only `authorized_keys` and the key pair: no `config`, no `known_hosts` | `ls ~/.ssh` |
| F8 | `install-remote.sh` (v0.0.21 `960e1d5c`): host regex `:17`; URL default `:24`, validation `:26`; `run_checkout` `:43-60` runs one `ssh … bash -s` with the quoted URL; clone `:49`, origin must equal the URL `:51`, fetch `:54`. Its tests live in `tests/test_demo_host_install_remote.py` (`Rig` harness `:22`, 4 ssh calls asserted `:181`, `test_no_host_identifiers` `:346`, `test_make_target` `:354`, shellcheck `:365`); `tests/test_demo_host.py:1000` scans every file under `deploy/demo-host/` for host identifiers | read at the tag, Claude 2026-12-16 |
| F9 | OpenSSH: `IdentityFile` **accumulates over every matching `Host` block, in any order**, and over `-i`; `IdentitiesOnly yes` limits keys to that accumulated list, not to one block. A block placed first in `~/.ssh/config` still gets a later `Host *` IdentityFile added. Only a dedicated file read with `ssh -F` (or `-F /dev/null -i`) yields exactly one key | Duet on OpenSSH 9.6; confirmed by Claude on m4, OpenSSH 10.2p1, `ssh -G` with scratch configs, 2026-12-16 (rev 2's "first match wins" was wrong for IdentityFile) |

## Change

### 1. `deploy/demo-host/deploy-key.sh` (new; runs on m4, acts on the VM over ssh)

`bash deploy/demo-host/deploy-key.sh <ssh-host> setup|rotate|recover`, through `make demo-host-deploy-key HOST=<ssh-host> ACTION=setup|rotate|recover`.

**General rules.** `set -euo pipefail`, `set +x`. `<ssh-host>` must match `install-remote.sh`'s host regex (`:17`) and
the action must be exactly `setup`, `rotate` or `recover`, else usage and exit 2. Every ssh call is
`ssh -a -o BatchMode=yes -- "$host" bash -s -- <quoted args>` with the remote script on stdin (as `run_checkout` does),
never a command string built from values. Constants live in the script only: repo `wilddog64/tw-stock-demo`; alias
`github-tw-stock`; alias URL `git@github-tw-stock:wilddog64/tw-stock-demo.git`; VM paths `~/.ssh/tw_stock_deploy`,
`~/.ssh/known_hosts_github`; GitHub ed25519 fingerprint `SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU`;
the read-only refusal text `ERROR: The key you are authenticating with has been marked as read only.` No host name of
any machine is written in the script, README or tests (F8 scans): the key comment and GitHub title use the validated
`<ssh-host>` argument.

**Validation of outside values** (each refused with a message naming it): GitHub key id `^[0-9]+$`; a key body
`^[A-Za-z0-9+/=]+$`; a `.pub` read from the VM is taken from **line 1 only**, fields 1-2 (`ssh-ed25519`, body) —
the live `.pub` comment spans two lines (F3); GitHub's listed `.key` is compared on field 2 only (GitHub strips
comments). Every `gh api` value is sent with `-f` (raw string), except `-F read_only=true`; list calls use `--paginate`.

**`setup`** (idempotent; also the bootstrap on a rebuilt VM):
1. `gh api meta --jq '.ssh_keys[]'`: select the entries starting `ssh-ed25519 `; exactly one must exist and match
   `^ssh-ed25519 [A-Za-z0-9+/=]+$`; its fingerprint (field 2 of `ssh-keygen -lf -`) must equal the constant exactly.
2. Preflight on the VM: `~/.ssh` exists (mode set 0700), `~/.ssh/tw_stock_deploy` exists; refuse if
   `~/.ssh/tw_stock_deploy.ssh_config` or `known_hosts_github` is a symlink. GitHub side: list the repo's keys
   (`gh api --paginate repos/wilddog64/tw-stock-demo/keys --jq …`); refuse if **any** key has `read_only: false`
   (print its id); the VM key's `.pub` body must match exactly one listed key, and that key must be `read_only: true`.
3. Write with `umask 077`, each via `mktemp` in `~/.ssh` then `mv` (atomic): `known_hosts_github` =
   `github.com ssh-ed25519 <body>` (one line); and a **dedicated** file `~/.ssh/tw_stock_deploy.ssh_config`:
   `Host github-tw-stock` / `HostName github.com` / `User git` / `IdentityFile ~/.ssh/tw_stock_deploy` /
   `IdentitiesOnly yes` / `IdentityAgent none` / `StrictHostKeyChecking yes` / `UserKnownHostsFile ~/.ssh/known_hosts_github` /
   `GlobalKnownHostsFile /dev/null` / `UpdateHostKeys no`. **`~/.ssh/config` is never read or written** (F9).
4. Assert on the VM: `ssh -G -F ~/.ssh/tw_stock_deploy.ssh_config github-tw-stock` shows exactly one `identityfile`
   (the deploy key) and the other options as written.
5. If `~/tw-stock-demo` exists: set its `origin` to the alias URL and its `core.sshCommand` to
   `ssh -F ~/.ssh/tw_stock_deploy.ssh_config` (repo-local `git config`). If not, skip (install-remote clones it).
6. Proof, every git call with `-c core.sshCommand='ssh -F ~/.ssh/tw_stock_deploy.ssh_config'`:
   `git ls-remote <alias URL>` succeeds; in a scratch repo under `mktemp -d` on the VM, one commit made with
   `git -c user.name=deploy-key-check -c user.email=deploy-key-check@invalid -c core.hooksPath=/dev/null commit --allow-empty -m check`,
   then `git push --dry-run <alias URL> HEAD:refs/heads/deploy-key-ro-check` must exit non-zero **and** its stderr must
   contain the exact read-only refusal line. Success, or any other failure, is an error naming the write check. The
   scratch repo is removed (trap).

**`rotate`** (a working key exists at every moment):
1. Preflight: setup's preflight (including the GitHub read-only checks), plus: the dedicated ssh config and
   `known_hosts_github` exist; no `.new`/`.new.pub`/`.old`/`.old.pub` exists (refuse, pointing to `ACTION=recover` —
   never overwrite; `ssh-keygen` would also prompt); the current key works (ls-remote through the alias, as setup step 6);
   the current `.pub` body matches **exactly one** listed GitHub key (record its id as `old_id`).
2. On the VM: `ssh-keygen -t ed25519 -N '' -C '<ssh-host> tw-stock-demo deploy (read-only) YYYY-MM-DD' -f ~/.ssh/tw_stock_deploy.new`;
   read back only `.new.pub`, validated as one `ssh-ed25519 <body> <comment>` line.
3. Register: `gh api -X POST repos/wilddog64/tw-stock-demo/keys -f title=<comment> -f key='ssh-ed25519 <body>' -F read_only=true`.
   Validate the reply's `id` (digits, `new_id != old_id`). If `read_only` is not `true`: DELETE `new_id` at once, remove
   `.new*` on the VM, exit non-zero.
4. Prove the new key **alone**: on the VM, `GIT_SSH_COMMAND='ssh -F /dev/null -i ~/.ssh/tw_stock_deploy.new -o IdentitiesOnly=yes -o IdentityAgent=none -o StrictHostKeyChecking=yes -o UserKnownHostsFile=~/.ssh/known_hosts_github -o GlobalKnownHostsFile=/dev/null -o BatchMode=yes'`
   with `git ls-remote git@github.com:wilddog64/tw-stock-demo.git` (works) and the scratch-repo push dry-run (refused with
   the exact text). Before the proof, `ssh -G` with the same options must list exactly one identityfile, the `.new` one
   (a missing `-i` file is dropped with a warning and default `id_*` keys are tried).
5. Swap, in **one** remote script: current → `.old`, `.new` → current (key and `.pub`); if any move fails, the script
   restores the original names before exiting non-zero.
6. **Commit point** — prove through the alias (as setup step 6). On failure here: swap back, DELETE `new_id`, remove
   `.new*`, exit non-zero. If the swap back or the DELETE itself fails: report both (what is left where), exit
   non-zero, and **never** delete `old_id`.
7. After the commit point the new key stays, whatever happens: DELETE `old_id` (`404` = already gone, a warning); remove
   `.old`/`.old.pub` on the VM. A failure in this step does **not** swap back or delete the new key: it prints the
   remaining cleanup (old id or file) and exits non-zero.
8. Print the new fingerprint, `new_id`, and the next rotation date (one year on).

**`recover`** (after a dropped `rotate`: ssh lost mid-swap, or POST accepted but its reply lost). Reads the state and
acts only on what it can prove; one case per run:
1. `.new*` present, no `.old*` (stopped before the swap): DELETE any GitHub key whose body equals `.new.pub`'s; remove `.new*`.
2. `.old*` present (stopped after the swap): prove the current key through the alias. If it works, the rotation passed
   its commit point: DELETE the GitHub key whose body equals `.old.pub`'s (if listed); remove `.old*`. If it does not:
   move `.old` back to current, DELETE the GitHub key matching the failed key's body, remove leftovers.
3. Neither present: list GitHub keys; any key whose body matches no file on the VM is **reported** (id, title, date),
   never deleted automatically.
Every case ends with setup's checks and exits non-zero if they fail.

The private key is never read, printed, copied or sent: only `.pub` files are read back. `gh` uses the operator's login
on m4; no token is stored; JSON is parsed with `gh api --jq`, never by hand. Every remote `bash -s` script starts with
`set -eu`. Temporary files on the VM are made with `mktemp` inside `~/.ssh`. A `trap` removes scratch files on any exit.

### 2. `deploy/demo-host/install-remote.sh`

- Default repo URL (`:24`) becomes the alias URL.
- Validation (`:26`) also accepts that URL **by exact string equality** (not a regex); any other `git@`/`ssh://` URL is still refused.
- Inside `run_checkout`'s remote script (no new ssh call; 4 calls stay, F8), **only when** the URL equals the alias URL:
  before clone/fetch, if `~/.ssh/tw_stock_deploy.ssh_config` is not a regular file, print
  `missing deploy-key setup: run make demo-host-deploy-key HOST=<ssh-host> ACTION=setup` and exit 1. A first clone uses
  `-c core.sshCommand='ssh -F ~/.ssh/tw_stock_deploy.ssh_config'` and then sets it in the new checkout's config;
  fetch uses the checkout's setting. Local-path and `https://` URLs behave exactly as today.

### 3. `Makefile`, `deploy/demo-host/README.md`, `CHANGELOG.md`

`demo-host-deploy-key` target (added to `.PHONY`; usage message and argument forwarding like `demo-host-install`).
README "Deploy key": setup (also after a VM rebuild), yearly rotation, immediate-rotation triggers (VM rebuilt or
suspected compromised; anyone else gets a shell on it; the repo starts holding anything sensitive), revoke = delete the
key on GitHub. No machine names. One CHANGELOG line.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/deploy-key.sh` | new, section 1 |
| `deploy/demo-host/install-remote.sh` | section 2 |
| `Makefile` | target `demo-host-deploy-key`, `.PHONY` |
| `deploy/demo-host/README.md` | section "Deploy key" |
| `CHANGELOG.md` | one line |
| `tests/test_deploy_key.py` | new, tests 1-19 |
| `tests/test_demo_host_install_remote.py` | tests 20-23 (existing tests unchanged and green) |
| `tests/test_demo_host.py` | rev 4: add the git config key `core.sshcommand` to `allowed_hosts` in `test_demo_host_files_have_no_host_identifiers` (`:1002`); it is a false positive of the hostname pattern, not a host. Same entry in the `:346` scan of `tests/test_demo_host_install_remote.py` if it flags it. No other test change. |

## Tests

Harness for `tests/test_deploy_key.py`: a fake `gh` and a fake **VM** on `PATH`, built so the real tools stay
reachable. The fake `ssh` used for `<ssh-host>` runs the remote script with `bash` against a scratch `VM_HOME` (as `Rig`
does), so tests assert real file contents, modes and names; inside that VM, `ssh -G` is the **real** OpenSSH (called
by absolute path), and git's transport to `github.com`/`github-tw-stock` is a **fake GitHub transport**: it takes the
identity that `ssh -G` resolves for the call, maps its public key to the fake GitHub key list, serves `git-upload-pack`
from a local bare repo for a listed key, and answers `git-receive-pack` for a read-only key with exit 128 and the exact
refusal text. The fake `gh` serves replies shaped from the F4/F6 captures (sources in a comment) and records argv and
stdin. `ssh-keygen` is the real one, inside the scratch `VM_HOME`. The scratch HOME is asserted first. Each test by this name:

1. `test_setup_refuses_wrong_github_host_key`: meta key with another fingerprint → non-zero, VM untouched.
2. `test_setup_refuses_zero_or_two_ed25519_meta_keys`.
3. `test_setup_writes_dedicated_config_and_pinned_known_hosts`: exact lines in `tw_stock_deploy.ssh_config`, `known_hosts_github` exactly `github.com ssh-ed25519 <body>`, modes 0600/0700; checkout `origin` and `core.sshCommand` set.
4. `test_setup_never_touches_ssh_config_and_has_one_identity`: an existing `~/.ssh/config` with `Host *` and another IdentityFile is byte-identical after setup; `ssh -G -F tw_stock_deploy.ssh_config github-tw-stock` (real ssh) shows exactly one identityfile. Positive control: the same `ssh -G` without `-F` (reading `~/.ssh/config` plus a copied block) shows two (F9).
5. `test_setup_is_idempotent`: twice → byte-identical `config` and `known_hosts_github`.
6. `test_setup_refuses_symlinks_and_write_keys`: symlinked config/known_hosts files refused; a repo key with `read_only: false` listed → refused naming its id; VM key not listed → refused.
7. `test_setup_fails_when_push_is_not_refused` (positive control of the read-only proof): fake transport accepts the push → non-zero naming the write check; push fails with another message → non-zero too; VM with no git identity configured → the proof still runs (S1).
8. `test_setup_without_checkout`: no `~/tw-stock-demo` → origin step skipped, proofs run, exit 0.
9. `test_rotate_happy_path`: end state: one key file pair = the new one, no `.new*`/`.old*`; gh calls in order POST, DELETE old_id; output has fingerprint, id, next date.
10. `test_rotate_old_pub_with_two_line_comment`: old `.pub` as in F3 → the right old id is deleted.
11. `test_rotate_deletes_old_by_key_body_not_title`: two listed keys with the same title; only the body match is deleted.
12. `test_rotate_refuses_leftover_files`: any of `.new`/`.old` present → non-zero before any gh call.
13. `test_rotate_proof_uses_only_the_new_key`: the recorded proof ssh options include `-F /dev/null`, the `.new` identity and `IdentitiesOnly=yes`; with the new key unregistered at the fake GitHub the proof fails although the old key works.
14. `test_rotate_failure_before_commit_restores_old_key`: (a) new-key proof fails; (b) alias proof fails → old key back in place, `new_id` deleted, `old_id` not deleted.
15. `test_rotate_failure_after_commit_keeps_new_key`: DELETE old_id fails, or removing `.old` fails → new key stays active, `new_id` not deleted, no swap back, cleanup printed, non-zero.
16. `test_rotate_refuses_write_access_reply`: POST reply `read_only: false` → `new_id` deleted at once, `.new*` removed, non-zero.
17. `test_private_key_never_leaves_the_vm`: the base64 body lines of every private key file on the fake VM (current, and those `ssh-keygen` generated) never appear in stdout, stderr, any gh argv/stdin, or any file under the local HOME.
18. `test_recover_cases`: each of recover's three cases from a planted state (`.new*` only with a matching listed key; `.old*` with the new key working; `.old*` with the new key failing; an orphan listed key) → the end state stated in section 1, and the orphan is reported, not deleted.
19. `test_deploy_key_cli`: bad host, bad action → exit 2 before any call; `make demo-host-deploy-key` usage and forwarding; `shellcheck -S warning deploy/demo-host/deploy-key.sh`; tests 1, 9, 14 also under `/bin/bash` 3.2 (skip when absent, as `test_bash_32`).

In `tests/test_demo_host_install_remote.py`:

20. `test_install_remote_accepts_the_alias_url`: red on pre-fix (exit 2).
21. `test_install_remote_refuses_other_ssh_urls`: `git@github.com:wilddog64/tw-stock-demo.git`, `ssh://git@github.com/wilddog64/tw-stock-demo.git`, `git@github-tw-stock:other/repo.git`, `git@github-tw-stockXgit…` near-miss → exit 2. Green on pre-fix too (regression guard; see N5).
22. `test_install_remote_default_url_needs_setup`: `DEMO_HOST_REPO_URL` unset, VM home without `tw_stock_deploy.ssh_config` → checkout fails with the setup hint; the remote args carry the alias URL; still one checkout ssh call.
23. `test_install_remote_local_url_skips_setup_check`: the existing Rig (local URL) passes with no deploy-key file (positive control for 22).

## What NOT to do

- Do not read, print, copy or log a private key; do not create a key with write access; do not store any token.
- Do not write any machine name (for example the demo VM's ssh alias) in the script, README, tests or CHANGELOG.
- Do not change `deploy.sh`, the manifests, or any workload; do not add an ssh call to `install-remote.sh`.
- Do not run either action against a real host from the worker; Claude and the operator run the live steps.

## Contract readers

- Repo URL: writer/validator `install-remote.sh:24,26`; readers `install-remote.sh:49,51,54` (clone, origin check,
  fetch); `Makefile:20-22` (passes through); `deploy/demo-host/README.md`; tests `test_demo_host_install_remote.py`
  (`Rig` sets the URL, `:173-174` URL cases).
- Host identifiers: `test_demo_host_install_remote.py:346` and `test_demo_host.py:1000` scan the new and changed files.
- VM `origin`: read by `install-remote.sh:51` (must equal the URL); written by `setup` step 5.
- VM `~/.ssh/tw_stock_deploy.ssh_config` and `known_hosts_github`: new, read by ssh only through `-F` (checkout `core.sshCommand`, setup/rotate proofs) and by `install-remote.sh`'s setup check. VM `~/.ssh/config`: not read or written.
- VM checkout `core.sshCommand`: written by setup step 5 and by install-remote's first clone; read by git fetch.
- GitHub deploy keys of `wilddog64/tw-stock-demo`: written by `rotate` (POST/DELETE); read by `rotate` (list). The existing key id `173434264` (F4).

## Acceptance

```yaml
must:
  - id: M1
    text: After setup, make demo-host-install fetches the private repo on the demo VM with the deploy key, and the VM can read but not write the repo.
  - id: M2
    text: Rotate replaces the deploy key with a new read-only one, proves it alone, and removes the old one on GitHub and the VM; at every moment the VM has a key that works.
must_not:
  - id: N1
    text: A private key leaves the VM, or appears in output or logs.   # red on pre-fix (script absent); test 17; mutant: cat the private file
  - id: N2
    text: A key with write access is registered or kept.   # test 16; mutant: drop the read_only check
  - id: N3
    text: GitHub's host key is accepted without matching the pinned fingerprint.   # tests 1-2; mutant: skip the compare
  - id: N4
    text: A failed or dropped rotation leaves the VM without a working key, or deletes the wrong key on GitHub.   # tests 10, 11, 14, 15, 18; mutants: delete by title; no swap-back; swap back after the commit point; recover deletes an orphan
  - id: N5
    text: install-remote accepts any SSH URL other than the alias.   # test 20 is green on pre-fix (pre-fix refuses all SSH URLs); guarded by mutant "accept any git@ URL" (test 20 red); test 19 is the red-on-pre-fix test for the change
  - id: N6
    text: A key proof (new key, or through the alias) passes using any key other than the one it means to prove.   # tests 4, 13; mutants: drop -F /dev/null / IdentitiesOnly; write the block into ~/.ssh/config instead of the dedicated file
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4, N5, N6]
    command: by Claude on m4 - tests/test_deploy_key.py and tests/test_demo_host_install_remote.py (and tests/test_demo_host.py host-identifier scan) under bash 5 and /bin/bash 3.2, shellcheck, pre-fix red (tests 1-19 script absent; 20), and the named mutants
    intent: "On my Mac, Claude runs the new deploy-key tool against fake versions of GitHub and the demo VM. It shows the tool pins GitHub's real identity, never sends the VM's private key anywhere, only ever registers read-only keys, deletes exactly the old key on rotation, and that any failure halfway leaves the VM with a key that still works. It also shows the install script now accepts the new private-repo address and still refuses any other."
  - id: E2
    kind: live
    proves: [M1]
    command: operator runs make demo-host-deploy-key HOST=<demo VM alias> ACTION=setup, then make demo-host-install HOST=<demo VM alias> REF=<v0.0.21 head> ARGS="--skip-install" (no k3s restart); Claude reads the result read-only
    intent: "You run the setup once and then a normal deploy to the demo VM. The deploy fetches the private code with the read-only key and finishes as before; the VM still cannot change the repo. Nothing on the demo site changes except the deployed version."
  - id: E3
    kind: live
    proves: [M2]
    command: operator runs make demo-host-deploy-key HOST=<demo VM alias> ACTION=rotate once; Claude checks GitHub lists exactly one read-only key (a new id) and the VM fetch works
    intent: "You run one rotation right after setup to prove it works: GitHub ends up with exactly one new read-only key, the old one is gone, and the VM still fetches. After that, rotation is a yearly reminder."
interface:
  - make demo-host-deploy-key HOST=<ssh-host> ACTION=setup|rotate|recover
  - bash deploy/demo-host/deploy-key.sh <ssh-host> setup|rotate|recover
  - install-remote.sh default repo URL git@github-tw-stock:wilddog64/tw-stock-demo.git
```

## Open question (policy)

**Q1. Rotation reminder:** a calendar reminder each 2026-12-16 anniversary (recommended; first 2027-12-16), or only the
README's event triggers?
**Answer (operator, 2026-12-16):** "3. yes" — yearly reminder. Created by Claude: Google Calendar "Rotate tw-stock demo VM deploy key", yearly from 2027-12-16 10:00 PST, popup 10 min.
