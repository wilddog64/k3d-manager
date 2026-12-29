# The diagnosis of an alert comes to Slack in Chinese

**Status:** LANDED — ce2edfb7; the live check comes with the next hub deploy
**Fix commit:** ce2edfb7
**Triage:** carry → v1.52.0
**Branch:** k3d-manager-v1.52.0
**Priority:** P3
**Introduced by:** `8762c4a6` (v1.51.0, the rule for Traditional Chinese)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-12-16-ask-replies-in-simplified-chinese.md (found by name) — the fix of that bug caused this one
**Waiting on:** live check — since 2026-12-28

## What happened

2026-12-27 05:12 PST, hub `87b8cbe2`: the test alert `ArgoCDImageUpdaterFlapping` (`k3dm-release-test`) got its diagnosis in
Traditional Chinese. The content was right. The title was in English. Seen by the operator on 2026-12-28.

## Cause

`_call_gemini` (`scripts/lib/webhook/agent.py:601`) puts `_reply_script_rule()` (`agent.py:177`) before every prompt:
"When you write Chinese, use Traditional Chinese … Otherwise answer in the language of the question."
The rule was written for `/ask`, where a person asks a question. The alert prompt (`bin/k3dm-webhook:2625`) holds no question and
names no language, so the only language that the model reads about is Chinese. The model decides, so it does not happen each time.

## Decision (operator, 2026-12-28)

"command /ssk is a range only we said we want chinese and that will happen. but Hermes is different one. it should not change the language unless we ask for it"; then "fix but keep it flexible in case we need that".

## Fix

`_language_rule` (`scripts/lib/webhook/agent.py`): a prompt that holds the rule of `/ask` stays as it is; every other prompt names one fixed
language, `K3DM_HERMES_LANGUAGE` = `en` (default), `zh-TW` or `zh-CN`. The test that demanded the Chinese rule in the alert prompt is replaced.
Red without the fix; red when `/ask` loses its rule; all 39 webhook test files pass.

## Workaround

None needed: the diagnosis is right, only its language is not the expected one.
