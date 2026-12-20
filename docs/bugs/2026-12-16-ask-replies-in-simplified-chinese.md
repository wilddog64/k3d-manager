# /ask replies in Simplified Chinese; the operator and the tw-stock customer read Traditional (zh-TW)

**Status:** LIVE-VERIFIED 2026-12-16 — ZT-E2 on the hub (deploy/hub `ccf913ee`): `/ask claude` (job `97d7ce2e`), `/ask gemini` and `/ask codex` (job `487e0a88`) answered a Chinese question in Traditional Chinese; `/ask claude` asked for 簡體 answered in Simplified (job `4f06debd`). The first codex try (job `67fa9481`) failed on the hub's expired Codex token (separate bug `docs/bugs/2026-12-17-ask-codex-sandbox-blocks-token-refresh.md`). Previously: LANDED `8762c4a6`, offline verified (ZT-E1)
**Live evidence:** 2026-12-16 · run 487e0a88 · env hub-m5-ccf913ee · scenario ask-agents-chinese-and-simplified-request · commit 8762c4a6 · proves fix
**Evidence file:** ~/.local/share/k3d-manager/evidence/2026-12-16-ask-zh-tw-zt-e2-live.txt
**Fix commit:** 8762c4a6
**Priority:** P3
**Introduced by:** pre-existing (no /ask prompt names a Chinese script)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Prior art:** none found (`grep -rliE "simplified|zh-TW|traditional chinese" docs/bugs docs/issues`, 2026-12-16)
**Approval:** operator, 2026-12-16: "can we have claude use TW chinese?"; then "same for gemini and codex" — fix now, outside triage. Then "can we make it denpends on OS setting or when I prefer what" → policy answer (verbatim choice): "Setting + ask wins (Recommended)" — a hub setting picks the script (default zh-TW); a question that asks for the other script wins for that reply.

## What happened

2026-12-16 ~11:40 PST, hub `ceca5d22`, Slack: the operator asked `/ask claude` (in Chinese) to summarize a thread. The
reply was correct but in Simplified Chinese ("这个帖子里只有你的这条请求…总结…状态"). The operator, the zh-tw agents page
and the tw-stock customer use Traditional Chinese as written in Taiwan.

## Fix spec (rev 2, 2026-12-16, Claude; intents pending)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix; no plan slot)
**Intent approved:** operator, 2026-12-16
**Scope exception:** operator "Yes", 2026-12-16 — land with `docs/howto/slack-slash-commands.md` (the Change 4 guide, not named by path) and `docs/architecture/webhook-server.md` (generated table).
**Intent approval words:** "approved" (ZT-E1 and ZT-E2 as written below, sent in chat verbatim)

## Facts

| # | Fact | Proof |
|---|---|---|
| F1 | `scripts/lib/webhook/agent.py` builds a separate system prompt per /ask agent: the read-only tool rules ending at `:816` (gemini), the analysis prompt at `:895-905`, Claude's at `:1025-1036` (passed as `--system-prompt` at `:1039`/`:1055`), Codex's `codex_system` at `:1084-1099`. None mentions a language or script | code at `ceca5d22` |
| F3 | /ask settings are read from the webhook's environment in `scripts/lib/webhook/config.py` (e.g. `K3DM_ASK_MAX_TURNS`, `:35`). /ask runs on the hub and answers whoever asks in Slack, so no Mac's OS language is the asker's | code |
| F2 | `scripts/tests/bin/test_webhook_ask_claude_argv.py:18,109` capture Claude's launched argv with a stubbed subprocess; `test_webhook_ask_codex_egress.py` and `test_webhook_ai_fallback.py` launch the other agents the same way | code |

## Change

1. `config.py`: `ASK_CHINESE_SCRIPT = os.environ.get("K3DM_ASK_CHINESE_SCRIPT", "zh-TW")`; allowed values exactly
   `zh-TW` and `zh-CN`; anything else → `zh-TW` and one warning log line naming the bad value.
