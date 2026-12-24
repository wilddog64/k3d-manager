# The test lock can hang on a command with many backslashes in an open quote

**Status:** LANDED on `k3d-manager-v1.51.1`, 2026-12-24
**Priority:** P2 (blocks the security check of PR #177)
**Severity:** Low
**Introduced by:** 391d518b
**Should have been caught by:** review
**Introducing change reviewed:** yes
**Prior art:** none by slug; `make find-similar-docs` could not run (the Keychain is locked on the m4).

Found by CodeQL on PR #177, two high alerts (`scripts/lib/test_lock.py:62` and `:64`).

- **Cause.** `_clean_args` hides secret values before a command goes into the lock file and its log. Inside a quoted text its two expressions
  could read a backslash in two ways (`\\.` or `[^"]`). Without a closing quote the time doubled with each pair: 22 pairs took 0.32 s.
- **Second effect, found by the new test.** A quoted value with an escaped quote and no later closing quote was hidden only in part.
- **Reach.** Local only: the text is the command that the operator or a worker starts. No sign that a real value was written.
- **Fix.** A backslash is read together with the next character, in one way only. An open quote hides everything to the end.
- **Tests.** `test_an_open_quote_with_many_backslashes_is_cleaned_quickly`, `test_quoted_values_with_backslashes_stay_hidden`; both red before the fix.
