# Blind review (neon) — v1.48.0 plan 6 child specs A1, A2, B, C

**Reviewer:** Neon, agy gemini-4-neon-high, dispatch v148-p6-children-neon-review
**Brief:** `docs/plans/review-v1.48.0-p6-children-specs.md`
**Reviewed at:** af1976b6
**Captured:** 2026-12-04, verbatim reviewer output (file links stripped)

---

## Child A1 — `docs/plans/v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md`

**Verdict:** NEEDS FIXES

1. **blocker** — [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:27-28]: The state graph allows `taken → started | expired` and `started → exited | refused`, and raises on every other move. When B's pre-start checks fail (blob mismatch, symlink, `spec_intent`, WIP, release mismatch, one-per-file), the record is in `taken`, never `started`, so `taken → refused` will raise and break every runner refusal.
   - **Fix:** Allow `taken → started | refused | expired` and `started → exited` (disallow `started → refused` and `started → expired` unless an explicit post-start failure path is defined).

2. **blocker** — [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:31-32], [A1-M3:81]: `sanitize_note` drops `& < >` escaping, drops CR/CRLF → `\n` normalization, and sets the cap to 4096 bytes instead of the parent's 2500 UTF-8 bytes ([parent:193-195], confusing HTTP body cap 4096 with note text cap 2500). Without `& < >` escaping, untrusted runner/agent text can inject Slack mentions (`<!channel>`, `<!here>`, `<@U...>`) or spoofed links (`<https://...|label>`).
   - **Fix:** Require CR/CRLF → `\n`, keep `\n`, drop other control chars (`< 32`, `127`) and backticks, escape `& < >` (`&amp;`, `&lt;`, `&gt;`), and cap at 2500 UTF-8 bytes on a character boundary without splitting an escaped entity.

3. **blocker** — [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:33-37], [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:48]: Against [scripts/lib/webhook/policy.py:169-201], `effective_policy()` (`:192-201`) copies only `name`, `min_role`, and `provider` and silently drops any `roles` field; `_action_policy()` (`:169-183`) does exact `_ACTION_POLICY.get(path)` and cannot match `/api/v1/slack-dispatch/<id>/note`; `_policy_allows()` (`:154-166`) only grants capability roles `make:*` and `cluster-up|down@provider`, not exact policy names. Also line 48 omits `:61-73`, `:169-183`, and `:192-201` from Contract readers.
   - **Fix:** Specify in A1 Change 2 that: (a) `_action_policy` matches `/api/v1/slack-dispatch/claim` and `/api/v1/slack-dispatch/<s-id>/note` with `"roles": {"dispatch-runner"}` and `"min_role": "admin"`; (b) `effective_policy` preserves `"roles"` from either `dynamic` or `route`; (c) `_policy_allows` checks `"roles"` first (`return role in policy["roles"]` when present, refusing ranked roles including `admin`), adds `"dispatch-runner"` to `_ROLE_CAPABILITIES` with the two exact policy names, and refuses `dispatch-runner` on every policy lacking `"roles"`; (d) `_audit_remote_action` (`policy.py:212`) preserves `role` when `role in _ROLE_CAPABILITIES` while still normalizing unknown values to `"reader"` ([webhook_policy.py:326-330]). Add `:61-73,169-183,192-201` to Contract readers.

4. **blocker** — [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:25-32]: `records.py` omits fields (`id`, `slug`, `parent`, `role`) required by the parent's `claim` response ([parent:208]) and omits operations A2 needs without modifying A1 ([A2:72]): persistent `event_id` dedupe store, 10-cards/hour rolling-window counter, `expire_pending(now)` (1 h, returning expired records for thread notes), `expire_leases(now)` (10 min unstarted `taken`, returning expired records for thread notes), and atomic `record_note(record_id, state, text)` enforcing the 6-note cap under `RECORD_LOCK`.
   - **Fix:** Add `id`, `slug`, `parent`, `role` to the record schema and specify the exact `records.py` helper functions and return shapes for persistent `event_id` dedupe, hourly card cap, pending/lease expiry, and atomic note recording. Also specify how `<n>` in `s<n>-<hex8>` is chosen (e.g. fixed `s1-` like `c1-` in [cloud_approval.py:134] or persisted monotonic counter).

