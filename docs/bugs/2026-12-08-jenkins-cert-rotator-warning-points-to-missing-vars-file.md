# Jenkins cert-rotator warning tells the operator to edit a file that does not exist

**Status:** CLOSED — won't-fix, the feature or model is retired (operator, groom 2026-12-13 ("go with your suggestion")); reopen with a Recurrence section if it matters again
**Priority:** P3 (proposed) — Jenkins is deprecated and off by default
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** close, won't-fix — operator, groom 2026-12-13 ("go with your suggestion")
**Prior art:** exact-slug and identifier greps (docs/bugs, docs/issues): none; `make find-similar-docs` not run (m4, no local index)
**Filed:** 2026-12-08

## What happened

Found by the 2026-12-08 documentation audit. `scripts/plugins/jenkins.sh:644` warns "Set JENKINS_CERT_ROTATOR_IMAGE or
edit scripts/etc/jenkins/jenkins-vars.sh". `scripts/etc/jenkins/` has no `jenkins-vars.sh`; the variables live in
`scripts/etc/jenkins/vars.sh`. `docs/api/vault-pki.md` cited the same dead path (doc fixed 2026-12-08).

## Fix options (for triage)

Point the message at `scripts/etc/jenkins/vars.sh`, or drop with the Jenkins removal if that is planned.
