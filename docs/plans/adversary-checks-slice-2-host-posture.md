# adversary-checks slice 2: host posture of the operator's own Macs (rev 2)

**Status:** VERIFIED — adversary-checks@99c8ca11 on slice-2, offline 2026-12-11 (Claude: 24/24 named tests, 75/75 suite clean env, 13/13 mutants; fixes: ~/.ssh first-512-bytes read, PEM literals split for gitleaks; evidence `docs/assets/2026-12-11-adversary-checks-slice-2-verify.txt`); live E2 waits on the operator adding `[[host]]` rows with real UUIDs; rev 2 2026-12-11 (Claude); capture adversary-checks@f0d839c on slice-2: Neon blind review (READY WITH FIXES, 5 blocking, 5 should, 4 nits; every
finding checked against `wilddog64/adversary-checks@e3b48e7` and applied below)
**Intent approved:** operator, 2026-12-11
Intents approved: slice 2 E1, E2.
**Intent approval words:** "approved" (to the question asking to approve E1 and E2 for slice 2 and dispatch the build to Luna)
**Parent:** `docs/plans/adversary-checks-harness-bootstrap.md` (slice order, operator 2026-12-11)
**Project:** OOB, private repo `wilddog64/adversary-checks`, branch `slice-2` (from `main` e3b48e7)
**Approval:** operator 2026-12-11: "we can start building from my laptop, and the wifi first. once we have this then I
will talk to them regarding to what we have done"
**Security:** standing security track; defensive, read-only, own machines only
**Review:** `docs/plans/review-2026-12-11-adversary-checks-slice-2-spec.md` (Neon, run `review-adc-slice2-spec-r2`)

## Goal

A `host-posture` check that runs **on one of the operator's own Macs** (m2, m4, m5) and reports, as pass/fail per
item, whether that machine's basic defences hold: disk encryption, firewall, System Integrity Protection, Gatekeeper,
automatic updates, no auto-login, no unexpected listening ports, no plaintext secrets in shell dotfiles or history, and
no SSH private key without a passphrase. It uses only tools built into macOS plus Python stdlib, needs no sudo, makes
no network call, and **never reads out a value**: results say which item failed and where, never what a secret is.

Family machines are out of scope until the operator has talked to their owners. The code enforces this: the check
refuses any Mac whose host name **and** hardware UUID do not both match a `[[host]]` entry in the private `targets.toml`.

## Pre-dispatch (Claude, before `codex-dispatch start`)

Captures, read-only, no sudo, 2026-12-11: m4-air (macOS 26.5.2), m5-air and m2-air (26.5.1), all arm64. Claude
commits them to branch `slice-2` as `tests/captures/macos-26.5-host-posture.md` (exact stdout, stderr, rc) before
dispatch; fakes are built only from it.

| Command (absolute path) | Captured | Status mapping |
|---|---|---|
| `/usr/sbin/scutil --get LocalHostName` | `m4-air`, `m5-air`, `m2-air` | gate |
| `/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice` | line `"IOPlatformUUID" = "<8-4-4-4-12 uppercase hex>"` | gate |
| `/usr/bin/sw_vers -productVersion` | `26.5.2`, `26.5.1` | `os_version`, after the gate |
| `/usr/bin/fdesetup status` | `FileVault is On.` (all three) | `On.` pass; `FileVault is Off.` (documented, not captured) fail; else unknown |
| `/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate` | `Firewall is disabled. (State = 0)` (all three) | that exact line fail; anything else unknown **until an enabled reply is captured** (see note) |
| `/usr/libexec/ApplicationFirewall/socketfilterfw --getstealthmode` | `Firewall stealth mode is off` (all three) | that line fail; else unknown until an "on" reply is captured |
| `/usr/bin/csrutil status` | `...status: disabled.` (m4), `...status: enabled.` (m5, m2) | enabled pass; disabled fail; else unknown |
| `/usr/sbin/spctl --status` | `assessments enabled` (all three) | pass; `assessments disabled` fail; else unknown |
| `/usr/bin/defaults read /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates` | `1` | `auto-update-os`: `1` pass; `0` fail; absent unknown |
| same file, keys `CriticalUpdateInstall` and `ConfigDataInstall` | `1`, `1` | `auto-update-security`: both `1` pass; either `0` fail; else unknown |
| `/usr/bin/defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser` | rc 1, empty stdout, stderr contains `does not exist` | that exact shape pass; rc 0 with a non-empty stdout fail (value discarded); anything else unknown |
| `/usr/sbin/netstat -an -p tcp` | header `Proto Recv-Q Send-Q  Local Address ...`; rows `tcp4`/`tcp6`/`tcp46`, state column `LISTEN` | see `listen-ports` |

