# Blind spec review brief — v1.48.0 plan 4 — operator waiting queue

**Status:** review brief, 2026-12-02
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Write spec for 3 am vs 4 am vs have them reviewed by neon and fable"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

The spec below (rev 1, inlined in full, written 2026-12-02). Check every claim about existing code against this worktree.

## Files

| File | Change |
|---|---|
| `docs/howto/operator-waiting-queue.md`, `scripts/etc/machine/not-installed.list`, `scripts/lib/waiting_queue.py`, `scripts/tests/bin/test_waiting_queue.py`, `scripts/tests/fixtures/waiting/`, `bin/k3dm-codex-dispatch`, `scripts/lib/spec_intent.py`, `bin/k3dm-slack-notify`, `bin/k3dm-dispatch-stall-watch`, `scripts/etc/projects.list` | read only (new files do not exist yet) |

## Questions

1. Are the claims about existing code, data and contracts accurate (file:line)?
2. Is this the smallest slice that meets the intent lines? What would you cut or add?
3. Acceptance: does each must_not have a test that can go red; does each evidence item prove what it claims and carry
   an operator-facing intent; any contract reader or writer missing?
4. Security and privacy: secrets, private data, least privilege, outward messages.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.

---

## The spec (rev 1, inlined)

## v1.48.0 plan 4 — operator "waiting on you" queue (first slice: one read-only list, and a Slack ping when CI goes red)

**Status:** DRAFT rev 1 — spec for review (Neon + Fable); intents not approved; not dispatched
**Approval:** operator, 2026-11-29 groom ("Accept, swap into v1.48.0"; Fable rank 1); spec requested 2026-12-02 ("Write spec for 3 am vs 4 am vs have them reviewed by neon and fable. Then send me intents")
**Source:** `docs/ideas.md:91` (2026-11-17 "needs you" view, merged into the 2026-11-29 waiting-on-you queue); `docs/roadmap.md` v1.48.0 plan 4
**Branch:** `k3d-manager-v1.48.0`
**Risk:** medium — new read-only tool over several sources; one outward message (Slack) on CI red
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-02

### Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator, at a terminal or away from it, who today learns what is waiting on them only when Claude says
   so in chat.
