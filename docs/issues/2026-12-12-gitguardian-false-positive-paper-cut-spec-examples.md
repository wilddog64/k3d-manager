# GitGuardian False Positive: made-up credentials in the paper-cut loop specs and reviews

**Date:** 2026-12-12
**Status:** FALSE POSITIVE — nothing to rotate; resolve the 3 incidents in the GitGuardian dashboard (operator)
**GitGuardian:** 3 secret incidents (2 "Generic CLI Secret", 1 "Username Password" in a `curl` command), detected 07:39 PT, alert 07:48 PT
**Flagged commits:** `6ef98145` (paper-cut loop rev 2 specs), `ecb89382` (paper-cut loop rev 1 blind reviews in `docs/assets/`)
**Branch:** `k3d-manager-v1.50.0`

---

## What was flagged

Both commits document a defect: `scrub_credentials` does not redact opaque values after `--password`, `--token`,
`-u user:pw`, `PASS=` and similar. The specs and the two reviews show that defect with **made-up example values**
(for example a `curl -u admin:<made-up>` line and `k3dm-demo --token <made-up>`), which are exactly the shapes
GitGuardian's generic CLI secret and username-password detectors look for.

## How it was checked (Claude, m4, 2026-12-12, no value printed)

- Every value after a credential flag or key in the added lines of both commits was classified by script against the
  set of placeholders the reviewers used (`hunter2…`, `madeup…`, `<…>`, `***REDACTED***`). All matched except two.
- Those two, by shape and context only: one is the literal `...` (an ellipsis in prose); the other is a 10-letter
  upper-case word that Astra typed into its own sandboxed Python experiment (`codex.log` of run `review-paper-cut-astra`,
  test case labelled "space flag") and called "synthetic" in its report. The reviewer ran read-only with no Keychain
  or network access, so it could not have seen a real credential.
- No real credential used by this project has these shapes (Vault, GitHub, Slack and cloud tokens all carry fixed
  prefixes or lengths that none of these match).

**Conclusion:** test data. Nothing was exposed and nothing needs rotating.

## Resolution

- Operator: mark the 3 incidents as false positive ("test credential") in the GitGuardian dashboard.
- Not added to `.gitguardian.yaml`: `ignored_matches` needs the hash ggshield computes for each match, and an
  `ignored_paths` entry for `docs/` would hide real leaks in docs. Leave the file unchanged.
- Going forward: specs and reviews show credential examples as `<made-up>` or `<value>` placeholders, never a
  realistic-looking literal; tests build such values at runtime, as they already do for token shapes. The paper-cut
  loop rev 3 and child D follow this.
