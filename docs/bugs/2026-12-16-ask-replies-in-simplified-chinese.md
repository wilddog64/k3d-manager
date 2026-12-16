# /ask replies in Simplified Chinese; the operator and the tw-stock customer read Traditional (zh-TW)

**Status:** OPEN — captured 2026-12-16 by Claude; fix spec below
**Priority:** P3
**Introduced by:** pre-existing (no /ask prompt names a Chinese script)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** intent approval — since 2026-12-16
**Prior art:** none found (`grep -rliE "simplified|zh-TW|traditional chinese" docs/bugs docs/issues`, 2026-12-16)
**Approval:** operator, 2026-12-16: "can we have claude use TW chinese?"; then "same for gemini and codex" — fix now, outside triage.

## What happened

2026-12-16 ~11:40 PST, hub `ceca5d22`, Slack: the operator asked `/ask claude` (in Chinese) to summarize a thread. The
reply was correct but in Simplified Chinese ("这个帖子里只有你的这条请求…总结…状态"). The operator, the zh-tw agents page
and the tw-stock customer use Traditional Chinese as written in Taiwan.

## Fix spec (rev 1, 2026-12-16, Claude; intents pending)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix; no plan slot)
**Intent approved:** (pending)

### Facts

| # | Fact | Proof |
|---|---|---|
| F1 | `scripts/lib/webhook/agent.py` builds a separate system prompt per /ask agent: the read-only tool rules ending at `:816` (gemini), the analysis prompt at `:895-905`, Claude's at `:1025-1036` (passed as `--system-prompt` at `:1039`/`:1055`), Codex's `codex_system` at `:1084-1099`. None mentions a language or script | code at `ceca5d22` |
| F2 | `scripts/tests/bin/test_webhook_ask_claude_argv.py:18,109` capture Claude's launched argv with a stubbed subprocess; `test_webhook_ask_codex_egress.py` and `test_webhook_ai_fallback.py` launch the other agents the same way | code |

### Change

1. One module constant in `agent.py`:
   `_REPLY_SCRIPT = "Whenever you write Chinese, use Traditional Chinese as written in Taiwan (zh-TW, 繁體中文), never Simplified Chinese. Otherwise answer in the language of the question."`
2. Append it to every /ask system prompt in F1 (Claude both paths, Gemini, Codex, and the analysis prompt), next to the
   existing "Be concise / Slack mrkdwn" line. No other prompt text changes.

### Files

| File | Change |
|---|---|
| `scripts/lib/webhook/agent.py` | Change 1-2 |
| `scripts/tests/bin/test_webhook_ask_reply_script.py` | new |
| `CHANGELOG.md` | one line |

### Tests (each by this name; stubbed subprocess as `test_webhook_ask_claude_argv.py:18`)

1. `test_claude_prompt_requires_traditional_chinese` (both Claude paths: plain and filing/fix).
2. `test_gemini_prompt_requires_traditional_chinese`.
3. `test_codex_prompt_requires_traditional_chinese`.
4. `test_analysis_prompt_requires_traditional_chinese`.
5. `test_reply_script_rule_appears_once_per_prompt` (positive control: the existing rules text is still present and unchanged around it).

### Acceptance

```yaml
must:
  - id: ZT-1
    text: Every /ask agent (Claude, Gemini, Codex) is told to write Chinese in Traditional characters as used in Taiwan.
must_not:
  - id: ZT-N1
    text: An /ask agent prompt lacks the Traditional Chinese rule.   # tests 1-4; mutant: drop the rule from one agent's prompt
  - id: ZT-N2
    text: The change alters any other /ask prompt rule.   # test 5; mutant: drop the adjacent "Be concise" line
evidence:
  - id: ZT-E1
    proves: [ZT-1, ZT-N1, ZT-N2]
    kind: offline
    intent: "On my Mac, Claude shows that all three /ask helpers, Claude, Gemini and Codex, are now told to write Chinese in Taiwan's Traditional characters, and that nothing else in their instructions changed."
    command: by Claude on m4 - pytest scripts/tests/bin/test_webhook_ask_reply_script.py plus the existing test_webhook_ask_*.py and test_webhook_ai_fallback.py, make lint-python, pre-fix red (tests 1-4), the named mutants
  - id: ZT-E2
    proves: [ZT-1]
    kind: live
    intent: "After the next hub update, you ask /ask claude, /ask gemini and /ask codex something in Chinese, and each answers in Traditional Chinese."
    command: operator, after make hub-deploy past the landed commit - one Chinese question to each agent in Slack; Claude reads the replies from the operator's screenshots
interface:
  - scripts/lib/webhook/agent.py _REPLY_SCRIPT, appended to every /ask system prompt
```
