# agy no longer offers gemini-4-argon-medium; the dispatch default and the Argon review role still name it

**Status:** LIVE-VERIFIED — `26644b7a` on `k3d-manager-v1.47.0`; E2 passed 2026-12-02 (agy dispatch without `--model` started on `gemini-4-neon-medium`, `model_source: default`)
**Live evidence:** 2026-12-02 · run v1470-plan2-rev3-neon-e2 · env m4-air · scenario agy-dispatch-no-model · commit 26644b7ac18d7272558cb18022dd2b1bd9b91b7c · proves E2
**Fix commit:** 26644b7ac18d7272558cb18022dd2b1bd9b91b7c
**Priority:** P2 (proposed; Neon classifies)
**Classified:** P2 (high end; P1 only if a release PR review is blocked and nobody passes `--model`) by Fable (claude-fable, blind; agy unusable: login keychain locked), 2026-12-01
**Introduced by:** pre-existing (default set in `61256041`, 2026-10-25; the model was withdrawn upstream about 2026-12-01)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Intent approved:** operator, 2026-12-01
**Intent approval words:** "approved" (rev 2 intents E1, E2, E3 as shown ~20:45 PST; Hydrogen medium as third gemini.sh choice accepted)
**Triage:** patch → k3d-manager v1.47.0 (operator, 2026-12-01: "please dispatch Argo-retrement P2 to luna")
**Branch:** `k3d-manager-v1.47.0`
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Risk:** medium (dispatcher default and shared model allowlists; agent docs)
**Prior art:** none above threshold (exact-slug glob only; `make find-similar-docs` unavailable: embeddings key unreadable, login keychain locked)

## What happened

m4, 2026-12-01 ~17:41 PST, agy just signed in again:

- `agy models` lists the Neon, Carbon and Hydrogen families, `gemini-pro-orchestrator-argon` and Claude models, but no
  `gemini-4-argon-*`. The operator's interactive picker shows only Gemini 4 Neon, Carbon and Hydrogen.
- `agy --model gemini-4-argon-medium --print='Reply with the single word OK.'` →
  `Error: invalid model selection (--model "gemini-4-argon-medium" --effort ""): model gemini-4-argon-medium is not recognized as a known model or custom model in settings`.
- The same prompt with `--model gemini-pro-orchestrator-argon` answered `OK`.

Effects:

- `bin/k3dm-codex-dispatch:1034`: `--agent agy` with no `--model` defaults to `gemini-4-argon-medium`. The model check
  right after it fails, so every default agy dispatch (including `--role review`) is refused. Workaround: pass `--model`.
- `scripts/plugins/gemini.sh:44-62` picks only `gemini-4-argon-{medium,low}` or a `*-flash-medium` model; with Argon
  gone, it falls back to Flash if one is listed, otherwise fails with "no usable agy model".
- `MODEL_IDENTITY_ALLOWLIST` (`bin/k3dm-dispatch-metrics:45-51`, and the copy in `bin/k3dm-dispatch-stall-diagnose:27-33`)
  has no `gemini-4-neon-*` or `gemini-4-carbon-*`, so Neon/Carbon runs record their model as unknown. The Argon
  entries should stay for historical rows.
- Process text names Argon (`gemini-4-argon-medium`) as the bug classifier and release-PR reviewer: CLAUDE.md, AGENTS.md
  and GEMINI.md (shared block, checked by `bin/k3dm-check-agent-docs`), `docs/process/rules.md`,
  `docs/process/verification-and-review.md`, and test fixtures under `scripts/tests/fixtures/` (agy-models-1.5.20.txt,
  remote-promote docs copies), `scripts/tests/bin/codex_dispatch_agy.bats`, `scripts/tests/lib/antigravity.bats`.

## Operator decision (2026-12-01)

Neon replaces Argon for all three Argon jobs: bug classification, release-PR review, and low-risk spec review. Carbon is the
optional second reviewer for medium/high-risk specs. Hydrogen stays for cheap implementation work.

## Fix options (for triage)

1. Default agy model → a Neon ID (`gemini-4-neon-medium`); add Neon and Carbon IDs to both allowlists and the price
   file; make gemini.sh accept Neon; rename the Argon role in the three agent docs and the process docs; refresh the
   agy models fixture from a new read-only capture.
2. Also drop the hardcoded default and require `--model` for `--agent agy`, so the next model withdrawal fails loudly at start.

## New fact (2026-12-01 ~20:20 PST, m4, agy 1.5.21, read-only `agy models`)