5. **blocker** — [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:36], [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:49], [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:63]: Line 36 calls `k3dm-slack-dispatch-allowlist` an "allowlist file", contradicting the Keychain storage used everywhere else ([auth.py:113], [parent:266], `secrets.hub.list`). Change 2 also omits adding `_get_dispatch_runner_token()` and wiring it into `_resolve_token_role()` ([auth.py:60-88]), and line 49 omits `:60-88` from Contract readers. Note also that [scripts/tests/bin/webhook_policy.py:27-35] calls `_resolve_token_role("unknown-tok")` without patching `_get_dispatch_runner_token`, which will shell out to the real macOS Keychain on a host with that item if left unpatched.
   - **Fix:** Specify `dispatch_allowlist()` reads `K3DM_SLACK_DISPATCH_ALLOWLIST` env var or `_keychain_secret("k3dm-slack-dispatch-allowlist")` per call (fail closed to empty set when unset/empty), specify `_get_dispatch_runner_token()` (`K3DM_WEBHOOK_TOKEN_DISPATCH_RUNNER` or `_keychain_secret("k3dm-webhook-token-dispatch-runner")`) in `_resolve_token_role()`, cite `auth.py:60-88,111-137`, and allow patching `_get_dispatch_runner_token` in `webhook_policy.py:27-42` (or list it as an expected 1-line isolation update).

6. **blocker** — [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:88-92]: Parent `S-N5` ("admin, reader or cloud-runner refused on claim/note; red on pre-fix `policy.py` where `admin` passes") is missing from `must_not:`. Both `A1-X1` and `A1-X2` fail only on missing module/role pre-fix, whereas `S-N5` is the genuine assertion-red pre-fix test on `policy.py`.
   - **Fix:** Add `A1-X3` under `must_not:` for admin/reader/cloud-runner refusal on claim and note policies (red on pre-fix `policy.py` where `admin` passes; mutant: drop `roles` check → red) and include `X-K3DM-Role: admin` / `X-K3DM-Role: dispatch-runner` header spoofing tests in `A1-E1`.

7. **should** — [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:38-40], [v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md:47], [A1-E2:99-103]: In [workers/slack-relay/index.js:266-293], the `c` branch hardcodes `"cloud requests"` (`:271`) and `"the cloud bridge runs it on its next poll (up to ~1 min)"` (`:291`). A1 mentions only the `s` re-auth text and omits the `s`-specific unauthorized and approved dispatch wording (parent `:146,212`), and `A1-E2` does not name pre-fix red (`s1-...` rejected by `HERMES_ACTION_ID_RE`) or Deny/second-press tests. Also `:47` cites `index.js:259-299`; the branches span `:258-300`.
   - **Fix:** Specify `s`-specific unauthorized and approved replacement text in Change 3, update the citation to `index.js:4-5,258-300`, and add Deny-recorded + second-press-refused + `r`/`d`/`c` unchanged assertions and pre-fix red check to `A1-E2`.

---

## Child A2 — `docs/plans/v1.47.0-slack-agent-dispatch-a2-hub-webhook.md`

**Verdict:** NEEDS FIXES

