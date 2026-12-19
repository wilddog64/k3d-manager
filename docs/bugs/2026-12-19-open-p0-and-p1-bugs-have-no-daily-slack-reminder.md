# Open P0 and P1 bugs have no daily Slack reminder

**Status:** LANDED `a2782f7f`, 2026-12-19; verified offline by Claude (SR-E1: 773 tests, 20 of 20 planted faults red, right on the real list); live check SR-E2 waits for the next hub update
**Priority:** P2 (proposed) — two P0 fixes waited 8 and 6 days and nothing told the operator; workaround: the Bugs dashboard, if opened
**Introduced by:** pre-existing
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-19
**Branch:** k3d-manager-v1.51.0
**Parent:** `docs/bugs/2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md` (the check for Claude). This one tells the operator and needs no Claude session.
**Depends on:** the parent landed first; its `scripts/lib/urgent_bugs.py` is reused
**Approval:** operator, 2026-12-19, "yes, also t-rex might need these too.." (to "Do you want me to write the spec for this Slack reminder, with P0 after 1 day and P1 after 3 days, repeated daily until closed?")
**Prior art:** slug glob: none; `scripts/lib/hermes/docs_drift.py` (weekly message) is the pattern to follow
**Implementer:** Luna; **Verifier:** Claude
**Intent approval words:** "yes" (operator, 2026-12-19, to "Do you approve SR-E1 and SR-E2 for the daily Slack reminder?")
**Intent approved:** operator, 2026-12-19

## Why Hermes and not an alert rule (code read 2026-12-19)

- `k3dm_bug_info` has priority, status and age, but no rule uses it. A `warning` rule goes out by email with a 72 h repeat
  (`scripts/etc/prometheus/alertmanager.yaml.tmpl:31-36`), `critical` as a text message. The Slack path from Alertmanager (`alertmanager-config.yaml`)
  starts an AI analysis per alert, which is wrong for a reminder.
- Hermes runs on the hub every 300 s. `_refresh_index` (`bin/k3dm-hermes:925-`) fetches the newest release branch and keeps its name in
  `state["index_ref"]` (written before the fetch, and unchanged when the fetch or the branch lookup fails, so it proves nothing about freshness; see Change 2), so a bug pushed by any machine is seen within minutes, without a hub promote. `post_summary` already posts to the
  operator's Slack channel.
- A dead Hermes is outside this spec: its heartbeat is already published.

## Change

1. **New `scripts/lib/hermes/urgent_bug_reminder.py`**, function `daily_reminder(read_bugs, state, now, environ, post)` in the manner of
   `weekly_docs_drift_advisory` (`docs_drift.py:84-109`); `now` is a local time with zone; returns `disabled`, `no_relay`, `early`, `already`, `quiet`, `posted`, `post_failed`.
   - Once per local day, in the first cycle at or after 09:00 hub time. The day is kept in `state["urgent_bugs_day"]` only after a successful
     post or when there is nothing to say (no due bug and no open bug without a priority); a failed post is tried again in the next cycle.
   - **Due:** open P0 with age 1 day or more; open P1 with age 3 days or more. Open, priority and age come from
     `urgent_bugs.py` (age from the file name, so editing a doc changes nothing). Age unknown counts as due. A bug being fixed or contained is still
     listed until its status is closed. `DEFERRED` counts as open.
   - Text, P0 first, then oldest, at most 15 lines, then `and N more`:

     ```text
     Open urgent bugs (k3d-manager, release branch k3d-manager-v1.51.0 at 4acd20cb):
     - P0, 9 days: 2026-12-10-….md, waiting on: dispatch
     - P1, 5 days: 2026-12-14-….md, waiting on: dispatch
     This comes every day until they are closed.
     ```

   - Open bugs without a valid priority: one line with the count; it is posted also when no P0 or P1 is due. Only checked file names and the six fixed "waiting on" words are printed, never a title or
     other text from a doc. A bug whose file name fails the check is listed as `<unsafe file name>`, never dropped or cleaned up. `origin/` is cut from
     the branch name; a name that does not match `^[A-Za-z0-9._/-]+$` is shown as `unknown branch`, a commit that is not 7-40 hex digits as `unknown`.
   - **Failure is said:** if the bugs cannot be read, the copy is not fresh, the branch is not a release branch, or the list of docs is empty, the day's message is
     `Hermes could not read the bug list: <error class>. Open P0/P1 bugs are unknown today.` It counts as the day's message.
   - `K3DM_HERMES_URGENT_BUGS_ENABLED=0` turns it off; default on.
