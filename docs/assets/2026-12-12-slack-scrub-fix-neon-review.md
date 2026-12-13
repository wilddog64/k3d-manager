# Neon review: Slack token scrub fix, rev 2

**Reviewer:** Neon (gemini-4-neon-medium), blind, read-only. **Date:** 2026-12-12. **Verdict:** READY WITH FIXES. File links flattened to text, host name shortened; otherwise as received.

### Verdict: **READY WITH FIXES**

Reviewed the rev 2 fix spec in 2026-12-12-webhook-redact-misses-slack-token-shapes.md against redact.py, test_redact.py, all direct/indirect callers, and the six other Slack scrubbers.

---

### Findings

#### BLOCKING

- **B1 — M1 contradicts `_SLACK_TOKEN_RE` for glued `xapp-` tokens (leaks after `\n`, `%20`, ANSI, and `SLACK_`).**
  - **Evidence:** 2026-12-12-webhook-redact-misses-slack-token-shapes.md, L266, L290; agent.py.
  - M1 requires: *"scrub_credentials redacts Slack bot, user, refresh, rotating, cookie and app tokens, even when glued to a prefix"*. Because `_SLACK_TOKEN_RE` keeps `\b` before `xapp-\d+-`, and `n`, `0`, `m`, and `_` are word characters, an `xapp-1-…` token passes through unredacted in all four glued contexts tested for bot tokens: JSON literal `\n`, URL-encoded `%20`, ANSI color codes (`\x1b31m`, which matters because [agent.py calls `scrub_credentials` *before* `_ANSI.sub`), and `SLACK_`. Known limits (L266) only mentions `SLACK_xapp-…`.
  - **Fix:** Either (a) drop `\b` before `xapp-\d+-` (the `-\d+-` + 6-char tail already keeps `xapp-launcher` and `xapp-store-release` untouched; `mxapp-1-abcdefgh` is contrived), drop the `mxapp` control/M-h, and add a glued `xapp-` test case; or (b) narrow M1 to specify *"glued to a prefix (for `xox*` tokens)"* and update Known limits L266 to include `\n`, `%20`, and ANSI `\x1b31m` before `xapp-`. Option (a) is recommended because ANSI and JSON-`\n` output occur in real callers.

#### SHOULD

- **S1 — `<` in the webhook stop set has no test or mutant.**
  - **Evidence:** [2026-12-12-webhook-redact-misses-slack-token-shapes.md, L212-L220, L339-L343; k3dm-cloud-bridge.
  - Mutants M-s..M-w cover dropping `)`, `>`, `|`, `"`, `'` from `[^\s\"'<>|)]+`, but nothing tests `<`. In `test_slack_webhook_redaction_keeps_json_and_xml_parseable`, `_HOOK_URL` is only inside `message="…"` (stopped by `"`). Removing `<` from the stop set leaves all 82 tests green, yet breaks XML when a webhook URL appears in an element body (`<failure>POST https://hooks…</failure>` swallows `</failure>` and fails `minidom.parseString` with `mismatched tag`).
  - **Fix:** Include `_HOOK_URL` inside the `<failure>…</failure>` element body in `test_slack_webhook_redaction_keeps_json_and_xml_parseable` and add mutant `M-x` (drop `<` from the stop set -> red on `parseable`).

- **S2 — Double-escaped JSON (`\"`) is corrupted by `_SLACK_WEBHOOK_RE`.**
  - **Evidence:** 2026-12-12-webhook-redact-misses-slack-token-shapes.md, L82-L84.
  - For a JSON string embedded in another JSON object (`{"log": "{\"url\": \"https://hooks…\", \"ok\": true}"}`), `[^\s\"'<>|)]+` consumes the `\` immediately before `"`, leaving an unescaped `"` that fails `json.loads`.
  - **Fix:** Either match `(?:\\/|[^\s\"'<>|)\\])+` (consuming `\/` while stopping before `\"`) or record double-escaped JSON under Known limits.

#### NIT

- **N1 — Stale/incomplete caller references in Contract readers.**
  - **Evidence:**
    1. 2026-12-12-webhook-redact-misses-slack-token-shapes.md cites `bin/k3dm-hermes:601, :1004`; actual lines in this tree are `:662` and `:1065`.
    2. L245-L248 omits three indirect `e2e_triage.redact` call sites in `bin/k3dm-hermes:529`, `:619`, `:1143`.
    3. L256 groups `bin/k3dm-ask-bash:34` under `xox[abpr]` missing `xoxe`/`xoxs`/`xapp`; k3dm-ask-bash actually has `xox[a-z]-` and `xapp-` (what it misses is `hooks.slack.com`, the `xoxe.` prefix of rotating tokens, and `%` in `xoxd-`).
  - **Fix:** Update those line numbers, add `bin/k3dm-hermes:529, :619, :1143` to indirect callers, and adjust the `k3dm-ask-bash` note.

- **N2 — Bare host mention control is also intent-only.**
  - **Evidence:** 2026-12-12-webhook-redact-misses-slack-token-shapes.md, L336, L345-L346.
  - Under M-p (`+` -> `*`), `_HOOKS + " is the relay host"` still passes because the following space is excluded by `[^\s"'<>|)]+`; only `"https://" + _HOOKS + "/ is up"` fails. Note it beside the docs-link control at L345.

---

### Checked and found fine

- **Coverage & pattern design:** `_SLACK_TOKEN_RE` covers `xoxb-`, `xoxp-`, `xoxa-`, `xoxr-`, `xoxe-`, `xoxd-` (including `%`-encoded cookies), `xoxc-`, `xoxs-`, rotating `xoxe.xoxp-`/`xoxe.xoxb-`, and `xapp-<digits>-` with a 6-char floor. `_SLACK_WEBHOOK_RE` covers all `hooks.slack.com` and `hooks.slack-gov.com` paths, mixed case, optional `:port`, `\/`, and `%2F`, while preserving the host via group 1 at redact.py.
- **False positives:** Full non-test repo scan across `scripts/`, `bin/`, and `Makefile` produced 0 runtime hits (only one docstring comment at render.py).
- **Ordering & caller interaction:** Running after `_KEY_VALUE_RE` and `_URL_USERINFO_RE` works cleanly (including userinfo + webhook URLs). Keeping `hooks.slack.com/` preserves compatibility with lifecycle.py and runner.py, and harmlessly supersedes the downstream regexes in k3dm-dispatch-logs and k3dm-dispatch-metrics.
- **Mutants:** Executed all 24 listed mutants (`M-a`..`M-w`) in memory against the exact spec diff; every single mutant reproduced its exact failure count and test set (0 mismatches).
- **Scope:** Leaving the six other scrubbers out of scope here is right — four already run on top of `scrub_credentials` (directly or via `e2e_triage.redact`), and consolidating `k3dm-dispatch-stall-diagnose` and `k3dm-ask-bash` is a separate follow-up.

---

### Gate / Read-only verification

- Machine: `m4` (`hostname && uname -n`).
- Read-only compliance: `git status --short` returned empty (no files modified, no commits, no network calls, no Keychain, no `memory-bank/` edits, no real secrets printed).
- Files changed: **None** (read-only review).
