# Fable review: Slack admin fix, child 1 rev 4

**Reviewer:** Fable, blind, read-only. **Date:** 2026-12-12. **Verdict:** READY WITH FIXES. As received, with one invisible character written out.

VERDICT: READY WITH FIXES

No BLOCKING finding. Across about 37,000 generated inputs nothing reached a Hostinger or hub teardown or a Hostinger bring-up, and no refusal wrote an allowed line or two lines. Three SHOULD fixes are small; two of them make a stated guarantee false as written.

All work was in the scratch clone /private/tmp/claude-501/s/637390814052/scratchpad/fable-slack4 (push remote /nonexistent), under env -i with stubs first in PATH, scratch HOME, nice -n 15, one command at a time. Nothing was written in the repo. The stub log shows only `security` (113 calls, at module import); no make, ssh, kubectl, k3d, helm, cloudflared, osascript or pkill stub was hit by anything I ran except the one known `make -n` from the existing webhook_make_targets test.

## Findings

### SHOULD 1 — New Worker with old webhook turns a dry run into a real ACG teardown or bring-up (reproduced)
- Where: spec "Window between the deploys" (line 163, "Either order is safe"), Report route cost (line 161), edit W3/W5 (`payload.dry_run = true`), pre-fix `bin/k3dm-webhook` API cluster handler (ignores `dry_run`).
- Failing input: `/cluster-down aws dry-run` (or `/cluster-up gcp dry-run`) sent while the Worker is new and the webhook is still old.
- New Worker relays `{"action":"down","provider":"aws","dry_run":true}`. The pre-fix webhook answers 202 and queues `_run_cluster("down","aws")` with no dry-run keyword, so it is a real teardown.
- The old Worker refused the same text ("unknown cluster `aws dry-run`", no relay), so this is new exposure in that window.
- Limited to aws/gcp/az; Hostinger and the hub are not reachable this way.
- Smallest fix: replace "either order is safe" with a hard order (webhook promote before the merge to main, as E2 already assumes), put it in the Definition of Done, and add it to the open questions. No code change needed.

### SHOULD 2 — An API request that raises inside the handler writes no audit line (reproduced; regression against pre-fix)
- Where: `bin/k3dm-webhook` after edit B33 (the allow line moved into the `_json` wrapper, about line 2936), kill branch `_JOB_ID_RE.match(job_id)` about line 3055, `_persist_notification_context` / `response_url` write about lines 3119–3125; same shape in `cluster_resume`.
- Failing inputs: `{"action":"kill","job_id":5}` and `{"action":"up","provider":"aws","response_url":5}` (also `thread_ts: 3`).
- Result on the fix: TypeError, no response, 0 audit lines. The second also leaves a job directory with status `queued` and an `action` file and no runner. Pre-fix wrote the allow line first for both.
- This makes M6 ("exactly one audit line" on the API) false for these inputs. The caller needs the bearer token, so exposure is low.
- Open question 12 describes this crash as "after the allow line"; that is no longer true.
- Smallest fix: one type check at the top of the `cluster` and `cluster_resume` handlers (400 unless `job_id`, `response_url`, `channel_id`, `thread_ts` are strings), plus one test per route.

### SHOULD 3 — "A dry run really is one" is wider than what is proven (reasoning only; I did not run make)
- Where: spec lines 46 and M9; `Makefile:207-220`; `bin/cluster-up:664-674`; `scripts/plugins/observability.sh:18-40`.
- Input: `cluster-up aws dry-run` (Events, Worker, or API `dry_run: true`, which this revision newly exposes).
- `make up CLUSTER_PROVIDER=k3s-aws` with `DRY_RUN=1`: `bin/cluster-up` prints its plan and exits 0, then the recipe runs `$(MAKE) observability` (`deploy_observability --confirm`, which does `_kubectl apply` with no DRY_RUN check) and `$(MAKE) platform-ops` against the hub.
- This is a reconcile, not a teardown, and it is pre-existing, but the plain-words claim is not true for `up`.
- Smallest fix: narrow the sentence to the three things the tests prove (no state recorded, no post-provision check, no cleanup) and list the make-side behaviour as a known limit or a P2/P3 bug doc.

### NIT 1 — Six Old blocks are mid-line fragments
- Edits B11, B13, B16, B18, B20, B23 end mid-line (for example B18 Old is `n_tag} — lab sandbox only — queue`).
- A whole-line apply fails on exactly these six (reproduced); a substring replace applies all 79 cleanly.
- Fix: one sentence under "How the blocks below were produced" saying Old/New are substring replacements with no trailing newline.

