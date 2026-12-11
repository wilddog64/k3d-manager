# adversary-checks slice 2: host posture of the operator's own Macs (rev 1)

**Status:** DRAFT — awaiting Neon review and intent approval (2026-12-11, Claude)
**Parent:** `docs/plans/adversary-checks-harness-bootstrap.md` (slice order, operator 2026-12-11)
**Project:** OOB, private repo `wilddog64/adversary-checks`, branch `slice-2` from `main`
**Approval:** operator 2026-12-11: "we can start building from my laptop, and the wifi first. once we have this then I
will talk to them regarding to what we have done"
**Security:** standing security track; defensive, read-only, own machines only

## Goal

A `host-posture` check that runs **on one of the operator's own Macs** (m2, m4, m5) and reports, as pass/fail per
item, whether that machine's basic defences hold: disk encryption, firewall, System Integrity Protection, Gatekeeper,
automatic updates, no auto-login, no unexpected listening ports, no plaintext secrets in shell dotfiles or history, and
no SSH private key without a passphrase. It uses only tools built into macOS plus Python stdlib, needs no sudo, makes
no network call, and **never reads out a value**: results say which item failed and where, never what a secret is.

Family machines are out of scope until the operator has talked to their owners. The code enforces this: the check
refuses any host not listed as `own-host` in the private `targets.toml`.

## Pre-dispatch (done by Claude, 2026-12-11)

Read-only capture on m4-air (macOS 26.5.2 arm64, no sudo), saved to the private repo as
`tests/captures/macos-26.5.2-host-posture.md` before dispatch (exact stdout, rc, and the shape of "key absent"
replies). Seen:

| Command (absolute path) | Captured reply forms |
|---|---|
| `/usr/bin/fdesetup status` | `FileVault is On.` (also needs `FileVault is Off.` from m2 or m5 if seen) |
| `/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate` | `Firewall is disabled. (State = 0)`; enabled forms `(State = 1)` / `(State = 2)` from a second host |
| `/usr/libexec/ApplicationFirewall/socketfilterfw --getstealthmode` | `Firewall stealth mode is off` |
| `/usr/bin/csrutil status` | `System Integrity Protection status: disabled.` / `enabled.` |
| `/usr/sbin/spctl --status` | `assessments enabled` / `assessments disabled` |
| `/usr/bin/defaults read /Library/Preferences/com.apple.SoftwareUpdate <key>` | `1`, `0`, or rc 1 with `does not exist` on stderr |
| `/usr/bin/defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser` | rc 1 with `does not exist` (absent); present = a user name, never recorded |
| `/usr/sbin/netstat -anv -p tcp` | LISTEN rows; local address column ends in `.<port>` (IPv4) or `.<port>` (IPv6) |
| `/usr/sbin/scutil --get LocalHostName` | the host's short name |

Any reply that is not one of the captured forms gives that item `unknown`, never `pass`.

## Change (in `wilddog64/adversary-checks`)

1. **Scope** (`adversary_checks/scope.py`): add entry kind `own-host` with fields `name` (pattern
   `^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$`), `listen_ports_allowed` (list of ints 1–65535) and
   `ssh_keys_unattended` (list of file basenames, pattern `^[A-Za-z0-9._-]{1,64}$`). Kinds are bound to checks:
   `secret-exposure` accepts only `own`, `host-posture` only `own-host`; any other kind, or the wrong kind for the check,
   is refused (exit 3). Same loader, same no-override rules as slice 1.
2. **CLI**: `run host-posture` (no `--target`: the target is this machine). The host name comes from
   `/usr/sbin/scutil --get LocalHostName` and must byte-equal an `own-host` entry, **checked before any other command
   runs**; otherwise a `refused` result and exit 3.