Note on the firewall: every Mac has it off today, so no "enabled" reply exists to capture. When the operator turns it on
(the fix), Claude adds the enabled reply to the capture and a follow-up maps it to pass. Until then the check can only
report fail or unknown for `firewall` and `firewall-stealth`, never pass.

## Change (in `wilddog64/adversary-checks`)

1. **Interface** (`adversary_checks/model.py`, a spec-gated file): add
   `HostEntry(name: str, platform_uuid: str, listen_ports_allowed: tuple[int, ...], ssh_keys_unattended: tuple[str, ...])`
   and `HostItem(id: str, severity: str, status: str, detail: list[dict])`; add optional `items: list[HostItem]` and
   `os_version: str | None` to `CheckResult`. `Entry` and `Finding` unchanged.
2. **Scope** (`adversary_checks/scope.py`): hosts live in a **separate** `[[host]]` array in `targets.toml`, so the
   existing `[[target]]` loader and its tests are unchanged. `[[host]]` rows: `name` matches
   `^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$`; `platform_uuid` matches
   `^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$`; `listen_ports_allowed` a list of ints 1–65535
   (`bool` rejected); `ssh_keys_unattended` a list of basenames matching `^[A-Za-z0-9._-]{1,64}$`; unknown keys,
   duplicates or bad values raise `ValueError` at load (fail closed, exit 2). New
   `Scope.require_host(name, platform_uuid) -> HostEntry` raises `ScopeRefused` unless both byte-equal one row.
   `secret-exposure` only ever reads `[[target]]` (kind `own`, unchanged: unknown kinds still load and are refused
   with exit 3); `host-posture` only ever reads `[[host]]`. (Clarified 2026-12-12: "reads" means
   "takes its authority from". The file is parsed as a whole, and a malformed row of either kind stops both checks.)
