# Blind review — paper-cut loop child D rev 1 (Fable)

**Verdict: NOT READY.** The design is sound, but six defects block dispatch: one unbuildable API dependency, one self-contradictory key list, one contradictory test, one undefined cleaning rule, a missing generated-doc file, and an authorization `must_not` whose mutant and tests cannot go red.

Method: I read the child and parent specs, children A and C, and the code named in the brief plus `auth.py`, `policy.py`, `config.py`, the Worker, its test harness, `docs-regen.py` and the t-rex protocol. I ran no experiments; every finding is from reading code at 79be2c1c. Children A and C are not in the tree (`scripts/lib/papercut*` is absent), so D was checked against their specs, not landed code.

Spec = `docs/plans/v1.50.0-paper-cut-loop-d-slack-and-display.md`.

## BLOCKING

**B1. N2 is not proven: mutant M-l stays green and the case the handler exists for is untested.** (spec :315, :184-185; `scripts/lib/webhook/policy.py:135-143`; `auth.py:153-160`)
- Test 18 sends `X-K3DM-Role: admin` with an unmapped id. `_effective_make_role` caps that to `reader`, so `do_POST` answers 403 at the policy check (`bin/k3dm-webhook:2866-2877`) before the handler runs.
- Test 19 sends no `slack_user_id`. `_slack_user_role('')` is `reader`, so `handle_phone` refuses even with `allowlisted = True`.
- M-l (`allowlisted = True`) is therefore green on both 18 and 19. `allowlisted` is implied by `role == 'admin'` from the same map, so no test can kill it.
- The case the Proof section (:49) calls out is never tested at route level: admin token, **no** role header, an unmapped or operator-mapped `slack_user_id`.
- Fix: add test 19b for that case (expect 403, store empty). Replace M-l with `role = 'admin'` in the handler, red on 19b. Either drop the redundant `allowlisted` argument or keep it with no mutant.

**B2. D needs "newly stored" counts that child A's `append` cannot give.** (spec :87, :96, :116, :133; A spec :98-101)
- A's `append(...) -> bool` returns `True` both when it wrote and when `skip_if` matched.
- D needs the difference for the `harvest_ledger` return value, `pulled N, M new`, `would store M`, and `new_phone`. Tests 3, 26, 29 and 33 and mutants M-s and M-ab depend on it.
- Fix: state the mechanism. Either change `append` in A's rev 3 to return `'written' | 'skipped' | False` and list A's and B's callers under Contract readers, or add a D-owned helper that dedupes and writes under one `store_lock`. A worker cannot build this from the spec alone.

**B3. `trex_items` key list has 10 keys; the source demands 11.** (spec :126 vs :138 and test 35; `bin/k3dm-trex-source:12`)
- `:126` says "keys exactly `id kind state blocked_kind title project agent detail since_ts progress`", which omits `parent`.
- Built as written, every row is dropped by the "exactly the protocol's eleven" check.
- Fix: add `parent = None` to the list.

**B4. Whether `build_record` runs `reduce_prose` for the two Slack sources is undefined, and three things hinge on it.** (spec :64, :92-96, :98, tests 8 and 25, M-a :300; A spec :71-73, :80-82)
- If it does: M-a is green on test 8, because `build_record` re-cleans the raw text anyway.
- If it does: `reduce_prose` is not idempotent. It drops the word after a flag on each pass, so a note quoting a flag loses one more word in `handle_phone`, again in the hub `build_record`, and again in the m4 rebuild. No test catches this; the "plain sentence" controls carry no flag.
- If it does not: test 25's `--token <made-up>` in `doing` is stored on m4, since only `scrub_credentials` runs.
- Fix: declare `slack-phone` and `slack-bot` prose sources and have `handle_phone` pass the text straight to `build_record`, keeping only the empty check. Re-point M-a at "slack-phone treated as non-prose". Ask A's rev 3 to make `reduce_prose` idempotent by replacing the dropped token with a fixed placeholder. Add a test that rebuilding a rebuilt record is a fixed point.

