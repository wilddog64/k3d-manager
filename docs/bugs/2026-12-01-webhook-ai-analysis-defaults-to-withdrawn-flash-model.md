# Webhook AI analysis defaults agy to gemini-3.8-flash-medium, which agy no longer offers

**Status:** LIVE-VERIFIED 2026-12-05 11:28 PT — fix 4f8c2911 deployed (deploy/hub 1c77fa38, webhook pid 5774 on m5); operator Slack `/ask gemini` got a real Gemini answer, m5 webhook log has no `webhook.agent` fallback/unavailable line (E2) — CONFIRMED live 2026-12-05 09:19 PT (Slack `/gemini`: `agy: unknown-model; gemini: exit 41`); fix spec `docs/plans/v1.49.0-webhook-analysis-model-neon.md`
**Priority:** P2 (Neon 2026-12-05; was: P2 (proposed; the agy candidate of the AI analysis fails; other candidates and `K3DM_ANALYSIS_MODEL` are the workaround))
**Triage:** v1.49.0 webhook batch, after plan 1 lands — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** k3d-manager `k3d-manager-v1.49.0`
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-01 — agrees
**Introduced by:** pre-existing (default chosen when Flash was offered; Flash withdrawn upstream by 2026-12-01)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Fix commit:** 4f8c2911
**Live evidence:** 2026-12-05 · run hub-promote/20261205T192446Z · env hub-m5-webhook-pid-5774 · scenario slack-ask-gemini-real-answer-no-agent-fallback · commit 4f8c29118c08722c03d634cab5e826882eeefb68 · proves E2
**Prior art:** `docs/bugs/2026-12-01-agy-argon-model-retired-dispatch-default.md` (exact read) — same upstream cause, different component; kept separate (that fix does not touch the webhook)

## What happened

- m4, 2026-12-01 ~20:20 PST, agy 1.5.21, read-only `agy models`: no `gemini-3.8-flash-*` (and no `gemini-4-argon-*`);
  the Gemini ids are Neon, Carbon, Hydrogen and the orchestrators.
- `scripts/lib/webhook/agent.py:36`: `GEMINI_MODEL = os.environ.get("K3DM_ANALYSIS_MODEL", "gemini-3.8-flash-medium")`,
  passed as `--model` at `:110`. With the model gone, the agy candidate of the webhook AI analysis fails unless
  `K3DM_ANALYSIS_MODEL` is set on the hub. Not yet observed in a live webhook run.
- Also stated in `docs/guides/ai-analysis-fallback.md:25,68` and tested in `scripts/tests/bin/test_webhook_ai_fallback.py:29,109`.
- Found by Fable in the blind review of the Argon-retirement fix spec, 2026-12-01; verified by Claude.

## Fix options (for triage)

1. Default to `gemini-4-hydrogen-medium` (cheap) or `gemini-4-neon-medium`; update the guide and tests; hub promote.
2. Set `K3DM_ANALYSIS_MODEL` in the hub's webhook environment now as a stopgap.

## Recurrence 2026-12-05 — confirmed live, and a second defect

Re-filed by mistake on 2026-12-05 as `2026-12-05-webhook-analysis-default-model-retired-flash.md` (dedup grep searched
"retired", this doc says "withdrawn"); Neon caught the duplicate in the fix-spec review. That doc is folded in here and
removed. Operator chose `gemini-4-neon-medium`, no stopgap, verify after the code fix (2026-12-05).

### Probe 2026-12-05 (hub m5, agy 1.5.17) — inconclusive

- `agy --model gemini-3.8-flash-medium` and the control `--model gemini-4-neon-low` over SSH: **both** rc 1,
  `authentication required` (the SSH session cannot reach agy's Keychain login; the launchd webhook can). No conclusion.
- `~/Library/Logs/k3dm-webhook.log` (4.8 MB) records no AI calls or candidate failures.
- `_call_gemini` (`scripts/lib/webhook/agent.py:116-224`) falls through `K3DM_AI_BIN_ORDER` (default `agy,gemini`): if agy
  fails, `gemini` (no `--model` unless `K3DM_ANALYSIS_MODEL_GEMINI`) answers and the reply looks normal. A success's
  `AIResult.metadata["candidate"]` is never persisted or posted, and earlier failures are dropped on success.

**Second defect (observability):** a dead primary model is invisible while a fallback answers, so a retired default
can sit for months. Fix scope adds: log failed candidates on success, and surface the answering candidate in the job
record.

**Confirm:** (1) Slack `/ask` → `AI analysis unavailable — agy: …; gemini: …` confirms user impact; a real answer means
the fallback is covering. (2) If it answers: operator runs both `agy --model … --prompt "Reply with the single word OK."`
lines in a local Terminal on m5 (GUI session) — Neon OK and Flash error confirms the retirement.

### Confirmed (2026-12-05 09:19 PT, Slack)

`/ask gemini what is the vault status on the hub?` → `🤖 gemini: AI analysis unavailable — agy: unknown-model; gemini: exit 41`.

- `agy: unknown-model`: agy is authenticated under the webhook's launchd session and rejects `gemini-3.8-flash-medium`.
  Retirement confirmed; no sign-in needed.
- `gemini: exit 41`: the fallback gemini CLI fails authentication (gemini-cli exit 41 = auth error). The fallback is
  down too, so nothing covers the dead primary.
- Replacement id known good on agy: `gemini-4-neon-high` ran Neon reviews via agy on m4 today
  (`lf-v0515-cross-spawn-spec-neon`); `-low`/`-medium` are in the dispatch model lists.
