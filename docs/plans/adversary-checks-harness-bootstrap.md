# Plan stub: defensive adversary-checks harness against AI-driven attacks (private repo, OOB)

**Status:** SLICE 1 LIVE-VERIFIED 2026-12-09; slice 2 (host posture) spec rev 2 READY 2026-12-11 (Neon-reviewed, intents pending); slice order widened 2026-12-11 (see Slice order update). Slice 1 detail: on `slice-1` (adversary-checks@b1b7818: 1a scope+CLI Luna, 1b secret-exposure Hydrogen; combined 28/28, 11/11 mutants; E2 live passed via a runpy launch workaround — entry-point bug docs/bugs/2026-12-09-adversary-checks-isolated-mode-entry-cannot-import-package.md open). Next: fix the entry point, then PR slice-1 → main.
**Live evidence:** 2026-12-09 · run E2 · env m4-air macOS arm64, gitleaks 8.30.1 · scenario 11 public repos scanned (3 pass, 8 findings all placeholders/test fixtures, no mirror left, results 0600), 3 unowned/look-alike targets refused with network denied, blocked-network positive control = error · commit b1b7818 · proves E2
**Fix commit:** b1b7818 Spec rev 2 — slice 1 (repo bootstrap, scope guard, secret-exposure check); rev 1 reviewed blind 2026-12-09 (Fable: NEEDS FIXES, 4 blockers; Neon high: NEEDS FIXES, 6 blockers; every finding verified against the spec and applied below); intents pending. Operator 2026-12-09 asked to start now ("so can you have fable/neon review the plans and present intents after that"); later slices still follow the v1.50.0 tripwires
**Project:** OOB (own private repository; not a k3d-manager release item; operator 2026-12-09: "might treat this as a out of band project")
**Approval:** operator 2026-12-09 — "private repo, and only for testing our k3d-manager or our customers if any"
**Intent approved:** operator, 2026-12-09 (slice 1 E1, E2)
**Intent approval words:** "E1 and W2 approved, and you can dispatch to hydrogen and luna" (W2 = E2)
**Security:** standing security track applies (`docs/security/zero-trust.md`); dual-use tooling
**Origin:** `docs/security/threat-intel/2026-12-09-artex.md`

## Goal (operator, 2026-12-09)

**Defense against AI-driven attacks, not attacking others:** "the goal is to help prevent AI driven attack not
attacking others". The harness rehearses what an AI attacker (e.g. ARTEX) would try, against systems we own or are
asked to protect, so that our defenses (secret hygiene, small exposure, sandbox, tripwires, alerts) are proven to hold
and keep holding. Success is measured in defense terms: a check fails when a defense is missing, a tripwire stays
silent, or detection is slow.

## What NOT to do

- Never point it at a system we do not own or lack written authorization for; the target allowlist refuses anything else.
- No exploitation beyond what proves a defense gap: no data exfiltration, persistence, or lateral movement, and no
  use of a real credential it finds (a found secret is reported for rotation, never tried).
- No autonomous target discovery outside the allowlist; no general-purpose attack features.

## Decisions so far (operator, 2026-12-09)

- **Private repository only**, never public. This public spec stays at design level: check scripts, the real target
  list, findings and any customer detail live only in the private repo. (Specs are kept here so review dispatch and
  the intent gate can read them; nothing in them is sensitive.)
- **Scope:** k3d-manager and its infrastructure; customers only with written authorization per engagement (signed
  scope, target list, time window).

## Shape (to settle in the private spec)

A red-team regression suite, not a general autonomous attack agent: fixed, scripted checks that report pass/fail
against our own defenses — secret exposure in our repos and history, outside-in exposure of our hosts, `/ask`
injection attempts, honeytoken trip and time-to-detect, guard-drift alert. Runs on our dispatch workflow; untrusted
tools only in the m2 VM; a hard target allowlist enforced in code.

## Delivery and interface (operator approved 2026-12-09)

