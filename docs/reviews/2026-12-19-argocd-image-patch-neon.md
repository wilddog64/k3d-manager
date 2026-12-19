# Neon blind review — Argo CD security patch by image tag, rev 1 (2026-12-19)

Reviewer: `gemini-4-neon-medium`, dispatch `review-argocd-patch-neon`, read only. Verdict: READY WITH FIXES. Summary by Claude; each claim was checked in the code, all were taken.

| # | Severity | Finding | Rev 2 |
|---|---|---|---|
| 1 | blocking | The command waits for Dex, which we disable: every upgrade would end in failure after 10 minutes; the parts to check were not named | Dex only when present; five parts named; test 8, U-h |
| 2 | blocking | The result of `helm upgrade` is ignored; some failures stop without the way back | Test 9, U-i |
| 3 | blocking | Inline test stubs and a pinned dry-run line were not covered | Files, change 3 |
| 4 | blocking | The same chart counts as a downgrade; `appVersion` may be quoted | Change 2, U-j |
| 5 | should | An empty override was overwritten | `${VAR-…}` |
| 6 | should | The tag check was not shared, and not tested on the helm functions | One helper, test 5 |
| 7 | should | Readers missing; Argo CD on app clusters not named | Contract readers, out of scope |

Confirmed: chart 10.10.5 with v3.5.13 is safe (no CRD, RBAC, Redis or config change in v3.5.6 to v3.5.13).