2. **`bin/k3dm-hermes`:** in `_poll_cycle`, right after the docs-drift block (with the same `relay` guard and the same `_save_state` when the day was
   kept; the call stays directly in `_poll_cycle`, `test_offer_attempts.py:988` checks that). Pass
   `datetime.fromtimestamp(now).astimezone()`. An exception inside must not stop the cycle; log only its class name.
   - **Freshness:** `_refresh_index` sets `state["index_fetched"] = {"ref": ref, "at": now}` right after its `git fetch` of the branch succeeds, and only if
     the branch lookup succeeded too. `_newest_release_branch` keeps its return values (`test_hermes_checkout_lag.py:176-185`); let it report a failed lookup another
     way, for example an optional argument. A missing lookup for a fixed `K3DM_INDEX_REF` is no failure.
   - `read_bugs` uses the ref in `index_fetched` and raises when it is missing or older than 2 hours, or is not `origin/k3d-manager-vX.Y.Z`. Two hours lets one failed fetch pass.
   - It reads with `subprocess.run(..., timeout=60)`: `git ls-tree -z <ref> -- docs/bugs/`, not recursive, only `blob` entries ending in `.md`
     (`docs/bugs/archive/` holds 208 old docs without status), then `git cat-file --batch` with their object ids, and the short commit. No fetch of its own.
3. **`scripts/lib/urgent_bugs.py`** (from the parent): only if needed, let its parsing take name and text instead of a file. The session-start output stays
   byte for byte the same.
4. **`docs/process/rules.md`**, "Waiting on line": one sentence on this reminder.

## Files

`scripts/lib/hermes/urgent_bug_reminder.py` (new), `bin/k3dm-hermes`, `scripts/lib/urgent_bugs.py`, `docs/process/rules.md`,
`scripts/tests/hermes/test_urgent_bug_reminder.py` (new), `scripts/tests/bin/test_hermes_checkout_lag.py` (only if a stub needs the new argument), `scripts/tests/hermes/conftest.py` (sets the switch to 0 so existing
cycle tests post nothing new; the new test file turns it on).

## New tests (`test_urgent_bug_reminder.py`; fixed clock, scratch git repository, stub `post`)

1. `test_p0_after_one_day_p1_after_three` — P0 of 0 and 1 days, P1 of 2 and 3 days: only the second of each; a P2 of 40 days and a `LANDED` P0: absent; exact text.
   `age unknown` is due. 20 due bugs: 15 lines, then `and 5 more`. No due bug but one without priority: posted.
2. `test_once_a_day_after_nine` — 08:59 `early`; 09:00 posts; 09:05 `already`; next day 09:00 posts again, the age one higher.
3. `test_contained_or_being_fixed_is_still_listed` — `OPEN — contained`, `Waiting on: fix running`, `DEFERRED`.
4. `test_editing_the_doc_does_not_restart_the_age` — `since` set to today: same age.
5. `test_failed_post_is_tried_again` — `post` returns false, then raises, then true: day kept only at the third.
6. `test_unreadable_or_old_list_is_said` — no `index_fetched`, one of 2 h 1 min ago, a branch that is not a release branch, unknown ref, empty directory, git timeout: failure
   message, once that day. Through `_refresh_index`: a failed `git fetch` and a failed `git ls-remote` leave `index_fetched` as it was, a good one renews it. Control: no due bug: `quiet`, no post.
