# tw-stock-demo v0.0.21 child M — deploy from the private repo with a read-only deploy key

**Status:** DRAFT — rev 1, 2026-12-16 (Claude); not reviewed; intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` (enabling work: no deploy reaches kgi-vm since the repo went private on 2026-12-15)
**Track:** security (zero-trust standing track)
**Approval:** operator, 2026-12-16: "readonly deploy key is fine"; key generation location answered by Claude (on the VM, never leaves it), operator generated it; registration "yes"; "so the at leas there a make <target> to execute rotation and registration"
**Intent approved:** (pending)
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

## Change

### 1. `deploy/demo-host/deploy-key.sh` (new; runs on m4, acts on the VM over ssh)

`bash deploy/demo-host/deploy-key.sh <ssh-host> setup|rotate`, through `make demo-host-deploy-key HOST=<ssh-host> ACTION=setup|rotate`.

Constants in the script, nowhere else: repo `wilddog64/tw-stock-demo`; alias `github-tw-stock`; VM paths
`~/.ssh/tw_stock_deploy`, `~/.ssh/known_hosts_github`; GitHub ed25519 host-key fingerprint
`SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU`.

**`setup`** (idempotent):
1. Read GitHub's ed25519 host key with `gh api meta`; refuse unless its fingerprint equals the constant.
2. On the VM write `~/.ssh/known_hosts_github` (0600) with that one line, and a block in `~/.ssh/config` (0600) between
   `# BEGIN tw-stock-demo deploy key` / `# END …` markers, replacing an existing block and nothing else:
   `Host github-tw-stock`, `HostName github.com`, `User git`, `IdentityFile ~/.ssh/tw_stock_deploy`,
   `IdentitiesOnly yes`, `StrictHostKeyChecking yes`, `UserKnownHostsFile ~/.ssh/known_hosts_github`.
3. Set the VM checkout's `origin` to `git@github-tw-stock:wilddog64/tw-stock-demo.git`.
4. Check: `git ls-remote origin` succeeds; a `git push --dry-run` to a throwaway ref is refused with the read-only
   message (F5). Either check failing is an error naming which.

**`rotate`** (the old key keeps working until the new one is proven):
1. On the VM generate `~/.ssh/tw_stock_deploy.new` (ed25519, no passphrase, comment
   `kgi-vm tw-stock-demo deploy (read-only) YYYY-MM-DD` on one line). Read only the `.pub` back; refuse anything that is
   not one `ssh-ed25519 <base64> <comment>` line.
2. Register it with `gh api -X POST repos/…/keys -F read_only=true`; refuse a reply whose `read_only` is not `true`.
3. Prove the new key (ls-remote ok, push refused) using it explicitly.
4. Swap on the VM: current → `.old`, `.new` → current (same for `.pub`).
5. Prove again through the alias. Then delete the old key on GitHub, found by matching the old `.pub` key body to the
   list (never by title); then remove `.old` on the VM.
6. On a failure before step 4: delete the new GitHub key and the `.new` files; the old key is untouched. On a failure
   after step 4: swap back, delete the new GitHub key, and report.
7. Print the new fingerprint and key id, and the next rotation date (one year on).

Rules for both: the private key is never read, printed, copied or sent; only `.pub` files leave the VM. `gh` uses the
operator's own login on m4 (no token is stored by this change). Every ssh call uses `-o BatchMode=yes`. Every value
taken from `gh` output or the VM is validated before use (key id digits only; key body base64 only).

### 2. `deploy/demo-host/install-remote.sh`

- Default repo URL (`:24`) becomes `git@github-tw-stock:wilddog64/tw-stock-demo.git`.
- Accept that exact URL in addition to today's two forms (`:19-20,25`); any other `git@`/`ssh://` URL is still refused.
- If the VM has no `Host github-tw-stock` block, stop with: run `make demo-host-deploy-key HOST=<host> ACTION=setup` first.

### 3. `Makefile`, `deploy/demo-host/README.md`, `CHANGELOG.md`

Target `demo-host-deploy-key` (usage message like `demo-host-install`); README section "Deploy key" with setup, yearly
rotation, and the immediate-rotation triggers (VM rebuilt or suspected compromised; anyone else gets a shell on it; the
repo starts holding anything sensitive) and how to revoke (delete the key on GitHub).

## Files

| File | Change |
|---|---|
| `deploy/demo-host/deploy-key.sh` | new, section 1 |
| `deploy/demo-host/install-remote.sh` | section 2 |
| `Makefile` | target `demo-host-deploy-key` |
| `deploy/demo-host/README.md` | section "Deploy key" |
| `CHANGELOG.md` | one line |
| `tests/test_deploy_key.py` | new, tests 1-10 |
| `tests/test_demo_host.py` | install-remote URL tests 11-12 (existing URL tests stay green) |

## Tests (each by this name; `ssh` and `gh` are fake executables on `PATH`, built from the F4-F6 captures, with a scratch HOME asserted first)

