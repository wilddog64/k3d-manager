# Blind review: Slack scrubber fix spec rev 1

Spec: `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md` (lines 33-145)

## Verdict: READY WITH FIXES

The design is sound and the two patterns do what the spec's own tests say. Three things need fixing before dispatch: a missed live credential shape, leaks through common escaped forms, and mutant claims that do not hold as written (E1 could not be met).

I edited nothing in the repo, made no commits, and used no network, Keychain or live system. All experiments used made-up secrets, run with `python3 -I` or in a scratch copy of tracked `bin/`, `scripts/` and `Makefile`.

---

## BLOCKING

### B1. Slack `response_url` credentials are not covered
- **Evidence:** spec line 64 allows only `(?:services|workflows|triggers)/`. Slash-command and interactive `response_url`s are `https://hooks.slack.com/commands/...` and `/actions/...`.
- **Why it matters here:** they are short-lived bearer credentials, and this project stores them at `bin/k3dm-webhook:3030`, `:3166`, `:3262`, `:3331`.
- **Existing scrubbers already cover them:** `scripts/lib/webhook/lifecycle.py:98` (`https?://hooks\.slack\.com/\S+`, IGNORECASE) and `scripts/lib/acceptance/runner.py:46` (`https://hooks\.slack\.com/\S+`). Rev 1 would leave the shared scrubber narrower than both.
- **Callers that get no cover:** `job_output.py:54`, `status.py:472`, `bin/k3dm-cloud-bridge:499/666/733`, `bin/k3dm-hermes:601/1004`, `e2e_triage.py:70`.
- **Experiment (rev 1):**
  ```
  SAME 'resp https://hooks.slack.com/commands/T0/123/EXAMPLEsecret'
  SAME 'resp https://hooks.slack.com/actions/T0/123/EXAMPLEsecret'
  SAME 'app https://hooks.slack.com/app/T0/123/EXAMPLEsecret'
  ```
- **Fix:** drop the path allowlist and redact any non-empty path after `hooks.slack.com/`. The control `"hooks.slack.com is the relay host"` still passes, as does `"https://hooks.slack.com/ is up"`. Add test-1 parameters for `/commands/` and `/actions/`.

### B2. Mutant claims in N1/N2 are wrong or ambiguous
Spec lines 122 and 124. I applied each mutant to a scratch copy with the spec's new test parameters added (each replacement asserted `count==1`).

| Mutant | Spec claim | Observed |
|---|---|---|
| Pre-fix | red on tests 1, 3 | 9 failed (7 in test 1, 2 in test 3) — as claimed |
| Fixed | green | 53 passed |
| M-a drop token pattern | red on 1, 3 | 6 failed (5 in test 1, 1 in test 3) — as claimed |
| M-b drop webhook pattern | red on 1, 3 | 3 failed (2 in test 1, 1 in test 3) — as claimed |
| M-c narrow to `xox[abpr]` | red on 1: xoxe, xapp | red on `refresh xoxe-` and `rotating` only; **xapp stays green** (it is a separate alternative) |
| M-d remove `(?:\.xox[a-z])?` | red on 1: "rotating keeps its secret" | red on 1, but only by exact match: output is `rotating xoxe.***REDACTED***`, the secret is gone |
| M-e floor to `+` | red on 2 | red on `xoxo-hugs` — as claimed |
| M-e floor to `{5,}` | — | **survives, 53 passed** (`hugs` is 4 characters, so the boundary is not pinned) |
| M-f as `(?<=hooks\.slack\.com/)\S+` | red on 2 | **survives, 53 passed** |
| M-f as `hooks\.slack\.com\S*` | red on 2 | red on 2 and also on two test-1 parameters |
| Drop `triggers` (not in spec) | — | **survives**: no test covers `triggers` |
| Drop `xapp` (not in spec) | — | red on 1 (app) |
| Drop `\b` (not in spec) | — | **survives**: no test needs the boundary |

Also: the control `"see https://api.slack.com/messaging/webhooks"` cannot go red under any mutant of either pattern.

**Fix:**
- Write each mutant as an exact before/after string.
- Correct M-c's claim to "xoxe, rotating", or add a separate drop-`xapp` mutant.
- Reword M-d to "leaves the `xoxe.` prefix".
- Pin the floor with a 5-character control (`xoxo-hello`) and a 6-character positive.
- Add a `triggers` parameter if the allowlist stays.
- If B1 is adopted, replace M-f with "pattern loses the `/` requirement", red on the bare-host control.

