# Blind review: plan 4 alert intake, rev 2 (umbrella + children A, B)

Reviewer: Fable. Read-only; no files edited, no network, Keychain or live systems. One local `python3 -I` experiment against `scripts/lib/webhook/redact.py` with made-up inputs.

## Verdicts

- **Child A (bugdraft helper): NOT READY** — two blocking defects (A-1, A-2), both small spec fixes.
- **Child B (webhook trigger): NOT READY** — three blocking defects (B-1, B-2, B-3), plus it inherits A-1.
- **Umbrella:** the operator flow in its diagram cannot complete as written (U-1).

---

## BLOCKING

### A-1. The final whole-document scrub can delete a closing fence, so untrusted text ends up outside its block (breaks N2/M3)
- Spec: child A `:98` ("the whole document goes through `scrub(...)` once more"); umbrella `:43-44`.
- Cause: several shared patterns let `\s*` or `\s+` run across a newline before `\S+`: `scripts/lib/webhook/redact.py:11-14` (`_KEY_VALUE_RE`), `:15` (`_BEARER_RE`), `:16` (`_BASIC_RE`), `:27` (`_KUBECONFIG_DATA_RE`).
- Reproduced: a section text ending in `password=`, `my token:`, `api_key =`, `note Bearer`, `auth: Basic` or `client-key-data:` is unchanged by the per-section scrub. In the rendered document the next line is the closing fence, and the final pass replaces it with `***REDACTED***`. All six cases ate the fence.
- Effect: fence parity flips. The next section's opening fence closes the block, and the Diagnostics and Model diagnosis text (kubectl output and model reply, both attacker-influenceable) render as live Markdown. A line `## Priority: P0` or `**Status:** ...` there becomes a real heading or header in the draft and in the promoted doc.
- An attacker needs only a `description` annotation ending in `password=`; it is the last line of the Alert section (child B `:59-60`). Ordinary text ending in "Bearer" or "token:" does it too.
- Fix (either):
  1. Drop the whole-document pass and scrub each helper-rendered field explicitly (`scrub` before `safe_token`/`slugify` for title, slug, source, key).
  2. Keep it, but afterwards check that every line outside a fence equals the helper's own skeleton and the fence lines are unchanged; on a mismatch, replace section bodies with a fixed "withheld" line.
- Add a test with each of the six endings above, asserting the heading and fence line sequence is unchanged.

### A-2. Several `must_not` mutants are not caught by the test they name
- **M-c** (drop the final pass) "red on 6" (child A `:250`, test 6 at `:167`). A token split as `ghp_` in one section and its tail in the next is never rejoined: fence and heading lines sit between them. In my experiment the whole-document pass left that document unchanged. Test 6 passes with or without the final pass, so M-c stays green.
- **M-h** (heading not validated) "red on 4 and 5" (`:253`). Neither test 4 (`:165`) nor test 5 (`:166`) passes a bad heading and expects `ValueError`. No test does.
- **M-l** (`O_EXCL` dropped) "red on 18" (`:256`). Test 18 (`:179`) covers a bad slug and a missing `docs/bugs`. The pass-1 glob already refuses any existing `*-<slug>.md`, so M-l is an equivalent mutant as specified.
- **M-a** "red on 2, 6, 12": test 6 uses `extra_redact` with the word `SECRET`, so skipping `scrub_credentials` does not turn it red. It holds for 2 and 12 only.
- **M-o** (no flock) "red on 13": two processes making 20 drafts each is a probabilistic race and can pass without the lock.
- Fix:
  - Add to test 5 a hostile heading (`"x\n## Priority"`) that must raise `ValueError`.
  - Retarget M-c at a title or source canary in test 12, or drop it along with the final pass (A-1).
  - Drop M-l, or add a test that plants the target file between the pass-1 check and the write.
  - Make test 13 deterministic: hold `ledger.lock` in the test and assert `create_draft` blocks.

