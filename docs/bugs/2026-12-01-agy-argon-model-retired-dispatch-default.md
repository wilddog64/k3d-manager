# agy no longer offers gemini-4-argon-medium; the dispatch default and the Argon review role still name it

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Classified:** P2 (high end; P1 only if a release PR review is blocked and nobody passes `--model`) by Fable (claude-fable, blind; agy unusable: login keychain locked), 2026-12-01
**Introduced by:** pre-existing (default set in `61256041`, 2026-10-25; the model was withdrawn upstream about 2026-12-01)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-01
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