2. `agent.py`: `_reply_script_rule()` returns, for `zh-TW`:
   `"When you write Chinese, use Traditional Chinese as written in Taiwan (zh-TW, 繁體中文) unless the question explicitly asks for Simplified Chinese. Otherwise answer in the language of the question."`
   and for `zh-CN` the mirror sentence (Simplified, 简体中文, unless the question asks for Traditional).
3. Append that sentence to every /ask system prompt in F1 (Claude both paths, Gemini, Codex, the analysis prompt), next
   to the existing "Be concise / Slack mrkdwn" line. No other prompt text changes.
4. README/guide line for the setting (`K3DM_ASK_CHINESE_SCRIPT`, values, default); CHANGELOG line. The hub keeps the
   default (no plist change).

## Files

| File | Change |
|---|---|
| `scripts/lib/webhook/config.py` | Change 1 |
| `scripts/lib/webhook/agent.py` | Change 2-3 |
| the /ask guide in `docs/` (where `K3DM_ASK_MAX_TURNS` is documented) | Change 4 |
| `scripts/tests/bin/test_webhook_ask_reply_script.py` | new |
| `CHANGELOG.md` | one line |

## Tests (each by this name; stubbed subprocess as `test_webhook_ask_claude_argv.py:18`)

1. `test_claude_prompt_requires_traditional_chinese` (both Claude paths: plain and filing/fix).
2. `test_gemini_prompt_requires_traditional_chinese`.
3. `test_codex_prompt_requires_traditional_chinese`.
4. `test_analysis_prompt_requires_traditional_chinese`.
5. `test_reply_script_rule_appears_once_per_prompt` (positive control: the existing rules text is still present and unchanged around it).
6. `test_chinese_script_setting` (unset → zh-TW sentence; `zh-CN` → Simplified sentence in all prompts; `zh-tw`, `en`, empty → zh-TW plus one warning).
7. `test_rule_lets_the_question_override` (both sentences contain the explicit-request exception).

## Acceptance

```yaml
must:
  - id: ZT-1
    text: Every /ask agent (Claude, Gemini, Codex) is told to write Chinese in the hub's chosen script (default Traditional, Taiwan), unless the question asks for the other.
must_not:
  - id: ZT-N1
    text: An /ask agent prompt lacks the Traditional Chinese rule.   # tests 1-4; mutant: drop the rule from one agent's prompt
  - id: ZT-N2
    text: The change alters any other /ask prompt rule.   # test 5; mutant: drop the adjacent "Be concise" line
  - id: ZT-N3
    text: A bad setting value leaves an agent with no rule or a wrong script.   # test 6; mutant: pass the raw value through
evidence:
  - id: ZT-E1
    proves: [ZT-1, ZT-N1, ZT-N2, ZT-N3]
    kind: offline
    intent: "On my Mac, Claude shows that all three /ask helpers, Claude, Gemini and Codex, are told to write Chinese in Taiwan's Traditional characters by default, follow the hub setting if you change it, let a question ask for the other script, and that nothing else in their instructions changed."
    command: by Claude on m4 - pytest scripts/tests/bin/test_webhook_ask_reply_script.py plus the existing test_webhook_ask_*.py and test_webhook_ai_fallback.py, make lint-python, pre-fix red (tests 1-4), the named mutants
  - id: ZT-E2
    proves: [ZT-1]
    kind: live
    intent: "After the next hub update, you ask /ask claude, /ask gemini and /ask codex something in Chinese, and each answers in Traditional Chinese; one more question asking for Simplified gets Simplified."
    command: operator, after make hub-deploy past the landed commit - one Chinese question to each agent in Slack, plus one asking for 简体; Claude reads the replies from the operator's screenshots
interface:
  - env K3DM_ASK_CHINESE_SCRIPT (zh-TW default | zh-CN)
  - scripts/lib/webhook/agent.py _reply_script_rule(), appended to every /ask system prompt
```