### NIT 2 — "Edit S2" id is reused
- Ruling 8 says Edit S2 is dropped, but an "Edit S2" (the docs grep assertions in `slack_slash_commands.bats`) is still in the blocks. It is a different, legitimate edit; rename it.

### NIT 3 — Refusal-route lines can carry caller-chosen labels
- Where: `bin/k3dm-webhook` slack_refusal handler, `body=body` passed to `_audit_remote_action`.
- Input: `{"command":"/cluster-down","reason":"usage","action":"up","slack_user_id":"<any valid-shaped id>"}` from any bearer holder with reader role.
- Result: a denied line with `request_action: "up"` and that account id (30 of 6,000 fuzz cases showed the extra label). It is always denied, always path `/slack/commands`, vocabulary only.
- The account forgery is inherent and covered by open question 5. Fix for the label: pass only the four validated fields plus `slack_user_id`.

### NIT 4 — Rate limit drops reports silently and shares the general API bucket (reproduced)
- 200 reports in one window: 60 answered 200 with 60 lines, 140 answered 429 with no line. The next unrelated API call also got 429 because each report also counts against the shared `api` bucket (201 hits).
- Not a new denial-of-service (any relayed slash command already spends that bucket), but "each Worker refusal writes one denied line" holds only up to 60 a minute. Say so next to open question 3.

### NIT 5 — Worker and Python differ on exotic whitespace, only in which refusal reason
- `aws\x1fhostinger` and `aws\x85hub` split in Python only; `aws\ufeffhostinger` splits in JS only. Result is console-only on one side and not-from-slack or usage on the other.
- In 12,000 Worker inputs no case was allowed on one side and console on the other. The only allow/refuse differences are the three the table already documents (`azure` alias, trust-only, resume with extra words).

## Real output

Build from spec blocks:
```
new 5, edit 79, mutant 46; all 79 edits applied (substring mode); git diff: 13 files changed, 648 insertions(+), 76 deletions(-)
docs-regen rc=0; docs-regen --check rc=0
```

New and existing tests on the built tree:
```
test_webhook_console_only.py + test_webhook_slack_lifecycle_policy.py: 189 passed in 0.77s
webhook_policy: Ran 31 tests OK
webhook_lifecycle: Ran 35 tests in 34.466s OK
webhook_make_targets: Ran 47, FAILED (errors=1) test_trust_vault_ca_target_is_admin_only_and_dispatchable (stub make exit 97, as the spec says)
webhook_status: Ran 13 OK; webhook_request_hardening: Ran 6 OK
node --test workers/slack-relay/test/: tests 66, pass 66, fail 0
bats slack_slash_commands.bats, bash 5 and /bin/bash: 1..12, only "not ok 8 ... protected webhook files remain unchanged" (expected on a dirty tree)
```

Mutants: all 46 applied one at a time, each Old matched once, each killed (36 by the new pytest files, 8 by SlackClusterPolicyTests, 6 by node; 0 survived). Baseline green before and after.

Fuzz (harness in /private/tmp/claude-501/s/637390814052/scratchpad/fs4-tools, results in /private/tmp/claude-501/s/637390814052/scratchpad/fs4-out):
```
Worker, 4,000 texts x 3 commands = 12,000 slash commands: every one made exactly 1 fetch; 0 errors; 0 undefined replies
  /cluster-down: relay 92 (73 dry), console-only 1747, not-from-slack 2104, usage 57
  /cluster-up:   relay 92 (73 dry), console-only 932, usage 2976
  /cluster-resume: relay 19, usage report 3981
Worker output replayed into the Python webhook: every relay 202 with 1 allowed line (aws/gcp/az only), every report 200 with 1 denied line; sender, channel and actor present on all; problems: none
Events, 6,000 messages (top/thread/orphan, 3 roles, allowlisted or not, provenance fields): 0 multi-line, 0 canary or token in audit, 0 queued-without-allowed, 0 denied-but-queued, 0 dry mismatch
API, 9,000 bodies: 38 with 0 lines (all TypeError, SHOULD 2); otherwise 1 line each, allowed iff 2xx
slack-refusal, 6,000 bodies: problems {} — 87 x 200 (1 denied line, path /slack/commands), 4203 x 400 (0 lines), 1710 x 403 (1 generic denied line); no job dir, no thread, no line injection
flood: {"200": 60, "429": 140}, lines 60, next_other_api_call_status 429
```
The harness flagged 93 "forbidden argv" hits; all were my own substring check matching `K3DM_RESUME=1` (contains "k3d"), zero otherwise. Every real `_run_cluster` run through a recording spawn gave only `make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-<named>`, `make up CLUSTER_PROVIDER=k3s-<named>` or `./bin/cluster-up --trust-vault-ca`, with none of the 14 scrubbed keys present on down (compared by key name, with all 14 set to `k3s-hostinger` in the parent).

