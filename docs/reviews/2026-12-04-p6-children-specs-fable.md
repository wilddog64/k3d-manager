# Blind review (fable) — v1.48.0 plan 6 child specs A1, A2, B, C

**Reviewer:** Fable, blind read-only subagent
**Brief:** `docs/plans/review-v1.48.0-p6-children-specs.md`
**Reviewed at:** 35734d9e
**Captured:** 2026-12-04, verbatim reviewer output (file links stripped)

---

# Blind review — v1.48.0 plan 6 child specs A1, A2, B, C

Worktree `k3d-manager-v1.48.0` at `35734d9e`, read-only; no files changed, no other reviewer's output read. All four children need fixes before dispatch; the largest problems are cross-child (state graph, claim payload, `roles` plumbing) and every `bin/k3dm-webhook` line reference in A2 is stale.

Spec paths are abbreviated: `a1` = `docs/plans/v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md`, `a2` = `…-a2-hub-webhook.md`, `b` = `…-b-m4-runner.md`, `c` = `…-c-docs.md`, parent = `…-first-slice.md`.

## A1 — NEEDS FIXES

1. **blocker — `a1:26-28` state graph has no `taken → refused`.**
   - B's refusals (blob mismatch, path, spec_intent, WIP, release mismatch) all happen while the record is `taken` (`b:40-42`, parent `:159-166`). With "every other move raises", the runner can never record a refusal.
   - A1 also forbids `started → expired`, while `a2:40-41` allows `expired` as a forward state from `taken`/`started`.
   - Fix: put one transition table in A1 and have A2 cite it instead of restating: `pending → approved|denied|expired`; `approved → taken`; `taken → started|refused|expired`; `started → exited` (decide `started → refused|expired` explicitly).

2. **blocker — `a1:31-32` `sanitize_note` drops parts of the approved parent contract (parent `:191-195`).**
   - Parent: CR/CRLF → `\n`, `& < >` escaped, cap 2500 UTF-8 bytes. A1: no escaping, cap 4096.
   - Without escaping, note text (agent output: review verdict and headlines) can carry `<!channel>`, `<@U…>` or `<https://evil|label>` into a bot-token `chat.postMessage`. Precedent for the escape: `scripts/lib/webhook/cloud_approval.py:153-155`.
   - The 4096 cap is vacuous: the whole request body is already limited to `MAX_BODY = 4096` (`scripts/lib/webhook/config.py:15`, enforced at `bin/k3dm-webhook:2816-2821`).
   - Fix: restore the parent wording, add table rows for `<!channel>`, `<@U1>`, `<http://x|y>` and a lone `\r`, and add a must_not "note text never yields a Slack mention or link" with a mutant that drops the escape.

3. **blocker — the `roles` mechanism cannot work as cited (`a1:33-37,48`).**
   - `effective_policy` (`scripts/lib/webhook/policy.py:192-201`) rebuilds the policy with only `name`, `min_role`, `provider`. A `roles` field on a route or on `_ACTION_POLICY` (`policy.py:61-73`) is dropped before `_policy_allows` is called at `bin/k3dm-webhook:2838-2839`.
   - A2 may not edit A1's modules (`a2:72`), so nothing carries `roles` through.
   - The policy names and where the entries live are stated in neither child. The note route is a prefix path; `_ACTION_POLICY` and `_POST_ROUTES.get(self.path)` (`bin/k3dm-webhook:2831`) are exact-match.
   - Fix: add `policy.py:61-73,169-201` to Contract readers. State the names (`slack-dispatch-claim`, `slack-dispatch-note`), that `effective_policy` copies `roles` from the route or dynamic policy, and that `_ROLE_CAPABILITIES["dispatch-runner"]` is exactly those two names. Give A2 the shape of the `_POST_ROUTES` entry it must add.

4. **blocker — claim-payload fields are missing from the record (`a1:25-26`).**
   - Parent `:208` has the claim return `{…, slug, parent, role}`; B builds argv from them (`b:43-44`). A1's field list has none of the three, and A2 never says to derive them.
   - `command` is undefined. If it holds the raw message text, raw channel text reaches the M4 through the claim.
   - Fix: add `slug`, `parent`, `role` to the record. Define `command` as an enum (`dispatch|review`), never raw text. Add `claim_view(record)` returning exactly the parent's field whitelist (no nonce, requester, `event_id`).

