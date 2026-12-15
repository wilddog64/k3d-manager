# Verification and review: how a change earns "done"

An AI worker's "done" is a claim, not evidence. In this repo a change moves through separate stages, each run by a
different party that cannot see the conclusions of the stage before it. This page explains the ladder end to end. The
binding rule text is in [`rules.md`](rules.md) (Acceptance block, test controls, verify before trust). The ledger
commands are in [`../howto/codex-dispatch.md`](../howto/codex-dispatch.md).
Which of these steps need the operator, and which do not, is in [`operator-attention.md`](operator-attention.md).

## The ladder

| # | Stage | Who | Sees | Produces | Catches |
|---|---|---|---|---|---|
| 1 | Spec with `## Acceptance` | Claude writes; operator approves intent | the bug, the code | `must` / `must_not` / `evidence` / `interface`, mutants | vague "fixed" criteria |
| 2 | Spec review | Neon (low risk); Fable **and** Astra blind (medium/high risk; Carbon optional extra; Argon + Fable until 2026-11-18) | spec + code, not each other | findings with file:line | contradictions, missing contract readers |
| 3 | Implementation | dispatched worker (Codex, Sol, agy) in a worktree | spec + code | uncommitted diff + full gate output | — (stops on a spec contradiction) |
| 4 | Gate rerun | Claude, outside the worker sandbox | the diff | `make test`, `make test-pytest`, targeted suites | sandbox-only reds and sandbox-only greens |
| 5 | Pre-fix red | Claude | new tests + old code | which tests fail before the fix | tests that cannot fail |
| 6 | Independent verifier | a separate agent | **Acceptance block only** — never the diff or the worker's report | its own tests, mutant results, every error | a fix that passes its own tests but not the contract |
| 7 | Diff review / land call | Neon by default; Fable too for hub, security or shared-contract changes | diff + spec, blind to each other and to Claude | verdict + findings with file:line | design and safety defects tests do not cover |
| 8 | Land | Claude (coordinator) | all of the above | commit with `Coordinator:` trailer; `verify` ledger event | — |
| 9 | Live evidence | operator or Claude, **never Gemini** | the deployed system | `**Live evidence:**` line; Status `LIVE-VERIFIED` | anything only a real system shows |

## Why each separation exists

- **The worker never commits and never verifies.** A worker that verifies its own work has once "fixed" instead of
  verified, passed a test that could not fail, and written a memory-bank entry for work it never did. Workers hand back
  a diff and gate output; Claude checks both (`git log`, `gh run view`, rerun) before trusting either.
- **Gates rerun outside the sandbox.** The worker's sandbox lacks parts of the real environment. On 2026-11-15 a worker
  reported 83 bats and 25 pytest failures. Claude reran the same diff on the M4: both suites green. The reverse also
  happens: sandboxed runs have reported greens that a real run turned red.
- **`must_not` items must be red on pre-fix code.** A new test that passes before the fix proves nothing. Paired with
  mutants (deliberate one-line breakages named in the spec), this measures whether the tests can fail for the right reason.
- **The verifier reads only the Acceptance block.** If it saw the diff or the worker's tests it would inherit their blind
  spots. It writes its own probes in scratch repos, applies the spec's mutants itself, and reports every error it hit.
- **Reviewers are blind to each other and to Claude.** A reviewer handed a conclusion tends to confirm it. Each finding
  needs a file:line or a command, and Claude verifies every finding against the code before acting; a finding is
  rejected only when the code proves it wrong.
  - **What a review brief may carry (2026-11-30, from AWS AI-DLC's reviewer protocol):** the artifacts (spec, code
    paths, captures) and the questions. Never another reviewer's verdict or findings, the worker's reasoning or notes,
    or Claude's conclusion — not in the brief's Status line either. Each reviewer starts in a fresh context.
  - **The spec holds no review results until every blind review of that revision is in.** Record Review lines and
    `## Review` sections after the last reviewer returns. Exception, re-review only: a reviewer checking a revision
    against its own earlier findings may get that list as "mark each Fixed / Still applies"; a reviewer's first
    pass on a spec never sees anyone's findings.
  - Slip that prompted this: the ACG login rev 2 Neon brief named Fable's NEEDS FIXES and the spec already carried
    Fable's `## Review` section (2026-11-30); that Neon review is recorded as not fully blind.
