# The Argo CD rotator writes an empty password hash and reports success

**Status:** LANDED, 2026-12-28, `e3cf80c6` (with the rotator fix, by Luna; checked by the security agent and Claude)
**Priority:** P2 (a run by hand of the rotation repairs the login)
**Introduced by:** `fd281c85` (v1.24.0)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-28 (the monthly run, next 2027-01-01, after a hub deploy)
**Prior art:** exact slug: none; the similar-docs search had no credential on this machine

When the tool that makes the bcrypt hash gave nothing, `argocd-credential-rotator` still wrote the empty hash and ended with exit code 0. The admin login of Argo CD then stops working and nobody is told.

**Fix:** an empty hash ends the job with exit code 1 before anything is changed. Test: `scripts/tests/plugins/rotator_argv.bats` (a failure at each call).

**Seen in practice:** never; found on 2026-12-28 by the comparison of the old and the new script.
