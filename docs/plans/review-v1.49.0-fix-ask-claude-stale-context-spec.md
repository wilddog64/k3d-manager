# Blind review brief — v1.49.0 P2 fix (/ask stale context, wrong namespace, unrecorded refusal, denylist substring match)

**Status:** REVIEW BRIEF round 1 — 2026-12-07 (spec rev 1) · reviewer: Neon high (blind; touches a security control)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "please write specs for 4 P2 bug fixes" (covers writing and blind-reviewing this spec; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-fix-ask-claude-stale-context.md` (the spec under review); `docs/bugs/2026-12-05-ask-claude-answer-stale-context-wrong-namespace.md`; bin/k3dm-webhook (/api/v1/ask route ~:3276-3300, thread ask ~:1272-1290, /slack/events ~:2764-2815); scripts/lib/webhook/agent.py (thread handling ~:370-385, claude_system ~:414-451, composite_system ~:623-635, sandbox env ~:700-720); scripts/lib/webhook/render.py :129-144; bin/k3dm-ask-bash (whole); scripts/lib/webhook/vault_status.py; workers/slack-relay/index.js :410-575; scripts/tests/bin/test_webhook_ask_gemini_context.py, scripts/tests/bin/ask_bash_scope.bats; `docs/process/rules.md` | read only |

## Questions

1. Part D tightens the write-verb regexes in bin/k3dm-ask-bash (:41, :62). Can the new anchored patterns be bypassed to run a write (delete/label/annotate/patch/apply/scale/exec/rollout restart/cp/port-forward/auth can-i --list, quoted verbs, verbs after ; | && $( ` newline, tabs, `kubectl --context x delete`, `k delete` aliases, flags before the verb)? List any bypass with a concrete command. Is every currently denied command still denied?
2. Part C: is the refusal record safe (job dir validation, symlink refusal, 0600, 500-char single line, no secrets from the command line written — e.g. tokens in arguments)?
3. Part R writes ask-context.txt with the user prompt: is the scrubbing sufficient, and is this a new place secrets could land?
4. Part 0 tests pass on current code by design and are pinned by mutants S1/S2: are those mutants non-equivalent and the tests non-vacuous?
5. Part A heuristic: does it break legitimate thread follow-ups; is the edited existing test still a real positive control?
6. Should the spec be split into two dispatches (agent/webhook vs wrapper), and does either half alone leave a gap?

Also check generally: every file:line citation is accurate at HEAD; every must_not is red on pre-change code or tied to a named non-equivalent mutant; every new test is named; ## Files is complete; contract readers found by grep.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
