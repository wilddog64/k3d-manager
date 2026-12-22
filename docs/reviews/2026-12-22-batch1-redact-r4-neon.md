# Neon review: v1.52.0 batch 1 rev 4 (spec), 2026-12-22

Links removed; text is otherwise verbatim.

I have started running the repository's comparison script against a scratch implementation of rev 4 (with a 30-second alarm) and will continue once it completes.
I have launched a second probe covering XML breakage, nested JSON shapes, and long-line performance; waiting for it to finish.
**Verdict: NOT READY** — rev 4 of v1.52.0-batch-1-redact-joined-tokens.md has blocking **RJ-N4** regressions (secrets hidden today in redact.py become visible), blocking **RJ-N3** regressions (valid JSON and XML today break under `_AWS_QUOTED_RE` and `_VALUE`), and a comparison script (2026-12-22-batch1-redact-old-new-compare.py) whose generator systematically omits every failing character class.

Verified on `m4-air.local` against a scratch build of Change 1–3 in `$TMPDIR` (reproducing the spec's exact compare-script counts: `120000 cases, of them left out as ambiguous 6172 ; hidden before, shown now: 0`, `json broken 0 of 40000`, and `83 passed` on test_redact.py).

---

### 1. Realistic lines hidden today that rev 4 shows (RJ-N4 — Blocking)

#### B1. JSON-escaped forward slash `\/` leaks base64 and opaque secrets (`_VALUE` stops at `\`)
Base64 secrets (`aws_secret_access_key`, `Basic`, `client-key-data`, `client-certificate-data`) routinely contain `/`, and JSON serializers legally escape `/` as `\/` (already tested in test_redact.py and handled by `_SLACK_WEBHOOK_RE` in redact.py via `(?:\\/|...)`). Because `_VALUE` excludes `\` and only allows `\\*` before `["']`, any `\/` cuts off redaction or prevents matching altogether:

- Unquoted AWS key in JSON:
  - Input: `'{"msg": "aws_secret_access_key=wJalrXUtnFEMI\\/QSECRETQ"}'`
  - Old:   `'{"msg": "aws_secret_access_key=***REDACTED***'`
  - New:   `'{"msg": "aws_secret_access_key=***REDACTED***\\/QSECRETQ"}'`
- Leading `\/` (1 in 64 base64 keys starts with `/`), unquoted and escaped-quoted:
  - Input: `'{"msg": "aws_secret_access_key=\\/QSECRETQ"}'`
  - Old:   `'{"msg": "aws_secret_access_key=***REDACTED***'`
  - New:   `'{"msg": "aws_secret_access_key=\\/QSECRETQ"}'`
  - Input: `'{"msg": "aws_secret_access_key=\\"\\/QSECRETQ\\""}'`
  - Old:   `'{"msg": "aws_secret_access_key=***REDACTED***'`
  - New:   `'{"msg": "aws_secret_access_key=\\"\\/QSECRETQ\\""}'`
- Escaped-quoted AWS key with mid-value `\/`:
  - Input: `'{"msg": "aws_secret_access_key=\\"abc\\/QSECRETQ\\""}'`
  - Old:   `'{"msg": "aws_secret_access_key=***REDACTED***'`
  - New:   `'{"msg": "aws_secret_access_key=\\"***REDACTED***\\/QSECRETQ\\""}'`
- `Basic`, `Bearer`, and kubeconfig `client-key-data`:
  - Input: `'{"auth": "Basic dXNlcjp\\/QSECRETQ=="}'`
  - Old:   `'{"auth": "Basic ***REDACTED***'`
  - New:   `'{"auth": "Basic ***REDACTED***\\/QSECRETQ=="}'`
  - Input: `'client-key-data: LS0tLS1\\/QSECRETQ=='`
  - Old:   `'client-key-data: ***REDACTED***'`
  - New:   `'client-key-data: ***REDACTED***\\/QSECRETQ=='`
  - Input: `'{"auth": "Bearer eyJabc\\/QSECRETQ"}'`
  - Old:   `'{"auth": "Bearer ***REDACTED***'`
  - New:   `'{"auth": "Bearer ***REDACTED***\\/QSECRETQ"}'`

#### B2. Backslash (`\\` in JSON and single `\`) before any token (`_BOUNDARY` excludes `\\`)
Today's `\b` treats `\` as a non-word character, so every token after `\` or JSON-escaped `\\` is hidden today. Because Change 1 uses `[^A-Za-z0-9_\\]`, all 10 changed patterns regress:

- Input: `'{"msg": "path\\\\ghp_QSECRETQ12345678901234567890"}'`
  - Old: `'{"msg": "path\\\\***REDACTED***"}'`
  - New: `'{"msg": "path\\\\ghp_QSECRETQ12345678901234567890"}'`
- Input: `'{"msg": "path\\\\Bearer QSECRETQ"}'`
  - Old: `'{"msg": "path\\\\Bearer ***REDACTED***'`
  - New: `'{"msg": "path\\\\Bearer QSECRETQ"}'`
- Input: `'{"msg": "path\\\\AKIAQSECRETQ12345678"}'` (same for `hvs.`, `eyJ`, `aws_secret_access_key=`, `sk_live_`, `whsec_`)
  - Old: `'{"msg": "path\\\\***REDACTED***"}'`
  - New: `'{"msg": "path\\\\AKIAQSECRETQ12345678"}'`
- Input: `'C:\\secrets\\ghp_QSECRETQ12345678901234567890'`
  - Old: `'C:\\secrets\\***REDACTED***'`
  - New: `'C:\\secrets\\ghp_QSECRETQ12345678901234567890'`

Excluding `\\` from `[^A-Za-z0-9_\\]` is also unnecessary: changing it to `[^A-Za-z0-9_]` passes all 6 spec tests (including `C:\\nhvs.py`, `foo\xghp_…`, and `foo\Nhvs.py`, because the character immediately before the token in all three is a letter `n`/`x`/`N`, not `\`).

#### B3. Shell single-quote splicing (`'\''`) and CSV doubled quotes (`""`)
- POSIX shell command log (standard `sh -c '...'` quoting):
  - Input: `'sh -c \'curl -H "Authorization: Bearer \'\\\'\'QSECRETQ\'\\\'\'"\''`
  - Old:   `'sh -c \'curl -H "Authorization: Bearer ***REDACTED***'`
  - New:   `'sh -c \'curl -H "Authorization: Bearer \'\\\'\'QSECRETQ\'\\\'\'"\''`
- Shell quote splice mid-value:
  - Input: `"Bearer 'abc'\\''QSECRETQ'"`
  - Old:   `'Bearer ***REDACTED***'`
  - New:   `"Bearer '***REDACTED***'\\''QSECRETQ'"`
- RFC 4180 CSV doubled quotes:
  - Input: `'"Authorization: Bearer ""QSECRETQ"""'` (same for `Basic`, `client-key-data`)
  - Old:   `'"Authorization: Bearer ***REDACTED***'`
  - New:   `'"Authorization: Bearer ""QSECRETQ"""'`

#### B4. Spec ambiguity on `Bearer`/`Basic` whitespace ("a space or `%20`")
Today's `_BEARER_RE`/`_BASIC_RE` use `\s+`. Change 2 says "`Bearer`/`Basic` take a space or `%20` after the word" without specifying `\s+`. A literal `(?: |%20)` passes all 6 spec tests and all 83 existing `test_redact.py` tests while leaking:
- Input: `'Bearer  QSECRETQ'` — Old: `'Bearer  ***REDACTED***'`, literal `(?: |%20)`: `'Bearer  QSECRETQ'`
- Input: `'Bearer\tQSECRETQ'` — Old: `'Bearer\t***REDACTED***'`, literal `(?: |%20)`: `'Bearer\tQSECRETQ'`
- Input: `'Bearer\nQSECRETQ'` — Old: `'Bearer\n***REDACTED***'`, literal `(?: |%20)`: `'Bearer\nQSECRETQ'`

Change 2 needs to specify `(?:\s+|%20)` explicitly.

#### S1. Adjacent quoted AWS credentials and inner quotes / angle brackets
- Adjacent quoted AWS keys (because `_BOUNDARY` consumes a character where `\b` was zero-width, and `_AWS_QUOTED_RE` consumes the closing quote):
  - Input: `'aws_secret_access_key="first1"aws_secret_access_key="a QSECRETQ"'`
  - Old:   `'aws_secret_access_key="***REDACTED***"aws_secret_access_key="***REDACTED***"'`
  - New:   `'aws_secret_access_key="***REDACTED***"aws_secret_access_key="***REDACTED*** QSECRETQ"'`
- Inner quotes / angle brackets (`Bearer <<QSECRETQ>>`, `Bearer >QSECRETQ`, `Bearer abc'QSECRETQ`, `Bearer abc"QSECRETQ`, `Bearer abc<QSECRETQ`, `Bearer abc>QSECRETQ`): hidden today by `\S+`, shown or partially shown under `_VALUE`.

---

### 2. Are the "ambiguous" or "accepted" exclusions realistic log cases?

**Yes:**
- **"a value after a `\` inside an unquoted value ... (tokens do not look like this)":** Wrong for JSON-escaped `\/` in base64 `aws_secret_access_key`, `Basic`, and `client-key-data` (and shell `'\''`, YAML/nested JSON `\\`). It also fails to mention escaped-quoted values (`\"\/QSECRETQ\"`, `\"abc\/QSECRETQ\"`) and leading `\/`.
- **"A token right after a single `\` that is not `\n`/`\r`/`\t` (a Windows path) stays shown, like the glued case":** Two errors — (a) unlike the glued case `X_ghp_…`, today's `\b` **does** hide tokens after `\`, so this is an RJ-N4 regression, not an existing limit; (b) it also breaks **double** backslashes `\\` from standard JSON string escaping (`{"msg": "path\\ghp_…"}`).
- **The 6,172 compare-script `amb` exclusions (2,761 of which regress from hidden to shown):** Includes `/>` (not listed in the spec's accepted set `,` `:` `}` `]` `>`) and colon-prefixed credentials like `'{"m":"Bearer \\":a$|QSECRETQ/#\\"'` (empty-user `:secret` tokens).

---

### 3. Does `_VALUE` (or `_AWS_QUOTED_RE`) break valid JSON/XML today, or run slowly on a long line?

#### B5. Breaks valid JSON today (`_AWS_QUOTED_RE` lacks `(?!/?>|[,:}\]])`) — Blocking (RJ-N3)
`_AWS_QUOTED_RE` matches `"[^"]*"` / `'[^']*'` with no lookahead, so an empty `aws_secret_access_key=` at the end of a JSON string (after `\n` or other new boundaries where `\b` did not match today) consumes the closing quote and comma up to the next key's opening quote:

- Input: `'{"msg": "line1\\naws_secret_access_key=", "next": "ok"}'`
  - Old: `'{"msg": "line1\\naws_secret_access_key=", "next": "ok"}'` (valid JSON)
  - New: `'{"msg": "line1\\naws_secret_access_key="***REDACTED***"next": "ok"}'` (`JSONDecodeError`)
- Input: `'["line1\\naws_secret_access_key=", "ok"]'`
  - Old: `'["line1\\naws_secret_access_key=", "ok"]'` (valid JSON)
  - New: `'["line1\\naws_secret_access_key="***REDACTED***"ok"]'` (`JSONDecodeError`)

#### B6. Breaks valid XML today (`_VALUE`'s `<?`, `-->`, `]]>`, `?>`, and `_AWS_QUOTED_RE`) — Blocking (RJ-N3)
Because `_VALUE` includes `<?`, an empty prefix in XML element text (such as JUnit `<failure>` or `<system-out>` produced by `bin/k3dm-cloud-bridge:612`) eats the closing tag `</tag` or child tag `<c`:

- Input: `'<f>client-key-data: </f>'`
  - Old: `'<f>client-key-data: </f>'` (valid XML — `_KUBECONFIG_DATA_RE` previously required `^`)
  - New: `'<f>client-key-data: ***REDACTED***>'` (`ParseError`)
- Input: `'<testsuite><testcase name="t"><system-out>client-key-data: </system-out></testcase></testsuite>'`
  - Old: valid XML
  - New: `'<testsuite><testcase name="t"><system-out>client-key-data: ***REDACTED***></testcase></testsuite>'` (`ParseError`)
- Input: `'<testsuite><testcase name="t"><failure message="err">line1\\nBearer </failure></testcase></testsuite>'`
  - Old: valid XML (`\b` did not match after `\n`)
  - New: `'<testsuite><testcase name="t"><failure message="err">line1\\nBearer ***REDACTED***></testcase></testsuite>'` (`ParseError`)
- Same for `'<f>x\\nBasic </f>'`, `'<f>x\\naws_secret_access_key=</f>'`, `'<f>x%20Bearer </f>'`, `'<f>x\\nBearer <c>ok</c></f>'` (all valid XML today, all `ParseError` in rev 4).
- XML comments, CDATA, and Processing Instructions (valid today, `ParseError` in rev 4):
  - Input: `'<a/><!-- x\\nBearer -->'` → New: `'<a/><!-- x\\nBearer ***REDACTED***>'` (`ParseError`)
  - Input: `'<f><![CDATA[x\\nBearer ]]></f>'` → New: `'<f><!CDATA[x\\nBearer ***REDACTED***></f>'` (`ParseError`)
  - Input: `'<?pi data="x\\nBearer "?><a/>'` → New: `'<?pi data="x\\nBearer "***REDACTED***><a/>'` (`ParseError`; lookahead blocks `>` and `/>` but not `?>`)
- XML attributes with empty `aws_secret_access_key=` (`_AWS_QUOTED_RE` lacks lookahead):
  - Input: `'<f m="a\\naws_secret_access_key=" other="ok"/>'`
  - Old:   `'<f m="a\\naws_secret_access_key=" other="ok"/>'` (valid XML)
  - New:   `'<f m="a\\naws_secret_access_key="***REDACTED***"ok"/>'` (`ParseError`)
  - Input: `"<f m='a\\naws_secret_access_key=' other='ok'/>"`
  - Old:   valid XML
  - New:   `"<f m='a\\naws_secret_access_key='***REDACTED***'ok'/>"` (`ParseError`)

#### Performance on long lines
- **No ReDoS in `_VALUE` or `_BOUNDARY`:** All changed patterns scale linearly across 100 KB → 300 KB adversarial inputs (backslashes, spaces, ANSI without `m`, repeated `Bearer "`, `\\\"`). (Unrelated pre-existing finding: untouched `_URL_USERINFO_RE` is quadratic on long runs of `a`, taking >30 s on 300 KB on both old and new code.)
- **Minor factual discrepancy:** The spec claims `"A 300 KB line takes under 0.3 s"`, but on this `m4-air.local` the compare script itself measured `0.47 s` for `'Bearer "'` and `0.42 s` for `'\\\\\\"'` (and `0.48 s` for 300 KB of spaces).

---

### 4. Does the compare script test what it claims? What does it omit?

**No** — [2026-12-22-batch1-redact-old-new-compare.py reports `0` newly shown and `0` broken JSON only because its generator excludes every case that fails:

1. **`al` (`:11`) omits all 5 characters `_VALUE` stops on (`\`, `"`, `'`, `<`, `>`) plus spaces**, so none of the 120,000 cases generate `\/`, `\\`, inner quotes, CSV `""`, shell `'\''`, `<`/`>`, or spaces inside quoted values.
2. **`heads` (`:10`) omits 6 of the 10 changed patterns** (`_GITHUB_RE`, `_VAULT_RE`, `_STRIPE_RE`, `_WEBHOOK_SECRET_RE`, `_AWS_ACCESS_KEY_RE`, `_JWT_RE`), and **`pre` (`:13`) omits `\` and `\\`** (as well as literal `\n`/`\r`/`\t`, `\x1b[31m`, `%20`, `%0A`) — completely missing B2 across all 10 patterns.
3. **JSON validity loop (`:25-30`) never generates empty values** (`R.randint(1,10)`), nested JSON (`json.dumps(json.dumps(...))`), or `aws_session_token` (`if 'token' not in h` drops it) — completely missing B5.
4. **Zero XML validity checks** — completely missing B6.
5. **No multi-credential lines** (missing S1 adjacent quoted AWS keys) and **no `\t`/`\n`/`%20` after `Bearer`/`Basic`** (`heads` only has `'Bearer '`, `'Basic '`, `'bearer  '`).
6. **Skips 6,172 lines as `amb`** (2,761 of which regress from hidden to shown).

---

### 5. Mutants 1–16 and `must_not` coverage

- **Mutants 1–16:** All 16 mutants are killed by their named tests (tested individually on the scratch build). Two minor notes:
  - Mutant 4 (`Drop the boundary on _STRIPE_RE (no group)`) raises `IndexError` in `match.group(1) + _MARKER` rather than a pattern assertion unless a dummy group `()` is left; Mutant 9 (`Keep \b on the github_pat_ branch`) similarly raises `TypeError: NoneType + str` unless `match.group(1) or ""` is used (with `or ""`, `test_1` still kills Mutant 9 by assertion on `pre\ngithub_pat_…`).
  - Minor prose drift in Change 1: still says `(_AWS_CREDENTIAL_RE replacement code at redact.py:66-69 follows)`, whereas Change 2 moves the quoted replacement to `_AWS_QUOTED_RE` and puts `_AWS_CREDENTIAL_RE` on `_VALUE`.
- **`must_not` pre-fix red check and coverage gaps:**
  - On pre-fix code, **`RJ-N2`** (`test_identifiers_with_token_prefixes_unchanged`) and **`RJ-N4`** (`test_values_hidden_before_stay_hidden`) are both **green** (invariants; the spec relies on Mutants 4/5/12 and 13–15 instead). `RJ-N1` (test 1) and `RJ-N3` (test 4) fail on pre-fix code.
  - **Surviving mutants / untested `must_not` branches (all pass the 6 spec tests and all 16 mutants):**
    1. **`RJ-N4` (`test_5`) has no single-quoted AWS case (`aws_secret_access_key='a SECRET'`) and no `_AWS_QUOTED_RE` mutant.** Removing `'([^']*)'` from `_AWS_QUOTED_RE` passes all 6 tests and all 16 mutants while leaking:
       - Input: `"aws_secret_access_key='a QSECRETQ'"`
       - Old: `"aws_secret_access_key='***REDACTED***'"`
       - Mutant (double-quote-only `_AWS_QUOTED_RE`): `"aws_secret_access_key='***REDACTED*** QSECRETQ'"`
    2. **`RJ-N4` (`test_5`) has no multi-space/tab `Bearer`/`Basic` case**, so a literal `(?: |%20)` passes all 6 tests and all 83 existing tests while failing B4.
    3. **`RJ-N3` (`test_4`) only exercises `,` in `(?!/?>|[,:}\]])`** via `["Bearer ","x"]`. Narrowing the lookahead to `(?!,)` passes all 6 spec tests while breaking:
       - `'{"k":"Bearer "}'` → `'{"k":"Bearer "***REDACTED***'` (`JSONDecodeError`)
       - `'["Bearer "]'` → `'"Bearer "***REDACTED***'` (`JSONDecodeError`)
       - `'{"Bearer ":"x"}'` → `'{"Bearer "***REDACTED***"x"}'` (`JSONDecodeError`)
       - `'<f m="Bearer "/>'` → `'<f m="Bearer "***REDACTED***>'` (`ParseError`)

---

### Completion Report

- **Files modified:** None (read-only review; `git status --short` is empty and scratch files under `$TMPDIR/rev4_review` were removed).
- **Rules gates / shellcheck:** Not applicable (no repository files or `.sh` files were modified). Scratch verification of [test_redact.py against the rev 4 scratch module passed (`83 passed in 0.56s`), and 2026-12-22-batch1-redact-old-new-compare.py ran to completion (`0` newly shown, `0` broken JSON).
- **Secrets / credentials:** Confirmed none introduced (no files modified; all probe inputs used made-up placeholders).
- **Tests:** Confirmed no test was deleted or weakened.