1. **blocker** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:50-52]: Every single `file:line` citation in `bin/k3dm-webhook` and `config.py` is wrong (drifted after plan 2 landed):
   - `bin/k3dm-webhook:772-784,898-900` → `:772-784` is `_resolve_thread_job_target`; `_THREAD_COMMANDS`/`_STANDALONE_CMDS` are at [:793-805] and `_handle_thread_command` (`gemini`/`claude`/`codex` alias) is at [:895-922].
   - `:2476-2590` (`/slack/events`) → actually `_run_analyze`/`_run_ask_docs`; `/slack/events` is at [:2687-2800].
   - `:2432` (`_POST_ROUTES`) → actually `_run_analyze`; `_POST_ROUTES` is at [:2636-2652] (`_auth` at `:2667-2676`, `do_POST` dispatch at `:2831-2858`).
   - `:3036` (`do_GET`) → actually `do_POST` `diagnostics`; `do_GET` is at [:3272-3360].
   - `:3140-3153` (`main`) → actually `cleanup_stale_sandbox`/`make`; `__main__` is at [:3389-3403].
   - `scripts/lib/webhook/config.py:37` (bot token) → line 37 is `PUSHGATEWAY_URL`; `SLACK_BOT_TOKEN` is at [:38] (`SLACK_CHANNEL_ID` at `:39`).
   - **Fix:** Replace all six citations with the verified line ranges above.

2. **blocker** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:78-100]: Acceptance YAML places `A2-N1a`, `A2-N1b`, `A2-N2`, `A2-N3`, and `A2-N4` under `must:` instead of `must_not:`. Only `A2-X1` is under `must_not:`, and `A2-X1` claims `"red on pre-fix: no such check exists"` (an import failure on new code, with no mutant). Also `A2-N3` refers to runner argv (`agent, model and derived slug`) rather than the hub's actual subprocess argv (`git`), and `A2-E1` dropped the route-auth token matrix (`admin`/`reader`/`cloud-runner`/`X-K3DM-Role` refused on claim/note; `dispatch-runner` refused on existing routes).
   - **Fix:** Move `A2-N1a`..`A2-N4` under `must_not:` with explicit mutants (`A2-N1a` stays pre-fix red on `bin/k3dm-webhook` where a claimed line reaches `_run_cluster_ask`; `A2-N1b` drop on-disk `event_id` check; `A2-N2` skip nonce check; `A2-N3` `shell=True` or raw Slack text in `git` argv; `A2-N4` drop startup `_register_secret` for bot/drain/runner tokens; `A2-X1` drop `100644` mode check so symlink `120000` passes → red). Add the real-route token-role matrix and `X-K3DM-Role` checks to `A2-E1`.

3. **blocker** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:43], [A2-N4:96], [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:41-42]: Change 6 and `A2-N4` drop the **drain token** (`k3dm-hermes-approval-drain-token`), violating parent [Security:196-197] and [S-N4:302]. Change 5 also omits applying `_redact_secrets` before `sanitize_note` on incoming note text ([parent:192]) and repeats A1's wrong `cap 4096` instead of `2500` UTF-8 bytes (while HTTP body cap is `MAX_BODY = 4096`).
   - **Fix:** Register `SLACK_BOT_TOKEN`, the drain token, and `_get_dispatch_runner_token()` with `_register_secret` at startup, register `_get_dispatch_runner_token()` in `_Handler._auth()` ([bin/k3dm-webhook:2673-2675]) and the drain token when read per tick, run `_redact_secrets` before `sanitize_note` (2500 UTF-8 bytes), and include the drain token in `A2-N4`.

4. **blocker** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:29-35], [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:53]: Contract readers cites `bin/k3dm-codex-dispatch:415,1003` (parent-slug rule), but Changes and Acceptance never specify: (a) reading the review brief from `origin/<rel>:<path>`, parsing `**Parent:** <slug>` and refusing if missing or invalid; (b) computing and storing `slug` (`<stem without vX.Y.Z->-<record id>`, truncated to ≤ 120 chars keeping `-<record id>` intact) and `role` (`review` vs `build`) on the record; (c) returning `{id, path, agent, model, rel, commit_sha, spec_blob_sha, slug, parent, role}` from `POST /api/v1/slack-dispatch/claim`.
   - **Fix:** Add review-brief `**Parent:**` extraction/validation, 120-char slug derivation, and the exact `claim` JSON payload to Changes 3 and 5 and to `A2-M2`/`A2-M4`.

