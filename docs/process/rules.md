# Process rules — full text

This file holds the full original text of the rules summarised in [`CLAUDE.md`](../../CLAUDE.md):
precedents, history, rationale and dated decisions, moved here verbatim on 2026-11-12 (v1.43.15
post-merge Step 7c) so `CLAUDE.md` can stay short. `CLAUDE.md` remains the authoritative list; when a
rule changes, update both. Blocks between `<!-- shared:... -->` markers in `CLAUDE.md` are shared
verbatim with `AGENTS.md` and `GEMINI.md` (checked by `bin/k3dm-check-agent-docs`), so they were not
moved and are not copied here.

## Claude Session Rules

<a id="memory-bank-update"></a>
### Memory-bank update

- **Memory-bank update is mandatory and immediate** — after every completed action (spec written, PR created, agent assigned, merge done, task status changed), update `memory-bank/activeContext.md` and `memory-bank/progress.md` before doing anything else. Do not wait for the user to ask.

<a id="pr-creation-gate"></a>
### PR merge gate

- For every release PR, including patch releases, Claude updates both agent pages and the release stamp, runs `make agent-page-preview`, sends the operator both pages and the hash, and records the operator's approval words with the hash in the PR description. After `/post-merge` tags the release, Claude runs `make agent-page-publish TAG=vX.Y.Z HASH=<approved>`. Rollback: `bin/k3dm-agent-page rollback --yes` on the operator's word.