### B-1. The prior-art step is not "no network, no Keychain, no cluster", and its behaviour under launchd is unproven
- Claims: umbrella `:39`; child B `:44-45`, `:162`; child A `:12`, `:37-40` ("No live capture is needed").
- What `scripts/find-similar-docs.py` actually does through `hermes.prior_art.search` (`scripts/lib/hermes/prior_art.py:795-813`):
  - sends the query text to `https://generativelanguage.googleapis.com` (`prior_art.py:43`, `:668`);
  - reads the embeddings key from the environment, then the Keychain via `security find-generic-password ... -w` with a 30 s timeout per item (`prior_art.py:412-420`), then hub Vault;
  - runs `kubectl exec` psql into the vectordb pod (`prior_art.py:731-743`);
  - runs `git -C ROOT branch --show-current` (`scripts/find-similar-docs.py:35-43`).
- Consequences in the webhook:
  - Alert-derived text (alertname plus display name) leaves the host to a third-party API on every new draft.
  - The Contract readers statement at child B `:162` is false.
  - A 15 s outer timeout against 30 s Keychain attempts in a launchd context likely means every draft waits 15 s and records "unavailable". The spec owes proof here and treats it as settled.
- Fix: the webhook path should not run prior art. Have `intake_alert` pass `prior_art=lambda q, r: []` and render "not run by the webhook; run `make find-similar-docs` at promote". Alternatively run it in `bin/k3dm-bugdraft show/promote` on the operator's machine. If it stays in the webhook, correct the claims, list the readers (embeddings key, vectordb, Vault path), and add a live proof from the hub under launchd.

### B-2. Test 19 cannot work as written
- Test 19 (child B `:133`) replaces `bugdraft.subprocess.run` with a recorder.
- Child A fixes the signature as `default_prior_art(query, repo_root, *, run=subprocess.run)` (`:64`) and `create_draft(..., prior_art=default_prior_art, ...)` (`:67`). Both defaults are bound at definition time, so the patch never reaches the call.
- `_intake_alert` (child B `:79-88`) has no injection point, and child B may not edit `bugdraft.py` (`:175`).
- Fix in child A: `run=None`, resolved to `subprocess.run` at call time. Or adopt the B-1 fix and delete test 19.

### B-3. Test 15 contradicts Change §1 step 4
- Test 15 (child B `:129`) asserts a 1-minute-old alert leaves `K3DM_BUGDRAFT_DIR` not created.
- Step 4 (`:68`) calls `record_episode` for every non-excluded alert with a valid fingerprint and `startsAt`, before `eligible`. That writes `episodes.json` and creates the directory (`:53-55`). It has to, or the "3 distinct starts in 7 days" rule never sees the earlier starts (test 5, `:117`).
- A worker must fail test 15 or break recurrence.
- Fix: test 15 asserts no `drafts/` directory and no ledger, only `episodes.json`. Reword M-p/N4 the same way. Test 12's list (`:124`) is consistent and can stay.

---

## SHOULD

### Umbrella / operator flow
- **U-1. No path from a hub draft to a promote on the working machine.**
  - Drafts are written on the hub (child A `:151`, child B `:103`). The how-to says to copy with `ssh <hub> 'make bugdraft-show ID=<id> RAW=1'` and not to promote on the hub checkout.
  - `promote` needs the draft file and ledger entry in the local intake directory (child A `:105-107`), and there is no `import` command. The umbrella diagram (`:25`) therefore dead-ends.
  - Child A's E2 (`:272`) uses a synthetic local draft, so it would not notice.
  - Fix: add `bin/k3dm-bugdraft import` (reads stdin, re-scrubs, validates the skeleton, writes a local draft plus ledger entry) with a test, or state that promote runs on the hub and how the file reaches the working tree.
- **U-2. Hub activation step is incomplete.** Umbrella `:9`, `:80` and child B E2 (`:221`) say only `make restart-webhook`. The hub reads `deploy/hub`, so `make hub-deploy REF=<sha>` after a `make hub-promote-status` check must come first.
- **U-3. E2 may be uncollectable.**
  - E2 asks for `K3DM_INTAKE_MIN_FIRING_MINUTES=1` "for one run", but the plist sets none of these variables (child B `:159`) and no mechanism is given. An alert that is already firing passes 30 minutes anyway, so drop the override.
  - All 26 captured alerts are `tier: upstream` and excluded. E2 needs a real non-upstream ArgoCD or Trivy alert to be firing; say what happens if none is.