**B5. Test 24 contradicts the pull rule for an over-cap field.** (spec :98, :192, :193)
- `pull_records` says a record is rebuilt and dropped only when `build_record` returns `None`. `build_record` cuts an over-cap field; it does not return `None`.
- Correct code therefore stores three records where test 24 demands two. Test 25's "a line that would still change under the scrubber is dropped" is unreachable for the same reason.
- Fix: add the rule "drop the line unless the rebuilt record equals the received record field for field". A hub line is already `build_record` output, so it must be a fixed point. That makes 24, 25 and M-e (:304) well defined.

**B6. Files table misses `docs/architecture/webhook-server.md`.** (`scripts/docs-regen.py:173-200`; `.githooks/pre-commit:61-72`; markers at `docs/architecture/webhook-server.md:81,187,212`)
- Editing `bin/k3dm-webhook` and `policy.py` changes three generated blocks: the routes table, the monolith line count and the module line counts.
- Pre-commit runs `docs-regen --check` and refuses the commit; `land` refuses a file outside the frozen table.
- Contract readers (:251) only says "the worker runs it and reports".
- Fix: add the file to the table with "regenerate with `make docs-regen`".

## SHOULD

**Authorization and the "posted as the operator" question**

S1. **Existing Events path (outside D, security track): a post made in the operator's identity may run admin commands.**
- `bin/k3dm-webhook:2756-2773` authorizes a message by `ev.user` being in the role map. `_slack_message_is_command_candidate` (`:116-123`) rejects only `bot_id` and subtypes. Nothing checks `app_id` or `client_msg_id`.
- If a message posted by an agent with the operator's user token (Claude Duet, or the Slack connector this session exposes) arrives with `user` set to the operator and no `bot_id`, then top-level text such as `cluster-down`, `k3dm …`, `argocd-upgrade` or `claude …` runs at the operator's mapped role.
- I could not verify offline whether Slack adds `bot_id` to such events. This is an owed proof: a structure-only capture of one event (key names and booleans, no values).
- Fix: file a `docs/bugs/` security doc. Candidate fix: ignore events carrying `app_id` in the webhook and the Worker (`workers/slack-relay/index.js:391`).

S2. **D itself is safe from that path as written, but nothing pins it.** `papercut` is not added to `_THREAD_COMMANDS` or `_STANDALONE_CMDS` (`bin/k3dm-webhook:807-819`). Add a What-NOT-to-Do line and a test asserting `'papercut'` is in neither set and that an Events message `papercut x` from a mapped admin stores nothing.

S3. **`/papercut` via the Worker cannot be triggered by a posted message, as far as I can infer.** Slack sends the signed form with `user_id` only for a command typed in a client; `chat.postMessage` text starting with `/` is plain text. This is inferred, not proven. Add it to PD3 or a new owed proof if the claim "only the operator" is to rest on it.

S4. **N2 and the E1 intent overclaim.** Any holder of the hub admin token can record a cut by sending the operator's Slack id in the body with no role header. The id is not secret; it is already written to the audit log (S5). Reword N2 and E1 to "no Slack user other than you, and no caller without the hub's admin token".

**Slack text reaching stores and logs**

S5. **N1's "Slack id … logged" is false on the hub.** The Worker sends `X-K3DM-Actor: slack:<name>:<id>` (`index.js:422`) and `_audit_remote_action` writes it (`policy.py:234`). Test 20 checks text only. Scope N1 to the paper-cut stores, replies and notifications, or say the existing audit line is excepted.

S6. **Slack entity escapes in the note are not handled.** Typing an @-mention, a channel or a link puts `<@U…>`, `<#C…>` or `<https://…|label>` in `text`. A Slack id and a full URL with its query string then land in `happened`, against :270. Strip or replace these in `handle_phone` and add a test with placeholder-shaped entities.

S7. **The note text does reach a committed file through child C.** `happened` becomes a `draft` example line and, on `promote`, part of `docs/bugs/`. It is cleaned and fenced, and that is acceptable, but D's Purpose and howto should say so. The brief's intent "without storing message text" is inexact: cleaned text is stored by design.

S8. **A long or CJK note is silently "not recorded".** The webhook body cap is 4096 bytes (`config.py:15`, `bin/k3dm-webhook:2844-2848`); a longer body gets 413. Have the Worker cut `text` (for example to 600 characters) before relaying, and add a test.

