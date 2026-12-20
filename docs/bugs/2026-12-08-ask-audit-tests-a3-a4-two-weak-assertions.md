# ask_bash_scope.bats A3/A4: two assertions weaker than they look (Neon diff review nits)

**Status:** OPEN — captured 2026-12-08 from Neon's blind review of 592b6e29 (APPROVE WITH NITS)
**Priority:** P3 (test-only; production code is correct and every named mutant is killed)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Test-only assertion tightening; production code is correct and existing named mutants are already caught."
**Introduced by:** 592b6e29
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13 (batch with other `ask_bash_scope.bats` P3s)
**Prior art:** not run (`make find-similar-docs` needs the embeddings key; Keychain unavailable in this session); exact-slug pass: none

## Findings (Neon, checked against the test text by Claude)

1. **A3(b)** — `--token="CANARYQ1 CANARYQ2"` sits right after the opening quote, so the flag rule's `(^|[[:space:]])`
   anchor (`bin/k3dm-ask-bash:29`) does not fire and the key/value rule (`:30`) masks it. No space-separated flag in A3(b)
   carries a quoted value with a space, so reverting only the flag rule's quoted-value alternation would survive A3 (the
   spec's named mutant, reverting the whole line, is still killed). Fix: make `--token  CANARYSP` into
   `--token  "CANARYSP CANARYSP2"` and add `CANARYSP2` to the canary loop (`ask_bash_scope.bats:497`).
2. **A4** — the unset-`K3DM_ASK_JOB_DIR` case checks only two named paths for a stray log, unlike C3. Fix: after the
   loop (`:523`) add `[ -z "$(find "$TEST_ROOT" -name ask-commands.log ! -type l -print)" ]`.
