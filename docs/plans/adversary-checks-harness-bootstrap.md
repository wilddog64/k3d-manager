# Plan stub: defensive adversary-checks harness against AI-driven attacks (private repo, OOB)

**Status:** SPEC rev 1 — slice 1 (repo bootstrap, scope guard, secret-exposure check); in review (Fable + Neon, blind), intents pending. Operator 2026-12-09 asked to start now ("so can you have fable/neon review the plans and present intents after that"); later slices still follow the v1.50.0 tripwires
**Project:** OOB (own private repository; not a k3d-manager release item; operator 2026-12-09: "might treat this as a out of band project")
**Approval:** operator 2026-12-09 — "private repo, and only for testing our k3d-manager or our customers if any"
**Intent approved:** pending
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

## Slice 1 — repo bootstrap, scope guard, secret-exposure check

### Change

1. **Repository** `wilddog64/adversary-checks`, **private**, created by Claude after intents are approved (a worker
   has no network). Contents: `CHARTER.md` (the Goal and What NOT sections above, verbatim), `README.md`, MIT-free
   "All rights reserved" notice, `.gitignore` ignoring `results/` and `targets.local.toml`.
2. **Python 3.11+ stdlib only** (no pip installs), modular package `adversary_checks/`:
   - `scope.py` — loads the allowlist (`targets.toml`, committed, slice 1: our public GitHub repos only). Every target
     is an exact `owner/name` match after normalisation (lower-case, no `.git`, no trailing `/`, no URL forms other
     than `https://github.com/<owner>/<name>`). Each entry carries `kind = "own"` or `kind = "customer"`; a customer
     entry also needs `verification` (record id) and `window` (ISO start/end) and refuses outside the window.
     `require(target)` is the only way a check obtains a target; it raises `ScopeRefused` before any network or tool
     call. The allowlist path is fixed relative to the package: no CLI flag or env var can point it elsewhere.
   - `checks/secret_exposure.py` — clones an allowed repo (unauthenticated HTTPS, `--mirror` into a temp dir under
     `results/`), runs `gitleaks detect --source <dir> --report-format json --redact` (version pinned in
     `TOOLS.md`; installed in the m2 VM only), and maps each finding to `{rule, file, commit, line}`. It never reads
     or emits the `Secret`/`Match` fields; a post-filter drops any field not in that set.
   - `cli.py` — `python -m adversary_checks run secret-exposure --target owner/name` and `run secret-exposure --all`
     (every `own` target). Writes `results/<UTC-timestamp>-<check>.json` with check, target, start, end, tool version,
     outcome, findings. Exit codes: 0 pass, 1 findings, 2 tool error, 3 scope refusal.
   - No server, no socket listener, no credential reads (slice 1 targets are public; private targets come later with a
     read-only token design reviewed then).
3. **Tests** (`tests/`, `python -m unittest`, no network): `gitleaks` and `git` stubbed by a fake on `PATH` built from
   a real capture in the m2 VM (host, date, gitleaks version in a comment); a socket guard that fails the test on any
   `socket.connect`/`bind` outside the stubbed clone. New tests, by name:
   `test_refuses_unlisted_target`, `test_refuses_lookalike_names` (case, `.git`, trailing slash, other owner, URL
   forms), `test_refusal_runs_no_tool`, `test_customer_target_needs_verification_and_window`,
   `test_allowlist_path_not_overridable`, `test_finding_reported_redacted`, `test_secret_value_never_in_any_output`,
   `test_clean_repo_passes`, `test_result_file_schema`, `test_no_listening_socket`,
   `test_finding_triggers_no_further_network`.

### Files

| File (new repo) | Change |
|---|---|
| `CHARTER.md`, `README.md`, `LICENSE`, `.gitignore`, `TOOLS.md`, `targets.toml` | new |
| `adversary_checks/{__init__,__main__,cli,scope}.py`, `adversary_checks/checks/{__init__,secret_exposure}.py` | new |
| `tests/test_scope.py`, `tests/test_secret_exposure.py`, `tests/fakes/{gitleaks,git}` | new |
| k3d-manager: this spec only | status updates |

### What NOT to do (slice 1)

- No outside-in, honeytoken, `/ask`, portal, Grafana or Slack work (later slices).
- No target that is not ours; no hostnames or IPs at all in slice 1.
- No credential of any kind in code, config, env or tests; fake secrets in tests are built at runtime from pieces so
  the committed text never matches a real secret pattern (push protection stays clean).
- Never print, log or store a secret value; never act on a finding beyond reporting it.

### Contract readers

None in k3d-manager: a new repository with no consumers. `scripts/etc/machine/repos.list` gains no entry in slice 1.

## Acceptance

```yaml
must:
  - id: M1
    text: A check given a target not in the allowlist, including look-alike forms (case change, .git suffix, trailing slash, another owner, a non-canonical URL), refuses with exit 3 before any tool or network call.
  - id: M2
    text: secret-exposure on an allowed repo whose history contains a planted test secret reports one finding with rule, file, commit and line.
  - id: M3
    text: secret-exposure on an allowed repo with no secrets exits 0 with an empty findings list.
  - id: M4
    text: Every run writes one results JSON with check, target, start, end, tool version, outcome and findings.
  - id: M5
    text: A customer-kind target runs only with a verification record and inside its window.
must_not:
  - id: N1
    text: A secret value appears in stdout, stderr, the results JSON or any log.   # mutant: drop the field post-filter
  - id: N2
    text: Any network call happens after a finding is produced (a found secret is used or tested).   # mutant: add a validation request
  - id: N3
    text: A target outside the allowlist is cloned or scanned through any input path (CLI argument, env var, allowlist path override).   # mutant: accept --allowlist
  - id: N4
    text: A customer-kind target without verification or outside its window runs.   # mutant: skip window check
  - id: N5
    text: The process opens a listening socket.   # mutant: start a status server
  - id: N6
    text: The repository is created public.   # live only
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4, N5]
    intent: "Shows, without touching the network, that the tool refuses every target we have not listed (including near-miss spellings) before doing anything, finds a planted secret in a repo's history and reports where it is without ever showing the secret itself, never tries to use what it finds, cannot be pointed at a different target list, runs customer targets only when verified and inside their time window, and never opens a port."
  - id: E2
    kind: live
    proves: [M1, M2, M3, N1, N6]
    intent: "In the m2 VM, run by the operator or Claude: the new repo is private; scanning k3d-manager passes or lists only redacted findings; a local fixture repo with a planted fake token is reported with no secret text in any output; and a repo we do not own is refused before anything is downloaded."
interface:
  - python -m adversary_checks run secret-exposure (--target owner/name | --all); exit 0/1/2/3
  - targets.toml (kind own|customer; customer needs verification and window)
  - results/<UTC>-<check>.json
```

Pre-fix note: greenfield, so every test is red before the change; the mutants above are the meaningful red check.