- **PR merge gate** — open the release PR as a normal PR, never a draft (a draft blocks the Copilot review request), then do NOT merge until ALL of these pass: CI green, Copilot review comments addressed, Claude live smoke test (read-only kubectl on the hub), Claude scope check. **Copilot budget (operator, 2026-11-15):** Copilot reviews draw on a monthly premium-request allowance, which ran out on 2026-11-15 after 26 reviews on 22 PRs. Request Copilot only on k3d-manager release PRs, lib-foundation release PRs and shopping-cart-payment PRs. Request it once per PR, and again only after a substantial change, never after a fix-up push. Every other PR (dirused, P3 fixes, docs- or test-only) gets a blind Neon diff review instead, with Claude verifying each finding. After any Copilot request, confirm a `review_requested` event in the PR timeline; the API accepts requests it will never fulfil. **While the allowance is exhausted (operator, 2026-11-16; it resets monthly),** a gated PR gets a blind Neon review of every code change Copilot has not reviewed (diff from Copilot's last reviewed commit, docs and memory-bank excluded), verified by Claude; that review stands in for the Copilot gate. First used on PR #161: Copilot reviewed 34112fe3, Argon reviewed the 6-file delta after it. Was a PR *creation* gate until 2026-11-15; it contradicted Copilot, which only reviews an open PR (prompt-debt audit C1). The smoke test said Gemini until 2026-11-15, against the Acceptance rule that live evidence comes from the operator or Claude, never Gemini (audit C2; operator: "go ahead to run the release smoke test").

<a id="prove-external-behaviour"></a>
### Prove external behaviour before dispatch

- **Prove external behaviour before dispatch (operator, 2026-11-07).** If a fix depends on how something
  outside the repo behaves (a Grafana option or feature, kubectl, ArgoCD or Helm behaviour, a CLI's output
  format), the spec carries proof from the version actually deployed before it is dispatched: a read-only
  capture, the upstream source at the deployed tag, or a live probe, with host, date and version beside
  it. Offline tests share the spec's assumption and cannot catch a wrong one. Precedents: `sort: 8` on
  Grafana 11.4.0, which bundles a scenes version that ignores it; the invented `byRefId` matcher.

<a id="ideas-backlog-and-release-grooming"></a>
### Ideas backlog and release grooming

- **Ideas backlog and release grooming (operator, 2026-11-07; weekly 2026-11-08; grooming 2026-11-08).** A new
  feature idea goes in `docs/ideas.md` as one row, not a plan or a dispatch. Every Sunday afternoon and at each release
  cut, `/release-groom` checks the release order: must-do bugs, this week's dispatch queue within the WIP limit, the
  open and next release (5 plans each), the ordered backlog of written plans in `docs/roadmap.md`, and the idea rows.
  New work does not join a release by default: an idea or backlog plan enters the next release only by displacing a
  not-started plan, which goes back to the ordered backlog unnumbered. Only the open and next release carry version
  numbers; work further out is an ordered backlog with themes (v2.0.0, v3.0.0), numbered when groomed in. Rules in
  `docs/ideas.md`.

- **Small-idea lane (operator, 2026-12-05: "go ahead").** After the plans are ordered, each grooming may pull **up to
  2** idea rows into the **current** release, beside its plans: they take no plan slot and do not count toward the
  5-plan cap. A row qualifies only if it is **small** (a process tweak, a skill step or a small tool: about one
  dispatch, no full spec review; anything plan-sized still enters by displacing a not-started plan) and **tied to
  evidence** (a bug, an incident or a measured cost it fixes, cited in the row; "would be nice" does not qualify).
  The row leaves as `pulled (<release>, lane)`. Zero is a valid answer. Why: the backlog only drained by beating a
  full plan, so evidence-backed small fixes waited behind it indefinitely.
- **Expiry is enforced, not just written (operator, 2026-12-05).** The 4-week age limit in `docs/ideas.md` had never
  fired (2026-12-05: 70 `inbox` rows never decided, no row past `kept (2×)`). Each grooming increments every kept
  row's count, gives every `inbox` row a decision, and checks before committing that no `inbox` row older than the
  grooming remains and no `kept (4×)` row survives without a new reason written into the row.
- **Planning load (operator, 2026-12-13: "go with your suggestion").** Plan at most one heavy and one medium piece of
  work at a time, and keep only one project in design at a time. Any plan moved into a release names the plan it moves
  out, in the same edit. Why: on 2026-12-13 v1.51.0 held six plans and v1.52.0 seven, from "moved in" notes that
  displaced nothing.
- **15 or more bugs make a patch release (operator, 2026-12-23: "next time of after grooming, we have more than 15+ bugs
  then we should created a patch release. that way we won't get into the stituation to rename branch").** At the end of
  bug triage, Claude counts the bugs that the operator marked to fix (`patch` plus `carry`; `close` does not count).
  At 15 or more, they all go into the patch release `X.Y.N+1`, and that release comes before the next minor. Its branch
  `k3d-manager-vX.Y.N+1` is cut from `main`; the branch of the next minor is cut only after the patch release merges.
  Below 15, `patch` or `carry` stays a decision per bug. Why: on 2026-12-23 the bug batches were on the v1.52.0 branch,
  so the work moved to a new v1.51.1 branch and the m5 checkout kept the old branch name.
- **Roadmap plan membership (operator, 2026-12-16).** Each open release has one `**Plans vX.Y.Z (N of 5):**` line in `docs/roadmap.md`; that line is the membership source for the dashboard and drift check. Moving a plan means editing both Plans lines and using `git mv` so its filename prefix matches. Fix specs in open patch releases carry `**Fixes:** docs/bugs/<file>.md` in the header.
- **Review rounds are capped (operator, 2026-12-13: "approved").** After two failed reviews of one spec, stop. Claude lists
  what is still open, and the operator decides each item (fix now, accept, or a follow-up spec), or Claude splits the
  spec. After three worker stops on one dispatch, Claude rechecks the whole spec against the current code before the next
  resume. One spec-writing helper at a time unless the work is urgent.

**Blocked on (operator, 2026-11-12):** each grooming records, per open-release plan and queued bug batch, what it is blocked on (`nothing`, `intent`, `dependency`, `file overlap`, `operator input`, `review`) and batches every operator ask into one list, so asks are answered at grooming instead of mid-week. Steps in `/release-groom`.

<a id="enabling-work"></a>
### Enabling work rides with its parent

- **Enabling work rides with its parent; scope is decided when it appears (operator, 2026-11-28: "we should a rule for
  this, the dependeices should not block current release"; adopted with "Adopt + apply retroactively").** When in-flight
  work spawns new work (automating a manual step, a tool needed to produce a plan's evidence, a missing prerequisite),
  Claude classifies it in the same turn and tells the operator which kind it is:
  - **Enabling work:** needed to meet an existing plan's Acceptance or evidence. It is a child spec of that plan, takes
    no new slot and does not count toward the 5-plan cap. If the parent was carried into the open release, it rides
    with it into that release.
  - **New feature:** useful, but the parent's acceptance does not need it: an ideas row, groomed as usual.
- Enabling work is never parked until a groom: the operator decides at that moment whether it proceeds, and it is
  dispatched within the WIP limit.
- Enabling work never blocks the current release. If it cannot land in time, the parent's evidence stays owed (the manual
  path remains allowed) and the release proceeds.
- **Precedent (2026-11-27/28):** scripting the v1.45.0 plan 4 part B captures grew into the capture kit (a four-child
  spec), which Claude treated as a new feature and parked for the 2026-11-29 groom; it was briefly slotted as v1.47.0
  plan 2, displacing the Slack-agents slice, then reclassified as enabling work under this rule and the slice restored.

<a id="dispatch-wip-limit"></a>
### Dispatch WIP limit and P3 batching

- **Dispatch WIP limit and P3 batching (operator, 2026-11-07).** At most 3 dispatches open at once
  (running, or exited and not yet landed), and at most one open dispatch per file. A spec touching a file
  that an open dispatch edits waits, or is folded into the next dispatch for that file. P0 and P1 may exceed
  the limit. A review child (`start --parent P --role review`, which changes no files) does not count toward
  the limit (operator, 2026-11-08). A P3 is captured like any bug (`**Waiting on:** operator decision`, see capture-first); once triaged
  it is dispatched in a batch with other P3s on the same files when there is room. Precedent: four concurrent dispatches on `bin/k3dm-dispatch-metrics`
  on 2026-11-07.

`codex-dispatch start` enforces the one-open-dispatch-per-file rule for build dispatches by comparing `## Files`
declarations for open build tasks in the same project or repository pool. P0/P1 work may proceed with
`--allow-overlap '<reason>'` (1–200 printable characters); the reason and affected dispatches are recorded in the
start ledger event. Review and verify children are exempt.

<a id="verify-before-trust"></a>
### Verify before trust

- **Verify before trust** — never trust a commit SHA, BATS result, or "done" report from any agent without independently verifying via `gh api`, `gh run view`, or `git log`.

<a id="versioning-and-release-scope"></a>
### Versioning and release scope

Full text. `CLAUDE.md`, `AGENTS.md` and `GEMINI.md` carry a short summary in the shared `plan-cap` block.

- **Versioning and release scope (operator, 2026-11-07; supersedes the 2026-10-10 split-early-into-a-patch rule)** — `X.0.0` is a breaking change. `X.Y.0` is a feature release, a sprint story of at most 5 plan docs in `docs/plans/`. A 6th plan, or a release growing too big or too fast, splits into the next minor `X.(Y+1).0`, never into a patch. `X.Y.N` (N ≥ 1) is **bug-fix only**: specs from `docs/bugs/`, no `docs/plans/`, branch `k3d-manager-vX.Y.N` cut from `main` after the previous release merges. **Bugs before features (operator, 2026-11-07).** A P0 is fixed at once, whatever the release: a hotfix `X.Y.N` from `main` if the open release is not about to merge. A P1 blocks the open release's PR. **Capture first, triage later (operator, 2026-11-11; supersedes the 2026-11-08 P2 rules, effective now incl. v1.43.15).** A bug found live or anywhere else is captured as a short `docs/bugs/` doc (symptom, evidence, Priority, `**Introduced by:**`, `**Waiting on:** operator decision`): no fix spec, Acceptance block or dispatch yet. **Second-agent classification (operator, 2026-11-11):** Claude's Priority is a proposal; Gemini 4 Neon (`gemini-4-neon-medium`, cross-vendor; Argon until 2026-12-01) reads only the bug doc, not Claude's reasoning, and gives a Priority with one line of reason, recorded as `**Classified:** <P> by <agent>, YYYY-MM-DD`. **Priority is judged at capture (operator, 2026-11-15):** how bad the bug was when found, not its state now; the Status line says whether it is fixed, so a landed or closed bug keeps its Priority, and the classifier prompt says so. When they differ the higher Priority stands until the operator decides; Fable breaks a P1/P2 tie when asked. **Classification timing (operator, 2026-12-05, skill audit `docs/reviews/2026-12-05-skill-audit.md`):** a bug proposed P0 or P1 is classified at capture, so a disagreement upward still acts at once; a bug proposed P2 or P3 is classified at triage, all unclassified docs in one Neon run before priorities are set. Only P0 and P1 are fixed without triage. P2 and P3 wait for triage and never block a release PR by themselves. **Triage trigger (operator, 2026-11-11; from v1.44.0, after v1.43.15's post-merge grooming clears the backlog):** triage runs when 20 bugs have been captured since the last triage, or when the oldest of them is 7 days old, whichever comes first, and at each Sunday-afternoon `/release-groom` (grooming is Sunday afternoons only, operator 2026-12-14). Claude checks at session start and says "triage due"; it brings a one-line recommendation per bug. Related bugs from one live session are captured as one doc. The rules here are expected to be tuned as data comes in. If Claude judges a P2 costly to leave (e.g. it bypasses a safety gate), Claude says why and the operator decides. The full spec rigor (Acceptance, Contract readers, independent verifier, cross-vendor review) applies once a bug is chosen for a fix. Measured in docs/process-metrics.md. Patches are optional: after `/post-merge`, `/release-groom` triages every open bug as `patch` (cut `X.Y.N+1`), `carry` (into `X.(Y+1).0`) or `close`, and the operator decides. **Map to the target release (operator, 2026-11-16):** the decision is written on the bug doc as the release it moves to, not the release open at capture: `**Triage:** patch → vX.Y.N+1` (or `carry → vX.(Y+1).0`) plus a matching `**Branch:** k3d-manager-v…` line replacing any older one, so the Bugs dashboard shows each bug under the release that fixes it. A P2 goes to the patch if its workaround costs something now, otherwise it carries; a carried P2 lands in that release and is not carried twice without the operator saying so. P3s are batched into a release or a patch, at most 10 per release; a P3 passed over at two groomings is closed as won't-fix unless the operator gives a reason to keep it, the doc stays, and a recurrence reopens it. When bug work crowds a release, the lowest-priority plan not yet started moves to the next minor: plans move out, bugs stay. Bug specs never count toward the 5-plan cap. Claude decides splits, records them in `docs/roadmap.md`, and tells the operator. The queue after v1.43.15 was renumbered to this scheme on 2026-11-07 (old → new table in `docs/roadmap.md`).

<a id="no-network-path-out-of-a-cloud-session"></a>
### No network path out of a cloud session

- **No network path out of a cloud session** — if you are running in a Claude cloud
  environment with only the GitHub connection, you cannot reach the k3dm webhook, the cluster,
  or any host. Do not search for a token, do not attempt a tunnel, and do not ask the operator to
  place a credential in your environment — that is refused by policy. To read cluster state, file
  a request on the `cloud-requests` branch: see **`docs/howto/cloud-session-requests.md`**. The
  read-only actions listed in that how-to's table are available; everything else must be run
  by the operator.

<a id="hub-reads-deploy-hub"></a>
### The hub reads deploy/hub; promote to reach it

- **The hub reads `deploy/hub`; promote to reach it (operator, 2026-11-07; supersedes the 2026-07-24 release-branch tracking).**
  A release or feature branch does not reach the running hub until the operator runs `make hub-deploy REF=<commit-ish>`
  from the operator's tmux (Keychain). The command requires typed confirmation, tags the promotion, reapplies
  ApplicationSets only when changed, runs `appsets-check` and `platform-ops`, checks the exporter rollout, and
  reinstalls changed installed launchd agents with a wired installer. Before asking for a live check, confirm with
  `make hub-promote-status` that the commit is promoted, and ask for a promote if not. A new ApplicationSet must carry
  `k3dm.k3d.io/rollout-stage`. The manual fallback is `make hub-promote REF=<commit-ish>`, `make appsets-reapply`
  when ApplicationSets changed, `make appsets-check`, and `make platform-ops`; see `docs/howto/hub-promote.md`.
  `make appsets-reapply` pins both stages to `deploy/hub`; `APPSETS_STAGE=hub` stops after the hub stage to soak.
  `make platform-ops` applies the promoted tree and fails closed when `deploy/hub` is missing; the howto describes the
  first-promote bootstrap. Rollback: `make hub-rollback`.

Hub promote enforcement for `make hub-deploy REF=<commit-ish>` (moved from `CLAUDE.md` 2026-11-14; the rule is operator 2026-11-07, superseding 2026-07-24): green check runs and typed confirmation are enforced by `bin/k3dm-hub-promote` (`check_runs`, `show_and_confirm`); `k3dm.k3d.io/rollout-stage` on every ApplicationSet by `scripts/tests/plugins/argocd_appset_rollout_stage.bats`.

Promote can also use an approval from the root promote authority (`bin/k3dm-promote-client`): a Worker-signed envelope is checked there for signature, nonce, approver, TOTP code and check value, and evaluation and push run there; user-side scripts only ask. Until the GitHub ruleset in `docs/howto/promote-authority.md` is enabled after Part 2e, this authority is a gate on the honest path, not a barrier.

## Environment Constraints

<a id="environment-constraints"></a>
### Context management

- **Context Management:** Sessions ran in a 200K context window until 2026-11-21, with auto-compaction at about 167K. From 2026-11-21 the window is 1M and `autoCompactWindow` is 400000 as a trial (see `docs/metrics/context-window-experiment.md`); auto-compaction was observed at about 368K on 2026-11-29 (`preTokens` 368544 and 368292, session `d38be8b6`), so the 400K setting applies. The 2026-10-22 trial of `autoCompactWindow: 400000` never applied, because the setting cannot exceed the window; it was set back to 200000 on 2026-11-01. Run a manual `/compact` at a natural break (between tasks, never mid-step) before that point, so it never lands mid-step. The threshold is under measurement: `docs/plans/v1.43.6-claude-context-compaction-metrics.md`.

### One heavy test run at a time on m4
Hand-run whole-suite `bats`, `cargo test`, `pytest` and mutant loops go through `bin/k3dm-test-lock --`.
A push or land that may wait 30 minutes runs in the background.
`K3DM_TEST_LOCK=0` turns the lock off for one gate or land run (operator decision each time).

## Docs Conventions

<a id="bug-priority-and-escape-origin"></a>
### Bug priority and escape origin

Full text (moved from the shared block 2026-11-14; `CLAUDE.md`, `AGENTS.md` and `GEMINI.md` carry a summary):

Bug priority is urgency, separate from Severity: P0 outage/data loss/security now; P1 broken
without a workaround; P2 degraded with a workaround; P3 cosmetic, hygiene or test-only. Every
new `docs/bugs/` file must carry `**Priority:** P0`, `P1`, `P2`, or `P3` directly under Status.
**Escape origin (operator, 2026-11-07).** Every bug filed from 2026-11-07 also carries
`**Introduced by:** <commit or release | pre-existing | unknown>` and `**Should have been caught by:**`
one of `spec`, `offline test`, `review`, `deploy step`, `live check` or `none`: the first safety net that
should have stopped it. Write `unknown` rather than guess. Each retro counts them by release and by net.
**Review escape trial (operator, 2026-11-15).** Every bug filed from 2026-11-15 also carries
`**Introducing change reviewed:** yes (Neon|Argon|Fable|both) | no | unknown`: whether the change that introduced
the bug had an agent review before it landed (check `docs/process-metrics.md` and
`docs/reviews/reviewer-trial-fable-vs-argon.md` before writing `unknown`). Each release-cut retro compares the
escape rate of reviewed and unreviewed changes; the verdict on whether agent review improves release quality is
taken at the v1.46.0 cut, after two releases of data.
`bin/k3dm-bug-review-fill` proposes the value from git and the dispatch ledger; Claude confirms before writing.

**Review tiering (operator, 2026-11-15).** Spec review of a medium- or high-risk change (Makefile, hub,
dispatch tooling, a shared contract) goes to Fable and Astra (codex `gpt-6.2-astra`) in parallel, each blind to the
other; Claude verifies every finding against the code, drops refuted ones and sends one merged list. (Argon and Fable
until 2026-11-18; switched by the operator after Pair 6: "Fable is still the best of among three but Astra is also worth
a try for second eye. Google's Gemini 4 is the weakest one", then "default-reviewer go as you suggested".) A low-risk spec (docs,
a value pin, a single-file fix) goes to Neon only. Diff review after the verifier passes goes to Neon; Fable
only for a high-risk land call. Carbon (`gemini-4-carbon-medium`) is an optional extra blind reviewer for medium/high risk (operator, 2026-12-01). On a spec Claude wrote, Claude rejects a reviewer finding only when the code
shows it is wrong. Each dual review is logged as a trial pair in `docs/reviews/reviewer-trial-fable-vs-argon.md`.

<a id="review-balance"></a>
### Review balance

Operator, 2026-12-28: "my goal is to have cross checking to help us in a better spot. there need a some balance for this; otherwise, we can't
do anything"; then "yes" to the rule below. Where it differs from the reviewer lines above, this one holds.

| Kind of work | Reviewers |
|---|---|
| Small change under the standing approval | none; the tests are enough |
| Normal change | one (public repository: Neon; private repository: Astra 6.3) |
| Security, money, logins, live systems | two from different companies: Astra 6.3 and Fable, each blind to the other |

- At most two review rounds for each plan, then it is built; small open points are repaired during the build. Only a serious problem (a
  confirmed blocker) stops it.
- A reviewer without quota or budget does not stop the work: the other one goes first.
- Private content never goes to Neon, and no reviewer ever gets a password, key or token.

<a id="waiting-on-line"></a>
### Waiting on line

**Waiting on line (operator, 2026-11-06).** An open `docs/bugs/` doc says what it needs next, in its
header, with `**Waiting on:** <word>` or `**Waiting on:** <word> — since YYYY-MM-DD`. The word is one of
`dispatch`, `fix running`, `live check`, `scheduled run`, `investigation`, `operator decision`. The Bugs
table shows it; a doc without the line reads `not stated`, and any other word reads `invalid`. Update it
whenever the bug moves, and only write what you can support: leave it out rather than guess.

At session start, the urgent-bug check lists open P0/P1 bugs with age from the date in the filename,
their waiting-on label, and any running build. If a P0 has no running build, Claude raises it with the
operator before any other work (operator, 2026-12-19). Age counts from the filename date, not the
`since` date or the last edit. Hermes posts a daily Slack reminder after 09:00 for open P0 bugs aged
at least one day and open P1 bugs aged at least three days; failed reads are reported.

<a id="status-first-word"></a>
### Status first word

**Status first word (operator, 2026-11-06).** The Bugs table reads only the first word of a bug's Status. A landed fix starts `LANDED`, `VERIFIED` once independently verified, and `LIVE-VERIFIED` once live evidence is recorded; anything still open starts `OPEN`. The pre-commit hook refuses an `OPEN` Status that says the fix landed. Land writes a plan's Status as `LANDED`; pre-commit refuses a `DRAFT` plan with approved intent.

<a id="acceptance-block"></a>
### Acceptance block

**Acceptance block (operator, 2026-10-17).** Every new `docs/bugs/` or `docs/plans/` spec that gets
dispatched carries an `## Acceptance` section: a YAML block with `must`, `must_not` and `evidence`
(IDs like M1/N1/E1; each evidence item names what it `proves`, and whether it is `offline` or `live`),
plus an `interface` list of the entry points a black-box test needs. Rules: every `must_not` has a
test shown red against the pre-fix code; an independent verifier (a separately tasked agent) writes
its own tests from the Acceptance section only, never the fix spec or the diff, and both test sets
must pass; live evidence is run by the operator or Claude, never Gemini. Example:
`docs/bugs/2026-10-13-e2e-sandbox-does-not-provision-missing-acg-cluster.md`.
The whole ladder (spec, worker, gate rerun, pre-fix red, verifier, blind review, land, live) is explained in
[`verification-and-review.md`](verification-and-review.md).

<a id="intent-approval"></a>
### Intent approval

Kept verbatim in `CLAUDE.md` (shared `intent-approval` block).

<a id="standing-approval"></a>
### Standing approval for small changes

Operator, 2026-12-22: "I think we can auto approvel small changes to remove my burdon?", then "yes" to "Do you approve this standing approval for
small changes as a rule in the k3d-manager instructions?"

A change is **small** only when all five points hold:

1. It is code, tests or documents in a branch, and one commit can undo it.
2. It touches no live system: not the hub, Hostinger, the KGI computer or the operator's Macs.
3. It contains no new choice about access, secrets, money or data loss.
4. It repairs a recorded bug, or it is a part of an approved plan.
5. Every file in the spec's Files table is on `scripts/etc/agents/standing-approval.list`; paths in the fixed security and gate core are never eligible.

For a small change Claude approves the intents, starts the worker, verifies and lands it without a card. The spec says
`**Intent approved:** standing approval, YYYY-MM-DD`, and `**Intent approval words:**` names points 1 to 4 in one line (the tool checks point 5 itself). It never says "operator".
Everything else stays: spec, Acceptance, red on pre-fix, verification, review, WIP limit.
Every dispatch card shows its `checks-…` code. A yes without the code in the question is asked again. After the yes, do not write the code again before the start: a new mention counts as a new question.

Claude still asks before:

- a promote, a merge, a release or a change on a live system; a live evidence item keeps its own approval
- a deletion of data or apps
- a new row in the approved programs list of security-checks
- a change to security or secrets
- a payment, or a message to a different person
- a new plan, or a large change to an approved plan

Only Claude, as the coordinator, uses this rule. A worker or reviewer agent never approves its own work with it. In doubt, ask.
Claude puts open questions together in one card when possible. One short report each day lists each change made under this rule
(`grep -rl "Intent approved:\*\* standing approval" docs`). The operator ends the rule at any time with "stop".

<a id="policy-questions"></a>
### Policy questions before the spec is finished

- **Ask policy first (operator, 2026-12-12).** When a spec contains a policy choice (who may run a command, from which
  surface, what is throwaway versus durable, what loss is acceptable, which actions need an approval click), Claude asks
  the operator before finishing the spec: one short question per choice, the code facts first (file:line, what the
  command actually does), then a recommendation. The operator's answer is recorded verbatim on the spec. A writer or
  reviewer agent that meets an unanswered policy choice lists it under open questions and does not guess. Specs whose
  policy is already settled (regexes, test fixes, docs) keep the usual intent-only approval.
- Precedent: the Slack admin-command P1 fix (`docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`).
  Seven questions answered with code facts (what `kill` can stop, what Hostinger `cluster-up` and `cluster-refresh` do, ACG
  is throwaway, the Cloudflare Free plan) shrank the design from an Approve card on every destructive command to three
  command classes. Operator: "this time, we have more interactive than bline approval" and "that's a good pattern we
  should execurise".
- **Facts on a card show their check (operator, 2026-12-20: "yes").** Every fact on an approval or choice card shows
  where it was checked (file:line, or the command and its date) or says "not checked". A fact copied from a handoff,
  a memory or another agent is "not checked" until its source is read again. An approval settles the choice, never
  the fact. If a fact proves wrong later, correct every doc that repeats it and ask again when the choice depended on
  it. Precedent: Claude's card named three GitHub bulk readers; `bin/k3dm-dispatch-metrics` makes no GitHub call, and
  the claim had already reached the roadmap and the handoff.

<a id="contract-readers"></a>
### Contract readers and writers

**Contract readers (operator, 2026-11-08).** A spec that changes a shared contract (a git ref, a Keychain item, a
Slack app or webhook, a port, an env var, a file path another component reads) lists every reader under
`## Contract readers`, found by grep, with file:line, and says for each whether it changes or why it doesn't. A reader
found after dispatch is a spec defect. Precedent: the hub deploy-ref change moved the expected ref to `deploy/hub`
without listing `sensors.py:114`, so Hermes paged on it and offered a harmful repair.
**Writers too (operator, 2026-11-10).** The same list names every component that writes to the contract (commits to
the ref, sets the key, posts to the webhook), marked `writer`, with what happens to its writes after the change.
Precedent: the same deploy-ref change missed the CVE promoter (`app-cve-scan.sh:514-591`), which commits pins to the
branch its app tracks; `make hub-promote` would have discarded them
(`docs/bugs/2026-11-10-hub-promote-discards-cve-promoter-commits.md`).
**When it runs, and as whom (operator, 2026-12-31).** For each written thing that can be executed (a git hook, a script,
a tool or cache that Git ignores, a build file, a scheduled job), the list also says when it runs and with whose
rights. The writer alone does not show the risk: a write inside a sandbox looks harmless until the file runs outside
it, later, with the operator's rights. Precedent: an ignored tool in a worker's clone, run by the verifier's tests. The
idea came from a reader's comment on an article.
**It also starts without a shared contract (operator, 2026-12-31, on advice of the security lead).** A spec that adds or
changes anything executable that runs outside the context that wrote it (a git hook, a tool or cache that Git ignores, a
build or CI file, a scheduled job) carries this list, also if no listed contract changes.
**Higher rights need more than a list.** When the thing is written in one context and runs in another with higher rights
(sandbox to host, worker to verifier, CI to operator), the spec has a `must_not` that this cannot be abused, or names the
mechanism that removes it or checks its digest before it runs (`clone-tools` is this mechanism for a worker's clone). For
everything else the list is enough.

<a id="test-controls"></a>
### Test controls

**Test controls (operator, 2026-10-30; from "Four ways a test can lie").** Three more rules for
dispatched tests:
- **Paired positive control.** A test that asserts "X has no effect" (nothing loaded, nothing
  written, no call made) is paired with a test showing the effect does happen when X is enabled.
  Without the pair, a stub that never makes the call passes the negative test vacuously.
- **Stubs are captured, not imagined.** A stub that imitates an external tool's output (`pmset`,
  `docker`, `kubectl`, `launchctl`, `security`) takes that output from a real read-only capture,
  with the host and date in a comment beside it. Mutation tests cannot catch a wrong contract,
  because the code and the test share it: v1.43.12 `hub-new` passed every test against a
  `disablesleep` pmset line, a `kine` pod and an `identity` app that the real hub does not have.
- **Verify the target before the result.** A fixture first asserts what it is pointed at: a fake
  repo root rather than the real tree, a stub endpoint rather than the live hub, a scratch HOME
  rather than `~/Library/LaunchAgents`. Code under test resolves paths from its own root, never
  from the caller's current directory.

**Flaky tests (operator, 2026-12-13: "approved"):** no sleeps, skips or retries to hide a flake. Find the cause, or
delete the test and write down why. A bounded wait that checks something did not happen is not a sleep for stability.

**New blocking checks start as warnings (operator, 2026-12-13: "approved"):** a new pre-commit hook or a new refusal in
`codex-dispatch` ships warn-only, is replayed over recent history (about 200 commits, or the dispatch ledger) to count
false blocks, and blocks only after a clean replay. Security checks are excepted: they may block from the start.


<a id="bug-and-issue-folders"></a>
### docs/bugs and docs/issues

- **`docs/bugs/`** — unplanned bug fix specs filed by agents or Claude during a session.
- **`docs/issues/`** — Copilot PR findings and post-incident notes.

<a id="dedup-before-filing"></a>
### Dedup before filing — two passes

- **Dedup before filing — two passes.** The exact-slug glob only matches a slug someone already
  guessed correctly; this repo has refiled the same ESO defect under a name the glob could not
  match. Run both:
  - **Pass 1 — exact slug (authoritative).** Shell: `ls docs/bugs/*-<slug>.md 2>/dev/null` or
    `ls docs/issues/*-<slug>.md 2>/dev/null`; Python:
    `list(Path("docs/bugs").glob(f"*-{slug}.md"))`. If any match exists, use the existing path —
    do NOT create a second file.
  - **Pass 2 — similarity (advisory).** `make find-similar-docs Q="<the symptom in prose>"`. A high
    score means **read that file before filing**, not *do not file*: a recurrence is worth
    recording, and often belongs as a `Recurrence` section appended to the existing doc rather than
    as a new file. The command always exits 0 — a store that is down or an unset credential must
    never block filing. The v1.40.0 live eval found a modest recall gain on bugs only and more
    intrusion than a TF-IDF control, so scores stay advisory — never a filing gate.
    See `docs/howto/find-prior-art.md`.
  - **Record the result (operator, 2026-11-08).** Every new `docs/bugs/` doc carries
    `**Prior art:** <path> (<score>) — <what was done>` in its header: `read, different root cause`,
    `appended Recurrence` (then no new file), or `none above threshold`. Write `not run` rather than
    skip the line. Started 2026-11-08 to measure whether Pass 2 changes decisions; review at the first
    grooming after 2026-12-08 (keep, retune or drop the pass).

## Security Rules

<a id="security-rules"></a>

### Security first — a standing track

<a id="security-first"></a>
Operator, 2026-12-07: "this is an on going practice not limit to the release milestone. we treat security as highest pri".

- **Priority.** Security outranks features and process work. A security fix or hardening step is scheduled like a
  P0/P1 bug: it takes no plan slot in a release, needs no `/release-groom` to start, may exceed the dispatch WIP limit
  (one dispatch per file still applies), and lands on whatever release branch is open.
- **No parking.** A security finding (review, scan, incident, article-driven review) is captured as a bug doc at P2 or
  higher; it is never left as a P3 for later triage. A proposed P0/P1 is classified at capture as usual.
- **The track.** `docs/security/zero-trust.md` is the living plan and status table (identity, network, segmentation,
  certificates, policy as code, detection). Each step becomes an ordinary spec when it starts.
- **Same rigour.** Security work still needs a spec, Acceptance (must_not red on pre-fix), evidence intents approved by
  the operator, a blind review (Neon high for security controls), and operator approval for any live or outward-facing
  change. "Highest priority" never means skipping a gate.
- **Secrets.** Inventories and posture metrics record presence, owner, scope, age and expiry only; never a value.
New commits and annotated tags must use the email allowlist in `scripts/etc/commit-email-allowlist`; `.githooks` checks local commits and pushes, and CI checks pull requests and pushes.
Full text (moved from the shared block 2026-11-14; the agent files carry a summary):


**Shell Injection (OWASP A03)**
- Always double-quote variable expansions: `"$var"`, never bare `$var` in command arguments.
- Never pass external or user-supplied input to `eval`.
- Use `--` to separate options from arguments in CLI calls where arguments may contain hyphens.
- Variables expanded via `envsubst` in `*.yaml.tmpl` must not contain shell metacharacters — validate before substitution.

**Least Privilege (OWASP A01)**
- New Vault policies must grant only the minimum required paths (`read` unless `write` is explicitly needed).
- New Kubernetes ServiceAccounts must not use `cluster-admin`. Use namespace-scoped Role + RoleBinding.
- New ClusterRoles must be justified — prefer namespace-scoped resources.
- GitHub Actions workflows must use `permissions: contents: read` unless elevated access is explicitly required.

**Cryptographic Failures (OWASP A02)**
- `AD_TLS_CONFIG=TRUST_ALL_CERTIFICATES` and `insecureSkipVerify: true` are dev-only. Never introduce in production config paths.
- Vault PKI leaf cert TTL must stay short (≤720h). Do not increase `VAULT_PKI_ROLE_TTL` without justification.
- Never add `--insecure` or `-k` to scripts that may run against production endpoints.

**Secret Hygiene (OWASP A02)**
- Vault tokens must never appear in script arguments visible in shell history or CI logs. Use env vars or stdin.
- New sensitive CLI flags must be registered in `_args_have_sensitive_flag` in lib-foundation's `scripts/lib/system.sh` (change it upstream, then subtree-pull; `scripts/lib/system.sh` here only loads it).
- Test credentials (`alice/password`, etc.) are dev-only — never reference in production config paths.
- No secrets in `kubectl exec` command strings that appear in logs.

**Security Misconfiguration (OWASP A05)**
- Every new deployed service must use its own namespace — never `default`.
- New Helm chart installations must pin chart versions explicitly — no floating `latest`.

**Supply Chain Integrity (OWASP A08)**
- GitHub Actions steps must pin to a full commit with the version in a comment — never `@main` or `@latest`.
- New container image references in `*.yaml.tmpl` must use a pinned tag, not `latest`.
- **Pins get reviewed, not only set (operator, 2026-11-07).** A pinned chart or image never moves by itself: the
  observability stack sat at kube-prometheus-stack `67.9.0` (Grafana 11.4.0) for nearly two years. Severity sets the
  response. A critical or high CVE in a pinned image calls for a patch release. An upstream bug that hurts us and has a
  cheap workaround gets the workaround, with `**Fixed upstream in:** <component> <version>` in its bug doc. An upstream
  bug with no workaround, or several fixed-upstream bugs piling up, calls for an upgrade release. Absent any of those,
  review the pinned stack versions once a quarter and plan an upgrade when one is more than about two minor versions
  behind. The first `/release-groom` of each calendar quarter (January, April, July, October) lists every pinned chart
  and image with its upstream latest version and flags any more than about two minor versions behind; the first one is
  due at the first groom of January 2027.

**Existing protections — do not remove or weaken:**
- `_run_command` handles sudo probing and escalation safely.
- `_args_have_sensitive_flag` disables trace for commands with `--password`, `--token`, `--username`.
- ESO syncs credentials from Vault without exposing them in git.