**ssh pull: injection and host trust**

S9. **Harden the pinned argv.** Add `-o StrictHostKeyChecking=yes`, `-o ForwardAgent=no`, `-o ClearAllForwardings=yes`, `-T`, and `stdin=subprocess.DEVNULL`.
- Today host trust rests on the operator's ssh config. An `accept-new` or `no` entry for the `.local` name would let another machine on a foreign network answer as the hub.
- Without the stdin redirect ssh reads the caller's terminal.
- Default `ssh_bin` to `/usr/bin/ssh`, matching the absolute `osascript`. Update PD1 and test 22 to the new argv.

S10. **Trailing-newline bypass is not pinned.** The mutant shows `HOST_RE.fullmatch`, but :102 and :109 say "match", and Python `$` accepts a trailing newline. State `fullmatch` for host and cursor, on both write and read of `pull-state.json`. Add `host` plus a newline and a cursor plus a newline to tests 22 and 15.

S11. **A future `ts` from the hub freezes the pull for good.** `pull_records` takes `now` and never uses it. One accepted line with a far-future `ts` moves the cursor there and every later export is empty, which N3 ("loses records") forbids. Reject `ts > now + 300 s` and `ts` older than the window.

S12. **A poison block stalls the cursor.** If all 500 exported lines are rejected on m4 (for example hub and m4 on different code), the cursor never advances and each pull re-reads the same 500. Advance to the newest well-formed `ts` seen, or print a distinct `rejected N` line.

S13. **"Read-only ssh" is overclaimed.** `hub-export` writes the hub store on every call (harvest). Reword M3 and the intent to "runs one fixed command that changes nothing on the hub except its own paper-cut store".

S14. **Owed proofs do not prove what they gate.**
- PD1 runs `true`. It does not show the checkout path, that `python3` under a non-interactive ssh shell can parse `bin/k3dm-papercut`, or that ssh works from a LaunchAgent.
- The parent allows "the rest 3.11" (parent :107) and C wrote into `bin/k3dm-papercut`. A 3.9 hub `python3` would make every pull "hub unreachable", and test 16's 3.9 parse of that file could go red on C's code.
- `ledger_path` reads `K3DM_COMMAND_LEDGER` and `K3DM_JOB_DIR` from the ssh shell, not the webhook's LaunchAgent environment. If the plist sets either, the harvest silently reads the wrong file.
- Fix: PD1 records the `sys.version_info[:2]` of the hub's non-interactive `python3` and a boolean for whether the webhook plist sets those two variables. `hub-export` imports `papercut_group` lazily.

S15. **PD4 measures the wrong thing.** The access log (`bin/k3dm-webhook:3439`) times the hub handler only. For `ask-docs` and `cluster-status` that is a spawn-and-202. The papercut handler works inline with a lock wait of up to 2.0 s, and the tunnel hop is not measured.
- A cut stored at 1.9 s is reported "not recorded", so the operator retypes and stores a duplicate.
- Fix: cut the hub wait to 0.5 s or less. Word the timeout reply "papercut: not confirmed". Measure at the Worker, or drop the p95 claim.

**Notification rate limits**

S16. **Tests 32 and 33 are vacuous within the hour, so M-z and M-s are not red where named.** With a real clock, "second pull: none" and "same output again fires zero" pass by the 3600 s throttle alone. M-z is green on 32, and M-s is green on 33. Drive both in-process and advance the injected clock past 3600 s between pulls; name the seam.

S17. **Gaps that can exceed one per hour or hang the pull.**
- The `osascript` call has no timeout. A permission dialog under a LaunchAgent hangs the pull. Use `timeout=10` and treat a timeout as failure.
- Two concurrent pulls both read the state and both fire. Use a non-blocking `pull.lock` and have the second exit `pull already running`.
- If the state file cannot be written after a successful call, the next pull fires again. Probe-write the state before calling.
- A corrupt state, or a non-integer `last_notified_ts`, is unspecified. Define it as first run: seed and stay silent.
- Say that `--dry-run` never notifies.

**Mutants and tests**

