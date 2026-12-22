**Verdict: NOT READY** — [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md) has blocking contradictions, severe false-positive redactions on common code/test identifiers, missed credential shapes in the same file, and vacuous controls that fail to kill its own `RJ-N2` mutant.

---

### Findings (mapped to Review Questions 1–6)

#### 1. Facts verification (Q1)
- **Blocking / Factual drift — `Facts` item 1** ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L18-L20)): cites `scripts/lib/webhook/redact.py:16-27` for the eight listed `\b` patterns. In [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L15-L27), those eight patterns are on **lines 15–23** (`_BEARER_RE` is line 15, `_AWS_ACCESS_KEY_RE` is line 23; line 18 is `_URL_USERINFO_RE` with no `\b`). Lines **24–27** are `_AWS_CREDENTIAL_RE` (lines 24–26, which *does* start with `\b`) and `_KUBECONFIG_DATA_RE` (line 27, which starts with `^`)—both were included in the cited range yet omitted from the list and from `Change`.
- **Fact 2 proof** ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L21-L24)): **Confirmed true** against current [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py) at `a039d123`—all 7 made-up tokens are hidden after a space and shown after `\n`, `X_`, and `abc`, and `"the ghostly whisky skiing AKIAsmall hvs. nothing"` is unchanged.
- **Facts 3–4** ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L25-L29)): **Confirmed true** (`_SLACK_TOKEN_RE` at line 28 and `_SLACK_WEBHOOK_RE` at line 29 have no leading `\b`; `test_redact.py` has 10 test functions / 83 collected cases).

---

#### 2. Token shapes still missed after Change 1–3, plus internal contradiction (Q2)
1. **Blocking — `_AWS_CREDENTIAL_RE` (`aws_secret_access_key`) missed after escaped breaks, letters, digits, `_`, and ANSI codes** (`Change`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L31-L43); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L24-L26)):
   - `_AWS_CREDENTIAL_RE` requires `\baws_`. Unlike `aws_session_token` (caught by `_KEY_VALUE_RE` because it ends in `token`), `aws_secret_access_key` does **not** match `_KEY_VALUE_RE` (ends in `_access_key`).
   - **Repro:** `scrub_credentials(r"line1\naws_secret_access_key=MYSECRET123")`, `scrub_credentials("X_aws_secret_access_key=MYSECRET123")`, and `scrub_credentials("\x1b[31maws_secret_access_key=MYSECRET123\x1b[0m")` all return the secret unchanged.
2. **Blocking — `_KUBECONFIG_DATA_RE` missed after escaped line breaks or any inline prefix** (`Change`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L31-L43); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L27)):
   - Anchored to start-of-line `^`, and not matched by `_KEY_VALUE_RE`.
   - **Repro:** `scrub_credentials(r"line1\nclient-key-data: LS0tLS1SECRET")` and `scrub_credentials(r"line1\nclient-certificate-data: LS0tLS1SECRET")` return both values unchanged.
3. **Blocking — Legacy Vault `s.` missed after escaped line breaks (`\n`, `\r`, `\t`)** (`Change 2`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L38-L40); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L19)):
   - Keeping `\b` on `\bs\.[A-Za-z0-9]{24,}` without allowing `\\[nrt]` leaves JSON-escaped logs unredacted. Allowing `\\[nrt]` before `s.` still leaves `items.abcdefghijklmnopqrstuvwxyz0123` unchanged.
   - **Repro:** `scrub_credentials(r"line1\ns." + "a" * 24)` returns the token unchanged.
