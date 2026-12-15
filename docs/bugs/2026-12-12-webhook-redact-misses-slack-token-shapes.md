# `scrub_credentials` does not redact Slack tokens or Slack webhook URLs

**Status:** LANDED — 5bdb0a13, 2026-12-13 (Luna built it, Claude verified offline evidence E1); E2 passed on the hub 2026-12-13 (see the end)
**Priority:** P2 (proposed; security finding, standing track: never parked below P2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Intent approval words:** "yes" (2026-12-13, answering: "Are you OK with the two checks, one on this Mac and one on m5 after the next hub update, both using made-up passwords? If so, Luna can start on it.")
**Intent approved:** operator, 2026-12-13
**Prior art:** grep `xox` docs/bugs — `2026-10-25-dispatch-run-log-not-viewable-from-grafana.md` (read, different component: the dispatch run-log scrubber already has `xox[abpr]-[A-Za-z0-9-]{6,}`; `webhook/redact.py` never got it); `make find-similar-docs` not run

## What happened

Found by Astra's blind review of docs drift child B rev 1 (2026-12-12, finding S3) and confirmed by Claude on m4 the
same day:

```text
$ python3 -I -c '... from webhook.redact import scrub_credentials as s; print(s("fix <slack bot token> ghp_abcdefABCDEF1234"))'
fix <slack bot token> ***REDACTED***
```

The GitHub-shaped value is redacted; the Slack-shaped value passes through. `scripts/lib/webhook/redact.py:10-29` has
patterns for key=value, Bearer, Basic, JWT, URL userinfo, Vault, GitHub, Stripe, `whsec_`, AWS and PEM, but none for
Slack tokens (`xoxb-`, `xoxp-`, `xoxa-`, `xoxr-`, `xoxe.`/`xapp-`). `scrub_credentials` has 16 direct non-test call sites in
`scripts/` and `bin/` (grep 2026-12-12; rev 1 said 22, wrong) plus indirect callers through Hermes `e2e_triage.redact` and `acceptance.runner.redact` (listed under Contract readers), so any Slack post or log line that
carries a bare Slack token in free text is not scrubbed. A token written as `token=xoxb-…` is still caught by the
key=value pattern.

No live leak is known. The Slack bot token itself is held in Keychain and is not printed by any known path
(`2026-09-15-update-webhook-slack-token-echo.md`, FIXED).

## Recurrence / widened finding (Claude, m4, 2026-12-12)

The same probe shows three more shapes pass through unredacted, one of them worse than the bot token: a **Slack
incoming-webhook URL** (`https://hooks.slack.com/services/T…/B…/<secret>`) is a bearer credential (anyone holding it
can post to the channel), and the Hermes relay is one. `xapp-` app-level tokens and `xoxe.xoxp-` rotating tokens also
pass. Six other places already scrub Slack shapes, each differently (corrected 2026-12-12 from rev 1's four, which had a wrong line): `scripts/lib/acceptance/runner.py:46` (`https://hooks\.slack\.com/\S+|xox[abpors]-…`), `scripts/lib/webhook/lifecycle.py:98` (`https?://hooks\.slack\.com/\S+`, ignore-case), `bin/k3dm-dispatch-logs:22` (`xox[abpr]-…{6,}`, `hooks\.slack\.com/services/\S+`), `bin/k3dm-dispatch-metrics:871` and `bin/k3dm-dispatch-stall-diagnose:42` (same `xox[abpr]` family), `bin/k3dm-ask-bash:34` (sed `xox[a-z]-…`, no webhook URL). The shared scrubber has none.

```text
$ python3 -I -c '... print(repr(s(x))) for x in [hooks URL, xapp-…, xoxe.xoxp-…, xoxp-…]'
'post https://hooks.slack.com/services/T00000000/B00000000/EXAMPLEexampleEXAMPLE1234 failed'
'<xapp app token>'
'<xoxe.xoxp rotating token>'
'<xoxp user token>'
```

## Fix spec (rev 3)

## Before You Start

Read `CLAUDE.md`; `scripts/lib/webhook/redact.py` (whole file); `scripts/tests/bin/test_redact.py` (whole file; rev 1
named the wrong directory). Stay on `k3d-manager-v1.50.0`. lib-foundation carries no copy of `scrub_credentials` (grep
of `scripts/lib/foundation`, 2026-12-12), so there is no upstream-first step.

## Change (`scripts/lib/webhook/redact.py` only, three edits)

1. Add two patterns after `_KUBECONFIG_DATA_RE` (line 27), before `_PEM_PRIVATE_KEY_RE`:

```python
_SLACK_TOKEN_RE = re.compile(r"(?:xox[a-z](?:\.xox[a-z])?-|xapp-\d+-)[A-Za-z0-9%-]{6,}")
_SLACK_WEBHOOK_RE = re.compile(r"(?i)(hooks\.slack(?:-gov)?\.com(?::\d+)?(?:\\?/|%2F)+)(?:\\/|[^\s\"'<>|)\\])+")
```

2. Append both to the end of the `patterns` tuple (`redact.py:76-79`), token first:
   `_AWS_ACCESS_KEY_RE, _KUBECONFIG_DATA_RE, _PEM_PRIVATE_KEY_RE,` then a new line
   `_SLACK_TOKEN_RE, _SLACK_WEBHOOK_RE,`.
3. One-line change at `redact.py:79` (the `replacement = ...` line in the loop): the condition `pattern is _KUBECONFIG_DATA_RE`
   becomes `pattern in (_KUBECONFIG_DATA_RE, _SLACK_WEBHOOK_RE)`, so the webhook pattern keeps group 1 (scheme-less host
   plus the slash) and only the secret path is replaced, exactly as `_KUBECONFIG_DATA_RE` keeps its key. The token pattern
   keeps the plain `_MARKER` replacement.

What the patterns cover:

- `_SLACK_TOKEN_RE`: `xox` plus one letter then `-` (bot, user, legacy, refresh, `xoxe-`, `xoxd-`, `xoxc-` and so on), the
  rotating `xoxe.xoxp-` form, and `xapp-<digits>-` app tokens. There is no `\b` before `xox` or `xapp`, so a token glued to a prefix
  (`SLACK_`, `%20`, a literal `\n`, an ANSI colour code) is still caught. The tail class includes `%`, so a
  percent-encoded `xoxd-` cookie is redacted whole. The tail floor is 6 characters: a 5-character tail stays, a
  6-character tail goes. `xapp-` needs digits, so `xapp-launcher` and `xapp-store-release` stay.
- `_SLACK_WEBHOOK_RE`: every `hooks.slack.com` path (services, workflows, triggers, commands, actions, app), any
  case, an optional `:port`, `hooks.slack-gov.com`, and the escaped separators `\/` and `%2F`. Whatever follows the
  host and one or more separators, up to whitespace or one of `"` `'` `<` `>` `|` `)` or a backslash that is not part of `\/`, is the secret and is replaced; the
  host stays so a log still says a Slack post failed. The stop set keeps JSON (also JSON inside a JSON string), JUnit XML, Slack `<url|label>` links and
  parenthesised text parseable. A bare `hooks.slack.com` mention, or the host followed by a slash and a space, is not a
  credential and is left alone.

Known limits (recorded, not fixed here; see `## Known limits` below).

## Tests (names exact; all in `scripts/tests/bin/test_redact.py`)

Every canary token and URL is assembled at runtime from pieces (module constants `_XOX`, `_XAPP`, `_HOOKS`, `_PATH`,
`_BOT`, `_HOOK_URL`, `_MARKER`): no token-shaped literal appears in the file or in this spec, so GitHub push
protection has nothing to flag. Existing tests stay green unchanged.

1. `test_credential_shapes_are_scrubbed` gains 29 parameters (labels in the first word of each): tokens `bot`, `user`,
   `refresh`, `rotating`, `app`, `appjson` and `appansi` (an app token after a literal `\n` and after an ANSI code), `cookie` (percent-encoded `xoxd-`), `floor` (6-character tail), `text=hello%20`, `json`
   (literal `\n` before the token), `SLACK_`, `ansi`; webhooks `post`, `wf` (workflows), `trig` (triggers), `cmd`
   (commands), `act` (actions), `app` (app path), `upper`, `angle` (`<url>`), `quote` (single-quoted), `port`, `gov`,
   `jsonesc` (`\/`), `urlenc` (`%2F`), the JSON object, `(see url).` and `<url|relay>`; each with exact expected output.
2. `test_non_credentials_are_unchanged` gains 7 parameters: `xoxo-hugs`, the 5-character-tail control (`xoxo-hello`),
   `xapp-launcher`, `xapp-store-release`, the Slack docs link, the bare host mention, and the host
   plus slash and space. Positive controls for each: the `floor`, `app`, `bot` and webhook parameters of test 1 (the same
   patterns redact the 6-character, digit-bearing and slashed shapes).
3. `test_tier2_secrets_are_redacted_across_output_surfaces` gains the bot token and the webhook URL (they must vanish
   from `job_output`, the lifecycle Slack tail and Hermes `e2e_triage.redact`).
4. New `test_slack_secret_tails_are_absent_from_output_surfaces` (3 parameters: bot token, services URL, commands URL):
   on all three surfaces the secret AND its trailing characters are absent, so partial disclosure fails. On the lifecycle
   surface the webhook parameters are already green before the fix (`lifecycle.py:98` masks them on its own); they go
   red on the `job_output` and Hermes surfaces. The lifecycle surface is kept as a regression guard only.
5. New `test_slack_webhook_redaction_keeps_json_and_xml_parseable`: a JSON object and a JUnit-style XML document
   containing the webhook URL (in an attribute and in an element body), and a JSON object held as a string inside another, are scrubbed, still parse, and keep their neighbouring fields (`"next"`, the second
   `testcase`).

The full added test code (diff against the current file; run on a clone of `4660b965`, 83 passed fixed, 35 failed
pre-fix):

```diff
@@ -13,4 +13,13 @@ from webhook import job_output, lifecycle
 
 
+_XOX = "xo" + "x"
+_XAPP = "xa" + "pp"
+_HOOKS = "hooks." + "slack.com"
+_PATH = "T00000000/B00000000/EXAMPLE" + "example1234"
+_BOT = _XOX + "b-123-456-EXAMPLE" + "abc"
+_HOOK_URL = "https://" + _HOOKS + "/services/" + _PATH
+_MARKER = "***REDACTED***"
+
+
 def test_tildify_home_replaces_home_prefix(monkeypatch):
     monkeypatch.setenv("HOME", "/Users/k3dm-fake-home")
@@ -68,4 +77,35 @@ def test_tildify_home_keeps_other_paths(monkeypatch):
     ("GitHub ghp_githubvalue", "GitHub ***REDACTED***"),
     ("GitHub github_pat_githubvalue", "GitHub ***REDACTED***"),
+    ("bot " + _BOT, "bot " + _MARKER),
+    ("user " + _XOX + "p-12-34-EXAMPLE" + "abc", "user " + _MARKER),
+    ("refresh " + _XOX + "e-1-EXAMPLE" + "abcdef", "refresh " + _MARKER),
+    ("rotating " + _XOX + "e." + _XOX + "p-1-EXAMPLE" + "abc", "rotating " + _MARKER),
+    ("app " + _XAPP + "-1-A0EXAMPLE-1234-abcdef", "app " + _MARKER),
+    ('appjson "line1\\n' + _XAPP + '-1-A0EXAMPLE-1234-abcdef"', 'appjson "line1\\n' + _MARKER + '"'),
+    ("appansi \x1b[31m" + _XAPP + "-1-A0EXAMPLE-1234-abcdef\x1b[0m", "appansi \x1b[31m" + _MARKER + "\x1b[0m"),
+    ("cookie " + _XOX + "d-abc%2BSECRETTAIL" + "SECRETTAIL", "cookie " + _MARKER),
+    ("floor " + _XOX + "b-abcdef", "floor " + _MARKER),
+    ("text=hello%20" + _BOT, "text=hello%20" + _MARKER),
+    ('json "line1\\n' + _BOT + '"', 'json "line1\\n' + _MARKER + '"'),
+    ("SLACK_" + _BOT, "SLACK_" + _MARKER),
+    ("ansi \x1b[31m" + _BOT + "\x1b[0m", "ansi \x1b[31m" + _MARKER + "\x1b[0m"),
+    ("post " + _HOOK_URL + " failed", "post https://" + _HOOKS + "/" + _MARKER + " failed"),
+    ("wf https://" + _HOOKS + "/workflows/T0/A0/1/EXAMPLE" + "x", "wf https://" + _HOOKS + "/" + _MARKER),
+    ("trig https://" + _HOOKS + "/triggers/T0/1/EXAMPLE" + "x", "trig https://" + _HOOKS + "/" + _MARKER),
+    ("cmd https://" + _HOOKS + "/commands/T0/123/EXAMPLE" + "x", "cmd https://" + _HOOKS + "/" + _MARKER),
+    ("act https://" + _HOOKS + "/actions/T0/123/EXAMPLE" + "x", "act https://" + _HOOKS + "/" + _MARKER),
+    ("app https://" + _HOOKS + "/app/T0/123/EXAMPLE" + "x", "app https://" + _HOOKS + "/" + _MARKER),
+    ("upper https://" + _HOOKS.upper() + "/services/" + _PATH, "upper https://" + _HOOKS.upper() + "/" + _MARKER),
+    ("angle <" + _HOOK_URL + "> down", "angle <https://" + _HOOKS + "/" + _MARKER + "> down"),
+    ("quote sh '" + _HOOK_URL + "' failed", "quote sh 'https://" + _HOOKS + "/" + _MARKER + "' failed"),
+    ("port https://" + _HOOKS + ":443/services/" + _PATH, "port https://" + _HOOKS + ":443/" + _MARKER),
+    ("gov https://hooks.slack-gov.com/services/" + _PATH, "gov https://hooks.slack-gov.com/" + _MARKER),
+    ("jsonesc https:\\/\\/" + _HOOKS + "\\/services\\/T0\\/B0\\/EXAMPLE" + "x",
+     "jsonesc https:\\/\\/" + _HOOKS + "\\/" + _MARKER),
+    ("urlenc https%3A%2F%2F" + _HOOKS + "%2Fservices%2FT0%2FB0%2FEXAMPLE" + "x",
+     "urlenc https%3A%2F%2F" + _HOOKS + "%2F" + _MARKER),
+    ('{"url":"' + _HOOK_URL + '","ok":true}', '{"url":"https://' + _HOOKS + "/" + _MARKER + '","ok":true}'),
+    ("(see " + _HOOK_URL + ").", "(see https://" + _HOOKS + "/" + _MARKER + ")."),
+    ("<" + _HOOK_URL + "|relay> down", "<https://" + _HOOKS + "/" + _MARKER + "|relay> down"),
 ])
 def test_credential_shapes_are_scrubbed(line, expected):
@@ -80,4 +120,11 @@ def test_credential_shapes_are_scrubbed(line, expected):
     "secretName: app-tls",
     "items.abcdefghijklmnopqrstuvwxyz0123",
+    _XOX + "o-hugs",
+    _XOX + "o-hello",
+    "the " + _XAPP + "-launcher binary",
+    _XAPP + "-store-release",
+    "see https://api.slack.com/messaging/webhooks",
+    _HOOKS + " is the relay host",
+    "https://" + _HOOKS + "/ is up",
 ])
 def test_non_credentials_are_unchanged(line):
@@ -91,4 +138,5 @@ def test_non_credentials_are_unchanged(line):
     "client-key-data: abc123", "client-certificate-data: abc123",
     "-----BEGIN RSA PRIVATE KEY-----\nabc123\n-----END RSA PRIVATE KEY-----",
+    _BOT, _HOOK_URL,
 ])
 def test_tier2_secrets_are_redacted_across_output_surfaces(tmp_path, secret):
@@ -112,4 +160,53 @@ def test_tier2_secrets_are_redacted_across_output_surfaces(tmp_path, secret):
 
 
+@pytest.mark.parametrize("secret, tail", [
+    (_BOT, "EXAMPLE" + "abc"),
+    (_HOOK_URL, "EXAMPLE" + "example1234"),
+    ("https://" + _HOOKS + "/commands/T0/123/EXAMPLE" + "tail99", "EXAMPLE" + "tail99"),
+])
+def test_slack_secret_tails_are_absent_from_output_surfaces(tmp_path, secret, tail):
+    job_dir = tmp_path / "job"
+    job_dir.mkdir()
+    (job_dir / "target").write_text("e2e-sandbox")
+    (job_dir / "make.log").write_text(secret)
+    (job_dir / "status").write_text("success")
+
+    from hermes.e2e_triage import redact as triage_redact
+
+    for surface in (
+        job_output.read_job_output(job_dir),
+        lifecycle._sanitize_cluster_output(secret, lambda value: value),
+        triage_redact(secret),
+    ):
+        assert tail not in surface
+        assert secret not in surface
+
+
+def test_slack_webhook_redaction_keeps_json_and_xml_parseable():
+    import json
+    import xml.dom.minidom
+
+    payload = json.dumps({"url": _HOOK_URL, "ok": True, "next": "keepme"})
+    assert _PATH in payload
+    cleaned = redact.scrub_credentials(payload)
+    assert _PATH not in cleaned
+    assert json.loads(cleaned) == {"url": "https://" + _HOOKS + "/" + _MARKER, "ok": True, "next": "keepme"}
+
+    nested = json.dumps({"log": payload, "next": "keepme"})
+    cleaned = redact.scrub_credentials(nested)
+    assert _PATH not in cleaned
+    assert json.loads(json.loads(cleaned)["log"])["next"] == "keepme"
+
+    document = (
+        '<testsuite><testcase name="a"><failure message="POST ' + _HOOK_URL + '">POST ' + _HOOK_URL + '</failure></testcase>'
+        '<testcase name="b"/></testsuite>'
+    )
+    assert _PATH in document
+    cleaned = redact.scrub_credentials(document)
+    assert _PATH not in cleaned
+    parsed = xml.dom.minidom.parseString(cleaned)
+    assert [node.getAttribute("name") for node in parsed.getElementsByTagName("testcase")] == ["a", "b"]
+
+
 def test_sensitive_key_vocabulary_tracks_shell_sensitive_flags():
     assert "password" in redact.SENSITIVE_KEY_WORDS
```

## Files

| File | Change |
|---|---|
| `scripts/lib/webhook/redact.py` | two patterns, appended to the `patterns` tuple, one-line replacement condition at line 79 |
| `scripts/tests/bin/test_redact.py` | constants, new parameters in tests 1-3, two new tests |

Added at landing: `docs/architecture/webhook-server.md` (generated line count of `redact.py`, 112 to 115). The Files table had missed it; operator, 2026-12-13: "approved".

## Contract readers

`scrub_credentials` is a shared display and log scrubber. Direct callers (grep 2026-12-12, 16 non-test call sites; none
feeds the scrubbed text back as a URL or token): `scripts/lib/hermes/e2e_triage.py:70`, `scripts/lib/acceptance/runner.py:57`,
`bin/k3dm-cloud-bridge:499` (scrubs a whole `junit.xml`, then uploads it: this is why the match must stop before
quotes and angle brackets), `:666`, `:733`, `bin/k3dm-hermes:662`, `:1065`, `scripts/lib/webhook/ask_docs.py:59`,
`scripts/lib/test_runs.py:21`, `scripts/lib/webhook/agent.py:885`, `:1166` (its output then goes to
`_parse_gemini_observations`, which reads observation lines, not URLs), `scripts/lib/webhook/failure_notes.py:21`,
`scripts/lib/webhook/job_output.py:54`, `scripts/lib/webhook/lifecycle.py:103`, `scripts/lib/webhook/status.py:472`,
`scripts/lib/webhook/render.py:101`. All change the same way: a Slack token, or the path of a Slack webhook URL, becomes
`***REDACTED***` (the URL keeps its host and slash).

Indirect callers (through `hermes.e2e_triage.redact`, which calls `scrub_credentials` at `e2e_triage.py:70`; it
converts the marker to `<redacted>`): `bin/k3dm-hermes` (its `e2e_triage.redact` calls), `bin/k3dm-dispatch-logs:17`, `:83`; `bin/k3dm-dispatch-metrics:29`, `:870`;
`scripts/plugins/e2e.sh:1001`; `scripts/plugins/e2e_remote.sh:572`; `scripts/lib/hermes/e2e_bugs.py:8`,
`sensors.py:19`, `docs_drift.py:68`, `status_triage.py:5`, `app_health_triage.py:3`. Through `acceptance.runner.redact`
(`runner.py:57`): `scripts/lib/acceptance/drafts.py:10`, `scripts/lib/acceptance/scenarios/k3dm_tests.py:40`. No change
needed in any of them; each inherits the wider redaction. Writers: none (the scrubber writes nothing; the one writer of
scrubbed bytes outside logs is `bin/k3dm-cloud-bridge:499`, whose XML stays parseable by test 5).

Other Slack scrubbers (not changed here): `scripts/lib/acceptance/runner.py:46` and `scripts/lib/webhook/lifecycle.py:98`
run after the shared scrubber and still match an already-redacted URL harmlessly; `bin/k3dm-dispatch-logs:22`,
`bin/k3dm-dispatch-metrics:871` call Hermes redaction first and so inherit this fix; `bin/k3dm-dispatch-stall-diagnose:42`
and `bin/k3dm-ask-bash:34` are separate processes with their own rules (the first's `xox[abpr]` misses `xoxe`, `xoxs`, `xapp`; the second has `xox[a-z]-` and `xapp-` but no webhook URL, no `xoxe.` prefix and no `%` in `xoxd-`).

## Known limits (recorded, not fixed here)

- A secret split across a line wrap (`xoxb-123-456-` newline `EXAMPLE...`) leaks the part after the break.
- `scripts/lib/webhook/job_output.py:50-54` truncates before scrubbing, and `lifecycle.py:84-91,109-114` reads a bounded
  tail before scrubbing, so a secret cut at the boundary can lose its identifying prefix and pass. Fixing the order is a
  separate change.
- Accepted over-redaction: prose such as `xoxo-kisses`, `xoxb-your-token-here` or a branch named `fix/xoxa-rotation-handling`
  and a word that ends in `xapp-<digits>-` becomes `***REDACTED***` (no tracked file, branch or commit subject matches today).
- Other token families not enumerated (for example `xwfp-` workflow tokens) are not covered until verified against
  Slack's documentation, which this offline review could not do.
- Uppercase `XOXB-` and `xoxb_` are not real shapes and are left alone.

## Rules

Run, from the repository root (a scratch HOME is fine):
`python3 -m pytest scripts/tests/bin/test_redact.py scripts/tests/hermes/ scripts/tests/bin/test_dispatch_logs.py scripts/tests/bin/test_operator_acceptance.py scripts/tests/bin/test_cloud_bridge.py scripts/tests/bin/test_slack_bot_post_logging.py scripts/tests/bin/test_host_status.py scripts/tests/bin/test_describe_pod_env_masking.py scripts/tests/bin/test_diagnostics_job_id.py scripts/tests/bin/test_webhook_*.py -q`
and `python3 -m unittest webhook_lifecycle` from `scripts/tests/bin/`; then `make lint-python`; LF only; no other file.
On a clone (2026-12-12) this set gave 36 failures before the fix (35 new ones in `test_redact.py` plus one) and 1 after, 1418 passed.
The one is `test_repairs.py::test_r9_requires_stale_values_branch_and_pins_deploy_hub`, which needs `refs/remotes/origin/deploy/hub`: a plain
clone lacks that ref, the main checkout has it. `webhook_lifecycle`: 22 OK. `make lint-python`: clean.

## What NOT to do

No change to the other Slack scrubbers, `_MARKER`, existing patterns or their order; no memory-bank edits; no commit;
no PR; no `--no-verify`; no token-shaped or webhook-shaped literal in any file (assemble from pieces).

## Acceptance

```yaml
must:
  - id: M1
    text: scrub_credentials redacts Slack bot, user, refresh, rotating, cookie and app tokens, even when glued to a prefix, and the secret path of every hooks.slack.com or hooks.slack-gov.com URL (any path, any case, optional port, plain, backslash-escaped or percent-encoded), keeping the host, for every caller.
  - id: M2
    text: Scrubbing a JSON document (also one held as a string inside another) or a JUnit XML document that holds a Slack webhook URL leaves it parseable with its neighbouring fields intact.
must_not:
  - id: N1
    text: A Slack token or Slack webhook path survives scrub_credentials, job output, the lifecycle Slack tail or Hermes triage redaction, in whole or in part.   # red on pre-fix: 35 parameters and tests of the new set; mutants below
  - id: N2
    text: Ordinary text such as xoxo-hugs, a 5-character-tail xoxo word, xapp-launcher, a Slack docs link, a bare hooks.slack.com mention or the host with a slash and a space is altered.   # green on pre-fix (invariant); proved by mutants M-e, M-e2, M-g, M-p
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    command: by Claude on m4 - the Rules command set in a scratch copy, pre-fix red (35 failed), fixed green (83 passed), each mutant below applied with count==1 and red on exactly the tests listed, make lint-python
    intent: "On my Mac, Claude shows that Slack bot tokens and Slack webhook addresses of every kind are hidden in every log, Slack post and report that uses the shared scrubber, that JSON and test-report files still open afterwards, that ordinary words and Slack help links are left alone, and that each deliberately broken copy of the new rules is caught by a test."
  - id: E2
    kind: live
    proves: [M1]
    command: by Claude after the operator's hub promote - on m5, python3 -I with scripts/lib on sys.path, scrub_credentials on a fake bot token and a fake hooks URL assembled from pieces, from the promoted checkout (no real secret, no network)
    intent: "After the next hub update, Claude runs the hub's own copy of the scrubber on made-up Slack secrets and shows they come out hidden."
interface:
  - scripts/lib/webhook/redact.py scrub_credentials (same signature; more shapes redacted)
```

## Mutants (run by Claude 2026-12-12 on the fixed file, count==1, Python bytecode caching off)

Bytecode caching must be off (`PYTHONDONTWRITEBYTECODE=1`): several mutants have the same file size, and Python reuses the
previous mutant's cached module when both are written within one second, which reports the wrong test. Pre-fix code: 35
red; the 7 new test 2 parameters are green (invariants, proved by the mutants).

| Id | Change in `redact.py` | Red tests |
|---|---|---|
| M-a | tuple without `_SLACK_TOKEN_RE` | 15: token parameters of test 1, tier2 and tails for the bot token |
| M-b | tuple without `_SLACK_WEBHOOK_RE` | 20: webhook parameters of test 1, tier2, tails, parseable |
| M-c | `xox[a-z](?:\.xox[a-z])?-` -> `xox[abpr](?:\.xox[abpr])?-` | 3: `refresh` `rotating` `cookie` |
| M-d | delete `(?:\.xox[a-z])?` | 1: `rotating` |
| M-e | `{6,}` -> `{5,}` | 1: `xoxo-hello` control |
| M-e2 | `{6,}` -> `+` | 2: `xoxo-hugs` `xoxo-hello` |
| M-f | delete the `xapp-\d+-` alternative | 3: `app` `appjson` `appansi` |
| M-g | `xapp-\d+-` -> `xapp-` | 2: `xapp-launcher` `xapp-store-release` |
| M-h | put `\b` back before `xapp` | 2: `appjson` `appansi` |
| M-i | drop `%` from the token tail class | 1: `cookie` |
| M-j | delete `(?i)` in the webhook pattern | 1: `upper` |
| M-k | delete `(?:-gov)?` | 1: `gov` |
| M-l | delete `(?::\d+)?` | 1: `port` |
| M-m | separator without the escaped `\/` | 1: `jsonesc` |
| M-n | separator without `%2F` | 1: `urlenc` |
| M-o | webhook tail -> `\S+` | 6: `angle` `quote` JSON `(see` link with label, parseable |
| M-p | separator `+` -> `*` | 1: host plus slash and space control |
| M-q | replacement condition back to `pattern is _KUBECONFIG_DATA_RE` | 17: the 16 webhook parameters of test 1, parseable |
| M-r | webhook tail -> `(?:services, workflows or triggers)/\S+` | 12: `cmd` `act` `app` (path) and the delimiter shapes, tails commands, parseable |
| M-s | drop `)` from the stop set | 1: `(see` |
| M-t | drop `>` | 1: `angle` |
| M-u | drop the pipe | 1: link with label |
| M-v | drop `"` | 2: JSON parameter, parseable |
| M-w | drop `'` | 1: `quote` |
| M-x | drop `<` | 1: parseable (element body) |
| M-y | rev 2 tail (a backslash before `"` is swallowed) | 1: parseable (JSON in JSON) |
| M-z | stop at every backslash (no `\/` alternative) | 1: `jsonesc` |

Note: the test 2 control `see https://api.slack.com/messaging/webhooks` cannot go red under any mutant of these two
patterns; it documents intent only and is not counted as a proof. The same holds for the bare host mention (the space after it already stops the match).

## Review findings folded in (rev 1 -> rev 2)

Blind reviews: `docs/assets/2026-12-12-slack-scrub-fix-fable-review.md` (Fable) and
`docs/assets/2026-12-12-slack-scrub-fix-astra-review.md` (Astra). Coordinator decisions applied: every hooks.slack.com
path, any case, port, slack-gov, `\/` and `%2F`; stop set `[\s"'<>|)]`; host kept, path redacted; `xapp-\d+-` only; no
`\b` before `xox`; `%` in the tail; floor pinned by 5- and 6-character cases.

| Reviewer id | Finding | Done in rev 2 |
|---|---|---|
| Fable B1 | `/commands/`, `/actions/`, `/app/` response URLs missed | applied: any path after the host; `cmd`, `act`, `app` parameters; M-r |
| Fable B2 | mutant claims wrong or ambiguous (M-c, M-d, M-e `{5,}`, M-f, `triggers`, `xapp`, `\b`; docs-link control cannot go red) | applied: exact before/after table of 24 mutants, each with every red test; 5-character control; `trig` parameter; docs-link control marked as intent only |
| Fable B3 | escaped and glued forms leak (`%20`, literal `\n`, `_`, ANSI, `\/`, `%2F`, upper case, port, slack-gov) | applied: regexes of Fable's candidate, parameters for each, one-line change at `redact.py:79` named |
| Fable S1 | greedy `\S+` breaks JSON, JUnit XML, `<url\|label>`, parentheses | applied: stop set, M2, parseable test, 4 delimiter parameters, M-o and M-s..M-w; Contract readers no longer claims "cannot break" |
| Fable S2 | `\bxapp-` and low floor over-redact prose | applied: `xapp-\d+-`, controls `xapp-launcher`, `xapp-store-release`, `mxapp-`; accepted prose cases recorded under Known limits; rev 1's wrong "keeps `xoxo-`" sentence removed |
| Fable S3 | `xoxd-` cookie cut at the first `%` | applied: `%` in tail class, `cookie` parameter, M-i |
| Fable S4 | line-wrapped secrets leak the tail | applied as a recorded limit (not fixed) |
| Fable S5 | scrubber inventory wrong (`dispatch-metrics:34`) and incomplete | applied: six scrubbers with correct lines in the bug text and Contract readers; consolidation goes to an ideas row proposed by Claude |
| Fable S6 | indirect callers missing, count 22 vs 16 | applied: indirect callers listed, count corrected to 16 (verified by grep) |
| Fable S7 | test command too narrow | applied: Rules and E1 use the widened set plus `webhook_lifecycle` |
| Fable N-1 | stale Waiting on, find-similar-docs not run | Waiting on updated; find-similar-docs still "not run" (advisory, no dedup hit by slug) |
| Fable N-2 | tuple position not stated | applied: append at the end, token first |
| Fable N-3 | lifecycle surface green pre-fix for the webhook parameter | applied: stated in test 4; kept as regression guard |
| Fable N-4 | uppercase `XOXB-`, `xoxb_` | no action (rejected: not real shapes), listed under Known limits |
| Astra B1 | missing shapes: `xwfp-`, commands/actions, gov, escaped, mixed case | applied except `xwfp-`: rejected for now, it could not be verified against Slack documentation offline; listed under Known limits for a follow-up check |
| Astra B2 | webhook match corrupts JSON and JUnit XML | applied: same as Fable S1 (stop set; "bound to path components" rejected in favour of the stop set because path shapes vary: `/app/`, `/commands/`, future paths) |
| Astra B3 | truncation before scrubbing exposes suffixes | recorded as a known limit, not fixed here (coordinator decision 3); M1 and N1 are qualified by it |
| Astra S1 | ordinary text over-redacted (`xoxo-friends`, `xapp-config`) | applied: `xapp` fixed; longer prose controls added; `xox?-` prose accepted and recorded |
| Astra S2 | mutant expectations wrong (M-d, M-f, M-c) | applied with Fable B2 |
| Astra S3 | cross-surface tests overstate coverage; only whole-string absence checked | applied: test 4 asserts the tail is absent on each surface; lifecycle-already-masks noted |
| Astra S4 | caller inventory and display-only claim | applied: count, XML producer (`k3dm-cloud-bridge:499`) and `agent.py:1166` parser noted; four-scrubber table replaced by the six-scrubber list |
| Astra N1 | stale source references | applied (`dispatch-metrics:871`, `ask-bash:34`) |

Rev 2 -> rev 3 (Neon, blind, READY WITH FIXES; `docs/assets/2026-12-12-slack-scrub-fix-neon-review.md`):

| Neon id | Finding | Done in rev 3 |
|---|---|---|
| B1 | an app token glued to a literal `\n`, `%20`, an ANSI code or `SLACK_` leaks | applied: no `\b` before `xapp`; `appjson`, `appansi`; M-h reversed; the contrived `mxapp-` control dropped |
| S1 | nothing tests `<` in the stop set | applied: URL in an element body; M-x |
| S2 | JSON inside a JSON string is corrupted | applied: tail stops at a backslash unless it is `\/`; nested JSON check; M-y, M-z |
| N1 | stale line numbers, missing indirect callers, wrong note on `k3dm-ask-bash` | applied |
| N2 | bare host control proves nothing | applied: noted beside the docs link |

Proposed `docs/ideas.md` row (for the operator and `/release-groom`, not yet added): consolidate the six other Slack
scrubbers onto `scrub_credentials` so a Slack shape is defined once.

## Fix options (for triage)

1. Add a Slack pattern to `redact.py` (align with the dispatch run-log scrubber's `xox[abpr]-…`, plus `xoxe.`/`xapp-`),
   with a regression test and a positive control; check whether lib-foundation carries a copy that needs the same change
   upstream first.
2. Leave it and document the supported shapes (not recommended: security track).

## Live check, 2026-12-13

E2, hub checkout `3c01b48d`: a made-up bot token and a made-up hooks URL were both hidden by `scrub_credentials`; plain text was kept.
