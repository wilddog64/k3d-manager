# Neon blind review — paper-cut hook timing test, fix spec rev 1 (2026-12-19)

Reviewer: `gemini-4-neon-medium`, dispatch `review-papercut-timing-neon`, read only. Verdict: READY WITH FIXES, 0 blocking. Summary by Claude; all taken in rev 2.

- The bare start must be checked to succeed, or a typo would give a wrong baseline.
- The outlier case needs its other nine values (105 / 35), so that it tests the ratio.
- Guard against lists of different length and a bare time of 0. One line number was wrong.

Confirmed: the ratio and the limit of 4.0 fit the measurements; all named cases are right; both mutants are caught. Two accepted limits are in the spec.
