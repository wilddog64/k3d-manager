# The diagnosis of an alert comes to Slack in Chinese

**Status:** OPEN
**Priority:** P3
**Introduced by:** `8762c4a6` (v1.51.0, the rule for Traditional Chinese)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-12-16-ask-replies-in-simplified-chinese.md (found by name) — the fix of that bug caused this one
**Waiting on:** triage — since 2026-12-28

## What happened

2026-12-27 05:12 PST, hub `87b8cbe2`: the test alert `ArgoCDImageUpdaterFlapping` (`k3dm-release-test`) got its diagnosis in
Traditional Chinese. The content was right. The title was in English. Seen by the operator on 2026-12-28.

## Cause

`_call_gemini` (`scripts/lib/webhook/agent.py:601`) puts `_reply_script_rule()` (`agent.py:177`) before every prompt:
"When you write Chinese, use Traditional Chinese … Otherwise answer in the language of the question."
The rule was written for `/ask`, where a person asks a question. The alert prompt (`bin/k3dm-webhook:2625`) holds no question and
names no language, so the only language that the model reads about is Chinese. The model decides, so it does not happen each time.

## Proposed fix

The alert prompt says "Answer in English." and `_call_gemini` adds the rule for Chinese only when the caller answers a person.
Look at each caller of `_call_gemini`. Test: the alert prompt names English and holds no rule for Chinese; control: `/ask gemini` still holds the rule.

## Workaround

None needed: the diagnosis is right, only its language is not the expected one.
