# A build dispatch without `--model` runs on Codex's default model, not on Luna

**Status:** OPEN
**Priority:** P3 (proposed)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Default model hygiene mismatch easily avoided by passing `--model` explicitly."
**Triage:** patch → v1.50.1 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.50.1
**Waiting on:** dispatch — since 2026-12-13
**Introduced by:** unknown
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-11-05-dispatch-resume-ignores-task-model-and-records-wrong-worker.md` (found by file name; similarity search not run, no vector store on this Mac) — read, different root cause

## Symptom

2026-12-13, m4-air: `vault-login-a1` and `hermes-offers-c-attempts` were started without `--model`. Both ran on `gpt-6.1-terra`, the default in
`~/.codex/config.toml`. The output of `start` does not name the model. `vault-login-a1` ended with exit 0 and no changes.

## Cause

`bin/k3dm-codex-dispatch`: `--agent agy` gets a default model (line 1142), `--agent codex` gets none and is recorded as `inherited`.
The rule "Luna is the sole worker" exists only in prose.

## Proposed fix

Default a codex build dispatch to `gpt-6-luna` and print the model in the `start` output. An explicit `--model` still wins.

## Workaround

Pass `--model gpt-6-luna`.