5. **blocker** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:39-42], [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:65]: `bin/k3dm-webhook:2831` uses exact `_POST_ROUTES.get(self.path)`, so Change 5 must specify prefix/regex matching for `POST /api/v1/slack-dispatch/<id>/note` (validating `<id>` against `^s[0-9]+-[0-9a-f]{8}$`). Also `bin/k3dm-webhook:2847,2849` formats `requires {policy['min_role']}` on 403 (misleading when `policy["roles"]` is set), `self._json(204, ...)` would send a JSON body on 204 (must send empty 204), and [scripts/tests/bin/webhook_policy.py:213-220,344-354] (missing from Files) asserts every `_POST_ROUTES` entry declares `min_role in {"reader", "operator", "admin"}`.
   - **Fix:** Specify exact prefix/regex routing for `/api/v1/slack-dispatch/<id>/note`, keep `min_role: "admin"` alongside `"roles": {"dispatch-runner"}` on `_POST_ROUTES` entries, format 403/audit reason from `policy["roles"]` when present, send a body-less `204 No Content` on empty claim, and add `scripts/tests/bin/webhook_policy.py` and `scripts/tests/bin/test_role_capabilities.py` to Files (must stay green).

6. **blocker** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:36-38]: Change 4 expires `pending` records after 1 h, but omits expiring unstarted `taken` leases after 10 min and posting the lease-expiry thread note required by [parent:208].
   - **Fix:** Have the drain tick call A1's `expire_leases(now)` under `RECORD_LOCK` and post the expiry thread note for each expired lease; test in `A2-E1`.

7. **should** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:29-35]: Three `/slack/events` ordering/safety details are unspecified:
   - Existing [bin/k3dm-webhook:2730-2744] rejects unmapped users BEFORE command routing and posts `thread_ts=ev_thread_ts or None` (top-level!). Parent [Security:200-201] requires a threaded refusal (`thread_ts = ev_thread_ts or ev_ts`) for claimed lines from unmapped users in `SLACK_CHANNEL_ID`.
   - Must still gate with `_slack_message_is_command_candidate(ev)` (`:115`) so bot messages / edits cannot trigger claim loops.
   - Specify checking active/hourly caps before spawning the background `git` fetch thread (and re-checking under `RECORD_LOCK`), validating `rel` against `^k3d-manager-v[0-9]+\.[0-9]+\.[0-9]+$`, passing `--` before `<path>` in `git ls-tree`, and setting subprocess timeouts.
   - **Fix:** State these explicitly in Change 3 and cover unmapped top-level claimed line → threaded refusal in `A2-E1`.

8. **should** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:22-28]: `parse.py` and `models.list` have two edge-case gaps:
   - `bin/k3dm-webhook:2753` lowercases and `lstrip("/")`s command words. If `parse.py` is case-sensitive, `Codex dispatch docs/plans/x.md` returns `NotDispatch` and falls through to `_run_cluster_ask` (violating `A2-N1a`). Also clarify `/codex dispatch ...` in plain message text.
   - `models.list` format is unspecified; a flat list allows `codex dispatch ... model=gemini-4-neon-high` or `gemini dispatch ... model=gpt-6-luna`.
   - **Fix:** Match the first two words case-insensitively (and clarify leading `/` handling), include `codex review` in the `ParseError` table, and scope `models.list` by agent (e.g. `codex <model>` / `agy <model>`, `#` comments allowed).