Flash is gone too. The full list is: `gemini-4-neon-{high,xhigh,medium,low}`, `gemini-4-carbon-{medium,high,low}`,
`gemini-4-hydrogen-{high,xhigh,medium,low}`, `gemini-pro-orchestrator-neon`, `gemini-pro-orchestrator`,
`gemini-pro-orchestrator-argon`, `claude-opus-5-5-{low,medium,high}`, `claude-sonnet-5-5-{low,medium,high}`. So
`scripts/plugins/gemini.sh` `_gemini_models` now finds nothing and every `_agy_prompt` call fails with "no usable agy model"
(callers: `_gemini_ensure_github_session`, `gemini_trigger_copilot_review`, `gemini_poll_task`, `gemini.sh:139/194/213`).

## Fix spec

Option 1 (keep a default, move it to Neon). Neon ids are proven by the capture above.

## Changes

1. `bin/k3dm-codex-dispatch:1034`: default `model=gemini-4-neon-medium` (was `gemini-4-argon-medium`). Nothing else in
   the model check changes.
2. `scripts/plugins/gemini.sh` `_gemini_models` (`:30-78`): replace the Argon arms and the `argon_medium`/`argon_low`
   flags with a fixed priority list — `gemini-4-neon-medium`, `gemini-4-neon-low`, `gemini-4-hydrogen-medium` — each
   added to `_GEMINI_MODELS` only if `agy models` lists it, then the existing numerically sorted `*-flash-medium`
   models. `available_models` may be removed. Never pick any other id (no `-high`/`-xhigh`, no Carbon, no orchestrator,
   no `claude-*`, no Argon). Keep the single `agy models` call and the once-per-shell cache.
3. `bin/k3dm-dispatch-metrics:45-51` and the literal copy in `bin/k3dm-dispatch-stall-diagnose:27-33` (kept identical;
   `test_dispatch_stall_diagnose.py:34` asserts it): add `gemini-4-neon-low`, `gemini-4-neon-medium`, `gemini-4-neon-high`,
   `gemini-4-neon-xhigh`, `gemini-4-carbon-low`, `gemini-4-carbon-medium`, `gemini-4-carbon-high`. Keep every Argon and
   Flash entry (historical ledger rows).
4. New fixture `scripts/tests/fixtures/agy-models-1.5.21.txt`: first line
   `# capture: m4-air 2026-12-01, agy 1.5.21 (read-only)`, then `Fetching available models...`, then exactly these
   tab-separated lines:

   ```
   gemini-4-neon-high	Gemini 4 Neon (High)
   gemini-4-neon-xhigh	Gemini 4 Neon (XHigh)
   gemini-4-neon-medium	Gemini 4 Neon (Medium)
   gemini-4-neon-low	Gemini 4 Neon (Low)
   gemini-4-carbon-medium	Gemini 4 Carbon (Medium)
   gemini-4-carbon-high	Gemini 4 Carbon (High)
   gemini-4-carbon-low	Gemini 4 Carbon (Low)
   gemini-4-hydrogen-high	Gemini 4 Hydrogen (High)
   gemini-4-hydrogen-xhigh	Gemini 4 Hydrogen (XHigh)
   gemini-4-hydrogen-medium	Gemini 4 Hydrogen (Medium)
   gemini-4-hydrogen-low	Gemini 4 Hydrogen (Low)
   gemini-pro-orchestrator-neon	Orchestrator (Neon)
   gemini-pro-orchestrator	Orchestrator (Carbon)
   gemini-pro-orchestrator-argon	Orchestrator (Argon)
   claude-opus-5-5-low	Claude Opus 5.5 (Low)
   claude-opus-5-5-medium	Claude Opus 5.5 (Medium)
   claude-opus-5-5-high	Claude Opus 5.5 (High)
   claude-sonnet-5-5-low	Claude Sonnet 5.5 (Low)
   claude-sonnet-5-5-medium	Claude Sonnet 5.5 (Medium)
   claude-sonnet-5-5-high	Claude Sonnet 5.5 (High)
   ```

   Keep `agy-models-1.5.20.txt` as the historical capture; after the `AGY_FIXTURE` switch its only reader is the new
   Argon-exclusion test below.