### B3. Common escaped forms leak the full secret
Spec lines 63-64. Experiment (rev 1), all unchanged:
```
SAME 'text=hello%20xoxb-123-456-EXAMPLEabc'                 (\b fails after "0")
SAME 'json "line1\\nxoxb-123-456-EXAMPLEabc"'               (literal \n, \b fails after "n")
SAME 'tab\\txoxb-123-456-EXAMPLEabc'
SAME 'SLACK_xoxb-123-456-EXAMPLEabc'                        (\b fails after "_")
SAME 'ansi \x1b[31mxoxb-123-456-EXAMPLEabc\x1b[0m'          (\b fails after "m")
SAME 'jsonesc https:\\/\\/hooks.slack.com\\/services\\/T00000000\\/B00000000\\/EXAMPLEsecret'
SAME 'urlenc https%3A%2F%2Fhooks.slack.com%2Fservices%2FT00000000%2FB00000000%2FEXAMPLEsecret'
SAME 'upper https://HOOKS.SLACK.COM/services/...'
SAME 'port https://hooks.slack.com:443/services/...'
SAME 'gov https://hooks.slack-gov.com/services/...'
```
- **Most likely in practice:** ANSI-coloured output, JSON-escaped newlines in log lines, and the `\/` form (Slack's own API JSON escapes slashes).
- **Callers exposed:** make-log tails (`job_output.py:54`) and agent output (`agent.py:1166`, which scrubs before the ANSI strip at `:1167`).
- **Fix (candidate, tested):**
  ```python
  _SLACK_TOKEN_RE = re.compile(r"(?:xox[a-z](?:\.xox[a-z])?-|\bxapp-\d+-)[A-Za-z0-9%-]{6,}")
  _SLACK_WEBHOOK_RE = re.compile(r"(?i)(hooks\.slack(?:-gov)?\.com(?::\d+)?(?:\\?/|%2F)+)[^\s\"'<>|)]+")
  # replacement: group(1) + _MARKER, same lambda as _KUBECONFIG_DATA_RE at redact.py:79
  ```
- **Result:** 28 of 28 cases matched expectations — all spec test parameters and controls, every leak above, plus the B1, S1 and S2 cases.
- **Cost:** a one-line change to the replacement condition at `redact.py:79`; the spec must say so.
- If any form is deliberately left out, list it under a "known not covered" line instead of leaving it implicit.

---

## SHOULD

### S1. Greedy `\S+` eats structure after the URL
- **Experiment (rev 1):**
  ```
  '{"url":"https://hooks.slack.com/services/…","ok":true}'  -> '{"url":"https://hooks.slack.com/***REDACTED***'      (JSONDecodeError)
  '<failure message="POST https://hooks…/…">body</failure><testcase name="next"/>'
        -> '<failure message="POST https://hooks.slack.com/***REDACTED*** name="next"/>'                          (ExpatError)
  '(see https://hooks…/…).' -> '(see https://hooks.slack.com/***REDACTED***'
  '<https://hooks…/…|relay> down' -> '<https://hooks.slack.com/***REDACTED*** down'
  'url=https://hooks…/…;status=500;body=channel_not_found' -> 'url=https://hooks.slack.com/***REDACTED***'
  ```
- **Caller affected:** `bin/k3dm-cloud-bridge:499` scrubs a whole `junit.xml` and publishes it. So the Contract-readers claim "redacting more cannot break" (spec lines 97-98) is not strictly true.
- **Not a new class:** `_BEARER_RE` and the bare key=value branch do the same (`redact.py:13,15`), and `docs/plans/v1.49.0-dispatch-prior-art-a0a-webhook-quiet-lookup.md:70` already notes it.
- **Fix:** end the match at `[^\s"'<>|)]+` (as in the B3 candidate); add a JSON parameter with exact expected output.

### S2. False positives from `\bxapp-` and a low floor on prose
- **Experiment (rev 1):**
  ```
  CHANGED 'xapp-store-release' -> '***REDACTED***'
  CHANGED 'the xapp-launcher binary' -> 'the ***REDACTED*** binary'
  CHANGED 'xoxo-kisses' -> '***REDACTED***'
  CHANGED 'placeholder xoxb-your-token-here' -> 'placeholder ***REDACTED***'
  CHANGED 'file docs/bugs/webhook-xoxb-token-leak.md' -> 'file docs/bugs/webhook-***REDACTED***.md'
  CHANGED 'branch fix/xoxa-rotation-handling' -> 'branch fix/***REDACTED***'
  ```
- **Repo impact today:** none. No tracked filename, branch or commit subject (last 8000) matches; the only tracked text hits are test fixtures and docs examples such as `xoxb-QZ7K-fixture-secret-token`.
- **Fix:** `xapp-\d+-` removes the xapp cases (real app tokens are `xapp-1-…`). The `xox?-` prose cases are acceptable over-redaction, but record them under N2 as accepted. Spec line 68 is wrong that the floor keeps "short words such as `xoxo-`": it keeps only tails under 6 characters.

### S3. `xoxd-` session cookies are redacted only up to the first `%`
- **Experiment (rev 1):**
  ```
  'cookie d=xoxd-EXAMPLEaa%2BbbSECRETTAIL%2FccMORESECRET%3D%3D' -> 'cookie d=***REDACTED***%2BbbSECRETTAIL%2FccMORESECRET%3D%3D'
  SAME 'cookie xoxd-abc%2BSECRETTAILSECRETTAIL'
  ```
- Spec line 67 implies `xox[a-z]` coverage. This shape is unlikely in this project.
- **Fix:** add `%` to the character class (in the B3 candidate), or state `xoxd` as not covered.

### S4. Line-wrapped secrets leak the tail
- **Experiment (rev 1):** `'wrapped xoxb-123-456-\nEXAMPLEabcSECRET'` -> `'wrapped ***REDACTED***\nEXAMPLEabcSECRET'`; same for a URL split after `/B…/`.
- Related and pre-existing: `job_output.py:50-54` truncates before scrubbing, so a secret cut at the head boundary can lose its prefix and pass.
- **Fix:** out of scope here; record as a known limit in the bug doc.

### S5. The scrubber inventory in the spec is incomplete and one reference is wrong
- **Wrong reference:** spec lines 38-40 cite `bin/k3dm-dispatch-metrics:34 (xox[a-z]-…)`. That pattern is at `bin/k3dm-ask-bash:34`; dispatch-metrics has its own at `:871` (`xox[abpr]-…{6,}`, `hooks\.slack\.com/services/\S+`).
- **Not listed:** `bin/k3dm-dispatch-stall-diagnose:42` (same pattern as `:871`) and `scripts/lib/webhook/lifecycle.py:98`.
- So there are six other Slack scrubbers, not four.
- **Scope judgement:** leaving them out is right for this fix. `dispatch-logs:83` and `dispatch-metrics:870` call `hermes.e2e_triage.redact` first, so they inherit the fix. `ask-bash` is sed in a different process.
- **Fix:** correct the list and file one ideas row or P3 for consolidation, noting that `xox[abpr]` in three of them misses `xoxe`, `xoxs`, `xapp` on any path that does not go through `scrub_credentials`.

### S6. Contract readers omits the indirect callers
- **Direct list is complete:** my grep finds the same 16 direct call sites as spec lines 98-102.
- **Missing, via `hermes.e2e_triage.redact` (`e2e_triage.py:68-71`):** `bin/k3dm-dispatch-logs:17/83`, `bin/k3dm-dispatch-metrics:29/870`, `scripts/plugins/e2e.sh:1001`, `scripts/plugins/e2e_remote.sh:572`, `scripts/lib/hermes/e2e_bugs.py:8`, `sensors.py:19`, `docs_drift.py:68`, `status_triage.py:5`, `app_health_triage.py:3`.
- **Missing, via `acceptance.runner.redact`:** `scripts/lib/acceptance/drafts.py:10`, `scenarios/k3dm_tests.py:40`.
- **Count mismatch:** line 25 says "22 non-test callers"; the list has 16.
- I found no caller that reuses scrubbed text as a URL or token.
- **Fix:** add the indirect callers and correct the count.

### S7. The Rules test command is too narrow
- Spec line 107 runs only `test_redact.py` and `scripts/tests/hermes/`. Other suites carry Slack-shaped fixtures through scrubbed paths (list below).
- **Fix:** add `test_dispatch_logs.py`, `test_operator_acceptance.py`, `test_cloud_bridge.py`, `test_slack_bot_post_logging.py`, the `test_webhook_*.py` files and `webhook_lifecycle.py` to Rules and E1, or use the full land test set.

---

## NIT

- **N-1.** Spec line 8 `**Waiting on:** investigation` is stale for a doc with a drafted spec; line 11 says `make find-similar-docs` was not run.
- **N-2.** Spec line 60 does not say where in the `patterns` tuple the new entries go. Order is harmless in my tests; say "append at the end".
- **N-3.** On the lifecycle surface, test 3's webhook parameter is already green pre-fix because of `lifecycle.py:98`; it is red only via `job_output` and triage. The claim holds, but that surface proves nothing for that parameter.
- **N-4.** Uppercase `XOXB-…` and the underscore form `xoxb_…` pass unchanged. These are not real shapes; no action.

---

## Checked and found fine

- **Spec's own tests:** all new parameters are red on pre-fix code and green with the rev-1 patterns (9 failed pre-fix, 53 passed fixed).
- **Token coverage:** `xoxb`, `xoxp`, `xoxa-2-`, `xoxr`, `xoxs`, `xoxe-`, `xoxe.xoxp-`, `xoxe.xoxb-`, `xapp-1-` and `xoxc-` are all fully redacted. The `{6,}` floor lets no real token through.
- **Order after key=value, Bearer and userinfo:**
  - `token=xoxb-…`, `SLACK_BOT_TOKEN: xoxb-…`, `token: "xoxb-…"` and `Authorization: Bearer xoxb-…` keep their existing output.
  - `--token xoxb-…` and `SLACK_WEBHOOK_URL=https://hooks…` (no sensitive key word) are now caught by the new patterns.
  - `…/services/…?token=abc` gives `https://hooks.slack.com/***REDACTED***`.
  - There is no overlap with `_URL_USERINFO_RE`: `https://u:xoxb-…@hooks.slack.com/services/…` gives `https://u:***REDACTED***@hooks.slack.com/***REDACTED***`.
- **Punctuation around tokens:** `"…"`, `(…)`, `<…>` and JSON `{"t":"xoxb-…","ok":true}` keep their delimiters.
- **Downstream double redaction is harmless:** `runner.py:57` and `lifecycle.py:98` both still match the already-redacted URL, and `e2e_triage.redact` converts the marker to `<redacted>`.
- **No regressions in existing tests** (scratch copy, scratch HOME):
  - Suites run: `test_redact.py`, `scripts/tests/hermes/`, `test_operator_acceptance.py`, `test_slack_bot_post_logging.py`, `test_webhook_agent_env.py`, `test_host_status.py`, `test_webhook_ask_docs_thread.py`, `test_webhook_notify_route.py`, `test_webhook_cluster_status_thread.py`, `test_dispatch_logs.py`, `test_webhook_thread_dispatch.py`, `test_webhook_doctor.py`, `test_webhook_ask_delivery.py`, `test_cloud_bridge.py`, `test_describe_pod_env_masking.py`, `test_diagnostics_job_id.py`.
  - Result: 977 passed, 19 failed on baseline, and the identical 19 failed with the fix. I did not diagnose the 19 (in `test_repairs.py`, `test_slack_sensors.py`, `test_operator_acceptance.py`); the scratch copy has no `docs/` or `.git`, which is the likely cause.
  - `webhook_lifecycle.py`: 22 tests OK both before and after.
  - Not run: bats suites and `make lint-python`.
- **Upstream:** I did not re-check the spec's claim that lib-foundation carries no copy of `scrub_credentials`; my caller grep over `bin/` and `scripts/` showed no hit under `scripts/lib/foundation`.

## Experiment files

All in `/private/tmp/claude-501/s/637390814052/scratchpad/`:
- `/private/tmp/claude-501/s/637390814052/scratchpad/exp.py` — rev-1 regexes against token, boundary, URL, punctuation and false-positive cases
- `/private/tmp/claude-501/s/637390814052/scratchpad/exp2.py` — XML/JSON damage, key=value interaction, candidate patterns
- `/private/tmp/claude-501/s/637390814052/scratchpad/mut.sh` — pre-fix, fixed and mutant runs
- `/private/tmp/claude-501/s/637390814052/scratchpad/copy/` — scratch copy of tracked `bin/`, `scripts/`, `Makefile`, left with the rev-1 fix applied