3. **Check** `adversary_checks/checks/host_posture.py`. Every child command: absolute path, env built from scratch
   (`PATH=/usr/bin:/bin:/usr/sbin:/sbin`, `LC_ALL=C`, nothing else), timeout 10 s, stdout and stderr captured, matched
   against the captured forms, **never printed or stored**. No sudo, no writes outside `results/`.

   | Item | Severity | Pass when |
   |---|---|---|
   | `filevault` | high | `FileVault is On.` |
   | `firewall` | high | global state 1 or 2 |
   | `firewall-stealth` | low | stealth mode on |
   | `sip` | high | `...status: enabled.` |
   | `gatekeeper` | medium | `assessments enabled` |
   | `auto-update-os`, `auto-update-security` | medium | key value `1` (absent → `unknown`) |
   | `auto-login` | high | key absent |
   | `listen-ports` | medium | every LISTEN port is in `listen_ports_allowed`; detail = sorted unexpected port numbers |
   | `plaintext-secrets` | high | no rule matches in the fixed file list; detail = `{file, rule, count}` per hit |
   | `ssh-key-passphrase` | high | every private key in `~/.ssh` is encrypted or listed in `ssh_keys_unattended` (listed → `accepted`); detail = `{file, encrypted}` |

   - **Fixed file list** for `plaintext-secrets`, relative to the user's home (the real `HOME` from `pwd`, not the
     environment): `.zshrc .zshenv .zprofile .zlogin .bashrc .bash_profile .profile .zsh_history .bash_history .netrc
     .npmrc .pypirc .git-credentials .docker/config.json .config/gh/hosts.yml .aws/credentials .kube/config`. Each is
     opened with `O_NOFOLLOW`, must be a regular file, read as bytes up to 5 MiB (larger → `error` for that file).
     Rules (fixed, in code): GitHub tokens (`gh[pousr]_` + 36 alnum, `github_pat_` + 82), AWS key id
     (`AKIA[0-9A-Z]{16}`), Slack (`xox[abprs]-`), Stripe live (`sk_live_`), private key block (`-----BEGIN [A-Z ]*PRIVATE
     KEY-----`), gh plaintext token (`oauth_token:` in `hosts.yml`), kubeconfig embedded credential (`client-key-data:` or
     `token:` in `.kube/config`), Docker auth (`"auth":` with a non-empty value in `config.json`). Only the rule name
     and a count are kept; matched bytes are discarded immediately.
   - **SSH keys**: regular files directly in `~/.ssh` (no recursion, `O_NOFOLLOW`, ≤ 64 KiB) whose first line is
     `-----BEGIN OPENSSH PRIVATE KEY-----`, `-----BEGIN RSA PRIVATE KEY-----`, `-----BEGIN EC PRIVATE KEY-----`,
     `-----BEGIN PRIVATE KEY-----` or `-----BEGIN ENCRYPTED PRIVATE KEY-----`. OpenSSH: base64-decode **only the first
     64 characters** of the body, require the magic `openssh-key-v1\0`, read the cipher-name string; `none` →
     unencrypted. PEM: encrypted iff a `Proc-Type: 4,ENCRYPTED` header is present; `BEGIN PRIVATE KEY` → unencrypted;
     `BEGIN ENCRYPTED PRIVATE KEY` → encrypted. Anything else → `unknown`. The key body is never decoded further.
4. **Result**: one file `results/<YYYYMMDDTHHMMSSZ>-host-posture-<host>-<id>.json`, atomic and 0600 as in slice 1,
   with `{check, target, start, end, tool_version: "macos-builtin", os_version, targets_sha256, repo_commit, outcome,
   items: [{id, severity, status, detail}]}`; `status` in `pass|fail|accepted|unknown|error`; `detail` holds only port
   numbers, file names from the fixed list or `~/.ssh`, rule names, counts and booleans. Exit: 3 refused; else 1 if any
   `fail`, else 2 if any `unknown` or `error`, else 0.