5. **should — `a1:92` A1-X2 is green on pre-fix code, not red.**
   - Pre-fix, an unknown role fails `_policy_allows` (`policy.py:164-165`) and an unknown token gets 401 (`auth.py:74-87`). The assertion "never allowed elsewhere" passes; only a missing patch target makes the test fail.
   - The check that is red pre-fix is the parent's S-N5 (admin passes a `roles`-restricted policy because `roles` is ignored). A1 holds it only as must A1-M4 (`a1:83`).
   - Fix: add A1-X3 "admin, reader or cloud-runner is never allowed a policy whose `roles` excludes it (red on pre-fix: admin passes)". Keep X2 but say honestly it is mutant-proven, naming the mutants: `dispatch-runner` given the cloud-runner capability set; drop the capability early-return at `policy.py:149-150`; drop the `roles` check.

6. **should — `a1:90` A1-X1 is red only by import failure, and the mutant may not go red.**
   - A threaded double-claim against a lock-free mutant is a race the GIL will often hide.
   - The second clause ("no record moves from a terminal state") has no mutant.
   - Fix: require a deterministic interleave (inject a barrier between read and rename so the lock-free mutant always double-claims; assert count). Add a second mutant (open transition table) with a count assert.

7. **should — `a1:29-30` lock contract invites a deadlock.**
   - "Guards every transition and claim" plus "A2's drain and routes take the same lock" means a non-reentrant `threading.Lock` is acquired twice if the records functions lock internally.
   - `a2:36` runs the whole drain tick "under `RECORD_LOCK`", including a 10 s `fetch_approvals`, the delete and Slack posts, which would block claim and note.
   - Fix: records functions take the lock themselves, callers never hold it, no network I/O under it. Test: the claim route returns while a stubbed drain fetch is blocked.

8. **should — the public API is underspecified for a module A2 may not change.** Missing:
   - Lookup by id with `fullmatch`. The existing pattern uses `.match` with `$` (`scripts/lib/hermes/approvals.py:42`), which accepts a trailing newline; the id becomes a filename.
   - `expire(now)` for both pending > 1 h and lease > 10 min, returning the records so A2 can post notes. `a1:79` does not say who triggers lease expiry.
   - `add_note`.
   - Listing or counting records created in the last hour, for the 10-cards cap.
   - A cap-atomic `create(..., max_active=5)`. A2 resolves in background threads, so two commands can both pass `count_active()` before either creates.
   - Where `event_id` is persisted before a record exists. A2 persists it before release resolution (`a2:31`), but `create` needs `rel` and the SHAs.
   - How `<n>` in `s<n>-<hex8>` is chosen, and who generates the nonce (16 hex, `approvals.py:18`).
   - Fix: add an `interface:` list with signatures.

9. **should — `dispatch_allowlist()` (`a1:36-37`) has no must and no test.**
   - "Allowlist file" is wrong; it is a Keychain item (parent `:125`, `c:37`), read via `_keychain_secret` (`auth.py:22-30`).
   - Fix: add a must — returns an empty set (fail closed) on missing, empty or Keychain error; entries validated `^[A-Z0-9]{2,32}$`; re-read on every call (test changes the stub between calls). State whether an env override exists; if so it is a new contract to list.

10. **should — `a1:49` cites the wrong part of `auth.py`.**
    - `:113-137` is the Slack role map (actual `:111-137`), which A1 does not change.
    - The edits are a new token getter and a branch in `_resolve_token_role` (`auth.py:67-87`), and the readers `bin/k3dm-webhook:83-84,2672-2675`.
    - The token source is unstated. Fix: name `K3DM_WEBHOOK_TOKEN_DISPATCH_RUNNER` (env) and Keychain `k3dm-webhook-token-dispatch-runner`, and list the env var as a new contract.

11. **should — audit change (`a1:35`, `policy.py:212`) also changes existing cloud-runner rows from `reader` to `cloud-runner`.**
    - Fix: say so, restrict to `role if role in _ROLE_CAPABILITIES else _normalize_actor_role(role)`, and add a test. The `interface` line "no user-visible change" (`a1:105`) is then inaccurate.