S18. **Other mutant defects.**
- M-o (:318): its `before` text will not exist once `'/papercut'` is appended. It is also red on 43-47, not "exactly [43, 47]".
- M-ah (:349) turns every existing `test_trex_source.py` test red, not only 41.
- M-b (:301) is red on 21 only if 21's control asserts the body equals `{'recorded': True}`. Say so.
- M-f and M-u literals (`rec['source'] in SLACK_SOURCES`, `lines[:EXPORT_LIMIT]`) are likely to occur twice in the file, once in `export_lines` and once in `pull_records`.
- About 18 mutants are prose ("host check removed"), against the rule at :264 that each is a literal line with count 1.
- Fix: pin literals, or relax the rule to "red on at least the named tests; the worker lists any others".

S19. **Test 24 must state that each bad line differs from a good line in exactly one field.** Otherwise the `hook` line can be rejected by its session or tool pattern and M-f stays green.

S20. **The two-session rule is degenerate for `slack-bot`.** Every job is its own session (a hash of the job id), so three failed `cluster-status` calls in a minute qualify. That fires the popup, a 14-day `blocked/review` t-rex item and a C draft. An expired sandbox does this. Add it to open question 3, or derive the session from the UTC day.

S21. **`ledger_failures` "oldest first, at most 200" keeps the oldest 200.** Newer failures are dropped until old ones age out. Keep the newest 200.

## NIT

- `--host ''`: :109 implies "no hub host set, exit 0"; test 22 says exit 2. Pick one.
- `test_slack_dispatch_policy.py:32` iterates `_ACTION_POLICY` and is missing from Contract readers. It is harmless: the new entry is refused for `dispatch-runner`.
- The Worker test sandbox (`relay.test.mjs:27-36`) has no `setTimeout`; tests 43-46 must pass it through `overrides`. Test 44 holds a real 2.5 s timer.
- `capture_output=True` buffers all of stdout before the 1 MiB check; memory is bounded only by the 30 s timeout.
- The harvest re-reads a 256 KiB tail under the lock for each of up to 200 failures on every export. One read under one lock would do.
- `bin/k3dm-trex-source` validates `id`, `kind`, keys and `title` only. Also pin `state`, `blocked_kind` and a `detail` pattern.
- `COMMAND_ROLES` is `:9-25`, `relay` is `:313`. The Worker deploys only on push to `main` (`deploy-worker.yml:5-9`), so E2 waits for the merge; say so.
- Parent gate numbering reads 1, 2, 3, 5, 4 (parent :69-74).

## Checked and found fine

- **Ledger shape** (`commands.py:16-105`): matches the Proof section. Action, provider and status are enums and `job_id` is 8 hex. No user text is in the ledger and no code reads it today.
- **Role resolution**: `policy.py:121-143` and `auth.py:153-160` behave as the spec says. Reader, cloud-runner and dispatch-runner tokens all get 403 on an admin route (`policy.py:157-171`).
- **Worker**: the Slack signature is verified before `user_id` is read (`index.js:410-411`), and `relay` attaches it as `slack_user_id`. A 403, 413 or 500 gives `recorded` false, and the reply never includes `text`.
- **Logs**: the audit line and the access log hold no body text (`policy.py:227-245`, `bin/k3dm-webhook:3439-3455`).
- **Concurrency**: `ThreadingHTTPServer` (`:3474`) means a 2 s lock wait does not block other requests.
- **ssh argv**: a list with `--` before the host. The host pattern excludes a leading `-`, spaces, `@` and `;`; the cursor alphabet is shell-safe. `BatchMode=yes` fails closed on an unknown or changed host key under default ssh settings.
- **Notification argv**: the two fixed strings pass through `on run argv` with no shell, and no record text is in the argv.
- **t-rex**: the title regex admits only the tool word and six hex. The 10+1 item cap is far below the protocol's 500 items and 1 MiB. `attention`, `blocked`/`review` and `idle` are valid protocol values.
- **Line references**: all sampled ones resolve (`Makefile:81`, `bin/k3dm-repo-sync:397-398`, `_POST_ROUTES` `:2663-2680`, `ask_docs` `:3319-3339`, the howto and architecture rows).
- **Mutants that are red where named**: M-c, M-d, M-k, M-m, M-n, M-r, M-x, M-aa, M-ac, M-ad and M-ae.
