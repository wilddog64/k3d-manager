# Review: `v1.52.0` Batch 1 Rev 2 — Redaction After Escapes, Colour and URL Codes

**Verdict:** **READY WITH FIXES** (3 blocking findings, 3 should-fix findings)
**Machine verified:** `m4-air.local`
**Files changed:** none (read-only review; working tree clean)
**Reviewed files:**
- [v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md)
- [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py)

Rev 2's single left-boundary group fixes the rev 1 identifier false positives and stays linear-time (123–195 ms per 1 MB across all 9 patterns on normal, ANSI, `%20`, and `\n` stress inputs; only 6 lines across `scripts/`, `bin/`, and `docs/` move from unchanged to changed, all credential-shaped). However, three blocking issues make rev 2 fail its own Tests / Acceptance as written.

---

## Findings

### Blocking

1. **`_KUBECONFIG_DATA_RE` in Change 1 contradicts Test 1 and `RJ-M1` (not buildable as written).**
   - **Where:** `## Change` item 1 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L45-L46)), `## Tests` Test 1 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L58-L61)), `## Acceptance` `RJ-M1` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L111-L112)); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L27).
   - **Why it breaks:** Change 1 keeps `_KUBECONFIG_DATA_RE` anchored to line start and "after an escaped break", but Test 1 and `RJ-M1` require `client-key-data: x` to be redacted after a space, `\n`, `\r`, `\t`, `\x1b[31m`, `%20`, and `%0A`.
   - **How to show it:** Running `re.compile(r"(?im)((?:^|\\[nrtNRT])\s*(?:client-key-data|client-certificate-data):\s*)\S+")` on `"foo client-key-data: mykey999"`, `"foo\x1b[31mclient-key-data: mykey999"`, `"foo%20client-key-data: mykey999"`, and `"foo%0Aclient-key-data: mykey999"` leaves all four unredacted (and `"foo\\tclient-key-data: mykey999"` also fails if "escaped break" only allows `\n`/`\r`). Same for `client-certificate-data:`.
   - **Fix:** Apply the shared Change 1 left-boundary group to `_KUBECONFIG_DATA_RE` as well (`^` and whitespace are already matched by `^|[^A-Za-z0-9_]`, so indented YAML lines and `foo\n  client-key-data: x` still match).

2. **`_AWS_CREDENTIAL_RE` and `_KUBECONFIG_DATA_RE` still end in `\S+`, actively breaking JSON and XML after escaped line breaks (violates `RJ-N3`).**
   - **Where:** `## Change` item 2 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L47-L49)), `## Acceptance` `RJ-N3` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L117-L118)); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L24-L27).
   - **Why it breaks:** Change 2 only replaces `\S+` on `_BEARER_RE` and `_BASIC_RE`. Once Change 1 matches `_AWS_CREDENTIAL_RE` and `_KUBECONFIG_DATA_RE` after `\n` inside JSON strings and XML attributes, bare `\S+` consumes the closing `"`, `"/>`, `\nline2`, and `\x1b[0m` — turning previously valid JSON/XML into parse errors. This even triggers on existing lines in this repo ([test_chat_questions.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/tests/bin/test_chat_questions.py#L77) and [acg.bats](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/foundation/scripts/tests/lib/acg.bats#L27)).
   - **How to show it:** Under Change 1+2:
     - `json.dumps("line1\naws_secret_access_key=mysecret123")` → `'"line1\\naws_secret_access_key=***REDACTED***'` (`json.loads` fails: `Unterminated string`).
     - `json.dumps("line1\nclient-key-data: LS0tLS1CRUdJTi==")` → `'"line1\\nclient-key-data: ***REDACTED***'` (`json.loads` fails: `Unterminated string`).
     - `'<f m="a\\naws_secret_access_key=mysecret123"/>'` and `'<f m="a\\nclient-key-data: LS0tLS1CRUdJTi=="/>'` → closing `"/>` eaten (`ET.fromstring` fails: `unclosed token`).
   - **Fix:** Replace bare `\S+` on `_AWS_CREDENTIAL_RE` and `_KUBECONFIG_DATA_RE` with a delimiter-safe token class (e.g. `[A-Za-z0-9._~+/=-]+` or `[^\s"'<>\\]+`) and add `aws_secret_access_key`, `client-key-data`, and `Basic` cases to Test 3.

3. **`RJ-N3` is not proven red on pre-fix code by Test 3 (`test_json_and_xml_stay_well_formed`), and the XML check does not assert redaction.**
   - **Where:** `## Tests` Test 3 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L68-L70)), `## Acceptance` `RJ-N3` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L117-L118)); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L15-L16).
   - **Why it breaks:** Test 3 only places tokens after `\\n` (`'"line one\\nghp_…\\nBearer secret123"'` and `'<f m="a\\nBearer abc.def"/>'`). On current `redact.py`, `\b` never matches after `\\n`, so both strings pass through untouched — `json.loads` and `ET.fromstring` both **succeed** on pre-fix code (JSON only fails on `holds no token`, which tests `RJ-N1`, and XML only checks `fromstring` succeeds without asserting `abc.def` is gone).
   - **How to show it:** On head:
     - `json.loads(redact.scrub_credentials('"line one\\nghp_' + 'A'*36 + '\\nBearer secret123"'))` succeeds.
     - `ET.fromstring(redact.scrub_credentials('<f m="a\\nBearer abc.def"/>'))` succeeds (still containing `abc.def`).
     - By contrast, `json.loads(redact.scrub_credentials('{"auth": "Bearer secret123"}'))` fails (`JSONDecodeError`) and `ET.fromstring(redact.scrub_credentials('<f m="a Bearer abc.def"/>'))` fails (`unclosed token`).
   - **Fix:** Add space-preceded JSON and XML cases (e.g. `'{"auth": "Bearer secret123"}'` and `'<f m="a Bearer abc.def"/>'`) so `RJ-N3` fails on pre-fix code, and assert `abc.def` is absent from the scrubbed XML.

