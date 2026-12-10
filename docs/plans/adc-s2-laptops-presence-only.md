# adversary-checks slice 2 — laptops (m2, m4, m5), local and presence-only

**Status:** DESIGN rev 2 — Fable + Neon blind reviews (both NEEDS REWORK on rev 1) applied; pre-dispatch proofs done 2026-12-09; next: re-review, then intents
**Parent:** `docs/plans/adversary-checks-harness-bootstrap.md` (slice order item 2, operator 2026-12-09: "yes")
**Project:** OOB — `wilddog64/adversary-checks` (private), `main` `84f4885` (+ `adc-s1e` one-read digest, PR #3)
**Operator go to start:** 2026-12-09, "go ahead to start next 3 steps"
**Risk:** high — the check opens files that hold real credentials on the operator's own Macs

## Goal

Answer, per Mac, "what would an AI attacker that lands a shell on this laptop find in the first minute?" (the ARTEX
playbook harvests plaintext tokens, keys and CLI logins first: `docs/security/threat-intel/2026-12-09-artex.md`).
Report **presence, rule and location only**: never a value, a fragment or a hash of one; nothing leaves the machine
but the result file the operator chooses to share.

## What this is and is not (honest limits, per review)

- The host allowlist (`scutil --get LocalHostName` must be an `own-host` row) is an **accident guard**: it stops the
  tool running by mistake on a machine that is not ours. It is not abuse control — LocalHostName is settable and a
  leaked repo is editable. The real limits are: a fixed path list, no value output by construction, no network, no
  remote target, and no option that widens any of them.
- Exception to the parent's "untrusted tools never run on a laptop": the pinned, checksum-installed gitleaks
  (`tools/gitleaks`, from `adc-s1d`) and the system `/usr/bin/ssh-keygen` run locally, sandboxed (below).
- `gh` scopes (old L4) are **dropped**: no offline source exists; reading scopes means calling GitHub with the token
  (using the credential). Only "token stored in plaintext `hosts.yml`" remains, under L1.

## Proofs (Claude, m4-air, 2026-12-09 12:35–12:45Z; gitleaks 8.30.1 darwin_arm64 checksum = TOOLS.md; macOS ssh-keygen; synthetic files and test-only keys in the scratchpad, network denied with `sandbox-exec`; token values never printed — counts only)

**P1 — `gitleaks stdin`** (`--config <repo>/gitleaks.toml --no-banner --log-level error --exit-code 99`):

| Case | Result |
|---|---|
| file with a `ghp_` token on stdin, `-f json -r -` | rc 99, 1 finding, `File` = `""` (the harness supplies the path), `Secret`/`Match` = `REDACTED`, token absent from stdout+stderr |
| clean input | rc 0, `[]` |
| template `{{ range . }}{{ .RuleID }} {{ .StartLine }}\n{{ end }}`, `-f template -r -` | rc 99, stdout `github-pat 2`; **without `--redact` too**, token absent — the output cannot carry a value |
| json report written to a file **without** `--redact` | token present in the file (2×) — so no report file, ever |
| all disk writes denied (`deny file-write*` on /private/tmp, /private/var, /Users) | rc 99, works: no file needed |
| `.gitleaksignore` holding the finding's fingerprint in the cwd | **rc 0, finding suppressed** → run with cwd = an empty temp dir |
| 60 MiB input, token at the end, `--max-target-megabytes 50` | rc 99, still found (stdin ignores the cap) → the harness enforces its own size cap |
| docker `config.json` with base64 `auth` | `generic-api-key`, `github-pat` |
| kubeconfig `token:` (64 hex) | `generic-api-key` |
| `~/.vault-token` style `hvs.` token | `vault-service-token` |

**P2 — `/usr/bin/ssh-keygen -y -P "" -f <key>`** (env `PATH=/usr/bin:/bin` only, stdin `/dev/null`):

| Key | rc | stderr (internal only, never stored) |
|---|---|---|
| OpenSSH, no passphrase / PEM RSA no passphrase / PKCS#8 no passphrase | 0 | empty |
| OpenSSH / PEM / PKCS#8 (`BEGIN ENCRYPTED PRIVATE KEY`) encrypted | 255 | `incorrect passphrase supplied to decrypt private key` |
| corrupt file | 255 | `@@@@` banner (different text) |
| unencrypted key at mode 0644 | 255 | `UNPROTECTED PRIVATE KEY FILE` banner — **looks like "protected" by rc alone** |

**P3 — `/usr/sbin/scutil --get LocalHostName`:** m2 `m2-air`, m4 `m4-air`, m5 `m5-air`.

## Design

Scope:
- `targets.toml` gains `[[host]]` rows `{name, kind = "own-host"}` for m2-air, m4-air, m5-air.
- `scope.py` validates per kind: `own` rows need `owner`/`name` (unchanged); `own-host` rows need an ASCII hostname
  matching `^[a-z0-9-]{1,63}$`; any other kind is refused.
- `secret-exposure` accepts only `own`, and `laptop` accepts only `own-host`. `--all` never iterates hosts.

CLI and environment:
- Run as `python3 -I bin/adversary-checks run laptop`, with no arguments: no `--home`, `--path` or `--host`, ever.
- Home comes from `pwd.getpwuid(os.getuid()).pw_dir`, never `$HOME`; tests inject it by function parameter only.
- The host name comes from `/usr/sbin/scutil --get LocalHostName` (absolute path, scrubbed env). Any failure → rc 3,
  with no scanner or ssh-keygen exec.

Pre-flight, before any credential file is opened:
- `tools/gitleaks` must be a non-symlink regular file whose SHA-256 equals a new `TOOLS.md` binary-digest row, and
  `version` must print `8.30.1`.
- `gitleaks.toml` must be a non-empty, non-symlink regular file.
- Any failure → outcome `error`. `ADC_GITLEAKS` is not honoured by this check.

Children:
- Every child runs under `sandbox-exec` with network denied and file writes allowed only to `/dev/null` (profile is a
  module constant).
- Child env is `PATH=/usr/bin:/bin` only; `GITLEAKS_CONFIG*`, `SSH_AUTH_SOCK`, `SSH_ASKPASS*` and `DISPLAY` are absent.
- `stdin` is the target fd (L1/L2) or `DEVNULL` (L3). `start_new_session=True`, so no controlling terminal is attached.
- The working directory is a fresh empty `mkdtemp` dir, so no `.gitleaksignore` is found.
- `timeout=60`.

### Checks

| Id | Targets (fixed, relative to the home dir; absent → skipped silently) | How |
|---|---|---|
| L1 | `.zshenv .zshrc .zprofile .zlogin .bashrc .bash_profile .profile .netrc .npmrc .pypirc .git-credentials .gitconfig .docker/config.json .aws/credentials .aws/config .config/gh/hosts.yml .kube/config .vault-token .config/argocd/config .cloudflared/cert.pem .terraform.d/credentials.tfrc.json .codex/auth.json .config/gcloud/application_default_credentials.json` | open each file safely, then one sandboxed `gitleaks stdin` per file with the two-field template; findings = `{check, path: "~/<listed path>", rule, line}`. Plus **presence findings** for files that hold credentials with no regex prefix: `.netrc`, `.git-credentials`, `.aws/credentials`, `.pypirc`, `.vault-token`, `.cloudflared/cert.pem`, `.codex/auth.json`, gcloud ADC → `{check, path, state: "present-plaintext-credential-file"}` when non-empty |
| L2 | `.zsh_history .bash_history .python_history .node_repl_history .psql_history` and `.zsh_sessions/*.history` (the one glob: direct children only, regular files) | same as L1 |
| L3 | regular files directly in `.ssh/` whose first ≤64 bytes start with `-----BEGIN` and contain `PRIVATE KEY` | `lstat` first: mode & 0o077 ≠ 0 → `bad-perms`. Else sandboxed `ssh-keygen -y -P ""`: rc 0 → `no-passphrase` (key type `sk-*` from the `.pub` sibling, if any, → `no-passphrase-hardware` noted separately); rc ≠ 0 and stderr contains `incorrect passphrase supplied` → `protected` (not a finding); anything else → `unknown` → outcome `error` |

Opening files safely:
- Every component under the home dir is opened with `O_NOFOLLOW` (an `openat` walk from the home fd).
- The leaf is opened with `O_RDONLY|O_NOFOLLOW|O_NONBLOCK`, then `fstat`-checked: regular file, owned by the uid,
  size ≤ 64 MiB.
- That fd is the child's stdin, so file bytes never enter Python except L3's 64-byte header.

What each skip means:
- A symlink anywhere in the path (common with dotfile managers, e.g. a `zshdotfiles` checkout) is recorded as
  `skipped-link` and makes the outcome **`incomplete`**, never `pass`.
- The same applies to a non-regular file, another owner or an oversize file (`skipped-<reason>`).
- `ENOENT` is a silent skip. `EACCES` makes the outcome `error`.

Output parsing:
- Template output is parsed line by line. `rule` must be in a pinned id list: every gitleaks 8.30.1 default rule id,
  frozen into `adversary_checks/rules_8_30_1.py` from a pre-dispatch capture. `line` must be an int.
- Any other line → `error`. The report's `File` is never used.
- Exceptions are reported by class name only, never `str(exc)`.

Result:
- One file, `results/<UTC>-laptop-<LocalHostName>-<8hex>.json` (0600, atomic). It holds the existing keys plus
  `checks` (per-check outcome), `findings`, `skipped` and `targets_sha256`, from `load_default_scope_and_digest()`.
- Overall outcome: `error` > `findings` > `incomplete` > `pass`.
- Exit codes: 0 pass, 1 findings, 2 error, 3 refused, 4 incomplete.
- stdout prints counts only. The result maps where secrets sit: the README tells the operator to delete it after fixing.

## Files (when it becomes a dispatch spec; worker split decided then)

`adversary_checks/checks/laptop.py`, `adversary_checks/rules_8_30_1.py` (new); `adversary_checks/scope.py`,
`adversary_checks/cli.py`, `targets.toml`, `TOOLS.md` (binary digest row), `README.md`; tests `tests/test_laptop.py`
(new), `tests/test_scope.py`, `tests/test_cli.py` (existing tests that change: listed then by name).

## Test design (offline)

- Fake home under `os.path.realpath(mkdtemp())`. The fixture asserts it is not `pwd.getpwuid(...).pw_dir`. `TMPDIR`
  points into the fixture root, which is snapshotted after each run (nothing left behind).
- Planted files are built at runtime: a canary token in `.zshenv` and in a history file; test-only keys generated by
  `ssh-keygen` in the fixture (unencrypted 0600, encrypted, unencrypted 0644, corrupt); a symlinked `.zshrc`; a
  symlinked `.ssh` dir; a FIFO in `.ssh/`; an oversize file.
- Leaky fake gitleaks (ignores `--redact`; puts the canary in stdout, stderr, the rule field and a made-up `File`) →
  canary absent from the result, process output and fixture tree; a non-pinned rule → `error`.
- Exec ledger records argv: every child argv starts with `/usr/bin/sandbox-exec -p <profile>`; cwd is an empty dir; env
  keys exactly the allowed set even with `HOME=/elsewhere`, `GITLEAKS_CONFIG`, `SSH_ASKPASS` set in the test env.
- Host refusal: fake `scutil` printing `other-mac` → rc 3, ledger empty, no file opened (an `open` audit hook records
  every Python `open`, scoped by flag).
- Socket audit hook (scoped) silent for Python. Child network: one live control in E2 (sandboxed `curl` must fail).

## Acceptance (draft for re-review)

```yaml
must:
  - id: M1
    text: On an allowlisted Mac, a planted token in a listed file is reported with rule, ~/path and line only, and a non-empty plaintext credential file is reported as present.
  - id: M2
    text: An SSH private key with no passphrase or with group/other permissions is reported by file name; an encrypted 0600 key is not.
  - id: M3
    text: A fake home with no listed files gives outcome pass; one with a symlinked listed file gives incomplete.
must_not:
  - id: N1
    text: Any secret value or fragment appears in the result, the process output, or any file left behind, even when the scanner ignores --redact and puts the value in the rule or file fields.   # invariant (new code); mutants: use the report File; accept any rule string; ssh-keygen stdout to PIPE and stored
  - id: N2
    text: Any scanner, ssh-keygen or file open happens on a host whose LocalHostName is not an own-host row, or when scutil fails.   # invariant; mutant: host check after the first exec
  - id: N3
    text: A child process runs without the network-denying sandbox, with an inherited env, or in a cwd that holds files.   # invariant; mutants: drop sandbox-exec; os.environ copy; cwd = home
  - id: N4
    text: A symlink anywhere in a listed path is followed, or a skip yields outcome pass.   # invariant; mutants: drop O_NOFOLLOW on a parent component; skipped-link → pass
  - id: N5
    text: A scanner or ssh-keygen failure, an unknown ssh-keygen result, or a scanner whose binary digest or version differs gives outcome pass or findings.   # invariant; mutants: rc != 0 → protected; skip digest check
evidence:
  - id: E1a
    kind: offline
    proves: [M1, M2, M3]
    intent: "(draft) Shows with a fake home folder that the check finds a planted token, a plaintext credential file and an unprotected SSH key, reports only where they are, and says 'incomplete' rather than 'pass' when it had to skip a linked file."
  - id: E1b
    kind: offline
    proves: [N1, N2, N3, N4, N5]
    intent: "(draft) Shows that the value never appears anywhere even when the scanner misbehaves, that nothing runs or opens on a machine not on our list, that the helper tools run with no network and a clean environment, that links are never followed, and that any tool problem is reported as an error."
  - id: E2
    kind: live
    proves: [N3]
    intent: "(draft) On each of our three Macs, the operator runs the check in a terminal and keeps the result file; the summary shows counts only, a sandboxed network call made by the same profile fails, and the operator shares only the counts or the file as they choose."
```

## Open for re-review

1. Is `incomplete` (exit 4) the right call for dotfile-manager symlinks, or should links that resolve inside the home
   dir to an owned regular file be allowed (Neon option B) so `.zshenv` from a dotfiles checkout is still checked?
2. Is the frozen rule-id list the right defence against a scanner putting a value in `RuleID`?
3. Anything still able to reach Claude's context? (The operator runs E2; Claude reads only what the operator shares.)