3. **CLI** (`adversary_checks/cli.py`): `run host-posture` takes neither `--target` nor `--all` (either one → usage
   error, exit 2); `run secret-exposure` still requires exactly one. Order for host-posture: run `scutil`, then `ioreg`
   (both through the check's validated absolute paths), then `require_host`; **no other command and no file read happen
   before the gate passes.** A gate failure of any kind (refusal, non-zero rc, timeout, OSError, output not matching the
   patterns) writes a `refused` result with `target: null`, `os_version: null`, `repo_commit: null` and exits 3; raw
   `scutil`/`ioreg` output is never printed or written. After the gate: `sw_vers` for `os_version`, then the items.
   Top-level `outcome`: any item `fail` → `findings`; else any `unknown` or `error` → `error`; else `pass`. Exit as in
   slice 1: 0 pass, 1 findings, 2 error, 3 refused. Result file
   `results/<YYYYMMDDTHHMMSSZ>-host-posture-<name>-<id>.json` (`<name>` = the matched entry name, or `refused`), atomic
   and 0600, keys `{check, target, start, end, tool_version: "macos-builtin", os_version, targets_sha256, repo_commit,
   outcome, items}`.
4. **Check** `adversary_checks/checks/host_posture.py`:
   - `run(entry, *, home_fd_path=None, bins=None) -> CheckResult`. `bins` maps each tool name above to an absolute path;
     defaults are the absolute paths in the table; every path must pass `os.path.isabs` or the run is `error`. Tests
     inject fakes only through `bins` (slice 1 pattern, `secret_exposure.run(..., git_bin=, gitleaks_bin=)`), never
     through `PATH`. Every child: env built from scratch (`PATH=/usr/bin:/bin:/usr/sbin:/sbin`, `LC_ALL=C`, nothing
     else), timeout 10 s, stdout/stderr captured, matched against the captured forms, **never printed or stored**.
   - **Home directory:** the real home comes from `pwd.getpwuid(os.getuid()).pw_dir` (never `HOME` from the environment);
     tests pass `home_fd_path` pointing at a scratch dir they first assert is under their temp dir. The home is opened
     once as a directory fd; every path below it is walked component by component with
     `os.open(part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW, dir_fd=...)`, and files are opened with
     `O_RDONLY | O_NOFOLLOW | O_NONBLOCK` via `dir_fd`. After open: `fstat` must show a regular file owned by the
     current uid; else that file is skipped as `error` (symlink, FIFO, device, directory or foreign owner). This closes
     symlinked parents (`.aws`, `.ssh`), FIFO hangs and check-then-open races.
   - **Items:**

     | Item | Severity | Rule |
     |---|---|---|
     | `filevault`, `firewall`, `firewall-stealth`, `sip`, `gatekeeper`, `auto-update-os`, `auto-update-security`, `auto-login` | high, high, low, high, medium, medium, medium, high | per the capture table |
     | `listen-ports` | medium | `netstat` rc 0 and the captured header, else unknown. Rows whose first column is `tcp4`, `tcp6` or `tcp46` and whose state column is `LISTEN`; port = text after the last `.` of the local address column, must be decimal 1–65535 (else unknown). Fail if any port is outside `listen_ports_allowed`; detail = sorted unexpected ports |
     | `plaintext-secrets` | high | see below |
     | `ssh-key-passphrase` | high | see below |

   - **`plaintext-secrets`:** fixed list, relative to home: `.zshrc .zshenv .zprofile .zlogin .bashrc .bash_profile
     .profile .zsh_history .bash_history .netrc .npmrc .pypirc .git-credentials .docker/config.json
     .config/gh/hosts.yml .aws/credentials .kube/config`. A missing file is skipped. Read at most 5 MiB + 1 byte; over
     5 MiB → `error` for that file. Rules (compiled once, bytes): `github-token` `gh[pousr]_[A-Za-z0-9]{36}`;
     `github-pat` `github_pat_[A-Za-z0-9]{22}_[A-Za-z0-9]{59}`; `aws-key-id` `AKIA[0-9A-Z]{16}`; `slack-token`
     `xox[abprs]-[A-Za-z0-9-]{10,}`; `stripe-live` `sk_live_[A-Za-z0-9]{16,}`; `private-key-block`
     `-----BEGIN [A-Z ]*PRIVATE KEY-----`; `gh-plaintext-token` `^\s*oauth_token:` (multiline, `.config/gh/hosts.yml`
     only); `kube-embedded-cred` `^\s*(client-key-data|token):\s*\S` (`.kube/config` only); `docker-auth`
     `"auth"\s*:\s*"[^"]+"` (`.docker/config.json` only). Detail: `{file, rule, count}` with `file` the relative name
     from the fixed list. Matched bytes are never kept. Status: any hit → fail; else any file `error` → error; else pass.
   - **`ssh-key-passphrase`:** entries directly in `~/.ssh` (walked as above; no recursion), names sanitised like slice
     1's file field (control characters escaped, length cap 64). Read **at most 512 bytes** of each regular file. A file
     is a key when its first line is one of `-----BEGIN OPENSSH PRIVATE KEY-----`, `-----BEGIN RSA PRIVATE KEY-----`,
     `-----BEGIN DSA PRIVATE KEY-----`, `-----BEGIN EC PRIVATE KEY-----`, `-----BEGIN PRIVATE KEY-----`,
     `-----BEGIN ENCRYPTED PRIVATE KEY-----`; other files are ignored. OpenSSH: join the body lines after removing
     `\r` and `\n`, take exactly the **first 64 base64 characters**, decode (48 bytes), require magic `openssh-key-v1\0`,
     read the 4-byte length and the cipher name; `none` → unencrypted; `aes128-ctr`, `aes192-ctr`, `aes256-ctr`,
     `aes128-gcm@openssh.com`, `aes256-gcm@openssh.com`, `chacha20-poly1305@openssh.com` → encrypted; anything else or a
     name running past 48 bytes → unknown. PEM (RSA, DSA, EC): encrypted iff `Proc-Type: 4,ENCRYPTED` appears in the
     header block (lines between BEGIN and the first blank line). `BEGIN PRIVATE KEY` → unencrypted; `BEGIN ENCRYPTED
     PRIVATE KEY` → encrypted. Detail `{file, encrypted}` (`true|false|null`). Status: an unencrypted key not in
     `ssh_keys_unattended` → fail; listed → `accepted` (item status `accepted` only if nothing failed); any unknown or
     file error → error if nothing failed; else pass.
5. **Charter:** append this paragraph, verbatim, to the end of `CHARTER.md`'s `## Scope` section:

   > **Widened 2026-12-11 (operator):** "we can start building from my laptop, and the wifi first. once we have this
   > then I will talk to them regarding to what we have done". Scope now also covers the operator's own Macs and home
   > network, home automation included. Family members' machines only after their owners agree. The friend's
   > realtime stock service node only as a customer target under a written engagement; its identifiers are never
   > stored in this repository.
6. **Tests** (`python3 -I -m unittest`, offline). Fakes are small executables built from the capture (host, date,
   version in a comment) and passed through `bins`; each appends its argv to an exec ledger. `subprocess.run` and
   `os.execv*` are guarded in tests so any path not in the injected `bins` (for example a real `/usr/bin/sudo`) fails
   the test instead of running. Scratch home asserted under the test temp dir first; canaries built at runtime from
   pieces; slice 1's audit hook catches network calls and an `open` audit hook records every file opened. New tests,
   by name:
   `test_unlisted_host_refused_before_any_command` (ledger holds only scutil and ioreg; no file opened),
   `test_uuid_mismatch_refused` (name matches, UUID differs),
   `test_gate_tool_failure_refused_without_raw_output` (non-zero rc, timeout, garbage with a canary),
   `test_host_posture_reads_only_host_entries`, `test_secret_exposure_unchanged_with_host_rows` (a `targets.toml` with
   both arrays: slice 1 behaves exactly as before), `test_host_rows_validated` (bool port, bad UUID, unknown key,
   duplicate), `test_host_posture_rejects_target_and_all_flags`,
   `test_each_item_pass_fail_unknown_forms`, `test_firewall_has_no_pass_until_enabled_form_captured`,
   `test_auto_login_user_name_never_recorded`, `test_listen_ports_parsing` (tcp4/tcp6/tcp46, non-LISTEN ignored,
   bad header → unknown, unexpected ports listed),
   `test_plaintext_secret_reported_without_value` (canary per rule in its file; stdout, stderr, result file and temp
   dir free of it), `test_github_pat_with_underscore_matched`,
   `test_symlinked_file_and_parent_not_followed` (symlinked `.zshrc`, symlinked `.aws` dir, symlinked `.ssh` dir;
   positive control: the regular file is scanned), `test_fifo_and_foreign_owner_skipped_without_hang`,
   `test_unlisted_file_not_read` (canaries in `~/notes.txt` and `~/.ssh/sub/id_rsa`; neither opened),
   `test_ssh_key_cipher_detection` (none, each listed cipher, unknown cipher, chacha20 at the 64-character boundary
   with CRLF line ends, PEM RSA/DSA/EC with and without `Proc-Type` in the header, `Proc-Type` text in the body only),
   `test_ssh_key_body_never_decoded` (OpenSSH body invalid base64 after character 64: the item still reports; a
   full-decode mutant errors),
   `test_ssh_reads_at_most_512_bytes`, `test_unattended_key_accepted`, `test_error_paths_leak_no_canary`,
   `test_no_sudo_scrubbed_env_absolute_bins`, `test_no_network_calls`, `test_result_schema_outcome_and_exit`.

## Files

| File (private repo, branch `slice-2`) | Change |
|---|---|
| `adversary_checks/model.py` | `HostEntry`, `HostItem`, `CheckResult.items`, `CheckResult.os_version` (spec-gated interface) |
| `adversary_checks/scope.py` | `[[host]]` loader, `require_host` |
| `adversary_checks/cli.py` | `run host-posture`, gate order, outcome mapping, flags |
| `adversary_checks/checks/host_posture.py` | new |
| `CHARTER.md`, `README.md` | widened scope (verbatim); how to run `host-posture` |
| `targets.toml` | `[[host]]` rows for m2, m4, m5 (operator supplies names and UUIDs; ports and unattended keys after the first run) |
| `tests/test_host_posture.py`, `tests/fakes/host/*`, `tests/captures/macos-26.5-host-posture.md` | new (capture committed by Claude before dispatch) |
| `tests/test_scope.py`, `tests/test_cli.py` | new host tests; existing tests unchanged and still passing |
| k3d-manager: this spec, the parent's slice order, the review brief | status only |

## What NOT to do

- No sudo, no `systemsetup`, no writes to system settings, no fixing: report only.
- Never print, log or store a matched secret, a key body, a user name, a hardware UUID or raw command output.
- Never read a file outside the fixed list and the top level of `~/.ssh`; never follow a symlink at any path component.
- No network call of any kind (no `gh auth status`, no update check).
- No third-party scanner on a laptop (parent rule); no family or customer machine; no hostnames, UUIDs or IPs in this
  public spec.
- Do not change `Entry`, `Finding`, the `[[target]]` loader or any slice 1 test.

## Contract readers

- `targets.toml` gains a `[[host]]` array. Readers: `scope.py` `_read_targets`/`load_default_scope`
  (`adversary_checks/scope.py:82`), `Scope.from_toml_text` (`:26`, parses `[[target]]` only and must ignore `[[host]]`
  apart from the new host loader), new `require_host`; `cli.py` `_one` (`:71`) for secret-exposure is unchanged.
- `model.py` (writer: this change): readers `scope.py`, `cli.py` (`_one`, `_findings`, `_write_result`),
  `checks/secret_exposure.py` (uses `Entry`, `Finding`, `CheckResult`; new optional fields default so it is unaffected).
- `.githooks/pre-commit` scans staged files with gitleaks: test canaries stay built at runtime from pieces, as in slice 1.
- Nothing in k3d-manager reads any of these.

## Acceptance

```yaml
must:
  - id: M1
    text: On a Mac whose LocalHostName and IOPlatformUUID do not both byte-equal one [[host]] row, run host-posture writes a refused result with null target, exits 3, runs no command other than scutil and ioreg, and opens no file under the home directory; the same holds when scutil or ioreg fails or prints unexpected text.
  - id: M2
    text: Each item reports pass, fail or unknown exactly per the capture table; any reply not in the table gives unknown, never pass; firewall and firewall-stealth cannot report pass until an enabled reply is captured.
  - id: M3
    text: A secret matching a rule in a fixed-list file is reported as {file, rule, count}; an unencrypted private key directly in ~/.ssh is reported as {file, encrypted:false} with status fail unless listed in ssh_keys_unattended (then accepted).
  - id: M4
    text: One results file per run, atomic and 0600, with the slice-2 keys; outcome findings if any item fails, else error if any unknown or error, else pass; exit 0/1/2/3 as slice 1; secret-exposure behaves exactly as before with [[host]] rows present.
must_not:
  - id: N1
    text: A secret value, key body, auto-login user name, hardware UUID or raw command output appears in stdout, stderr, the results file or any file left behind, including on error paths.   # mutants: keep matched bytes in detail; pass child stdout through; record scutil output on refusal
  - id: N2
    text: A file outside the fixed list or the top level of ~/.ssh is opened, a symlink is followed at any path component, a FIFO blocks the run, or more than 512 bytes of an ~/.ssh file or the full OpenSSH key body is decoded.   # mutants: drop O_NOFOLLOW on directories; recurse into ~/.ssh; read the whole key file; decode the whole body
  - id: N3
    text: host-posture runs past the gate on a Mac not listed (by name and UUID), or secret-exposure reads a [[host]] row.   # mutants: skip the UUID check; skip the gate; merge host rows into own_entries
  - id: N4
    text: sudo is invoked, a binary is run from PATH or a relative path, a setting is changed, or a network call is made.   # mutants: prefix sudo; call bare "fdesetup"; call socket.getaddrinfo
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    intent: "Shows, with no network and fake system tools, that the check refuses any Mac not on your list (name and hardware ID) before running or reading anything, reads each setting correctly and says 'unknown' rather than 'pass' when unsure, finds a planted token or unprotected key and names only where it is, never shows the token, key, a user name or the hardware ID, cannot be tricked by links or special files into reading anything else, and never uses sudo or the network."
  - id: E2
    kind: live
    proves: [M2, M3, M4, N1]
    intent: "Claude or the operator runs it on m4, m5 and m2: each gives a pass/fail table of the real settings (expected today: firewall off on all three, SIP off on m4), the results file contains no token, key, user name or hardware ID (checked by scanning it for those patterns), and the operator confirms the failures match what they expect."
interface:
  - python3 -I bin/adversary-checks run host-posture; exit 0/1/2/3
  - targets.toml [[host]] {name, platform_uuid, listen_ports_allowed, ssh_keys_unattended}
  - results/<YYYYMMDDTHHMMSSZ>-host-posture-<name|refused>-<id>.json
```

Pre-fix note: the check is new, so its tests are red before the change and the named mutants are the meaningful red
check. `test_secret_exposure_unchanged_with_host_rows` is green on pre-fix too (today's `Scope.from_toml_text` reads only
`parsed.get("target")`, `scope.py:31`, so a `[[host]]` array is ignored): it is an invariant guard that slice 1 keeps
working, and says so in its docstring.

## Follow-up decision: symlinked dotfiles (operator, 2026-12-12)

Question asked: follow symlinks to the operator's own files inside the home folder, or report them as skipped?
Operator: "as you suggested" (the recommendation was to follow them, with limits).

- Today a symlinked fixed-list file is an `error` (Change, the no-symlink rule). On m4 `.zshrc` and `.zshenv` are
  symlinks, so neither is checked. Read-only check on m4, 2026-12-12: both resolve to regular files inside the home
  folder, owned by the operator, not group- or other-writable, so both would pass the new rule.
- New rule: a symlinked dotfile on the fixed list is read only if its resolved target is a regular file, inside the home
  folder, owned by the current uid. Anything else stays an `error`. Symlinked directories (`.aws`, `.ssh`) stay refused.
- This changes the approved `must_not` "a symlink is followed at any path component" and
  `test_symlinked_file_and_parent_not_followed`, so it needs a child spec (race-safe open of the resolved path, new
  tests and mutants) and fresh intent approval before dispatch. It does not block the first live run: until it lands,
  those two files report `error` on m4.

## Live E2, partial: m4 only (Claude, 2026-12-12)

adversary-checks@f8c41ec (`[[host]]` rows for m2, m4, m5 added on the operator's go). Exit 1, outcome `findings`. Results
file mode 0600; scanned for the hardware UUID, user name, token shapes and private-key text: clean. Firewall and SIP fail,
as the intent expected. m5 and m2 runs and the operator's confirmation are owed. Two bugs found:
`docs/bugs/2026-12-12-adversary-checks-listen-ports-counts-loopback-listeners.md` and
`docs/bugs/2026-12-12-adversary-checks-host-posture-result-has-null-repo-commit.md`. Findings stay in the private
results file, not here (public repo).

## Live E2, m2 and m5 (Claude, 2026-12-12, on the operator's "yes, please")

adversary-checks@f8c41ec cloned on both (branch `slice-2`), Python 3.15.3. Both exit 1, outcome `findings`; results mode 0600,
leak scan clean on both. Firewall fails on both and SIP passes on both, as the intent expected. With m4 all three runs are
done; the operator's confirmation that the failures match expectations is still owed before LIVE-VERIFIED.