### Child A
- **A-3. Title, slug, key and source are not stated as scrubbed before `safe_token`/`slugify`.**
  - Spec `:54-56`, `:68`, `:74-79`. A `ghp_...` value survives `safe_token` unchanged.
  - A lower-case token-shaped value in the slug survives `slugify` into the id, the file name, the ledger and the Slack line (child B `:71-72`).
  - Test 12's "no literal appears" is defeated by lower-casing and by `:` turning into `-`, and it is unclear whether file names count.
  - Fix: specify `slugify(scrub(slug))` and `safe_token(scrub(title))`; store `sha256(key)` in the ledger (a scrubbed key can collide two episodes onto one marker); have test 12 scan file names and compare case-insensitively against the secret part only.
- **A-4. Slug recovery from the id is ambiguous** (`:108`: "the id without its date and numeric suffix"). Slug `web-2` cannot be told from slug `web` with collision suffix `-2`. Store `slug` in the ledger entry and read it from there.
- **A-5. The promote body is specified two ways.** `:112-113` says "the draft body from the notice line on"; test 15 (`:176`) says `## Prior art (advisory)` is not copied. Say "from the notice line to just before the last line equal to `## Prior art (advisory)`". Use the last occurrence, because that heading can also appear inside a fenced block.
- **A-6. Hidden-character list is too narrow** (`:57-58`).
  - Missing: Unicode tag characters U+E0000-E007F (the usual invisible-instruction channel for a model reader), U+2028/U+2029 (split by `str.splitlines()`, so they can forge a line start for any line-based parser, including promote and test 4), U+00AD, U+180E.
  - Fix: drop every character of category `Cf`, `Cc` (except `\n`, `\t`), `Co`, `Cs`, `Zl`, `Zp`.
- **A-7. The Makefile pattern prescribed is itself shell interpolation** (`:145-146`).
  - `BUGDRAFT_ID="$(ID)"` places the value inside a double-quoted shell string, so a value with a double quote or a backtick executes.
  - Test 22's value `$(id)` is expanded by make to nothing before the shell sees it, so it does not test this.
  - `Makefile:1755` is not an "env pass-through"; it uses `Q_B64`. The env pattern in the repo is `Makefile:1759-1760` (`"$$FLAG"`).
  - Fix: use `"$$ID"` (command-line make variables are exported to the recipe) and add a quote and a backtick case to test 22.
- **A-8. Blocking `flock` with no timeout** (`:101`; same for `episodes.lock`, child B `:53`). A stuck lock holder hangs the analyze thread before the Slack post, which the `except Exception` wrapper cannot catch, so M5 fails. Use `LOCK_NB` with a bounded retry of about 5 s, then raise.
- **A-9. Pass-1 glob `*-<slug>.md` over-matches** (`:109`). Slug `crash` matches `...-pod-crash.md`. Match `[0-9]{4}-[0-9]{2}-[0-9]{2}-<slug>.md`.

### Child B
- **B-4. `alert["startsAt"]` raises `KeyError`** (`:67`). The existing routing tests' alerts have no `startsAt` (confirmed: no `startsAt` in `scripts/tests/bin/*.py`), so each would log `intake skipped: KeyError` instead of taking the clean path that `:138` describes. Use `alert.get("startsAt")`.
- **B-5. The `intake draft-limit` log cannot be written.** `:71` says the caller logs it, but `intake_alert` returns `""` for both draft-limit and seen-again, and the `_intake_alert` body at `:79-88` has no such log. Return `(line, reason)` or pass a `log` callable.
- **B-6. N1/N2 mutants are ill-defined** (`:199`, `:202`).
  - M-b and M-c mutate child A code, which this child may not edit.
  - M-c's "split-token case is in 11 (it is)" is untrue; test 11 (`:123`) has none.
  - M-d and M-e are equivalent mutants: the spec already passes the unscrubbed name to `create_draft`, which applies `safe_token` to the title again.
  - M-g is child A's code.
  - Replace with mutants in `alert_intake.py`: drop `extra_redact`, put `display_name` or `alertname` in the returned line, include `generatorURL`, use the raw alertname in `slug` without `slugify`.
