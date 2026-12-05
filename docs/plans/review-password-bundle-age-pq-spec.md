# Blind spec review brief — password-bundle rejects age 1.4.0 post-quantum keys (P1 fix)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; medium risk) · round 2: review rev 2 of the spec; check that each rev 1 finding is fixed and that nothing new broke
**Repo / branch:** k3d-manager, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "fix P1 in v1.48.0" (the fix and its review; the spec's E1 intent goes to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-04-password-bundle-rejects-age-1-4-post-quantum-keys.md`, `scripts/plugins/password_bundle.sh`, `scripts/tests/plugins/password_bundle.bats`, `docs/howto/service-password-travel-bundle.md` | read only |

## What to review

The fix spec in `docs/bugs/2026-12-04-password-bundle-rejects-age-1-4-post-quantum-keys.md` (sections "Fix spec" and
"Acceptance"), against `scripts/plugins/password_bundle.sh` and `scripts/tests/plugins/password_bundle.bats`.

## Questions

1. Does the change fix the symptom on age 1.4.0, using the proof the spec quotes (age v1.4.0 source, live probes)?
   Is "classic keys only" safe, given that age refuses to mix the two kinds?
2. The fallback from `age-keygen -pq=false` to plain `age-keygen`: can it ever store a post-quantum identity, leak the
   identity (argv, file, terminal, `set -x`), or hide a real failure? Is the check-before-Keychain order right?
3. Is each stub faithful to the real tool's behaviour (age 1.4.0 and 1.1.1)? Does each new test have an assertion that
   can fail? Does N1 go red on pre-fix code? Is a must or must_not missing?
4. Are the Files and Contract readers complete? Find any reader the spec missed (grep for `age-keygen`, `age1`, the
   Keychain service name).

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line or spec
section, the problem and a concrete fix. No praise.