12. **should — Worker wording is only half specified (`a1:38-40`).**
    - "Same semantics as `c`" reuses `c` strings that are wrong for dispatch: "the cloud bridge runs it on its next poll" (`workers/slack-relay/index.js:291`) and "not authorized to approve or deny cloud requests" (`:271`). The branch is `actionId.startsWith('c')` (`:266`). Parent `:212` says "own wording".
    - Fix: give the four `s` strings (not authorised, re-auth, approved, denied). Add tests: `s` Deny is recorded; second press refused; `x1-…` still rejected (`workers/slack-relay/test/relay.test.mjs:686-693`).

13. **nit — `a1:50-51,63` give grep commands, not file:line.**
    - `_post_slack_bot` callers: `bin/k3dm-webhook:46,1435,1457,2338,2529,2557,2610,2626,2735`; `scripts/lib/webhook/status.py:9`; `scripts/lib/webhook/agent.py:21`; `render.py:94`.
    - Trap tests to name: `scripts/tests/bin/webhook_policy.py`, `test_role_capabilities.py`, `test_slack_bot_post_logging.py`.

14. **nit — `JOB_DIR/slack-dispatch/` sits inside a directory other code iterates.**
    - Iterators: `bin/k3dm-webhook:648,676,700,743,1928,2023-2044` (the last does `rmtree`).
    - It is safe only while no file named `status`, `target`, `action` or `thread_ts` sits directly in it. State that and list the iterators as readers. Terminal records also have no retention rule.

15. **nit — the test file `test_slack_dispatch_records.py` also holds policy and render tests; A1-E1's intent does not mention M6 (`blocks`).**

**Boundary answer.** A1 needs nothing from P2. It needs no edit to `bin/k3dm-webhook` only if findings 3 and 8 are fixed. After A1 alone is promoted, a dispatch-runner token authenticates but is refused everywhere: POST by `_policy_allows`, GET by `_role_allows` (`bin/k3dm-webhook:3288`) or the 404 at `:3320`. That holds provided `_ROLE_CAPABILITIES` gains the role in A1.

## A2 — NEEDS FIXES