- **B-7. Test 18 does not say how the registered secret is registered.** It needs `wh._register_secret(...)` and must restore `_REDACT_VALUES`/`_REDACT_PATTERN` afterwards (module globals, `bin/k3dm-webhook:1383-1384`), or it leaks into later tests.
- **B-8. A flapping alert drafts on every episode after the third** (`:56`, `:69`). The key includes `startsAt`, so each new start is a new draft and Slack line, up to 200. Consider one waiting draft per fingerprint for the `recurring` reason.
- **B-9. The canary set has no Slack webhook URL shape**, although the dependency fix covers tokens and webhook URLs (commit `2ae0bdb4` subject). Add one, assembled at runtime, to tests 11, 18 and child A test 12.

---

## NIT

- Line references are off:
  - `REPO_ROOT` is `scripts/lib/webhook/config.py:21-24`, not `:19-22` (child A `:211`, child B `:20`, `:160`).
  - `_redact_secrets` ends at `bin/k3dm-webhook:1435`, not `:1432`.
  - The alertname matcher value is `alertmanager-config.yaml:13` and the CVE routes are `:16-34`.
- Child A test 21 expects "a safe-token title" in `list` output, but the `list` format (`:132`) has no title.
- Child A `:79`, "with the `-` runs kept as spaces", is unclear. Real hyphens (`argo-cd`) would become spaces; give one worked example.
- `parse_prior_art` rejects negative scores (`prior_art.py:798` allows -1..1). Harmless; say so.
- Child A test 13 uses `multiprocessing`. macOS spawn re-imports the test module; a `subprocess` running `python3 -c` is sturdier.
- Child B test 20 needs six alerts with distinct fingerprints, or they collapse to one draft plus seen-again.
- Child A `:123` uses "not yet read", which is not in the Prior art vocabulary in CLAUDE.md. Nothing enforces it today.
- `alert_intake.py` needs a one-line module docstring, or the regenerated module table shows `-` (`scripts/docs-regen.py:166-167`).
- N3 text in child A ("writes outside the one new bug doc") conflicts with `--append-recurrence`, which writes into an existing doc. Reword.
- Discarded draft files are never removed and the ledger is unbounded. That is bounded by operator action, but say so.

---

## Checked and found fine

- **Hook point:** `_run_analyze` is at `bin/k3dm-webhook:2456`, the sealed/else branch at `:2508-2544`, `message =` at `:2546`. `diagnostics` exists only in the `else`, so the `diagnostics_text` handling is right. `import datetime` is at `:5`, `_LOG` exists, `scripts/lib` is on `sys.path` at `:22`, and the import lists are at `:23-43` and `:60-63`.
- **`_redact_secrets`** covers only registered values (`:1415-1435`), so rev 2's "shared scrubber always, plus `extra_redact`" is correct.
- **Fixture claims:** 26 alerts, all `TrivyCriticalVulnerabilityDetected` / `tier: upstream` / `remediation: none` / `severity: warning`; `startsAt` has a millisecond fraction and `Z`; 16-hex fingerprint; payload `version: "4"`; annotations are `description` and `summary`. The provenance comment is at `test_webhook_analyze_routing.py:190-191`.
- **Dependency gate:** `scrub_credentials("x xoxb-123-456-EXAMPLE y")` returns the input unchanged today, so the gate correctly stops both children until the Slack fix lands.
- **Pre-commit Priority check:** `.githooks/pre-commit:15-23` refuses a new bug doc without `P0-P3`, so `Priority: TBD` blocks the commit as intended. `scripts/check-bug-status.py` accepts a Status starting `OPEN`.
- **`find-similar-docs.py`:** always exits 0; row format is at `:117-123`; `--k 3 -- <query>` parses under its argparse.
- **Fork safety:** `subprocess.run` inside the webhook has a precedent at `scripts/lib/webhook/ask_docs.py:77`, so the no-fork note at `bin/k3dm-webhook:1787-1789` is not a new risk.
- **Docs regeneration:** the `webhook-modules` and `webhook-monolith-size` generators (`scripts/docs-regen.py:142-200`) do change when child B adds a module and lines, so the regen step is needed. Child A adds no webhook module.
- **Makefile anchors:** `.PHONY` is at `Makefile:198-199` and the help line at `:2486`.
- **Slack line and existing tests:** the appended line carries only the id; the message is byte-identical when the note is empty. No existing Python test alert has `startsAt`, so none would write to the real HOME intake directory.
- **Not checked:** which Python the hub runs. The `str | None` annotations in the signatures need 3.10+ or `from __future__ import annotations`; the local interpreter is 3.13.6.