- **Live evidence is never Gemini's.** It is recorded by the operator or by Claude, on the real system, with host, date,
  commit and scenario.

## Spec review loop: from draft to dispatch

The steps a spec goes through before a worker may build it (operator, 2026-12-15: "next review just go to fable/neo and
send intents back to me. this does not need to ask approval").

1. **Write.** Claude, or a writer agent briefed by Claude, writes the spec in `docs/plans/` or `docs/bugs/`. A policy
   choice found while writing is not guessed: it goes under `## Open questions for the operator` with code facts
   (file:line) and a recommendation ([policy questions](rules.md#policy-questions)). Outside behaviour the fix relies
   on is captured read-only first ([prove external behaviour](rules.md#prove-external-behaviour)); a capture that needs
   a live system or a credential is run by the operator, or by Claude with the operator's go.
2. **Review, unasked.** Claude starts the blind reviews without asking. A brief `docs/plans/review-<date>-<topic>.md`
   (status, reviewers, approval words, the questions, files, rules, output format) goes to:
   - Neon: `bin/k3dm-codex-dispatch start --spec <brief> --slug review-<topic>-neon --agent agy --model
     gemini-4-neon-medium`, then `link --role review --parent <future build slug>` at once, so the row can be closed and
     never blocks a later dispatch on the same files;
   - Fable: an agent with `model: fable`, told not to read other reviews, `memory-bank/` or `docs/assets/`.

   **When Claude's weekly quota is at 70% or more, reviews are Neon only** until the reset, unless the operator asks
   for Fable (operator, 2026-12-15: "we probably need to reduce fable review for a bit").
3. **Keep the reviews.** Each finished review is saved word for word as
   `docs/assets/<date>-<topic>-<reviewer>-review.md`, and the Neon row is closed (`close --yes`).
4. **Fold.** Every finding is either fixed or rejected with a one-line reason, in a `## Reviews (<date>)` section of the
   spec. Claude checks the reviewers' file:line claims before folding; an operator answer already recorded is kept
   verbatim. A large fold may go to a writer agent with the spec, both review files and the operator's answers.
5. **Ask.** Claude brings the operator the open questions and then the intents. Questions are asked one at a time when
   the operator asks for that, each with code facts first and a recommendation; answers are recorded verbatim in the
   spec (`ANSWERED ... (operator, <date>: "<words>")`). A dramatic change after intents were approved sends the intents
   back again.
6. **Re-review if the design moved.** An answer that changes the design (a new evidence source, a new component) gets
   one more Neon pass before dispatch; a fold that only fixes findings does not.
7. **Dispatch** once `**Intent approved:**` carries the operator's date (`scripts/lib/spec_intent.py` refuses otherwise).

While a hub promote is pending, spec edits are committed but not pushed: every push restarts CI on the branch tip the
operator is about to promote ([freeze before promote](rules.md#hub-reads-deploy-hub)).

## Model tiering

| Role | Default | Escalate to |
|---|---|---|
| Implementation | Codex / Sol via `make codex-dispatch` | — |
| Spec and diff review | Neon (`gemini-4-neon-medium` via agy, read-only; Argon until 2026-12-01) | Fable, for high-risk land calls or a blocker Claude and Neon disagree on |
| Independent verifier | Sonnet | Opus when mutant hunting matters |
| Live check | operator or Claude | — |

Argon draws on a separate Gemini quota; Fable reviews were the largest extra Claude-quota cost in the week of
2026-11-12. Whether Argon-first loses review quality is being measured, not assumed:
[`../reviews/reviewer-trial-fable-vs-argon.md`](../reviews/reviewer-trial-fable-vs-argon.md) logs every blind pair and
scores each finding as confirmed, refuted, unverified or style. Judgement after about six pairs or at v1.45.0 grooming.

## Worked example: hub-promote containment (2026-11-15)

Spec: [`../bugs/2026-11-12-hub-promote-containment-check-blind-to-squash-merges.md`](../bugs/2026-11-12-hub-promote-containment-check-blind-to-squash-merges.md).
`bin/k3dm-hub-promote` moves the ref the production hub deploys from, so this is a high-risk change.

1. **Worker run 1 stopped instead of coding.** The spec required mutant m2 (ignore merge-tree's exit code) to turn
   test E6a red. The worker (gpt-6.1-sol) probed a scratch repo and showed the conflicted tree never equals the target
   tree, so E6a stays green under m2: the specified test could not catch the mutant. It stopped, as instructed on a
   contradiction. Claude added fixture E6c (exit 1 *and* the target tree), and run 2 implemented the full spec.
2. **Gate rerun.** The worker's broad gates were red in its sandbox (83 bats, 10 + 15 pytest). The byte-identical diff
   on the M4: `make test` and `make test-pytest` both exit 0.
3. **Pre-fix red.** On the old promoter, exactly the 7 new behaviour tests fail; the 4 refusal controls pass on both.
4. **Independent verifier (Opus, Acceptance only).** Every offline item PASS, E8 not verifiable offline; all four
   mutants killed, m2 only by E6c. 111K tokens, 32 tool calls, about 12 minutes.
5. **Blind review pair** (Argon diff review + Fable land call; pair 2 in the trial). Argon approved with test-strength
   changes. Fable replayed the incident's real SHAs and found the squash check still refuses: merging deploy/hub into
   the target conflicts (24 to 95 conflicts) because deploy/hub was promoted mid-release, before the PR gained more
   commits. Claude reproduced it. Every earlier stage used toy repos, so every earlier stage passed.
6. **Not landed.** Stages 1 to 6 were green and the change was still wrong for its purpose. The fix goes back to the
   spec: deploy/hub 9f5f0d89 is an ancestor of PR #160's head (`refs/pull/160/head`, kept by GitHub after the squash),
   which suggests a containment rule based on the merged PR's head rather than on tree content.

The lesson for the ladder: an acceptance test must include the real case that motivated the bug, not only a model of it.

## Worked example: ESO 403 after a Vault restart (2026-11-15)

The contrast case: the same ladder, and this time the change shipped, because the real failure was replayed live.

1. **Spec from upstream source.** The fix (store no `token_reviewer_jwt`; Vault reads and reloads its own ServiceAccount
   token) was proven from vault-plugin-auth-kubernetes v0.22.2, the version in the deployed Vault 1.20.1, before dispatch.
2. **Blind spec review pair** (Argon + Fable). Both returned CHANGES with the same main finding: five `test_vault` sites
   still put the root token in `kubectl exec` argv. One Argon claim (a here-string leaks under xtrace) was refuted by a
   test, not by argument. A related token-in-argv finding outside the spec became its own bug, not scope creep.
3. **Worker (Flash, 35 minutes).** Claude's checks: 160/160 targeted bats; on the old code exactly the 5 new behaviour
   tests fail and the positive control passes. Claude fixed one dead code path in the cleanup function before landing.
4. **Argon diff review** found that test E2 never saw the token handoff to the cleanup trap. Claude confirmed it by
   removing the handoff: 0 tests went red. A count assertion (exactly 5 stdin deliveries) closed the gap. The worker's
   tests and the verifier had both missed it.
5. **Independent verifier (Sonnet, Acceptance only).** All offline items PASS; mutants m1 to m6 killed.
6. **Land and promote.** Landed `f09edf77`. The first promote was refused because a later push had cancelled that
   commit's CI; the hub was promoted to the next CI-green commit `0c0e3a44`. Lesson: don't push while waiting on a green
   run you intend to promote.
7. **Live check E5: the motivating incident, replayed.** With the operator's go, Claude deleted `vault-0` on the hub
   (18:30:21Z). After the operator re-unsealed it, a forced ExternalSecret refresh synced at 18:31:25Z, both secret stores
   stayed Ready and 9/9 ExternalSecrets stayed synced through the watch window. Before the fix, the same restart broke
   every hub ExternalSecret for 70 minutes.

The difference from the hub-promote case is step 7: acceptance ended with the real event that caused the bug, on the
real system, not a model of it.
