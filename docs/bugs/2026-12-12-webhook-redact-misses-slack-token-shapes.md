# `scrub_credentials` does not redact Slack token shapes (`xoxb-…`, `xoxp-…`)

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; security finding, standing track: never parked below P2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-12
**Prior art:** grep `xox` docs/bugs — `2026-10-25-dispatch-run-log-not-viewable-from-grafana.md` (read, different component: the dispatch run-log scrubber already has `xox[abpr]-[A-Za-z0-9-]{6,}`; `webhook/redact.py` never got it); `make find-similar-docs` not run

## What happened

Found by Astra's blind review of docs drift child B rev 1 (2026-12-12, finding S3) and confirmed by Claude on m4 the
same day:

```text
$ python3 -I -c '... from webhook.redact import scrub_credentials as s; print(s("fix xoxb-123-456-EXAMPLE ghp_abcdefABCDEF1234"))'
fix xoxb-123-456-EXAMPLE ***REDACTED***
```

The GitHub-shaped value is redacted; the Slack-shaped value passes through. `scripts/lib/webhook/redact.py:10-29` has
patterns for key=value, Bearer, Basic, JWT, URL userinfo, Vault, GitHub, Stripe, `whsec_`, AWS and PEM, but none for
Slack tokens (`xoxb-`, `xoxp-`, `xoxa-`, `xoxr-`, `xoxe.`/`xapp-`). `scrub_credentials` has 22 non-test callers in
`scripts/` and `bin/` (grep 2026-12-12), including Hermes `e2e_triage.redact`, so any Slack post or log line that
carries a bare Slack token in free text is not scrubbed. A token written as `token=xoxb-…` is still caught by the
key=value pattern.

No live leak is known. The Slack bot token itself is held in Keychain and is not printed by any known path
(`2026-09-15-update-webhook-slack-token-echo.md`, FIXED).

## Fix options (for triage)

1. Add a Slack pattern to `redact.py` (align with the dispatch run-log scrubber's `xox[abpr]-…`, plus `xoxe.`/`xapp-`),
   with a regression test and a positive control; check whether lib-foundation carries a copy that needs the same change
   upstream first.
2. Leave it and document the supported shapes (not recommended: security track).