2. **Must never:** change anything (no edits to repos, specs, bugs, dispatches, PRs or the operator's tmux setup), print
   a secret, or show an empty list when a source could not be read.
3. **Done when:** one command lists everything waiting on the operator with what to do next, and a CI run going red on a
   release branch sends one Slack message, once.

### Why

What waits on the operator sits in five places: bug docs (`**Waiting on:** operator decision` / `live check`), specs
whose evidence intents are not yet approved, dispatches that exited but were not landed, open PRs awaiting merge, and a
red CI head on the release branch. On 2026-12-02 alone: the v0.0.9 promote, two intent approvals, two PR merges and 81
untriaged bugs were each surfaced only in chat.

### Change 1 — `scripts/lib/waiting_queue.py` (new) and `bin/k3dm-waiting` (new, thin wrapper)

A read-only collector. Each source is a function returning `items` or raising; the collector catches the error and
emits one `unknown` item for that source naming the error class (never the error text if it could hold a URL or token),
so the list is never silently empty.

| Source | How it is read | Item when |
|---|---|---|
| `bugs` | `docs/bugs/*.md`, `docs/*/bugs/*.md` header lines | `**Waiting on:** operator decision` or `live check` (first word after `**Waiting on:**`); also a count of `**Status:** OPEN — captured, not triaged` with the triage trigger (≥20 or oldest ≥7 days) |
| `intents` | `docs/plans/*.md` with Status `DRAFT` or `READY` whose `## Acceptance` has evidence items | `scripts/lib/spec_intent.check(path)` returns the gap `missing **Intent approved:** header` (reuse the function; do not re-parse) |
| `dispatches` | `$K3DM_DISPATCH_WORKTREE_ROOT/ledger.jsonl` (same root and event rules as `_dispatch_open`, `bin/k3dm-codex-dispatch`) | a non-review task with a `start`, an `exit` event, and no `land` / `abandon` |
| `prs` | `gh pr list --state open --json number,title,url,isDraft,headRefName` for each repo in `scripts/etc/projects.list` that names a GitHub repo | a non-draft PR whose head is a release branch (`k3d-manager-v*`, `v[0-9]*`) |
| `ci` | `gh api repos/<repo>/commits/<release-branch-head>/check-runs` for k3d-manager's current release branch | any check-run concluded `failure`, `timed_out` or `cancelled` on the head |

Output: grouped text, one line per item with **what to do** (e.g. `merge PR #11`, `approve intents in <spec>`,
`land or abandon <slug>`, `run live check for <bug>`); `--json` for machines; exit 0 always (a status tool, not a gate).
`--source <name>` limits to one source. No network except `gh` for `prs` and `ci`; with `--offline` those two report
`skipped`.

### Change 2 — `--notify-ci-red` (CI-red ping, the roadmap's first-slice hook)

`bin/k3dm-waiting --notify-ci-red` evaluates only the `ci` source. When the release-branch head has a failed check-run
and that `(sha, failed check names)` pair is not already recorded in
`${XDG_STATE_HOME:-$HOME/.local/state}/k3dm/waiting/ci-red.json`, it pipes one message to
`${K3DM_WAITING_NOTIFY_BIN:-bin/k3dm-slack-notify}` on stdin (as `bin/k3dm-dispatch-stall-watch:9` does) and records the
pair. Message: repo, branch, short sha, failed check names, run URL. No message when green, pending, or already sent.
The state file is the only file this tool writes.

Scheduling is **not** in this slice: the operator or Claude runs it (from a Claude Code hook or by hand); a LaunchAgent
is a fill-in below.

### Change 3 — tmux segment (opt-in, additive)

`bin/k3dm-waiting --tmux` prints one short line (`⚑ 5` or empty when nothing waits; `⚑ ?` when a source is unknown)
for an operator who chooses to add `#(bin/k3dm-waiting --tmux --offline)` to their own status line.
`docs/howto/operator-waiting-queue.md` shows the snippet. The tool never writes tmux configuration.

### Change 4 — `make waiting`, docs

`Makefile`: `waiting:` runs `bin/k3dm-waiting`. `docs/howto/operator-waiting-queue.md` (new): sources, what each item
asks, `--json`, `--notify-ci-red`, the tmux snippet.

### What NOT to do

- No writes anywhere except the CI-red state file; no edits to bug docs, specs, the ledger, PRs or tmux config.
- No secret in arguments, output or logs; the Slack webhook stays inside `bin/k3dm-slack-notify` (Keychain).
- Do not duplicate `spec_intent` parsing or `_dispatch_open` rules; reuse or mirror them with a test that pins parity.
- No Slack slash command (`/k3dm needs-me`) and no Hermes repair-proposal source in this slice (fill-in 3).
- No network in tests; `gh` and the notify binary are stubbed from real read-only captures (host, date in a comment).

### Files

| File | Change |
|---|---|
| `scripts/lib/waiting_queue.py` | new — collector and sources (Change 1, 2) |
| `bin/k3dm-waiting` | new — wrapper (Changes 1-3) |
| `scripts/tests/bin/test_waiting_queue.py` | new — pytest |
| `scripts/tests/fixtures/waiting/` | new — captured `gh` JSON, sample bug docs, specs, ledger |
| `Makefile` | `waiting` target |
| `docs/howto/operator-waiting-queue.md` | new |
| `scripts/etc/machine/not-installed.list` | only if the machine-setup audit requires classifying the new bin |

### Contract readers

- Reads `**Waiting on:**` and `**Status:**` header lines (writers: every `docs/bugs/` doc; `scripts/check-bug-status.py`
  enforces Status). Reads `spec_intent.check` (writer: `scripts/lib/spec_intent.py:226`). Reads the dispatch ledger
  (writer: `bin/k3dm-codex-dispatch`, events `start` / `exit` / `land` / `abandon`; reader today `_dispatch_open`
  `bin/k3dm-codex-dispatch:2014`). Calls `bin/k3dm-slack-notify` (stdin contract, `scripts/tests/bin/k3dm_slack_notify.bats:10`).
  Changes none of them.

### My fill-ins (operator: keep or cut)

1. **Notification channel is Slack** (the existing `k3dm-slack-notify`), not a phone push; Claude Code's push
   notification only reaches you while a session is open.
2. **The `prs` source lists release PRs only** (head `k3d-manager-v*` or `v*`), not Dependabot PRs.
3. **Deferred to a later slice:** Slack `/k3dm needs-me`, Hermes repair proposals, a LaunchAgent running
   `--notify-ci-red` every 10 minutes, and the dashboard view.
4. **The triage count is one line**, not 81 items.

### Acceptance

```yaml
must:
  - id: M1
    text: "bin/k3dm-waiting lists, grouped by source, each waiting item with a what-to-do line: bugs waiting on operator decision or live check, specs missing intent approval, exited-not-landed non-review dispatches, open non-draft release PRs, failed check-runs on the release head"
  - id: M2
    text: "a source that cannot be read yields one 'unknown' item naming the source, so the output is never empty because of a failure"
  - id: M3
    text: "--notify-ci-red sends exactly one message per (sha, failed checks) to the notify binary on stdin, and none when green, pending or already sent"
  - id: M4
    text: "--json emits the same items; --tmux prints one short line; --offline skips gh sources as 'skipped'"
must_not:
  - id: N1
    text: "the tool writes any file other than the CI-red state file"
    red_on_prefix: "invariant (tool is new); pinned by a test running every mode in a scratch HOME and repo copy and asserting no file changed except ci-red.json"
  - id: N2
    text: "a failing source makes the output empty or silently drops that source"
    red_on_prefix: "invariant (new); mutant swallowing the source exception without the unknown item fails the test"
  - id: N3
    text: "the same red CI head pings Slack twice"
    red_on_prefix: "invariant (new); mutant skipping the state-file check fails the two-runs test"
  - id: N4
    text: "a review-role dispatch, a landed one or an abandoned one is listed as waiting"
    red_on_prefix: "invariant (new); pinned by a ledger fixture with all four kinds and a parity test against `codex-dispatch open` on the same ledger"
  - id: N5
    text: "a secret or token-bearing string appears in output or in the notify message"
    red_on_prefix: "invariant (new); pinned by a test whose stubbed gh error text contains a fake token: output names only the error class"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    kind: offline
    command: "Claude on m4: pytest scripts/tests/bin/test_waiting_queue.py under the repo's pinned Python, plus mutants for N2, N3, N4; make lint-python"
    intent: "The tests fail if the list misses something waiting on you, hides a source it could not read, pings Slack twice for the same red CI, shows a finished dispatch as waiting, leaks a token, or changes any file."
  - id: E2
    proves: [M1, M2]
    kind: live
    command: "Claude on m4 after landing: bin/k3dm-waiting against the real repo and gh (read-only); every item checked by hand against its source"
    intent: "Run for real, the list shows what is actually waiting on you today, each with the right next step, and nothing that is not."
  - id: E3
    proves: [M3]
    kind: live
    command: "operator-approved one-off: K3DM_WAITING_NOTIFY_BIN pointing at the real k3dm-slack-notify against a known red head (or a deliberately failing check on a scratch branch); one Slack message arrives, a second run sends none"
    intent: "When CI goes red on the release branch, you get one Slack message saying which checks failed, and not a second one for the same failure."
interface:
  - "bin/k3dm-waiting [--json|--tmux] [--offline] [--source NAME] [--notify-ci-red]; make waiting"
```

### Worker environment

k3d-manager, branch from `k3d-manager-v1.48.0`. No network: stub `gh` and the notify binary via PATH or the env
overrides; scratch HOME and repo copy for N1.

### Worker definition of done

Changes 1-4 in the listed files; the new pytest green; `make lint-python` green. Last message: the diff summary, exact
commands and counts, anything you could not run.