### Should-fix

4. **Change 2 (`[A-Za-z0-9._~+/=-]+` on `Bearer`/`Basic`) leaks quoted values and `:`/`%`-bearing tails that current code redacts.**
   - **Where:** `## Change` item 2 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L47-L48)); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L15-L16).
   - **How to show it:** Under Change 2:
     - `'Authorization: Bearer "secret123"'` → unchanged (leaked verbatim; previously redacted).
     - `'Authorization: Basic "dXNlcjpwYXNz"'` → unchanged (leaked verbatim).
     - `'Authorization: Bearer keyid:secretpart'` → `'Authorization: Bearer ***REDACTED***:secretpart'` (leaks `:secretpart`).
     - `'Authorization: Bearer abc%2Fsecretpart'` → `'Authorization: Bearer ***REDACTED***%2Fsecretpart'` (leaks `%2Fsecretpart`).
   - **Fix:** Handle optional quoted values (or use a class that excludes only whitespace and structural delimiters `"`, `'`, `<`, `>`, `\`, `\x1b` while allowing `:`) — or explicitly document RFC 6750 bare-token scope if non-RFC 6750/quoted `Bearer`/`Basic` tokens are out of scope.

5. **Change 2 weakens `_AWS_ACCESS_KEY_RE`'s right boundary from `\b` to `(?![0-9A-Za-z])`, changing `_`-suffixed identifiers, and no control tests the right boundary.**
   - **Where:** `## Change` item 2 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L49)), `## Tests` Test 2 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L62-L67)); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L23).
   - **How to show it:** Current `redact.py:23` ends in `\b`, which already matches before `"`, `'`, `\`, `\x1b`, `%`, `<`, space, and end-of-string while leaving `_`-joined identifiers alone. With `(?![0-9A-Za-z])`, `"ASIA20261221PROD0001_v2"` and `"AKIA1234567890ABCDEF_test_id"` change to `"***REDACTED***_v2"` / `"***REDACTED***_test_id"`. Furthermore, removing the right boundary completely (`(?:AKIA|ASIA)[0-9A-Z]{16}`) passes all 22 controls in Test 2 (`0` failures) while corrupting `"AKIA1234567890ABCDEF999"`.
   - **Fix:** Keep trailing `\b` (or `(?![0-9A-Za-z_])`) on `_AWS_ACCESS_KEY_RE`, and add `"AKIA1234567890ABCDEF999"` and `"ASIA20261221PROD0001_v2"` to Test 2.

6. **`\\[nrtNRT]` over-matches uppercase `\N`/`\R`/`\T` and escaped backslashes (`\\n`), and Change 1's "both branches" wording risks a `NoneType` capture bug.**
   - **Where:** `## Change` item 1 ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L41-L45)); [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L19-L20), [redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L66-L75).
   - **How to show it:**
     - `\N`, `\R`, `\T` are not JSON or log newline/tab escapes (Goal and Tests only specify `\n`, `\r`, `\t`), yet `\\[nrtNRT]` alters `r"foo\Nhvs.py"` and `r"foo\TBasic auth"`, and without checking preceding backslashes it matches the second `\` of an escaped backslash in JSON/Windows paths (`r"C:\\nhvs.py"` → `r"C:\\n***REDACTED***"`, `r"C:\\tsk_test_1"` → `r"C:\\t***REDACTED***"`).
     - Literally replacing both `\b`s in `_VAULT_RE` and `_GITHUB_RE` with the capturing group creates two capturing groups, so `match.group(1)` is `None` on the second branch (`s.`, `github_pat_`) and `match.group(1) + _MARKER` raises `TypeError`.
   - **Fix:** Use `\\[nrt]` (or `(?<!\\)\\[nrt]` if `\\n` paths matter — note double-escaped `\\\\n` logs are rare; choose explicitly), specify factoring the single boundary group outside `(?:...)` for `_VAULT_RE` and `_GITHUB_RE`, and note the group-index shift in `_AWS_CREDENTIAL_RE` ([redact.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/scripts/lib/webhook/redact.py#L66-L69)). Also update the `Files` table ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L86)) from `the three tests` to `the four tests`.

---

## Direct Answers to the Five Review Questions

1. **Which token shape of `redact.py` is still missed after `\n`, `\r`, `\t`, a colour code, or `%XX`?**
   - `_KUBECONFIG_DATA_RE` (`client-key-data:` and `client-certificate-data:`) is missed after `\x1b[31m`, `%20`, `%0A`, `foo ` (space after text), and `\t` (if "escaped break" means only `\n`/`\r`) — **Blocking #1**.
   - `_BEARER_RE` and `_BASIC_RE` miss quoted values (`Bearer "secret123"`, `Basic "dXNlcjpwYXNz"`), URL-encoded spaces (`Bearer%20secret123`, `Basic%20dXNlcjpwYXNz`), and tails after `:` or `%` (`Bearer keyid:secretpart`, `Bearer abc%2Fsecretpart`) — **Should-fix #4**.
   - Pre-existing / adjacent shapes also missed (outside this spec's current mechanism): JSON dict form `{"aws_secret_access_key": "x"}` (`_AWS_CREDENTIAL_RE` lacks `\"?`), JSON-escaped ANSI `"\u001b[31mghp_..."` (only raw `\x1b` matched), ITU colon-separated SGR `\x1b[38:2::255:0:0mghp_...`, and JWTs whose 3rd segment ends in `-` (pre-existing trailing `\b`).
   - All other shapes (`gh[pousr]_`, `github_pat_`, `hvs.`, `s.`+24, `sk_`/`rk_`, `whsec_`, `AKIA`/`ASIA`, JWT, unquoted RFC 6750 `Bearer`/`Basic`, `aws_secret_access_key=`, `aws_session_token=`, `_KEY_VALUE_RE`, `_URL_USERINFO_RE`, `_PEM_PRIVATE_KEY_RE`, `_SLACK_*`) are caught after all listed prefixes.

2. **Which ordinary text would now change? Are the 22 controls enough?**
   - **Ordinary text that now changes:**
     - English log lines with `Basic <word>` or `Bearer <word>` right after `\n`, `\r`, `\t`, ANSI, or `%XX` (e.g. `'line1\\nBasic authentication failed'`, `'\x1b[32mBasic tests passed\x1b[0m'`, `'line1\\nBearer token is required'`).
     - `_`-suffixed AWS-key-shaped identifiers (`ASIA20261221PROD0001_v2`, `AKIA1234567890ABCDEF_test_id`) due to `(?![0-9A-Za-z])` (**Should-fix #5**).
     - Double-backslash Windows/JSON paths and uppercase `\N`/`\R`/`\T` (`C:\\nhvs.py`, `C:\\tsk_test_1`, `foo\Nhvs.py`) (**Should-fix #6**).
     - Percent-encoded URLs / `%XX` format strings directly before a token prefix (`https://example.com/files/doc%20hvs.py`, `printf %02s.<24>`).
     - Ordinary hex/base64 blobs without embedded delimiters stay unchanged.
   - **Are the 22 controls enough?** No — missing: (a) AWS right-boundary controls (`AKIA1234567890ABCDEF999`, `ASIA20261221PROD0001_v2`), (b) left-glued controls for `_AWS_CREDENTIAL_RE` / `_KUBECONFIG_DATA_RE` (`myaws_secret_access_key=x`, `xclient-key-data: x`), (c) non-matching escape/percent controls (`foo\xghp_...`, `foo%ZZghp_...`), and (d) a long hex/base64 control.

3. **Does any change break JSON or XML around a token, or change output for text with no token?**
   - **Breaks JSON and XML:** **Yes** — `_AWS_CREDENTIAL_RE` and `_KUBECONFIG_DATA_RE` still end in `\S+` and eat closing `"`, `"/>`, and `\nnext` (**Blocking #2**).
   - **Changes output for text with no token:**
     - `Bearer`/`Basic` followed by non-token punctuation now stays intact instead of being mangled (an improvement on `Basic (default) mode`, `--password-store=basic \`, `Authorization: Bearer ${TOKEN}`, `# Basic validation:`), though quoted `Bearer "secret"` also stops matching.
     - English `Basic`/`Bearer` phrases after `\n`/`\r`/`\t`/ANSI/`%XX` and `_`-suffixed `AKIA`/`ASIA` identifiers (`ASIA20261221PROD0001_v2`) now change.

4. **Is the scope limit (tokens glued to a letter, digit or `_` stay shown) stated so a reader cannot miss it?**
   - **In the spec body, yes:** bold `**Not in scope, on purpose:**` paragraph in `## Goal` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L16-L19)) plus dedicated `test_glued_tokens_stay_a_known_limit` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L72-L73)).
   - **One gap:** the operator-facing `intent` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L122)) and the bug-closeout row in `## Files` ([v1.52.0-batch-1-redact-joined-tokens.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch1r2-neon/docs/plans/v1.52.0-batch-1-redact-joined-tokens.md#L87)) do not mention that `X_`-glued tokens stay shown. Adding a short clause to `intent` ensures the operator sees the limit on the approval card.

5. **Which `must_not` has no test that fails on the current code; does each mutant fail the named test?**
   - **`must_not` green on current code:**
     - `RJ-N2` (acknowledged invariant; proven by Mutants 3 and 4).
     - `RJ-N3` (**Blocking #3**): Test 3's `json.loads` and `ET.fromstring` both pass on current `redact.py` because `\\n`-preceded tokens are ignored by `\b`.
   - **Mutants 1–7:** Once Blocking #1 (`_KUBECONFIG_DATA_RE`) is fixed so baseline Test 1 passes, all 7 mutants fail their named test:
     - M1 (`Remove \\[nrtNRT]`): fails Test 1 (39 cases).
     - M2 (`Remove colour-code branch`): fails Test 1 (13 cases).
     - M3 (`Drop boundary on _STRIPE_RE`): fails Test 2 (8 controls, incl. `task_test_runner`).
     - M4 (`Drop {16} on AWS`): fails Test 2 (`AKIA1`, and `ASIA2026` if replaced with `+`; replacing `{16}` with `+` is cleaner so Test 1 stays green).
     - M5 (`Put \S+ back on Bearer`): fails Test 3 (both JSON and XML).
     - M6 (`Keep \b on github_pat_`): fails Test 1 (6 cases).
     - M7 (`Leave _BASIC_RE unchanged`): fails Test 1 (6 cases).
   - **Uncovered mutations to consider adding:** `%[0-9A-Fa-f]{2}` branch removal, AWS right-boundary removal (currently 0 failures in Test 2), and `\S+` on `_AWS_CREDENTIAL_RE` / `_KUBECONFIG_DATA_RE` / `_BASIC_RE` in Test 3.