4. **Blocking — Internal spec contradiction (`Goal` & `Acceptance RJ-M1` vs `Change 2`, `Tests`, and `What NOT to do`)** ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L13-L14), [#L38-L40](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L38-L40), [#L48](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L48), [#L88](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L88), [#L96-L97](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L96-L97)):
   - `RJ-M1` states: *"A GitHub, Vault, Stripe, webhook-secret, AWS key, JWT or Bearer token is hidden also when it follows a letter, digit, underscore or an escaped line break."*
   - `Change 2` and `What NOT to do` forbid matching `Bearer`, `Basic`, and `eyJ` after a letter, digit, or underscore. No implementation can satisfy both `RJ-M1` and `Change 2`.
   - Furthermore, keeping only `\\[nrt]` on `_BEARER_RE`, `_BASIC_RE`, and `_JWT_RE` misses **ANSI SGR prefixes** (`\x1b[31mBearer secret\x1b[0m`, `\x1b[31meyJ...\x1b[0m`, where `m` is a word char) and URL-encoded spaces (`%20Bearer ...`, `%20eyJ...`). That matters directly in [agent.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/agent.py#L1303-L1304), which calls `scrub_credentials(raw)` *before* `_ANSI.sub("", raw)`.
5. **Blocking — `_BEARER_RE` / `_BASIC_RE` trailing `\S+` corrupts JSON/XML strings on the exact test shape in the spec** (`Tests`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L52-L53); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L15-L16)):
   - Because `_BEARER_RE` ends with `\S+`, applying Change 2 to the JSON string in `test_json_escaped_log_line_is_scrubbed` (`'"line one\\nghp_...\\nBearer secret123"'`) swallows the closing `"` → `'"line one\\n***REDACTED***\\nBearer ***REDACTED***'` (unterminated JSON string). In `'{"log": "line1\\nBearer secret123\\nline two"}'` it swallows `\\nline` too; in `junit.xml` ([k3dm-cloud-bridge](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/bin/k3dm-cloud-bridge#L612)), `<failure message="line1\nBearer secret123"/>` loses `"/>` and becomes unparseable XML (violating the invariant in [test_redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/tests/bin/test_redact.py#L185-L208)).
   - Also note: if Change 2 adds `(?<=\\[nrt])` under global `(?i)` on `_BEARER_RE`/`_BASIC_RE`, it also matches `\N`, `\R`, `\T`; scope case-insensitivity to `(?i:Bearer)`/`(?i:Basic)` if keeping lookbehind.

---

#### 3. Ordinary words / log text wrongly hidden & inadequate controls (Q3)
- **Blocking — Unconditionally dropping `\b` on 1-char-minimum (`+`) patterns corrupts common code identifiers, test names, filenames, and URLs** (`Change 1`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L35-L37); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L19-L23)):
  - Verified with Python against Change 1 patterns:
    - `_STRIPE_RE` (`(?:sk_(?:live|test)|rk_(?:live|test))_[A-Za-z0-9_]+`): destroys any snake_case word ending in `sk`/`rk` before `_test_` or `_live_`:
      - `task_test_runner` → `ta***REDACTED***`
      - `work_test_dir` → `wo***REDACTED***`
      - `network_test_suite` → `netwo***REDACTED***`
      - `disk_test_1` → `di***REDACTED***`
      - `flask_test_client` → `fla***REDACTED***`
      - `ask_test_guard` → `a***REDACTED***`
      - `mark_test_done` → `ma***REDACTED***`
      - `fork_test_branch` → `fo***REDACTED***`
    - `_GITHUB_RE` (`gh[pousr]_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+`): destroys snake_case words ending in `ghs`/`gho`/`ghp`/`ghu`/`ghr` before `_` and compound `github_pat_` identifiers:
      - `highs_lows` → `hi***REDACTED***`
      - `boroughs_list` → `borou***REDACTED***`
      - `test_github_pat_with_underscore_matched` (literally in [adversary-checks-slice-2-host-posture.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/adversary-checks-slice-2-host-posture.md#L146)) → `test_***REDACTED***`
    - `_VAULT_RE` (`hvs\.[A-Za-z0-9_-]+`): destroys filenames and hostnames ending in `hvs` before `.`:
      - `test_hvs.py` → `test_***REDACTED***`
      - `libhvs.so` → `lib***REDACTED***`
      - `https://authvs.example.com/api` → `https://aut***REDACTED***.com/api`
    - `_WEBHOOK_SECRET_RE` (`whsec_[A-Za-z0-9_]+`): `test_whsec_redaction` → `test_***REDACTED***`.
    - `_AWS_ACCESS_KEY_RE` (`(?:AKIA|ASIA)[0-9A-Z]{16}\b`): `EURASIA20261221PROD0001` → `EUR***REDACTED***`.
  - Note: raising minimum payload lengths to avoid these (e.g., 24+ chars) would break existing short fixtures in [test_redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/tests/bin/test_redact.py#L75-L77) (`sk_live_livevalue`, `ghp_githubvalue`) and [#L138-L139](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/tests/bin/test_redact.py#L138-L139) (`hvs.a-b`, `whsec_ABCDEFGHIJKLMNOP`, `gho_ABCDEFGHIJKLMNOP`) unless the spec addresses either length bounds + fixtures or left-context restrictions (e.g., `\b`, `\\[nrt]`, `_`, `%20`, ANSI `m`, rather than arbitrary lowercase mid-word letters like `ta`+`sk_test_` or `hi`+`ghs_`).
- **Blocking — Controls in `test_joined_token_ordinary_words_unchanged` are not enough** (`Tests`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L49-L51)):
  - Every listed control (`ghost_`, `skiing_`, `AKIAsmall`, `hvs.`, `sk_live`, `whsec`, plus Fact 2's line) lacks the literal prefix or uppercase class, so none exercises any false positive caused by dropping `\b`.
  - None tests Change 2's promised boundaries (`unBearer secret`, `unBasic dXNlcjpwYXNz`, `xeyJabc.eyJdef.sig`); dropping `\b` completely on `_BEARER_RE`, `_BASIC_RE`, or `_JWT_RE` (violating `What NOT to do` item 2) is uncaught by the entire test suite.

---

#### 4. Catastrophic backtracking / performance (Q4)
- **No blocking ReDoS finding.** Benchmarked Change 1–2 patterns (`(?:\b|(?<=\\[nrt]))` for Change 2; `\b` removed for Change 1) against 1 MB adversarial and log inputs (`"a"*100_000`, `"ghp_"*250_000`, `"eyJ"+"a"*1_000_000`, `"eyJa."*200_000`, `"\\neyJ"*50_000`, `"\\nBearer"+" "*100_000`, 1 MB structured log): all patterns are linear `O(N)` with no nested quantifiers, completing in **46–67 ms total across all 8 patterns per 1 MB** (worst single pattern 14–24 ms/MB).

---

#### 5. Contract readers (Q5)
- **No missing direct callers:** `git grep -n 'scrub_credentials'` matches all 16 files and all 20 line numbers listed in `Contract readers` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L70-L82)).
- **Blocking / Inaccurate statement — "All only display or store the result ... no caller parses a token out of it"** ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L80-L82)):
  - [bin/k3dm-cloud-bridge](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/bin/k3dm-cloud-bridge#L612) scrubs `junit.xml` (structured XML parsed by downstream consumers); Change 2's `\S+` on `_BEARER_RE`/`_BASIC_RE` breaks XML when an escaped-newline Bearer/Basic token sits inside an attribute or element (see Finding 2.5 above).
  - [scripts/lib/trex_error_lines.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/trex_error_lines.py#L32) (`clean_log`) feeds `pick(...)` in [trex_projects.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/trex_projects.py#L276) and [trex_steps.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/trex_steps.py#L281), and Markdown heading/paragraph parsing in [trex_exchange.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/trex_exchange.py#L79-L121). Because `clean_log` runs *before* `pick(...)`, `_STRIPE_RE` false positives (Finding 3) corrupt pytest `FAILED` lines containing `task_test_`, `work_test_`, `ask_test_`, `disk_test_`, etc.
  - [scripts/lib/webhook/agent.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/agent.py#L1303-L1304) runs `scrub_credentials(raw)` *before* `_ANSI.sub("", raw)`, meaning ANSI-prefixed `Bearer`/`Basic`/`eyJ` tokens remain unredacted after Change 2 (Finding 2.4).

---

#### 6. `must_not` tests that do not fail on current code & untested spec branches (Q6)
1. **Blocking — `RJ-N2` has no test that fails on current (pre-fix) code, and its own mutant survives** (`Tests`, `Mutants`, `Acceptance`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L49-L51), [#L57-L59](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L57-L59), [#L101-L102](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-joined-tokens.md#L101-L102)):
   - On current [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py), every input in `test_joined_token_ordinary_words_unchanged` is already unchanged (test is **green pre-fix**; as a regression invariant, it should be marked as such and proven via mutation).
   - Worse, the spec's own third mutant (`drop the {16} length on AWS`, i.e. `(?:AKIA|ASIA)[0-9A-Z]+\b` or `[0-9A-Z]*\b`) **survives** `test_joined_token_ordinary_words_unchanged` and all existing tests in `test_redact.py`, because `AKIAsmall` has lowercase letters that do not match `[0-9A-Z]`. **Fix:** add a short uppercase control such as `AKIA1` / `ASIA2026` (plus `unBearer secret`, `unBasic dXNlcjpwYXNz`, `xeyJabc.eyJdef.sig`, and real snake_case controls).
2. **Blocking — `_BASIC_RE` and `_GITHUB_RE`'s `github_pat_` branch are untested** (`Change 1–2`, `Tests`, [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L35-L40), [#L47-L53](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L47-L53); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L16), [#L20](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1-redact-neon/scripts/lib/webhook/redact.py#L20)):
   - `test_tokens_joined_to_text_are_scrubbed` tests only "the seven types of fact 2" (`ghp_`, `hvs.`, `sk_live_`, `whsec_`, `AKIA`, `eyJ`, `Bearer`).
   - `_BASIC_RE` is never tested (leaving its `\b` intact passes all tests).
   - `_GITHUB_RE` has two separate `\b` anchors (`\bgh[pousr]_...|\bgithub_pat_...`); leaving the second `\b` on `github_pat_` passes all tests.

---

### Completion Report

- **Machine verified:** `m4-air.local` (`hostname && uname -n`)
- **Files changed:** None (0 files changed — read-only review; `git status --short` is clean; `memory-bank/` untouched)
- **Shellcheck:** N/A (no `.sh` files modified)
- **Baseline gate output** (reviewed spec `RJ-E1` command; review brief itself has no `## Rules` gates):
  ```text
  $ python3 -m pytest -q scripts/tests/bin/test_redact.py scripts/tests/bin/webhook_redaction.py && bats scripts/tests/lib/system_overrides_redaction.bats
  ........................................................................ [ 80%]
  .................                                                        [100%]
  89 passed in 0.37s
  1..3
  ok 1 system overrides: failure handler redacts inline VAULT_TOKEN commands
  ok 2 system overrides: docker password forms are redacted from failures
  ok 3 system overrides: ordinary failure arguments remain visible
  ```
- **Secrets / tests check:** No files were modified; no credentials, tokens, or secrets added; no tests deleted or weakened.