9. **should** — [v1.47.0-slack-agent-dispatch-a2-hub-webhook.md:44-45], [A2-E2:106-110]: `bin/k3dm-hub-deploy:236-255` does NOT reinstall `com.k3d-manager.webhook.plist` (`webhook` is not in `target_for`, so `hub-deploy` only warns to run its setup command). Also Change 7 omits `GIT_TERMINAL_PROMPT=0` and the exact P4b `GIT_SSH_COMMAND` value (`/usr/bin/ssh -o BatchMode=yes -o ConnectTimeout=8 -o UseKeychain=yes`, [bin/k3dm-plan2-probe:166]).
   - **Fix:** Name the exact `K3DM_HERMES_APPROVAL_DRAIN_URL`, `GIT_SSH_COMMAND`, and `GIT_TERMINAL_PROMPT=0` values in Change 7, and note in `A2-E2` that the operator must re-run `bin/k3dm-webhook-setup` on the hub after `hub-deploy` so the live plist picks up the new env keys.

---

## Child B — `docs/plans/v1.47.0-slack-agent-dispatch-b-m4-runner.md`

**Verdict:** NEEDS FIXES

1. **blocker** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:54], [v1.47.0-slack-agent-dispatch-b-m4-runner.md:77]: Child B adds `scripts/etc/launchd/com.k3d-manager.slack-dispatch-runner.plist.tmpl` and a `Makefile` `install-*` target without updating `scripts/etc/machine/not-installed.list`. Both [scripts/tests/bin/machine_setup.bats:264-277] and [scripts/tests/bin/machine_setup_acceptance.bats:336-356] FAIL CI if any `install-*` Makefile target or `scripts/etc/launchd/com.k3d-manager.*.plist.tmpl` is absent from `agents.*.list` and `not-installed.list`.
   - **Fix:** Add `scripts/etc/machine/not-installed.list` (entries `install-slack-dispatch-runner|...` and `slack-dispatch-runner|...`, matching lines 38-41 for `dispatch-stall-watch` and `dispatch-metrics`) to Changes, Files, and Contract readers (along with `machine_setup.bats:264-277`, `machine_setup_acceptance.bats:336-356`, `bin/k3dm-hub-deploy:249-250`). Name the exact Makefile targets (`install-slack-dispatch-runner` / `uninstall-slack-dispatch-runner`, honoring `K3DM_AGENT_LOAD=0` like `Makefile:89-106`).

2. **blocker** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:61], [v1.47.0-slack-agent-dispatch-b-m4-runner.md:79], [B-E1:117]: Wrong test file for `bin/k3dm-dispatch-metrics`. `scripts/tests/bin/codex_dispatch_metrics.bats` tests `bin/k3dm-codex-dispatch` (scheduling lock, `make codex-dispatch`, fast gate, evidence); it has zero tests for `bin/k3dm-dispatch-metrics` rendering or `k3dm_dispatch_model_identity`. The real test suite is [scripts/tests/bin/test_dispatch_metrics.py] (`:3064-3115`, `:4555-4595`). Also missing from Contract readers: [scripts/tests/bin/test_dispatch_stall_diagnose.py:34], which asserts `mod_diag.MODEL_IDENTITY_ALLOWLIST == mod_met.MODEL_IDENTITY_ALLOWLIST`.
   - **Fix:** Replace `codex_dispatch_metrics.bats` with `scripts/tests/bin/test_dispatch_metrics.py` in Changes, Files, and `B-E1`; add `test_dispatch_stall_diagnose.py:34` to Contract readers; specify in Change 6 that `vendor="slack"` and `model="operator"` apply only when `role == "coordinator"` in `bin/k3dm-dispatch-metrics:1883-1895` (not `worker`, so a worker with `model="operator"` still maps to `"other"`).

3. **blocker** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:44]: Runner writes `<run>/slack-thread.json` with `{channel, thread_ts, record}`, but `POST /api/v1/slack-dispatch/claim` ([parent:208]) returns `{id, path, agent, model, rel, commit_sha, spec_blob_sha, slug, parent, role}` — neither `channel` nor `thread_ts` is in the claim response. The hub already owns `channel` and `thread_ts` on its record; the runner posts notes to `/api/v1/slack-dispatch/<id>/note` and actually needs `{record, slug, role, agent}` (for exit scanning build vs review and codex vs agy).
   - **Fix:** Change `<run>/slack-thread.json` to `{record, slug, role, agent}` (least data on M4; no hub-side contract change needed), or explicitly add `channel`/`thread_ts` to A2's claim payload. Also specify how the runner locates `<run>` (from `K3DM_WORKTREE_ROOT/<version>/<slug>.run` or parsing `run:` from `start` stdout at [bin/k3dm-codex-dispatch:1187]) and computes `changed-file count` (`git -C <worktree> status --porcelain`).

