# Webhook AI analysis defaults to the retired `gemini-3.8-flash-medium`

**Status:** OPEN — CONFIRMED live 2026-12-05 09:19 PT (Slack `/gemini`: `agy: unknown-model; gemini: exit 41`)
**Priority:** P2 (proposed) — every AI analysis (alerts, failure summaries, `/gemini`) posts "AI analysis unavailable"; alerts themselves still fire
**Introduced by:** b5500db2 (2026-10-02, default moved to `gemini-3.8-flash-medium`); exposed when Flash was retired (operator, 2026-12-05)
**Should have been caught by:** none (a provider retirement, not a code change)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-05
**Prior art:** `docs/bugs/v1.23.0-bugfix-webhook-agy-model-drift.md` (exact slug/grep pass; `make find-similar-docs` not run, unavailable on m4) — read, **same root cause, second occurrence** (then `gemini-2.5-flash`)

## Problem

`scripts/lib/webhook/agent.py:37` — `GEMINI_MODEL = os.environ.get("K3DM_ANALYSIS_MODEL", "gemini-3.8-flash-medium")`.
No launch agent on the hub (m5) sets `K3DM_ANALYSIS_MODEL` (checked 2026-12-05), so Slack `/ask`, cluster-ask and alert
analysis call a model the operator reports retired. Not yet seen failing: the webhook log was not found at the paths tried.

## Confirm (live, read-only)

One Slack `/ask` on the hub: an empty answer or an agy model error confirms it.

## Fix direction

Second time a hardcoded model default has drifted. Move the default to the current Google reviewer model (Neon, low or
medium; operator picks), and make the hub's launch agent set `K3DM_ANALYSIS_MODEL` explicitly so the next retirement is
a config change. The metrics and stall-diagnose model lists (`bin/k3dm-dispatch-metrics:52`,
`bin/k3dm-dispatch-stall-diagnose:34`) keep the Flash IDs so old ledger records still parse.

## Probe 2026-12-05 (hub m5, agy 1.5.17) — inconclusive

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

## Confirmed (2026-12-05 09:19 PT, Slack)

`/ask gemini what is the vault status on the hub?` → `🤖 gemini: AI analysis unavailable — agy: unknown-model; gemini: exit 41`.

- `agy: unknown-model`: agy is authenticated under the webhook's launchd session and rejects `gemini-3.8-flash-medium`.
  Retirement confirmed; no sign-in needed.
- `gemini: exit 41`: the fallback gemini CLI fails authentication (gemini-cli exit 41 = auth error). The fallback is
  down too, so nothing covers the dead primary.
- Replacement id known good on agy: `gemini-4-neon-high` ran Neon reviews via agy on m4 today
  (`lf-v0515-cross-spawn-spec-neon`); `-low`/`-medium` are in the dispatch model lists.
