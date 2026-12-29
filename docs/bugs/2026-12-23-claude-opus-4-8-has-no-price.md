# The agent dashboard leaves out the cost of Claude Opus 4.8

**Status:** OPEN — captured 2026-12-23; fix in the same commit, live check open
**Priority:** P2 (the Claude cost total is too low while an Opus 4.8 session works)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — differs from P2: "Cost-reporting hygiene gap for a new model; tokens still display and no operational workflow is degraded."
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-23
**Prior art:** none by slug; `make find-similar-docs` was not available (login Keychain locked)

`scripts/etc/agent/codex-model-prices.json` had no entry for `claude-opus-4-8`, so its messages counted as unpriced. The tokens were shown, the
cost was not. Fix: the rates from https://platform.claude.com/docs/en/about-claude/pricing (read 2026-12-23): input 5.00, cache write 6.25 (5 minutes)
and 10.00 (1 hour), cache read 0.50, output 25.00 USD per million tokens.