4. **blocker** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:36-51], [B-N4:111]: Change 2 never mentions redaction at all, and [scripts/lib/webhook/redact.py:11-28] has **no pattern for bare Slack tokens** (`xox[bpoas]-...`, `xapp-...`). Since the M4 runner does not hold a bot token, literal replacement cannot catch a bare `xoxb-...` token printed inside an agent's `last-message.md` or `agy.log`, violating `B-N4` ("any bot token").
   - **Fix:** Explicitly require `webhook.redact.scrub_credentials`, `tildify_home`, literal replacement of the runner token, and scrubbing bare Slack token prefixes (`\bxox[bpoas]-[A-Za-z0-9-]+\b`, `\bxapp-[A-Za-z0-9-]+\b`) in Change 2 (or add the Slack-token pattern to `redact.py` and list `redact.py` in Files).

5. **should** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:56-57]: The review prompt wording drops `$prompt_spec` (the path to the brief!) and the safety/isolation lines from [bin/k3dm-codex-dispatch:1177-1184] (`Do not run git add, git commit or git push`, `Do not touch memory-bank/`, `Do not unset or override the K3DM_* and TMPDIR variables`).
   - **Fix:** Specify the exact review prompt template including `$prompt_spec` and preserving the git, `memory-bank/`, and `K3DM_*`/`TMPDIR` isolation lines.

6. **should** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:34-55]: Four operational/security contracts are underspecified:
   - Runner plist/entry never states how the runner knows the hub URL (`K3DM_WEBHOOK_URL`), `K3DM_REPO_ROOT`, `GIT_TERMINAL_PROMPT=0`, or `StartInterval` (30 s), nor passing `cwd=repo_root` to `bin/k3dm-codex-dispatch` (whose `:7-8` runs `git rev-parse --show-toplevel` in `cwd`).
   - Defense-in-depth validation of the claimed JSON fields before building `argv` is missing (`agent in {"codex", "agy"}`, safe `model`, `SLUG_RE`, `PARENT_RE`, `rel` regex, 40-hex `spec_blob_sha`, `path` regex) — do not blindly trust hub responses.
   - `check_wip` should specify matching [dispatch_overlap.py:68-89] (latest `start` per `(version, slug)` without subsequent `land`/`abandon`; default project `"k3d-manager"`; handle invalid non-int `K3DM_DISPATCH_WIP_GLOBAL` fail-closed).
   - State-file retry order: flush any unposted `started` notes from the local 0600 state file BEFORE claiming a new record on each tick, and clear/archive once the note succeeds or hub returns 404/409.
   - **Fix:** Add these four items concisely to Changes 1–4.

7. **should** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:103-111]: All four `must_not` items target new runner code (import-only pre-fix), while the two existing files B edits (`bin/k3dm-codex-dispatch` review prompt and `bin/k3dm-dispatch-metrics` coordinator-only allowlist) have clean pre-fix assertion-red tests that aren't in `must_not:`. Also `B-N2`'s mutant `"skip the claim check"` is vague.
   - **Fix:** Add a `must_not` that `worker_identity` with `model="operator"` never emits `model="operator"` (mutant: add `operator` to `MODEL_IDENTITY_ALLOWLIST` → red), note pre-fix red on `--role review` prompt and `slack/operator` metrics in `B-E1`, and make `B-N2`'s mutant concrete (e.g., ignore HTTP 204 / skip `spec_blob_sha` check / skip post-claim `HEAD == origin/<rel>` check).