1. **blocker — every `bin/k3dm-webhook` line reference in `a2:50-51` is stale** (copied from the parent's 2026-12-02 citations).

   | Cited | What it is | Actual |
   |---|---|---|
   | `:772-784` | command sets | `:793-805` |
   | `:898-900` | thread alias | `:919-922` |
   | `:2476-2590` | `/slack/events` | `:2687-2800` |
   | `:2432` | `_POST_ROUTES` | `:2636` |
   | `:3036` | `do_GET` | `:3272` |
   | `:3140-3153` | main | `:3389-3403` |

   - Main is an `if __name__ == "__main__":` block, not a `main` function.
   - The parent's "webhook has no periodic loop" is also wrong: `_start_detached_watcher` (`:1989-1991`, started at `:3400`) is one and is the pattern to copy.
   - Fix: re-cite; add `_auth` `:2667-2676` and the policy gate `:2831-2858`.

2. **blocker — five must_nots are filed under `must:` (`a2:87-96`: N1a, N1b, N2, N3, N4).**
   - Only X1 is a must_not, so the pre-fix-red and mutant obligations are gone. The parent's named mutants were: drop the on-disk `event_id` check; skip the nonce check; `shell=True` or raw text in argv; drop the `_register_secret` of the bot token.
   - Fix: move them to `must_not` with those mutants and count asserts. N1a keeps its real pre-fix red (reaches `_run_cluster_ask`).

3. **blocker — parent S-N5 at route level is in neither child.**
   - A1 can only test policy dicts. `a2:39-42,105` say "allowed only to dispatch-runner" and "through the real routes" with no token matrix.
   - The wiring is where it breaks: the note route is a prefix path, so A2 must match it before or instead of `_POST_ROUTES.get` (`:2831`), and can easily bypass `_policy_allows` (`:2839`).
   - Fix: add must_not "admin, reader, cloud-runner, no token, and admin with `X-K3DM-Role` are refused on claim and note; dispatch-runner is refused on every existing POST and GET route", with a mutant that handles the prefix route before the policy gate. Validate `<id>` with `fullmatch` before any filesystem use.

4. **blocker — parent requirements that fell out of A2.**
   - **Lease expiry sweep and its thread note** (parent `:208`) are not in the drain (`a2:36-38`) or in any must.
   - **Slug derivation and `**Parent:**` extraction** from the brief blob, and the claim response shape, are not in Changes. `a2:53` lists the dispatcher rule as "reader only" with no change that does the reading.
   - **Drain token**: parent `:196` and S-N4 register and protect bot, drain and runner tokens; `a2:43,96` name only bot and runner. A2 also never says how the webhook obtains the drain token; Keychain `k3dm-hermes-approval-drain-token` gains a new reader and must be listed.
   - **Unmapped user** posting a claimed line gets a refusal in the thread (parent `:200-201`). Today it is dropped at `:2730-2744`, with feedback posted top-level (`thread_ts=ev_thread_ts or None`).

5. **should — refusal posts are unbounded outward messages (`a2:30`).**
   - Any member of any channel the bot is in can trigger one per message; the 10-per-hour cap covers cards only.
   - Fix: refusals use fixed reason strings and never echo message text; they are rate-capped. For `channel != SLACK_CHANNEL_ID`, log only and do not post. Add a must_not "a refusal never contains the offending text".

6. **should — drain details (`a2:36-38`).**
   - Do not hold `RECORD_LOCK` across HTTP (see A1 finding 7).
   - Poll the Worker only while a `pending` record exists (precedent `cloud_approval.py:181`). The Worker lists KV on every GET (`index.js:222`, limit 50, shared by four drainers); check the KV list quota before adding an always-on 30 s poller.
   - Process decisions before the expiry sweep in a tick (Worker TTL 3600 s equals the 1 h pending expiry, `index.js:2`).
   - Post a note only on an actual transition; if `delete_approval` fails (best effort, `approvals.py:47-59`) the same decision returns every tick.
   - Accept only `decision == "approve"` as approve; the Worker defaults a missing decision to approve (`index.js:234`).
   - On a wrong nonce or unknown id, delete the entry and post no note. Compare the nonce with `hmac.compare_digest`.

7. **should — contract readers and writers missing.**
   - The plist template is rendered by `bin/k3dm-webhook-setup:76-104`, which carries over only three env keys from the installed plist. Other readers: `bin/k3dm-webhook-doctor:228-230`, `scripts/tests/bin/launchd_plist_path.bats:85`, `scripts/tests/bin/machine_setup.bats:1729`.
   - The hub checkout's `refs/remotes/origin/k3d-manager-v*` gains a writer (the top-3 fetch). Reader: `bin/k3dm-hub-promote:209` picks the release by newest committerdate over exactly those refs; other fetchers are at `:212,249,348,410`. State the effect and what happens on a ref-lock collision with a promote.
   - Inline the values. The parent's P4b line does not record them. `GIT_SSH_COMMAND` is `/usr/bin/ssh -o BatchMode=yes -o ConnectTimeout=8 -o UseKeychain=yes` with `GIT_TERMINAL_PROMPT=0` (`bin/k3dm-plan2-probe:166`). The drain URL is at `scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl:25-26`.

8. **should — `a2:43` registers tokens "on load".**
   - API tokens are re-read from Keychain per request and registered in `_auth` (`:2673-2675`); a rotated runner token would be unregistered.
   - Fix: add the runner token there; register the bot and drain tokens at start.

9. **should — the claim rule is undefined for case and whitespace (`a2:26-27`).**
   - Today's routing lowercases and strips `/` (`:2753`). `Codex Dispatch docs/…`, double spaces, or `/codex dispatch …` typed as a message would fall to the ask path.
   - Fix: claim leniently (case-insensitive, any whitespace, optional leading `/`), parse strictly, with table rows for each.

10. **should — `models.list` (`a2:28`) has no content or format.**
    - A bare model list lets `codex dispatch x model=gemini-4-neon-high` pass and then fail at `start` after approval (`bin/k3dm-codex-dispatch:1031-1041`).
    - Fix: specify `agent|model` rows and the initial entries.

11. **should — size and gate.**
    - A2 is too large for one session in a 3,403-line file: parser, claim, async git resolution, card, drain thread, two routes, plist, secrets.
    - Only the parser and claim need P2. Gating routes, drain and resolution on P2 holds B behind P2 for no reason.
    - Fix: split into A2 (routes, drain, a `resolve_release()` callable, plist/config, secret registration; no P2 gate) and A3 (`parse.py`, `models.list`, claim-before-ask, card; P2 gate). Both touch `bin/k3dm-webhook`, so they run in series under one-per-file.

12. **should — A2-E1 (`a2:102-105`) proves ten items with one intent.**
    - The intent covers only "queue or refuse"; nothing operator-facing covers approval/Deny/expiry, runner pickup, or token leakage.
    - Fix: split into three evidence items, each with its own intent.

13. **nit — smaller route and timing points.**
    - Card builder contract is unstated: the Worker accepts only `hermes_approve`/`hermes_deny` with value `<id>|<nonce>` (`index.js:258-260`).
    - A 204 needs a body-less response; `_json` always writes a body (`:2678-2684`).
    - The per-request Keychain read for the allowlist must not delay the 200 past Slack's 3 s limit.

## B — NEEDS FIXES

1. **blocker — B-N1 "no second start under any failure" (`b:87,105`) is not met by the design (`b:45-46`).**
   - `started` is persisted "before posting the note", not before or around `start`. A crash after `start` succeeds and before the state write leaves the record `taken` locally, and the next tick can start it again.
   - The dispatcher's slug handling (`bin/k3dm-codex-dispatch:1068-1071` plus its collision refusal) is an unstated backstop.
   - Fix: write `starting` to the state file before exec. On recovery never re-run `start`; look up the run dir by slug and continue to the note. Add a mutant that drops the `starting` write.

2. **blocker — the hub endpoint is not specified.**
   - There is no env var for the hub URL, no https-only rule, no timeout. The webhook is public at `webhook.3ai-talk.org` (`scripts/etc/cloudflared/config.yml:17-18`), with the bearer as the only control.
   - Fix: name the variable, refuse a non-`https://` URL (precedent `scripts/lib/hermes/approvals.py:22-23`), send the token only in the `Authorization` header, never follow redirects to another host, and list this under Contract readers.

3. **should — B is stale against the split.**
   - `b:9` (children list), `b:12` ("Depends on: child A"), `b:18-19,21` ("those are A"), `b:68` ("written by A"), `b:124` ("no new flags beyond those in A", which means nothing).
   - Fix: name A1 (role, records, `claim_view`) and A2 (routes, heartbeat) for each dependency.

4. **should — lease versus note failure.**
   - If the `started` note fails for more than 10 minutes, the hub expires the record while the dispatch runs. Later `started` and `exited` notes are refused, and the thread says "expired".
   - Also unstated: what the runner does on 409/404/401 from the note route.
   - Fix: decide jointly with A1's graph. Either the hub accepts `started` for a lease-expired record, or the runner stops retrying on a terminal answer and logs it. Add a test.

5. **should — `check_wip` (`b:34-35`) re-implements the dispatcher's own count.**
   - Existing logic: `bin/k3dm-codex-dispatch:1738-1765` and `open_build_tasks` in `scripts/lib/dispatch_overlap.py` (used at `:1078-1086`).
   - Fix: reuse `open_build_tasks`, cite both as readers, and add a parity test on one ledger fixture.

6. **should — `git fetch origin` every 30 s in the M4 working checkout (`b:37`).**
   - It takes ref locks next to interactive sessions and dispatch lands.
   - P4 as specified proves `git ls-remote origin HEAD`, not `fetch` (parent `:96-97`), while B's gate says `git fetch origin` (`b:11`).
   - Fix: tick with `git ls-remote origin refs/heads/<branch>` and fetch only when it differs from the local `origin/<branch>`. Make the gate text match what P4 runs.

7. **should — more readers to cite.**
   - Run-dir discovery from `start` stdout: `bin/k3dm-codex-dispatch:1187`. Exit file: `:187`.
   - Second vendor check in metrics: `bin/k3dm-dispatch-metrics:1158` (state whether it changes).
   - The B citations that are present (`:1177-1184`, `:41,45-53,1889-1894`) are accurate.

8. **should — the review prompt is advisory only.**
   - A `--role review` worker still gets a writable worktree (`bin/k3dm-codex-dispatch:323-334`).
   - Fix: say so in the spec, and have the exit note for a review report a non-zero changed-file count.

9. **should — exit-note text comes from agent output (`b:48-51`).**
   - It needs the same mention/link escaping as A1 finding 2 on the hub side; B's redaction covers only credentials. State that the hub sanitiser is the control.

10. **nit — smaller gaps.**
    - No uninstall make target (C's rollback boots the agent out by hand).
    - The parent's "presence warning for a bot token on the M4" (parent `:187-190`) is in no child; put a presence-only check at runner start here, or drop it explicitly.
    - `b:129-130` dispositions refer to "child A".

## C — NEEDS FIXES (small)

1. **blocker (contract-readers rule) — `c:42,53` omit the production readers of the secret lists.**
   - Missing: `bin/k3dm-machine-secrets:122`, `bin/k3dm-machine-setup:68,469,500`.
   - Missing tests: `scripts/tests/bin/machine_setup.bats:1495-1496,1846`, `scripts/tests/plugins/argocd_platform_ops_notifications_slack.bats:112`.
   - `bin/hub-new:81` fails the hub check when a listed item is absent, so once C is promoted both items must exist on the hub. Say so.
   - The cited lines (`hub-new:81`, `machine_secrets.bats:198,383-397`, `machine_setup.bats:658-659`, `machine_secrets_real_keychain.bats:49`) are accurate.

2. **should — "names only" (`c:37-38`) does not match the file format.**
   - Rows are `service|account|purpose|setup command` (`scripts/etc/machine/secrets.hub.list:1`). A bare name breaks the parsers.
   - Fix: give the exact rows, for example `k3dm-webhook-token-dispatch-runner|k3dm|Slack dispatch runner token|operator: see docs/howto/slack-agent-dispatch.md`, and likewise for the allowlist.

3. **should — ordering.**
   - A2-E2 and B-E2 live runs need the Keychain items, the Worker deploy and the runner install, but the setup text lands last.
   - Fix: inline the setup steps in the `how` of A2-E2 and B-E2, or move the two list rows and a short setup section into A1.

4. **should — C-N2 (`c:74`) has no test that can be red; C-N1 (`c:72`) names no scanner.**
   - An arbitrary pasted value will not trip a pattern scanner.
   - Fix: move N2 to "What NOT to do" plus the reviewer read. For N1, name the hook or command and use a mutant value in a recognised token shape.

5. **nit — stale and missing items.**
   - `c:9,12,67,80` still say "A".
   - The howto should also cover the new runner-token env var, the hub URL variable from B, that approved records wait indefinitely if the runner is down, and the fact that roles are read at startup while the allowlist is read per request.

## Cross-child

1. **State graph** is defined three ways (`a1:26-28`, `a2:40-41`, parent `:207-209`). Make A1 the single owner and include `taken → refused`.
2. **Claim payload** (`slug`, `parent`, `role`, field whitelist) is owned by no child: A1 has no fields, A2 has no derivation, B consumes it.
3. **`roles` plumbing** through `effective_policy` and the policy names is a contract A1 and A2 each assume the other defines. The token-by-route matrix (S-N5) is tested by neither at route level.
4. **Lease expiry sweep and note, unmapped-user refusal, drain-token redaction, the M4 bot-token presence warning** exist in the parent and in no child.
5. **Cap leak.** `count_active()` counts `approved`, `taken` and `started`. A record whose exit note never arrives stays `started` forever, and `approved` never expires if the runner is down. Five of these refuse all dispatch, and a stale approval can still be claimed days later (the blob check limits what runs, not when). Add an `approved` TTL and a `started` ceiling, or count only `pending` toward the cap.
6. **Sanitising is duplicated and divergent**: A1 `sanitize_note`, A2 "cap 4096" (`a2:41-42`), B's redaction. State once: runner redacts credentials; hub escapes, strips and caps at 2500; the 4096 figure is the HTTP body limit only.
7. **Parent S-E4 live checks** (second account refused, approve without re-auth, spec edited after the card) are in no child's evidence. Either add them to A2-E2 and B-E2 or state they stay as the parent's release-level live check.
8. **Sequencing.** With A2 split as suggested, the order is A1 → A2 (routes, drain; no P2) → B (P4) in parallel with A3 (parser, claim; P2) → C. Only A3 waits on P2.