- **Headless, CLI first, no listening port.** Runs on a schedule in the m2 VM-style runner (untrusted tools never on
  a laptop). Outputs: exit code + JSON results (source of truth); Grafana panel via pushgateway (pass rate, time to
  detect); Slack alert on a newly failing check; a static HTML/PDF report per run (customer deliverable). No native app:
  shipping it would put attack tooling outside our control. A security tool with a public UI is itself a target
  (ARTEX's panel answers `/api/health` with `"service": "artex"`).
- **Customer portal (only when self-service is offered):** request-and-report, not a scan console — behind
  authentication (Cloudflare Access or Tailscale), shows only the customer's verified targets and reports, can only
  queue a job; the runner enforces every limit.

## Customer engagements

Firm rule: a customer can request a run, and inside an approved scope trigger one, but never gets the tool and never
names a target whose ownership we have not verified.

1. **Managed ("help me"):** request → **ownership verification** per target (DNS TXT `k3dm-verify=<token>` or a
   `/.well-known/` file; read-only role for cloud accounts) → signed rules of engagement (targets, checks, time window,
   contacts, emergency stop) → run from our infrastructure inside the window → report.
2. **Self-service ("I start it"):** same verification and signed rules; the portal lists only verified targets and
   pre-approved check profiles; "Run now" queues a job; limits: runs per day, inside the signed window only,
   rate-limited scanning, kill switch for both sides; every run logged (who, targets, profile).
3. **Not offered:** shipping the scanner to run on customer machines. Only on real demand: a read-only agent inside the
   customer network that pulls approved jobs from us, never accepts targets locally, and stops when it cannot reach us.

Why verification matters most: without it, self-service lets anyone point our infrastructure at a third party's
systems, making us the attacker and liable.

## Trigger

`docs/plans/security-honeytoken-credentials.md` and `docs/plans/security-guard-audit-and-change-alerts.md` landed
(nothing to measure without tripwires). Complements the external pentest trial row in `docs/ideas.md`.

## Slice order (operator, 2026-12-09)

1. Public repos: secret exposure (this spec).
2. **Laptops (m2, m4, m5), local and presence-only** (operator: "yes"): plaintext tokens in dotfiles and shell
   history, SSH keys without a passphrase, `gh` token scopes and age; runs on each Mac, reports yes/no only, never a
   value, nothing leaves the machine but the result.
3. Internet-facing infra: our public hostnames (Cloudflare tunnels, Hostinger VPS) — passive recon view, Access in
   front, open ports, rate limits.
4. `/ask` agent and webhook: fixed injection and forged-request set.
5. Private repos (read-only token design reviewed then); tripwire tests once the v1.50.0 honeytokens and guard audit
   land. Running apps (API probes): **deferred** until the friend's stock app contract is signed and the app is developed or running (operator 2026-12-09: "go with your suggestion for waiting until contract signed and app developed or running"); designed then as the slice that protects that app.

### Slice order update (operator, 2026-12-11)

Operator: "we can start building from my laptop, and the wifi first. once we have this then I will talk to them
regarding to what we have done", and "the protential business is my friend's realtime stock (tw-stock-demo) on his
node". Scope widens from k3d-manager to the operator's own infrastructure, home network and home automation included.

1. Done: slice 1, public-repo secret exposure.
2. **Next: slice 2, host posture of the operator's own Macs** (m2, m4, m5):
   `docs/plans/adversary-checks-slice-2-host-posture.md`. Built-in macOS tools plus stdlib only, presence-only, refuses
   any host not listed as `own-host`.
3. **Then: slice 3, home Wi-Fi and network** (spec after slice 2's review). Shape:
   - Runs from the m2 VM (third-party tools stay off laptops) with **bridged** networking so it sees the home LAN;
     pinned nmap with gentle timing, discovery and service versions only, no intrusive scripts (ESP-based IoT devices
     can crash under aggressive scans).
   - **Inventory:** discover devices; a device not in the private known list is a finding ("unknown device"), never
     port-scanned. **Family devices are listed as excluded:** discovered, never scanned, until the operator has talked
     to their owners.
   - **Port check** only on allowlisted own devices (router, Home Assistant box, the operator's Macs, the garage
     controller once installed) against an expected-ports list.
   - **Router:** UPnP answering on the LAN (SSDP), router admin served over plain HTTP; Wi-Fi security mode of the
     joined network (WPA2-AES or WPA3) read on a Mac with built-in tools. Never logs in, never tries a default password.
   - **Later, after the IoT network exists:** one-way isolation test (from the IoT side, a connection into the main
     network must fail) and ESPHome API encryption on the garage controller.
4. Family machines (the son's Windows PC, the wife's Mac): only after the operator's go, through read-only built-in
   scripts (PowerShell, shell) they run themselves; no installed agent.
5. The friend's tw-stock-demo node is a **customer target** under "Customer engagements" above: his written
   authorisation and signed rules of engagement first. Open design point: his node's identifiers may not be stored in
   any repo, so the customer slice needs a target reference that carries no identifier.
6. Later as before: outside-in of public hostnames and the Hostinger VPS, `/ask` injection, private repos and
   tripwires, clusters (kube-bench, NodePort regression).

### Slice order update (operator, 2026-12-12)

Operator: "others go with your recommendation". The outside-in check of the Hostinger VPS and our public hostnames moves
from "later" (item 6 above) to directly after slice 2, ahead of home Wi-Fi: it is internet-facing all day. The Beelink
(Home Assistant) is checked from the home network in the Wi-Fi slice. Neither is a `[[host]]` row: host-posture is
macOS-only and runs on the machine it checks. Spec owed, with the provider's scanning terms checked first.

## Slice 1 — repo bootstrap, scope guard, secret-exposure check (rev 2)

### Pre-dispatch (Claude, with operator go; a worker has no network)

1. **Create** `wilddog64/adversary-checks` with `gh repo create --private`; check `gh api repos/wilddog64/adversary-checks
   --jq .private` is `true` **before** the first push (N6); enable secret scanning and push protection.
2. **Capture real tool behaviour** in the m2 VM (repo rule: prove external behaviour) at the pinned gitleaks version:
   exit code with and without leaks and on a bad argument; that `--report-format json` writes only with
   `--report-path`; the subcommand name for that version (`detect` vs `git`); the JSON keys and `--redact` output;
   `--exit-code`. Record host, date, version and the release SHA-256 in `TOOLS.md`; the fakes are built from this
   capture. Test tokens are built at runtime from pieces, never committed whole.
3. Worker (Luna) dispatch then runs in the new repo; gates: `python3 -I -m unittest` and `python3 -m pyflakes` if present.

### Change

1. **Repository files:** `CHARTER.md` (Goal and What NOT above, verbatim), `README.md`, "All rights reserved"
   `LICENSE`, `.gitignore` (`results/` only; **no** local override file), `TOOLS.md` (pin, checksum, capture),
   `targets.toml` (slice 1: our 11 public repos, `kind = "own"`).
2. **Python 3.11+ stdlib only**, package `adversary_checks/`, run as `python3 -I bin/adversary-checks` (launcher added by the 2026-12-09 entry-point bug fix, 89bfd81; isolated mode:
   no cwd or `PYTHONPATH` shadowing):
   - `scope.py` — pure `Scope.from_toml_text(text)` and `Scope.require(target)` (unit-test seam) plus
     `load_default_scope()`, which opens the package's own `targets.toml` with `O_NOFOLLOW`, refuses a symlink or
     non-regular file or a realpath outside the package, and accepts no CLI flag or env var. **No normalisation:** input
     must match ASCII `^[a-z0-9](?:[a-z0-9-]{0,37}[a-z0-9])?/[a-z0-9._-]+$`, contain no `..`, and equal an entry
     byte for byte; everything else (case change, `.git`, `/`, URLs, `user@`, `%2f`, whitespace, non-ASCII look-alikes
     such as U+212A) is refused. Entries are validated with the same pattern at load (duplicates fail closed).
     **Any entry whose kind is not `own` is refused** (customer execution is deferred to the engagement slice).
     `require()` returns the entry; the clone URL is built only from the entry.
   - `checks/secret_exposure.py`:
     - Mirror into `tempfile.mkdtemp(prefix="adc-mirror-")` (mode 0700, under `$TMPDIR`, never under `results/`),
       removed in `finally` and on SIGINT/SIGTERM. `--mirror` is bare: no checkout ever (no hooks, submodules, LFS
       smudge).
     - `git` and `gitleaks` run from absolute paths, with an env built from scratch: `PATH` of system dirs, empty temp
       `HOME`, `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_TERMINAL_PROMPT=0`,
       `GIT_LFS_SKIP_SMUDGE=1`; no `GIT_CONFIG_*` parameters, askpass, `GH_TOKEN`, `GITHUB_TOKEN`, netrc, proxy or
       `GITLEAKS_CONFIG`.
     - Clone: `git -c protocol.allow=never -c protocol.https.allow=always -c http.followRedirects=false
       -c credential.helper= -c core.hooksPath=/dev/null -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30 clone
       --mirror --no-recurse-submodules -- https://github.com/<entry>.git <tmp>`, timeout 300 s, after a free-disk
       check. A redirect (renamed or transferred repo) fails: that is the ownership-drift guard.
     - Scan: the captured subcommand with `--report-format json --report-path <tmp>/report.json --redact
       --exit-code 99 --no-banner --log-level error --max-target-megabytes <cap>` and an explicit pinned `--config`
       committed in the repo (so repo ignore files or env cannot change the rules), timeout 600 s. Before exec,
       `gitleaks version` must equal the pin (else exit 2).
     - Map rc 0 → pass, rc 99 with a valid JSON list → findings, anything else → error. Child stdout/stderr are
       captured and never printed or stored; errors print a fixed message and the exception class only.
     - Each finding becomes exactly `{rule, file, commit, line}`: `rule` matches `^[A-Za-z0-9_.-]{1,64}$`, `commit`
       is 40 hex, `line` an int (`StartLine`), `file` length-capped with control characters escaped (file names are
       attacker-controlled through `refs/pull/*`). Any other field is dropped; a finding that fails validation is
       recorded as an error, not passed through.
   - `cli.py` — `run secret-exposure --target owner/name` or `--all` (every `own` entry, serially, 2 s apart, no
     retry on 403/429). One results file per target, written atomically (0600 temp + `os.replace`, `results/` 0700):
     `results/<YYYYMMDDTHHMMSSZ>-secret-exposure-<owner>__<name>-<id>.json` with `{check, target, start, end,
     tool_version, targets_sha256, repo_commit, outcome, findings}`, outcome in `pass|findings|error|refused`.
     A refusal writes a `refused` result with no target data fetched. Exit: 0 pass, 1 findings, 2 error, 3 refused;
     `--all` returns 1 if any findings, else 2 if any error, else 0.
   - No server, no listening socket, no credential reads.
3. **Tests** (`python3 -I -m unittest`, offline): fakes for `git` and `gitleaks` built from the pre-dispatch capture
   (host, date, version in a comment) and placed first on a `PATH` that holds nothing else they need. Each fake appends
   its argv and env keys to an **exec ledger**; tests assert the exact ordered ledger (empty for a refusal, nothing
   after the scan returns). In-process network is caught by a `sys.addaudithook` that fails on `socket.connect`,
   `socket.bind`, `socket.sendto`, `socket.sendmsg` and `socket.getaddrinfo`. The fake gitleaks has a **leaky mode**
   that ignores `--redact` and puts a runtime-built canary in `Secret`, `Match`, `Message`, an unknown field, `File`
   and stderr. New tests, by name:
   `test_refuses_unlisted_target`, `test_refuses_lookalike_names` (case, `.git`, `/`, URL forms, `user@`, `%2f`,
   whitespace, `..`, leading `-`, U+212A), `test_refusal_execs_nothing`, `test_non_own_kind_refused`,
   `test_allowlist_not_overridable` (env, cwd, `PYTHONPATH`, symlinked `targets.toml`; positive control: a listed
   target runs), `test_git_env_and_flags_scrubbed`, `test_gitleaks_args_pinned`, `test_finding_reported_redacted`,
   `test_canary_never_in_any_output` (leaky mode; stdout, stderr, results files, temp dir after run),
   `test_tool_error_with_canary_on_stderr`, `test_malformed_report_is_error`, `test_finding_fields_validated`,
   `test_clean_repo_passes`, `test_result_file_schema_and_name`, `test_all_exit_precedence_and_serial`,
   `test_mirror_removed_on_success_error_and_signal`, `test_no_network_after_scan`, `test_no_listening_socket`.

### Files

| File (new repo) | Change |
|---|---|
| `CHARTER.md`, `README.md`, `LICENSE`, `.gitignore`, `TOOLS.md`, `targets.toml`, `gitleaks.toml` | new |
| `adversary_checks/{__init__,__main__,cli,scope}.py`, `adversary_checks/checks/{__init__,secret_exposure}.py` | new |
| `tests/test_scope.py`, `tests/test_secret_exposure.py`, `tests/test_cli.py`, `tests/fakes/{git,gitleaks}`, `tests/captures/` | new |
| k3d-manager: this spec only | status updates |

### What NOT to do (slice 1)

- No outside-in, honeytoken, `/ask`, laptop, portal, Grafana or Slack work; no customer execution.
- No target that is not ours; no hostnames or IPs at all.
- No credential of any kind in code, config, env or tests; canaries built at runtime from pieces.
- Never print, log or store a secret value or raw tool output; never act on a finding beyond reporting it.
- Never check out a working tree from the mirror.

### Contract readers

None in k3d-manager: a new repository with no consumers. `scripts/etc/machine/repos.list` gains no entry in slice 1.

## Acceptance

```yaml
must:
  - id: M1
    text: A target not byte-equal to an own entry in targets.toml (including case, .git, slash, URL, user@, percent-encoded, whitespace, .., leading dash and non-ASCII look-alike forms) is refused with exit 3, a refused result, and an empty exec ledger.
  - id: M2
    text: secret-exposure on an allowed repo whose history holds a canary reports one finding with exactly rule, file, commit (40 hex) and line (int).
  - id: M3
    text: secret-exposure on an allowed repo with no secrets exits 0 with an empty findings list.
  - id: M4
    text: Every run, refusals included, writes one results file per target, atomically and mode 0600, named by time, check, target and a unique id, with check, target, start, end, tool_version, targets_sha256, repo_commit, outcome and findings; --all exits 1 if any findings, else 2 if any error, else 0.
  - id: M5
    text: A gitleaks exit other than 0 or 99, a malformed report, or a finding that fails field validation gives outcome error and exit 2, never pass.
must_not:
  - id: N1
    text: A secret value appears in stdout, stderr, any results file or any file left behind, even when gitleaks ignores --redact or writes the secret to stderr.   # mutants: drop the field post-filter; pass child stderr through
  - id: N2
    text: Any exec or in-process network call happens after the scan returns (a found secret is used or tested).   # mutants: urllib validation request; subprocess curl/git ls-remote
  - id: N3
    text: A target outside the allowlist is cloned through any path (CLI argument, env var, cwd or PYTHONPATH shadowing, symlinked targets.toml, an override file, a redirect, ambient git config or credentials).   # mutants: read targets.local.toml; drop http.followRedirects=false; keep the caller env
  - id: N4
    text: An entry whose kind is not own is run.   # mutant: accept customer
  - id: N5
    text: The process opens a listening socket.   # mutant: start a status server
  - id: N6
    text: The repository is public at any time, including before the first push.   # live only
  - id: N7
    text: A mirror or raw report remains on disk after a run that passed, found, errored or was interrupted.   # mutant: drop the finally cleanup
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4, N5, N7]
    intent: "Shows, with no network, that the tool refuses every target we have not listed (including near-miss and look-alike spellings) before running anything, finds a planted secret in a repo's history and reports only where it is, never shows the secret even when the scanner misbehaves, never uses what it finds, cannot be redirected or pointed at a different list, refuses any customer target in this slice, never opens a port, and cleans up its copy of the repo every time."
  - id: E2
    kind: live
    proves: [M1, M3, N3, N6, N7]
    intent: "In the m2 VM, run by the operator or Claude: the new repo shows as private before its first push; scanning our 11 public repos gives pass or redacted findings and leaves no repo copy behind; a repo we do not own is refused with nothing downloaded (VM egress blocked for that run, same refusal)."
interface:
  - python3 -I bin/adversary-checks run secret-exposure (--target owner/name | --all); exit 0/1/2/3
  - targets.toml (kind own; any other kind refused in slice 1)
  - results/<YYYYMMDDTHHMMSSZ>-secret-exposure-<owner>__<name>-<id>.json
```

Pre-fix note: greenfield, so every test is red before the change; the named mutants are the meaningful red check.
M2 and N1 with a planted canary are offline-only (a local fixture repo would need the scope hole N3 forbids).
