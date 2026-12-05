# Webhook AI analysis defaults agy to gemini-3.8-flash-medium, which agy no longer offers

**Status:** OPEN — captured, not triaged
**Priority:** P2 (Neon 2026-12-05; was: P2 (proposed; the agy candidate of the AI analysis fails; other candidates and `K3DM_ANALYSIS_MODEL` are the workaround))
**Triage:** v1.49.0 webhook batch, after plan 1 lands — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** k3d-manager `k3d-manager-v1.49.0`
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-01 — agrees
**Introduced by:** pre-existing (default chosen when Flash was offered; Flash withdrawn upstream by 2026-12-01)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-05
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