7. `test_no_text_from_a_doc_is_posted` — `CANARY` and `<!channel>` in title, status and waiting line, and a due P0 named `2026-12-10-CANARY-<!channel>.md`: neither text is in the message,
   the bug is there as `<unsafe file name>`. A bad branch name and a bad commit show as `unknown branch` and `unknown`.
8. `test_reads_the_fetched_branch_not_the_checkout` — a bug only on `origin/<branch>` is listed; one only in the working tree is not, nor an open P0 in `docs/bugs/archive/`.
9. `test_poll_cycle_calls_it_and_survives_its_error` — one post in a full `_poll_cycle`; with an exception inside, the cycle still writes its heartbeat.
10. `test_switch_off` — `0`: `disabled`, no post; unset: on. No relay: `no_relay`, nothing read, day not kept.

Mutants for the verifier: R-a (age from `since`) red on 4; R-b (day kept before the post) red on 5; R-c (a read error returns `quiet`) red on 6; R-d (skips bugs being
fixed) red on 3; R-e (title printed) red on 7; R-f (reads the checkout) red on 8; R-g (freshness not checked) red on 6; R-h (unsafe name dropped) red on 7.

## Contract readers

- `state["index_ref"]`: writer `_refresh_index`; readers `_maybe_probe_retrieval` (`:1040`) and the health metrics call (`:1301`); this reminder does not use it.
- `state["index_fetched"]`: new; writer `_refresh_index`, reader `read_bugs`. `state["urgent_bugs_day"]`: new, only this module.
- Keychain item `k3dm-slack-webhook`: read once in `_poll_cycle` as today; never logged; no new reader.
- `docs/bugs` header lines: as in the parent.

## Rules

Standard library only. `make lint-python` and all of `scripts/tests/hermes` pass. LF endings. No change outside `## Files`.

## What NOT to Do

- No new alert rule, Slack app, token or channel. No network call other than `post`. No AI call.
- Do not change `memory-bank/`, `CLAUDE.md`, `AGENTS.md` or `GEMINI.md`. Do not commit with `--no-verify`. No PR.

## Definition of Done

- [ ] Changes 1-4, 10 new tests green, the Hermes tests, `make lint-python` and `make test-pytest` green; report the files changed.

## Live (after the hub update, which the operator runs)

Claude compares the first 09:00 message with its own count of `docs/bugs` on the release branch. No test bug is made. Before the hub update, check which branch Hermes follows on the hub
(not checked on 2026-12-19: m4 could not verify the hub's SSH host key).

## Acceptance

```yaml
must:
  - id: M1
    text: Once a day Slack lists every P0 open for 1 day or more and every P1 open for 3 days or more, until its status is closed, with no Claude session needed.
  - id: M2
    text: The list comes from the newest release branch on GitHub, not from the hub's own checkout.
must_not:
  - id: N1
    text: A read failure, or an old copy of the list, looks like "no urgent bugs".
    red_on_prefix: new behaviour; mutants R-c and R-g red on test 6
  - id: N2
    text: A bug drops out because someone edited it, contained it or started a fix.
    red_on_prefix: new behaviour; mutants R-a and R-d red on tests 4 and 3
  - id: N3
    text: A failed Slack post counts as that day's reminder.
    red_on_prefix: new behaviour; mutant R-b red on test 5
  - id: N4
    text: Free text from a bug doc reaches Slack.
    red_on_prefix: new behaviour; mutant R-e red on test 7
evidence:
  - id: SR-E1
    proves: [M1, M2, N1, N2, N3, N4]
    kind: offline
    how: "tests 1-10 and mutants R-a..R-h, run by Claude"
    intent: "Claude shows with tests that Slack gets one reminder a day for each P0 open a day or longer and each P1 open three days or longer, that editing or containing a bug doesn't silence it, and that a failed read or an outdated list is reported instead of hidden."
  - id: SR-E2
    proves: [M1, M2]
    kind: live
    how: "after the hub update, the first 09:00 message compared with an independent count"
    intent: "After the hub update, the first morning message in your Slack names exactly the urgent bugs that are really open."
interface:
  - "Slack text; K3DM_HERMES_URGENT_BUGS_ENABLED"
```