5. Tests:
   - `scripts/tests/bin/codex_dispatch_helpers.bash:81-87` agy stub: list the 1.5.21 Neon/Carbon/Hydrogen ids plus the
     existing `gemini-test` line; no Argon line.
   - `scripts/tests/bin/codex_dispatch_agy.bats:10,14,15`: expect `gemini-4-neon-medium` (`agy:default:gemini-4-neon-medium`,
     `google:gemini-4-neon-medium:selected:unknown`). `:43-44` (display name refused) passes `'Gemini 4 Neon (Medium)'`
     and expects `unknown agy model: Gemini 4 Neon (Medium)`; the stub must emit `gemini-4-neon-medium<TAB>Gemini 4 Neon (Medium)`.
     `:46-47` (prefix id refused) uses `gemini-4-neon` instead of `gemini-4-argon`. New test: `start --agent agy --model
     gemini-4-argon-medium` exits 2 with `unknown agy model` — a control on the stub list only; it does not pin line 1034.
   - `scripts/tests/lib/antigravity.bats`:
     - `AGY_FIXTURE` (`:12`) → `agy-models-1.5.21.txt`; `:39-56` stubs succeed/429 on `gemini-4-neon-medium` → next
       `gemini-4-neon-low`.
     - `:85-94` expected order exactly `gemini-4-neon-medium gemini-4-neon-low gemini-4-hydrogen-medium` (keep the
       `run ! grep` with `^model (gemini-4-neon-high|gemini-4-neon-xhigh|gemini-4-carbon-|gemini-pro-orchestrator|gemini-4-hydrogen-(low|high|xhigh)|claude-)`).
     - New "Flash sorts after Hydrogen" case: stub `agy models` prints the 1.5.21 fixture plus one line
       `gemini-3.8-flash-medium<TAB>x`; every model call fails with `ModelNotFoundError`; the recorded order is exactly
       `gemini-4-neon-medium gemini-4-neon-low gemini-4-hydrogen-medium gemini-3.8-flash-medium`.
     - New "Argon is never picked" case: stub prints `agy-models-1.5.20.txt` (Argon + Flash ids); recorded models are
       exactly `gemini-3.8-flash-medium` (the only accepted id in that capture), and no `gemini-4-argon-` line.
     - The existing Flash sort test (`:96-117`, inline `printf` input) and `:128-136` keep passing unchanged.
   - `scripts/tests/bin/test_dispatch_metrics.py`: new test — `start` events whose `worker_identity` model is each of the
     seven Neon/Carbon ids, plus `gemini-4-argon-medium` and `gemini-3.8-flash-medium` as positive controls; each exports
     `model="<that id>"` in its `k3dm_dispatch_model_identity` line (a model outside the allowlist exports
     `model="other"`, `bin/k3dm-dispatch-metrics:1891-1892`; pre-fix the Neon/Carbon lines say `other`). Leave `:411` as is.
6. Docs (current rules only; history lines stay):
   - `CLAUDE.md:23`, `AGENTS.md:40`, `GEMINI.md:52` (shared block, identical in all three; `bin/k3dm-check-agent-docs`):
     "classified by Argon (`gemini-4-argon-medium`)" → "classified by Neon (`gemini-4-neon-medium`)". `CLAUDE.md:16`
     "a blind Argon review" → "a blind Neon review". `:57`/`:44`/`:56` vocabulary `yes (Argon|Fable|both)` →
     `yes (Neon|Argon|Fable|both)` (Argon stays valid for old docs).
   - `docs/process/rules.md`: `:20` current-rule sentences "a blind Argon diff review" / "a blind Argon review" → Neon
     (keep "First used on PR #161 … Argon reviewed" as history); `:91` "Gemini 4.0 Argon (`gemini-4-argon-medium`,
     cross-vendor)" → "Gemini 4 Neon (`gemini-4-neon-medium`, cross-vendor; Argon until 2026-12-01)"; `:145`
     `yes (Argon|Fable|both)` → `yes (Neon|Argon|Fable|both)`; `:156` "goes to Argon only. Diff review after the verifier
     passes goes to Argon" → "goes to Neon only. Diff review after the verifier passes goes to Neon", and add after the
     `:151-155` sentence: "Carbon (`gemini-4-carbon-medium`) is an optional extra blind reviewer for medium/high risk
     (operator, 2026-12-01)." Keep `:153-155` ("Argon and Fable until 2026-11-18 …") as history.
   - `docs/process/verification-and-review.md`, exact cells:
     - `:13` column 3 → `Neon (low risk); Fable **and** Astra blind (medium/high risk; Carbon optional extra; Argon + Fable until 2026-11-18)`.
     - `:18` column 3 → `Neon by default; Fable too for hub, security or shared-contract changes`.
     - `:54` → `| Spec and diff review | Neon (`gemini-4-neon-medium` via agy, read-only; Argon until 2026-12-01) | Fable, for high-risk land calls or a blocker Claude and Neon disagree on |`.
     - Lines 58-98 (trial history) unchanged.
   - `docs/howto/codex-dispatch.md:282-284`: heading "agy (Gemini 4 Neon)"; "The default model is `gemini-4-neon-medium`".
     `docs/roadmap.md:704` is a past plan summary: unchanged.
   - Skill text `~/.claude/skills/bugfix/SKILL.md` is outside the repo: Claude updates it, not the worker.

## Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | default model (one line) |
| `scripts/plugins/gemini.sh` | `_gemini_models` selection |
| `bin/k3dm-dispatch-metrics`, `bin/k3dm-dispatch-stall-diagnose` | allowlist additions, identical |
| `scripts/tests/fixtures/agy-models-1.5.21.txt` | new |
| `scripts/tests/bin/codex_dispatch_helpers.bash`, `scripts/tests/bin/codex_dispatch_agy.bats` | stub list, expectations, one new test |
| `scripts/tests/lib/antigravity.bats` | fixture, stubs, order, one new case |
| `scripts/tests/bin/test_dispatch_metrics.py` | one new test |
| `scripts/tests/fixtures/agy-models-1.5.20.txt` | unchanged (read by the new Argon-exclusion case) |
| `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/rules.md`, `docs/process/verification-and-review.md`, `docs/howto/codex-dispatch.md` | wording |

## Contract readers

The default agy model id (writer `bin/k3dm-codex-dispatch:1034`) and the model identity allowlist (writers
`bin/k3dm-dispatch-metrics:45-51`, `bin/k3dm-dispatch-stall-diagnose:27-33`). Readers, by
`grep -rn 'argon\|MODEL_IDENTITY_ALLOWLIST' bin scripts`:

- `bin/k3dm-codex-dispatch:1035-1040` model check against `agy models` — unchanged logic, sees the new default.
- Ledger `start` rows (`model`, `model_source`, `worker_identity`) — new rows say Neon; old rows untouched.
- `bin/k3dm-dispatch-metrics` identity export and `bin/k3dm-dispatch-stall-diagnose` — read the allowlist.
- `scripts/tests/bin/test_dispatch_stall_diagnose.py:34` — asserts the two allowlists are equal.
- `bin/k3dm-dispatch-stall-diagnose:289-291` validates `K3DM_STALL_DIAGNOSE_MODEL` against the allowlist; Neon/Carbon
  become accepted there (Gemini ids already were).
- `scripts/tests/bin/codex_dispatch_ledger.bats:505` runs a default `--agent agy` start (status 0) on the shared stub.
- `docs/howto/codex-dispatch.md:282-284` states the default (changed above).
- NOT changed here: `scripts/lib/webhook/agent.py:36,110` defaults the webhook AI analysis to `gemini-3.8-flash-medium`
  (also `docs/guides/ai-analysis-fallback.md:25,68`, `scripts/tests/bin/test_webhook_ai_fallback.py:29,109`) — Flash is
  withdrawn, captured separately as `docs/bugs/2026-12-01-webhook-ai-analysis-defaults-to-withdrawn-flash-model.md`.
- `docs/guides/grafana-dashboards/k3dm-agent-cost.md:159` mentions Argon rates changing 2026-12-01: unchanged (Claude notes it).
- `scripts/plugins/gemini.sh:85` `_agy_prompt` → `_GEMINI_MODELS`; callers `:139`, `:194`, `:213`; sourced by
  `scripts/lib/providers/k3s-aws.sh:12` (sourcing has no side effect; `antigravity.bats:148`).
- `scripts/etc/agent/codex-model-prices.json:13` prices `gemini-4-argon` by family; no Neon/Carbon price is proven, so
  it is NOT changed (cost for Neon runs stays unpriced). Not a reader of the default.

## What NOT to do

- Do not remove Argon or Flash ids from the allowlists or the prices file; do not invent Neon/Carbon prices.
- Do not change `scripts/tests/fixtures/remote-promote-*` copies (frozen doc snapshots for the promote tests).
- Do not touch `scripts/lib/foundation/` (subtree) or any doc's history/trial sections.
- Do not call the real `agy`; every test uses the stub or a fixture.
- No other refactor of `_gemini_models` (keep its single `agy models` call and once-per-shell cache).

