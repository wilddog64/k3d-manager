# `scrub_credentials` does not redact Slack tokens or Slack webhook URLs

**Status:** OPEN — fix spec rev 1 DRAFT, 2026-12-12 (Claude); security track (no triage slot needed)
**Priority:** P2 (proposed; security finding, standing track: never parked below P2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-12
**Intent approval words:** pending
**Intent approved:** pending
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

## Recurrence / widened finding (Claude, m4, 2026-12-12)

The same probe shows three more shapes pass through unredacted, one of them worse than the bot token: a **Slack
incoming-webhook URL** (`https://hooks.slack.com/services/T…/B…/<secret>`) is a bearer credential (anyone holding it
can post to the channel), and the Hermes relay is one. `xapp-` app-level tokens and `xoxe.xoxp-` rotating tokens also
pass. Four other scrubbers already cover Slack, each differently: `scripts/lib/acceptance/runner.py:46`
(`hooks\.slack\.com/\S+|xox[abpors]-…`), `bin/k3dm-dispatch-logs:22` (`xox[abpr]-…{6,}`, `hooks\.slack\.com/services/\S+`),
`bin/k3dm-dispatch-metrics:34` (`xox[a-z]-…`), `bin/k3dm-ask-bash:42`. The shared scrubber has none.

```text
$ python3 -I -c '... print(repr(s(x))) for x in [hooks URL, xapp-…, xoxe.xoxp-…, xoxp-…]'
'post https://hooks.slack.com/services/T00000000/B00000000/EXAMPLEexampleEXAMPLE1234 failed'
'xapp-1-A0EXAMPLE-1234-abcdef'
'xoxe.xoxp-1-EXAMPLE'
'xoxp-12-34-EXAMPLE'
```

## Fix spec (rev 1)

### Before You Start

Read `CLAUDE.md`; `scripts/lib/webhook/redact.py` (whole file, 112 lines); `scripts/tests/bin/test_redact.py` (whole
file). Pull `k3d-manager-v1.50.0`. lib-foundation carries no copy of `scrub_credentials` (grep of
`scripts/lib/foundation`, 2026-12-12), so there is no upstream-first step.

### Change (`scripts/lib/webhook/redact.py` only)

Add two patterns and include them in `scrub_credentials`'s `patterns` tuple (replacement `_MARKER`, like the others):

```python
_SLACK_TOKEN_RE = re.compile(r"\b(?:xox[a-z](?:\.xox[a-z])?|xapp)-[A-Za-z0-9-]{6,}")
_SLACK_WEBHOOK_RE = re.compile(r"(?<=hooks\.slack\.com/)(?:services|workflows|triggers)/\S+")
```

`_SLACK_TOKEN_RE` covers `xoxb-`, `xoxp-`, `xoxa-`, `xoxr-`, `xoxs-`, `xoxe-`, the rotating `xoxe.xoxp-` form and
`xapp-`; the `{6,}` floor keeps short words such as `xoxo-` in prose. `_SLACK_WEBHOOK_RE` keeps the scheme and host
(`https://hooks.slack.com/***REDACTED***`) so a log still says a Slack post failed. No other change: the four other
scrubbers listed above stay as they are (consolidating them is out of scope).

### Tests (names exact; all in `scripts/tests/bin/test_redact.py`)

1. `test_credential_shapes_are_scrubbed` — add parameters, exact expected output:
   `("bot xoxb-123-456-EXAMPLEabc", "bot ***REDACTED***")`, `("user xoxp-12-34-EXAMPLEabc", "user ***REDACTED***")`,
   `("refresh xoxe-1-EXAMPLEabcdef", "refresh ***REDACTED***")`, `("rotating xoxe.xoxp-1-EXAMPLEabc", "rotating ***REDACTED***")`,
   `("app xapp-1-A0EXAMPLE-1234-abcdef", "app ***REDACTED***")`,
   `("post https://hooks.slack.com/services/T00000000/B00000000/EXAMPLEexample1234 failed", "post https://hooks.slack.com/***REDACTED*** failed")`,
   `("wf https://hooks.slack.com/workflows/T0/A0/1/EXAMPLE", "wf https://hooks.slack.com/***REDACTED***")`.
2. `test_non_credentials_are_unchanged` — add (positive controls for the `{6,}` floor and the path anchor):
   `"xoxo-hugs"`, `"see https://api.slack.com/messaging/webhooks"`, `"hooks.slack.com is the relay host"`.
3. `test_tier2_secrets_are_redacted_across_output_surfaces` — add `"xoxb-123-456-EXAMPLEabc"` and
   `"https://hooks.slack.com/services/T00000000/B00000000/EXAMPLEexample1234"` to its parameters (they must vanish
   from `job_output`, the lifecycle Slack tail and Hermes `e2e_triage.redact`).

Every existing test in the file stays green unchanged.

### Files

| File | Change |
|---|---|
| `scripts/lib/webhook/redact.py` | two patterns, added to the `patterns` tuple |
| `scripts/tests/bin/test_redact.py` | new parameters in tests 1-3 |

### Contract readers

`scrub_credentials` callers (grep 2026-12-12, all display/log/post paths; none uses the scrubbed text as a URL or
token afterwards, so redacting more cannot break a send): `scripts/lib/hermes/e2e_triage.py:70`,
`scripts/lib/acceptance/runner.py:57`, `bin/k3dm-cloud-bridge:499`, `:666`, `:733`, `bin/k3dm-hermes:601`, `:1004`,
`scripts/lib/webhook/ask_docs.py:59`, `scripts/lib/test_runs.py:21`, `scripts/lib/webhook/agent.py:885`, `:1166`,
`scripts/lib/webhook/failure_notes.py:21`, `scripts/lib/webhook/job_output.py:54`, `scripts/lib/webhook/lifecycle.py:103`,
`scripts/lib/webhook/status.py:472`, `scripts/lib/webhook/render.py:101`. Behaviour change for each: a Slack token or
webhook URL in their text becomes `***REDACTED***` (webhook URL keeps `https://hooks.slack.com/`).

### Rules

`python3 -m pytest scripts/tests/bin/test_redact.py scripts/tests/hermes/ -q`; `make lint-python`; LF; no other file.

### What NOT to do

No change to the four other scrubbers, `_MARKER`, existing patterns or their order; no memory-bank edits; no commit;
no PR; no `--no-verify`.

### Acceptance

```yaml
must:
  - id: M1
    text: scrub_credentials redacts Slack bot, user, refresh, rotating and app tokens, and the secret path of a Slack webhook URL (keeping the hooks.slack.com host), wherever its callers use it.
must_not:
  - id: N1
    text: A Slack token or Slack webhook URL survives scrub_credentials, job output, the lifecycle Slack tail or Hermes triage redaction.   # red on pre-fix: the new parameters of tests 1 and 3; mutants M-a drop _SLACK_TOKEN_RE from patterns (red on 1, 3); M-b drop _SLACK_WEBHOOK_RE (red on 1, 3); M-c narrow to xox[abpr] (red on 1: xoxe, xapp); M-d remove the (?:\.xox[a-z])? group (red on 1: rotating keeps its secret)
  - id: N2
    text: Ordinary text such as "xoxo-hugs", Slack documentation links or a bare hooks.slack.com mention is altered.   # green on pre-fix (invariant); mutants M-e drop the {6,} floor (red on 2: xoxo-hugs), M-f drop the path anchor so any hooks.slack.com text is redacted (red on 2)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1, N2]
    command: by Claude on m4 - pytest test_redact.py and scripts/tests/hermes/ in a clean env; pre-fix red on the new N1 parameters; mutants M-a..M-f applied (count==1), each red on its named test; make lint-python
    intent: "On my Mac, Claude shows that Slack bot tokens and Slack webhook addresses are now hidden in every log, Slack post and report that uses the shared scrubber, that ordinary words and Slack help links are left alone, and that each deliberately broken copy of the new rule is caught by a test."
  - id: E2
    kind: live
    proves: [M1]
    command: by Claude after the operator's hub promote - on m5, python3 -I with scripts/lib on sys.path, scrub_credentials on a fake xoxb- token and a fake hooks.slack.com URL from the promoted checkout (no real secret, no network)
    intent: "After the next hub update, Claude runs the hub's own copy of the scrubber on made-up Slack secrets and shows they come out hidden."
interface:
  - scripts/lib/webhook/redact.py scrub_credentials (same signature; more shapes redacted)
```

## Fix options (for triage)

1. Add a Slack pattern to `redact.py` (align with the dispatch run-log scrubber's `xox[abpr]-…`, plus `xoxe.`/`xapp-`),
   with a regression test and a positive control; check whether lib-foundation carries a copy that needs the same change
   upstream first.
2. Leave it and document the supported shapes (not recommended: security track).
