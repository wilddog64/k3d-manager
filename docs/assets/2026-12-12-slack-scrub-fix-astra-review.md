# Verdict — NOT READY

The proposed fix passes its named examples, but leaves Slack credential shapes exposed and can corrupt structured output.

The dispatched spec explicitly requires a **blind, read-only review**. I completed that review without modifying files, accessing live systems, or reading other reviews.

## BLOCKING

**B1 — Missing Slack credential shapes.**  
`docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md:63-69`

The proposed patterns miss the following synthetic examples.

- Workflow tokens beginning with `xwfp-`.
- Slack response URLs under `/commands/` and `/actions/`.
- GovSlack webhook URLs.
- JSON-escaped and percent-encoded webhook paths.
- Mixed-case webhook hostnames.

The repository already contains response URL fixtures at `scripts/tests/bin/test_webhook_notify_route.py:564` and `scripts/tests/bin/webhook_lifecycle.py:311`.

**Fix:** Extend the recognized token families, hosts and credential paths. Define supported escaped representations and add exact-output regression cases for each. Verify the complete token inventory against Slack documentation before approval, since this review prohibits network access.

**B2 — Webhook matching corrupts JUnit XML and JSON.**  
`docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md:64`  
`bin/k3dm-cloud-bridge:499`

The proposed `\S+` consumes closing quotes, XML tags, Slack link delimiters and adjacent JSON fields. The cloud bridge applies the scrubber directly to serialized JUnit XML.

The in-memory probe produced:

```text
{"u":"https://hooks.slack.com/***REDACTED***
JUnit parse: no element found: line 1, column 58
```

**Fix:** Bound matches to credential path components. Add regression tests that parse the resulting XML and JSON and verify adjacent fields and punctuation survive.

**B3 — Output truncation can expose credential suffixes.**  
`scripts/lib/webhook/job_output.py:49-54`  
`scripts/lib/webhook/lifecycle.py:84-91,109-114`

Job output is truncated before scrubbing. Lifecycle also reads a bounded tail before scrubbing. A credential crossing either boundary can lose its identifying prefix while retaining sensitive content.

**Fix:** Scrub before truncation where possible. Handle partial leading records in bounded reads and add boundary-crossing tests. Expand the implementation scope or explicitly qualify M1 and N1.

## SHOULD

**S1 — Ordinary text is over-redacted.**  
`docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md:63,80-81`

Both `xoxo-friends` and `xapp-config` become `***REDACTED***`. The six-character floor protects only the short example.

**Fix:** Use documented token families and structural constraints. Add longer prose, package names and commit subjects as negative controls.

**S2 — Mutant expectations need correction.**  
`docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md:122-129`

- M-d leaves `xoxe.***REDACTED***`. The exact-output assertion catches the residual prefix, but the inner secret is already masked.
- M-f, when implemented as matching all `hooks.slack.com` text, also fails both webhook exact-output cases in test 1.
- M-c needs an exact replacement expression to establish whether `xapp-` remains supported.
- N2 passes on pre-fix code by design. Its regression evidence comes from mutants.

**Fix:** Specify each mutation literally and document the expected failing parameter IDs.

**S3 — Cross-surface tests overstate independent coverage.**  
`scripts/tests/bin/test_redact.py:101-111`  
`scripts/lib/webhook/lifecycle.py:98-106`

Lifecycle already masks the proposed HTTPS webhook example independently. Removing the shared webhook pattern therefore leaves that lifecycle assertion green.

The current assertions also check only whether the entire original string disappeared. Partial disclosure can pass.

**Fix:** Assert expected surface-specific output and absence of synthetic secret suffixes. Add independent cases for triggers, legacy tokens, rotating bot tokens and workflow tokens.

**S4 — Correct the caller inventory and scope assessment.**  
`docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md:25,95-103`

I found **16 direct non-test call sites**, all represented in Contract readers. The earlier count of 22 is inconsistent with the checkout.

The claim that all consumers are display-only also needs qualification. The cloud bridge produces XML artifacts, and `scripts/lib/webhook/agent.py:1166-1169` passes scrubbed output into an observation parser.

The four additional scrubbers can remain separate from this implementation, subject to tracking their residual coverage gaps. Three already receive shared redaction directly or through Hermes.

| Component | Evidence | Assessment |
|---|---|---|
| Acceptance runner | `scripts/lib/acceptance/runner.py:46,57` | Shared scrubber followed by local rules |
| Dispatch logs | `bin/k3dm-dispatch-logs:17,80-85` | Hermes redaction followed by local rules |
| Dispatch metrics | `bin/k3dm-dispatch-metrics:29,870-871` | Hermes redaction followed by local rules |
| Ask Bash | `bin/k3dm-ask-bash:34-37` | Independent rules, missing webhook coverage |

## NIT

**N1 — Correct stale source references.**  
The draft’s `bin/k3dm-dispatch-metrics:34` and `bin/k3dm-ask-bash:42` references should point to lines 871 and 34–35 respectively.

## Checks that passed

- All seven proposed credential examples were red on pre-fix code and green with the proposed patterns.
- All three proposed ordinary-text controls remained unchanged.
- The existing key-value and URL-userinfo handling correctly masked the synthetic credential cases I exercised.
- The proposed pattern handled a rotating `xoxe.xoxb-` example.
- The proposed webhook pattern handled `/triggers/`.
- No direct non-test caller was missing from Contract readers.

## Gate output

The dispatched review's Rules section contains no executable gate commands. It prohibits file edits, network calls and live-system access.

I ran read-only Python probes using the existing scrubber, the proposed expressions, extracted production functions and an in-memory job fixture. These are probe results, not a full pytest run.

```text
failed cases   T1/7 T2/3 T3/2  job lifecycle Hermes (exposed inputs)
pre            7 0 2     2 1 2
draft          0 0 0     0 0 0
M-a            5 0 1     1 1 1
M-b            2 0 1     1 0 1
M-c            3 0 0     0 0 0
M-d            1 0 0     0 0 0
M-d rotating: rotating xoxe.***REDACTED***
M-e            0 1 0     0 0 0
M-f            2 1 0     0 0 0
```

Additional synthetic probe output:

```text
https://hooks.slack.com/commands/T0/B0/EXAMPLE
https://hooks.slack.com/actions/T0/B0/EXAMPLE
https://hooks.slack.com/***REDACTED***
https:\/\/hooks.slack.com\/services\/T0\/B0\/EXAMPLE
https:%2F%2Fhooks.slack.com%2Fservices%2FT0%2FB0%2FEXAMPLE
https://HOOKS.slack.com/services/T0/B0/EXAMPLE
https://hooks.slack-gov.com/services/T0/B0/EXAMPLE
xwfp-123456-EXAMPLE
***REDACTED***
***REDACTED***
***REDACTED***
xoxb-%31EXAMPLE
token=***REDACTED***
https://u:***REDACTED***@host
<https://hooks.slack.com/***REDACTED***
{"u":"https://hooks.slack.com/***REDACTED***
JUnit parse: no element found: line 1, column 58
```

The probe harness emitted two invalid-escape `SyntaxWarning` messages for its mutation string. Execution completed successfully.

The implementation pytest, lint, Makefile and audit gates were not run under the read-only review restriction. No shell files were changed.

`git status --short` returned empty output.

**Changed files:** None.