8. **nit** — [v1.47.0-slack-agent-dispatch-b-m4-runner.md:9,12,19,21,68,124,129-130]: Still refers to unsplit "child A" in several lines and carries stale pre-review disposition text (`:129-130`).
   - **Fix:** Update "child A" / "A" references to "A1 and A2" and clear the stale disposition note.

---

## Child C — `docs/plans/v1.47.0-slack-agent-dispatch-c-docs.md`

**Verdict:** NEEDS FIXES

1. **blocker** — [v1.47.0-slack-agent-dispatch-c-docs.md:37-38], [C-M2:69], [C-E1:80]: `C-M2` ("both secret lists name the two new items") and `C-E1` ("grep for the two new names in both lists") directly contradict Change 6 (`k3dm-slack-dispatch-allowlist` is hub-only; `k3dm-webhook-token-dispatch-runner` is hub and M4). Putting `k3dm-slack-dispatch-allowlist` in `secrets.worker.list` breaks `machine-setup --role worker --check` on the M4.
   - **Fix:** Change `C-M2` and `C-E1` so `secrets.hub.list` adds both items and `secrets.worker.list` adds ONLY `k3dm-webhook-token-dispatch-runner` (and must NOT contain `k3dm-slack-dispatch-allowlist`), using the required 4-column `service|account|purpose|setup command` format (`k3dm` account, `operator: see docs/howto/slack-agent-dispatch.md`).

2. **blocker** — [v1.47.0-slack-agent-dispatch-c-docs.md:42], [v1.47.0-slack-agent-dispatch-c-docs.md:53]: Contract readers omits the actual scripts and failing tests that read `secrets.{hub,worker}.list`:
   - [scripts/tests/bin/machine_setup.bats:252-258] (`@test "N4: existing role manifests remain byte-for-byte unchanged"`) compares `git show HEAD:scripts/etc/machine/secrets.{hub,worker}.list` byte-for-byte against the working tree! Any uncommitted edit in Flash's worktree WILL FAIL `machine_setup.bats` until committed.
   - [scripts/tests/bin/machine_setup.bats:279-290] enforces the 4-column pipe format and verifies `operator: see <doc>` points to an existing file.
   - [scripts/tests/bin/machine_setup.bats:1814-1851], [bin/k3dm-machine-setup:68,469,500], and [bin/k3dm-machine-secrets:122].
   - **Fix:** Add all of these to Contract readers and Files, and explicitly note the `machine_setup.bats:252-258` uncommitted-working-tree behavior so the worker does not weaken/delete that test.

3. **blocker** — [C-E1:80]: `make lint` does not exist in [Makefile] (only `lint-python` at `:1629` and `check-doc-links` at `:1663`). Also `C-N1` names no concrete secret-scan command, and `C-N2` has no verification step in `C-E1`.
   - **Fix:** Replace `make lint and the doc-links check` with `make check-doc-links`, name the exact secret-scan command (`_agent_audit` / repo pre-commit hook) for `C-N1` (and test the paste-value mutant against it), and state how `C-N2` is verified (e.g. diff review / private wordlist check by operator/coordinator, without putting forbidden terms in the repo).

4. **should** — [v1.47.0-slack-agent-dispatch-c-docs.md:21-22], [v1.47.0-slack-agent-dispatch-c-docs.md:27-31]: Change 1 omits three setup items required by the Problem section and the parent:
   - One-time setup steps (Keychain creation for hub and M4, Event Subscriptions verification per P3, Worker deploy, hub promote, `make install-slack-dispatch-runner`).
   - Re-running `bin/k3dm-webhook-setup` on the hub after promote so `com.k3d-manager.webhook.plist` gets `K3DM_HERMES_APPROVAL_DRAIN_URL` and `GIT_SSH_COMMAND` ([bin/k3dm-hub-deploy:236-255] skips `webhook`).
   - The M4 Keychain bot-token presence warning required by [parent:188-190].
   - **Fix:** Add all three to Change 1 and `C-M1`.

