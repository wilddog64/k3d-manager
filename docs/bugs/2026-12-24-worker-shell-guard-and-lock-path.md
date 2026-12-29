# The worker shell guard checks one file of three, and the test lock changes the PATH

**Status:** OPEN
**Priority:** P3 (hardening; no credential is involved)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Minor shell-guard hardening, pyenv PATH hygiene, and test skip-message cleanup; no active breakage or credential exposure."
**Severity:** Low
**Introduced by:** ef5c82c2 (guard) and 391d518b (test lock)
**Should have been caught by:** spec
**Introducing change reviewed:** yes
**Waiting on:** operator decision — since 2026-12-24
**Prior art:** `docs/bugs/2026-12-24-worker-shells-read-operator-start-files.md` (the repair that both reviews looked at). `make find-similar-docs` could not run (the Keychain is locked on the m4).

Found by the two live reviews of batch 3b (Codex and Neon, 2026-12-24).

1. **Guard.** `bin/k3dm-codex-dispatch` stops only if `worker-shell/.zshenv` is missing. Without `.zprofile` a login zsh takes the PATH of macOS, without a word.
   All three files are in git together, so this needs a damaged checkout. Fix: check `.zshenv`, `.zprofile` and `.zshrc`, with a test for each.
2. **Test lock.** `bin/k3dm-test-lock` starts with `#!/usr/bin/env python3`, so pyenv puts its own folders in front of the PATH and adds four `PYENV_` names for land tests
   and the fast gate. Repeated by Neon. bash and python3 stay the same ones. Fix: `#!/usr/bin/python3 -I`, and compare the value of PATH in the test.
3. **Tests.** `codex_dispatch_environment.bats` leaves zsh out without a word if it is not installed. `test_shells_keep_the_path` skips its pyenv part there too, which does not need zsh.
   Fix: say "skipped: no zsh", and move the pyenv part to its own test.
4. **bash start files.** `ZDOTDIR` covers only zsh. A worker that starts `bash -l` reads `~/.bash_profile` or `~/.profile`. The m4 has neither (checked 2026-12-24).
   Found by the release review of v1.51.1 (`docs/issues/2026-12-24-release-v1.51.1-neon-review.md`). Fix: a warning in `codex-dispatch start` if one of these files is there.