1. `test_setup_refuses_wrong_github_host_key`: `gh api meta` stub returns a key with another fingerprint → non-zero, no ssh write call.
2. `test_setup_writes_pinned_known_hosts_and_config_block`: the VM-side writes carry exactly the block and the one known_hosts line, mode 0600.
3. `test_setup_replaces_only_its_own_block`: an existing config with other hosts keeps them byte for byte.
4. `test_setup_fails_when_push_is_not_refused` (positive control for the read-only proof): push stub succeeds → non-zero, message names the write check.
5. `test_rotate_happy_path_order`: recorded calls in order: generate `.new`, POST read_only, prove new, swap, prove alias, DELETE old id, remove `.old`.
6. `test_rotate_deletes_old_by_key_body_not_title`: two listed keys with the same title; only the one whose body matches the old `.pub` is deleted.
7. `test_rotate_failure_before_swap_keeps_old_key`: proof of the new key fails → new GitHub key deleted, `.new` removed, no swap, old id not deleted.
8. `test_rotate_failure_after_swap_swaps_back`: alias proof fails → swap back, new key deleted, old id not deleted.
9. `test_rotate_refuses_write_access_reply`: POST reply with `read_only: false` → the key is deleted at once, non-zero.
10. `test_private_key_never_leaves_the_vm`: across all calls, no ssh command reads `tw_stock_deploy` or `.new`/`.old` without `.pub`, and no stub output contains a private-key marker.
11. `test_install_remote_accepts_the_alias_url`: the alias URL passes validation (pre-fix: exit 2).
12. `test_install_remote_refuses_other_ssh_urls`: `git@github.com:…`, `ssh://…`, `git@github-tw-stock:other/repo.git` → exit 2.

## What NOT to do

- Do not read, print, copy or log a private key; do not create a key with write access; do not store any token.
- Do not change `deploy.sh`, the manifests, or any workload.
- Do not run either action against a real host from the worker; Claude and the operator run the live steps.

## Contract readers

Repo URL: `install-remote.sh:24-25` (writer and validator), `Makefile:20-22` (`demo-host-install` passes through),
`deploy/demo-host/README.md` (documents the URL). VM checkout `origin`: read by `install-remote.sh:30,35` (`clone`, `fetch`).
`~/.ssh/config` and `known_hosts_github` on the VM: new, read only by ssh for host `github-tw-stock`.

## Acceptance

```yaml
must:
  - id: M1
    text: After setup, make demo-host-install fetches the private repo on kgi-vm with the deploy key, and the VM can read but not write the repo.
  - id: M2
    text: Rotate replaces the deploy key with a new read-only one, proves it, and removes the old one on GitHub and the VM; any failure leaves a working key.
must_not:
  - id: N1
    text: A private key leaves the VM, or appears in output or logs.   # pre-fix: script absent (red); test 10; mutant: cat the private file
  - id: N2
    text: A key with write access is registered or kept.   # test 9; mutant: drop the read_only check
  - id: N3
    text: GitHub's host key is accepted without matching the pinned fingerprint.   # test 1; mutant: skip the compare
  - id: N4
    text: A failed rotation leaves the VM without a working key, or deletes the wrong key on GitHub.   # tests 6-8; mutants: delete by title; no swap-back
  - id: N5
    text: install-remote accepts any SSH URL other than the alias.   # test 12; mutant: accept any git@ URL
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4, N5]
    command: by Claude on m4 - tests/test_deploy_key.py and tests/test_demo_host.py in both shells, pre-fix red, the named mutants
    intent: "On my Mac, Claude runs the new deploy-key tool against fake versions of GitHub and the demo VM. It shows the tool pins GitHub's real identity, never sends the VM's private key anywhere, only ever registers read-only keys, deletes exactly the old key on rotation, and that any failure halfway leaves the VM with a key that still works. It also shows the install script now accepts the new private-repo address and still refuses any other."
  - id: E2
    kind: live
    proves: [M1]
    command: operator runs make demo-host-deploy-key HOST=kgi-vm ACTION=setup, then make demo-host-install HOST=kgi-vm REF=<v0.0.21 head>; Claude reads the result read-only
    intent: "You run the setup once and then a normal deploy to the demo VM. The deploy fetches the private code with the read-only key and finishes as before; the VM still cannot change the repo. Nothing on the demo site changes except the deployed version."
  - id: E3
    kind: live
    proves: [M2]
    command: operator runs make demo-host-deploy-key HOST=kgi-vm ACTION=rotate once; Claude checks GitHub lists exactly one new read-only key and the VM fetch works
    intent: "You run one rotation right after setup to prove it works: GitHub ends up with exactly one new read-only key, the old one is gone, and the VM still fetches. After that, rotation is a yearly reminder."
interface:
  - make demo-host-deploy-key HOST=<ssh-host> ACTION=setup|rotate
  - install-remote.sh default repo URL git@github-tw-stock:wilddog64/tw-stock-demo.git
```

## Open question (policy)

**Q1. Rotation reminder:** a calendar reminder each 2026-12-16 anniversary (recommended; first 2027-12-16), or only the
README's event triggers?
**Answer (operator, 2026-12-16):** "3. yes" — yearly reminder. Created by Claude: Google Calendar "Rotate tw-stock demo VM deploy key", yearly from 2027-12-16 10:00 PST, popup 10 min.