5. **should** — [C-M1:66-67]: `C-M1` checks only `docs/howto/slack-agent-dispatch.md` and has no acceptance requirement covering the four edited docs (`slack-slash-commands.md`, `hermes.md`, `cloudflare-slack-relay.md`, `webhook-server.md`).
   - **Fix:** Extend `C-M1` (or add `C-M3`) to require the four edited docs to document the `s` prefix, `dispatch-runner` role, allowlist, claim/note routes, drain thread, and record lock.

6. **nit** — [v1.47.0-slack-agent-dispatch-c-docs.md:9,12,35,60,80,87-88]: Still references unsplit "A", cites pre-A1 `workers/slack-relay/index.js:259-299` (`:258-300` today, and will shift after A1), and keeps the stale pre-review disposition (`:87-88`).
   - **Fix:** Update "A" → "A1 and A2", tell the worker to cite landed A1 line numbers, and clear the stale disposition note.

---

## Cross-Child Gaps, Overlaps, and Split Assessment

1. **A1/A2 split verdict:** The boundary is right in principle — A1 genuinely needs nothing from P2 (Slack text shape) or `bin/k3dm-webhook`, so it can dispatch ahead of P2 while keeping A2 focused on `parse.py` + `bin/k3dm-webhook`. Every child fits one worker session (optional: in B, the `bin/k3dm-codex-dispatch` review prompt + `bin/k3dm-dispatch-metrics` `slack/operator` edits have no dependency on A1/A2 or P4 and could be split out only if B runs long; otherwise B's existing exit-scanner fallback split is sufficient).
2. **Contract seams that fell between children:**
   - **A1 ↔ A2 (`records.py`):** `id`/`slug`/`parent`/`role` fields, `taken → refused` transition, persistent `event_id` dedupe, 10-cards/hr cap, `expire_pending`/`expire_leases`, and atomic `record_note` must live in A1 because A2 forbids editing A1's modules.
   - **A1 ↔ A2 (`policy.py` → `bin/k3dm-webhook`):** `effective_policy()` must preserve `"roles"` and `_action_policy()` must match `/api/v1/slack-dispatch/<id>/note` in A1; A2 must keep valid `min_role` on `_POST_ROUTES` for `webhook_policy.py` and add prefix/regex routing + `roles`-aware 403 messaging.
   - **Parent ↔ A1 ↔ A2 (`sanitize_note` & drain token):** Align `sanitize_note` across A1 and A2 with the parent (`& < >` escaping, CR/CRLF → `\n`, 2500 UTF-8 bytes) and restore drain-token `_register_secret` + `_redact_secrets` on notes in A2.
   - **A1 ↔ A2 (unstarted lease expiry):** A1 defines lease expiry, A2's drain loop forgot to call it and post the thread note.
   - **A1 ↔ A2 (parent `S-N5`):** Refusing `admin`/`reader`/`cloud-runner` on claim/note dropped out of both A1's and A2's `must_not:` blocks; put the unit-level `policy.py` `must_not` in A1 (red on pre-fix) and the real-route matrix in A2.
   - **A2 ↔ B (`claim` response vs `<run>/slack-thread.json`):** A2's `claim` does not return `channel`/`thread_ts`, while B expects to write them into `<run>/slack-thread.json`; align B to store `{record, slug, role, agent}` (hub owns thread routing).
   - **A2 ↔ C (hub plist rollout):** Neither A2-E2 nor C notes that `bin/k3dm-hub-deploy` does not reinstall `webhook`, so `bin/k3dm-webhook-setup` must be run on the hub.
   - **B ↔ C (`not-installed.list` & `secrets.worker.list`):** B must update `scripts/etc/machine/not-installed.list` for its new LaunchAgent template and Makefile target; C must keep `k3dm-slack-dispatch-allowlist` out of `secrets.worker.list`.

---

**Files changed:** none (blind, read-only review; `git status --short` clean; no `memory-bank/` edits, no secrets or tests altered).