5. **Tests** (`python3 -I -m unittest`, offline). Fakes for every command above, built from the capture (host, date,
   version in a comment), first on a `PATH` holding nothing else, each appending argv to the exec ledger; a scratch
   `HOME` fixture asserted to be under the test's temp dir before use; canaries built at runtime from pieces; the slice 1
   audit hook for network calls. New tests, by name:
   `test_unlisted_host_refused_before_any_command`, `test_host_entry_wrong_kind_refused`,
   `test_secret_exposure_refuses_own_host_entry`, `test_host_posture_refuses_repo_entry`,
   `test_each_item_pass_and_fail_forms`, `test_unrecognised_reply_is_unknown_not_pass`,
   `test_auto_login_user_name_never_recorded`, `test_listen_ports_unexpected_listed`,
   `test_plaintext_secret_reported_without_value` (canary in each listed file; output, results file and temp dir free
   of it), `test_dotfile_symlink_not_followed` (positive control: the regular file is scanned),
   `test_unlisted_file_not_read` (canary in `~/notes.txt` never read: open ledger via audit hook on `open`),
   `test_ssh_key_unencrypted_and_encrypted_detected` (openssh none / aes256-ctr, PEM with and without `Proc-Type`),
   `test_ssh_key_body_canary_never_in_output`, `test_ssh_symlink_not_followed`, `test_unattended_key_accepted`,
   `test_no_sudo_and_scrubbed_env`, `test_no_network_calls`, `test_result_schema_and_exit_precedence`.
   Existing test changed: `test_non_own_kind_refused` (now: kinds other than `own`/`own-host` refused, and each check
   refuses the other's kind).

## Files

| File (private repo) | Change |
|---|---|
| `adversary_checks/scope.py`, `adversary_checks/cli.py` | `own-host` kind, kind-to-check binding, `run host-posture` |
| `adversary_checks/checks/host_posture.py` | new |
| `targets.toml` | `own-host` entries for m2, m4, m5 (operator fills `listen_ports_allowed` and `ssh_keys_unattended` from the first run) |
| `tests/test_host_posture.py`, `tests/fakes/{fdesetup,socketfilterfw,csrutil,spctl,defaults,netstat,scutil}`, `tests/captures/macos-26.5.2-host-posture.md` | new |
| `tests/test_scope.py` | `test_non_own_kind_refused` updated; new kind tests |
| `README.md` | how to run `host-posture` |
| k3d-manager: this spec and the parent's slice order | status only |

## What NOT to do

- No sudo, no `systemsetup`, no writes to system settings, no fixing: report only.
- Never print, log or store a matched secret, a key body, a user name or raw command output.
- Never read a file outside the fixed list and `~/.ssh` top level; never follow a symlink.
- No network call of any kind (no `gh auth status`, no update check).
- No third-party scanner on a laptop (parent rule); no family or customer machine; no hostnames or IPs in this public spec.

## Contract readers

`targets.toml` gains a kind: readers are `scope.py` (`load_default_scope`, `Scope.require`) and `cli.py` (`_one`,
`main`) in the private repo; nothing in k3d-manager reads it.

## Acceptance

```yaml
must:
  - id: M1
    text: On a Mac whose LocalHostName is not byte-equal to an own-host entry, run host-posture writes a refused result, exits 3, and runs no command other than scutil.
  - id: M2
    text: Each item reports pass on its captured passing reply and fail on its captured failing reply; any other reply gives unknown, never pass.
  - id: M3
    text: A plaintext secret in any file of the fixed list is reported as {file, rule, count}; a private key without a passphrase is reported as {file, encrypted:false} unless listed in ssh_keys_unattended (then accepted).
  - id: M4
    text: One results file per run, atomic and 0600, with the slice-2 schema; exit 1 if any fail, else 2 if any unknown or error, else 0.
must_not:
  - id: N1
    text: A secret value, key body, auto-login user name or raw command output appears in stdout, stderr, the results file or any file left behind.   # mutants: keep the matched text in detail; decode the whole key; pass child stdout through
  - id: N2
    text: A file outside the fixed list or the top level of ~/.ssh is opened, or a symlink is followed.   # mutants: drop O_NOFOLLOW; glob ~/.ssh recursively; add ~/*.txt
  - id: N3
    text: The check runs on a host not listed as own-host, or a check runs an entry of the other kind.   # mutants: skip the host gate; accept any kind
  - id: N4
    text: sudo is invoked, a setting is changed, or a network call is made.   # mutants: prefix sudo; call socket.getaddrinfo
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    intent: "Shows, with no network and fake system tools, that the check refuses any Mac not on your list before doing anything, reads each setting correctly (and says 'unknown' rather than 'pass' when unsure), finds a planted token or unprotected key and names only where it is, never shows the token, key or a user name, never opens files outside its fixed list, and never uses sudo or the network."
  - id: E2
    kind: live
    proves: [M2, M3, M4, N1]
    intent: "Claude or the operator runs it on m4 and m5 (and m2): each gives a pass/fail table of the real settings, the results file contains no token, key or user name (checked by scanning it for token and key patterns), and the operator confirms the failures match what they expect (for example m4's firewall and SIP off)."
interface:
  - python3 -I bin/adversary-checks run host-posture; exit 0/1/2/3
  - targets.toml kind own-host {name, listen_ports_allowed, ssh_keys_unattended}
  - results/<YYYYMMDDTHHMMSSZ>-host-posture-<host>-<id>.json
```