Pre-fix against fix, same inputs:
```
kill job_id=5:            pre-fix TypeError, 1 line (cluster-kill allowed) | fix TypeError, 0 lines
up aws response_url=5:    pre-fix TypeError, 1 line, 1 queued job dir      | fix TypeError, 0 lines, 1 queued job dir
down aws dry_run=true:    pre-fix 202, queued ["down","aws"] kwargs {}     | fix 202, queued ["down","aws"] {"dry_run": true}
slack-refusal report:     pre-fix 404, 0 lines, nothing queued             | fix 200, 1 denied console-only line
old Worker "/cluster-down aws dry-run": no fetch, "unknown cluster `aws dry-run`"
```

## Checked and found sound
- **Events routes:** `classify_down` is an allowlist on exactly one of aws/gcp/az. Slack markup, case, Kelvin-sign K, Make-variable words (`CLUSTER_PROVIDER=k3s-hostinger`, `DELETE_HUB=1`) and prototype names (`constructor`, `__proto__`) are all refused. Dry-word and trust-flag parsing agrees with the old helpers, so no "said dry, ran wet".
- **`_run_cluster` and `_run_cluster_resume`:** first-statement refusal holds for direct calls; the Hostinger branch is gone; the down argv comes only from `down_argv`.
- **Other Slack-reachable make paths:** ArgoCD ACG upgrade is pinned to k3s-aws with the scrub. `/k3dm` has no up/down target and no provider variable; `e2e-sandbox-provision` pins `k3s-aws` in `scripts/plugins/e2e.sh:176`. The cloud-runner role stays limited to aws.
- **Makefile down:** command-line `CLUSTER_PROVIDER` and `KEEP_LOCAL=1` reach `bin/cluster-down`; an inherited `DELETE_HUB` with explicit `KEEP_LOCAL=1` errors out; `CLEANUP_STALE` and `HUB_CLUSTER_NAME` are scrubbed.
- **Audit writer:** `fullmatch` labels, O_NOFOLLOW/O_NONBLOCK/fstat, all exceptions swallowed. The handler runs HTTP/1.0, so the per-request `_json` wrapper cannot leak across requests.
- **Refusal route:** needs the bearer token, cannot produce an allowed line or any side effect, and an old webhook answers 404 with nothing run.
- **Old Worker with new webhook:** the old Worker does post the webhook's 400 text back (pre-fix `index.js:329`), so the spec's "not proven" there can be stated as proven by code reading.
- **Test 7/8 expected red until commit:** confirmed on the dirty tree in both shells.
- **Changed existing assertions** (Y1, Y2, R2–R6, S2) match the intended behaviour change, not a weakening.
- **Safe landed alone before child 2:** yes for the webhook; yes for the Worker only with the deploy order in SHOULD 1.

## The 14 open questions
- **Operator really has to answer (policy):**
  - 3 — loss of Worker refusal records; add the 60-a-minute drop and the deploy order.
  - 5 — is account-level identity enough.
  - 6 — API refuses Hostinger bring-up even for the operator's own curl.
  - 4 — audit file has no reader or rotation and is writable by agents; can be answered as "accept, zero-trust track".
- **One-word confirm:**
  - 1 — `cluster-up aws --trust-vault-ca` is now usage on Events. The API still accepts the same combination (`up` + `aws` + `trust_vault_ca: true` runs trust-only), so the question should say so.
  - 14 — launch environment trusted.
- **Not operator questions:**
  - 2 — safe-side ruling, already implemented.
  - 7 — bug-fix behaviour.
  - 8 — an action item for E2.
  - 9 — later cleanup.
  - 10, 11, 13 — technical notes; I agree with each recommendation.
  - 12 — just file the bug doc, but correct its text per SHOULD 2.
- **Header:** "none blocks dispatch" conflicts with the repo rule that policy choices are asked before the spec is finished; 3, 5 and 6 decide code or wording.
- **Missing:** the deploy-order question (SHOULD 1) and the `make up` dry-run limit (SHOULD 3).

## What I would cut
- Open questions 2, 7, 9, 10, 11, 13 as questions; keep them as one "notes" list.
- The table assertion that both `/cluster-down` and `/cluster-up` must have a row where `js != python` (`relay.test.mjs`, end of the shared-table test). It pins the existence of disagreement, not agreement; assert the exact three documented rows instead.
- `MAKEOVERRIDES` argument text in Facts (keep the tuple element, drop the paragraph).
- The rev 3 line counts in Proof run section 7.

What remains is small: two wording fixes (SHOULD 1, SHOULD 3), one two-line type check with two tests (SHOULD 2), and the nits.