## Acceptance

```yaml
must:
  - id: M1
    text: "bin/k3dm-codex-dispatch start --agent agy without --model starts with model gemini-4-neon-medium, model_source default"
  - id: M2
    text: "_agy_prompt tries gemini-4-neon-medium, gemini-4-neon-low, gemini-4-hydrogen-medium in that order, then any listed *-flash-medium models, and no other id (never Argon)"
  - id: M3
    text: "both MODEL_IDENTITY_ALLOWLIST copies contain the seven Neon/Carbon ids, still contain every Argon and Flash id, and stay identical"
  - id: M4
    text: "CLAUDE.md, AGENTS.md, GEMINI.md, rules.md, verification-and-review.md and codex-dispatch.md name Neon for bug classification, the blind PR review, low-risk spec review and the agy default; bin/k3dm-check-agent-docs passes"
  - id: M5
    text: "existing gemini-4-argon-medium and gemini-3.8-flash-medium ledger rows keep their model identity (positive control for N3)"
must_not:
  - id: N1
    text: "a default agy dispatch fails with 'unknown agy model' against the agy 1.5.21 model list"
    red_on_prefix: "codex_dispatch_agy.bats default test with the 1.5.21 stub list: pre-fix default gemini-4-argon-medium is not listed → exit 2"
  - id: N2
    text: "_agy_prompt fails with 'no usable agy model' against the agy 1.5.21 model list, or picks an Argon id when one is listed"
    red_on_prefix: "antigravity.bats selection test with agy-models-1.5.21.txt: pre-fix picker accepts only Argon/Flash → 'no usable agy model'; Argon-exclusion case with 1.5.20: pre-fix records gemini-4-argon-medium first"
  - id: N3
    text: "a Neon or Carbon worker is exported with model=\"other\" instead of its own id"
    red_on_prefix: "new test_dispatch_metrics.py test: pre-fix allowlist lacks Neon/Carbon → model=\"other\""
evidence:
  - id: E1
    proves: [M1, M2, M3, M5, N1, N2, N3]
    kind: offline
    intent: "with a stand-in agy that lists today's models, a dispatch with no --model starts on Neon, the Gemini helper picks Neon, then Neon low, then Hydrogen, and never an expensive, Claude or retired Argon model; dashboards show Neon and Carbon runs by name instead of 'other', while old Argon and Flash runs keep their names"
  - id: E2
    proves: [M1]
    kind: live
    intent: "on m4, Claude starts one real agy dispatch without --model (a read-only review brief) and the ledger start row says gemini-4-neon-medium, model_source default; the run answers"
  - id: E3
    proves: [M4]
    kind: offline
    intent: "the agent instruction files still match each other, and a text check finds Neon named as the bug classifier, PR reviewer and agy default in every listed doc, with no current-rule sentence left sending work to Argon"
interface:
  - "bin/k3dm-codex-dispatch start --agent agy [--model ID]; ledger start row fields model, model_source, worker_identity"
  - "scripts/plugins/gemini.sh _agy_prompt PROMPT [--dangerously-skip-permissions]; K3DM_AGY_BIN stub"
  - "bin/k3dm-dispatch-metrics k3dm_dispatch_model_identity{model=...}"
```

## Worker environment

- Repo k3d-manager, task branch from `k3d-manager-v1.47.0`. No network; never run the real `agy`.
- Gate: `bats scripts/tests/bin/codex_dispatch_agy.bats scripts/tests/bin/codex_dispatch_ledger.bats scripts/tests/lib/antigravity.bats` under bash 5 and macOS
  `/bin/bash` 3.2 paths, `python3 -m pytest -q scripts/tests/bin/test_dispatch_metrics.py scripts/tests/bin/test_dispatch_stall_diagnose.py`,
  `python3 -m pytest -q scripts/tests/bin/test_check_agent_docs.py`, `bin/k3dm-check-agent-docs`, `make lint-python`,
  `shellcheck -S warning scripts/plugins/gemini.sh`, and the E3 check:
  `grep -c 'classified by Neon (\`gemini-4-neon-medium\`)' CLAUDE.md AGENTS.md GEMINI.md` = 1 each;
  `grep -n -E 'goes to Argon|blind Argon (diff )?review|default model is .gemini-4-argon' CLAUDE.md docs/process/rules.md docs/process/verification-and-review.md docs/howto/codex-dispatch.md` = no output.
