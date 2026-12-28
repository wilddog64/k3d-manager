# Scripts that run inside pods pass tokens and passwords as process arguments

**Status:** LANDED, 2026-12-28, `e3cf80c6`; fix spec `docs/plans/in-pod-rotators-secrets-out-of-argv.md` (security agent, 2026-12-27); the deprecated Jenkins `cert-rotator.sh` stays as it is: not fixed, deprecated (operator, 2026-12-27)
**Priority:** P2 (proposed; security, so not parked below P2)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Secrets in in-pod argv expose credentials to same-pod or node readers; pod PID isolation limits immediate exposure."
**Branch:** none, security track
**Triage:** security track, no release — operator, groom 2026-12-27 ("yes, and we can pass security to 4.8"): the security agent (Opus 4.8) writes the fix spec
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-28 (RA-E2: one watched rotation; the jobs run on the 1st, never deploy this on the 31st)
**Prior art:** `docs/bugs/2026-12-13-keycloak-admin-login-in-curl-argv.md` and `docs/bugs/2026-12-13-vault-seed-puts-secret-values-in-argv.md` — same class, Mac-side scripts; operator scope card 2026-12-21 ("Group 1 now (Recommended)") moved the in-pod group here

## What happens (from the code, found by Neon `review-batch2-argv-neon`, 2026-12-21; not seen live)

- `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml:109`, `:111`, `:114-115`, `:120-121`;
  `keycloak-credential-rotator.yaml:75`, `:77`, `:83`, `:85`, `:91`, `:94`, `:96`, `:120`, `:122-123`;
  `argocd-credential-rotator.yaml:112`, `:124`, `:126`, `:133`, `:136`: in-pod `curl -H` / `-d`, `jq --arg`, `kubectl patch -p`
  with Vault tokens, service-account JWTs and passwords.
- `scripts/etc/argocd/platform-ops/notify.sh:39`, `:65`: `-H "Authorization: Bearer ${SENDGRID_API_KEY}"`, `-d "${_PD_PAYLOAD}"`
  (PagerDuty routing key).
- `scripts/etc/jenkins/cert-rotator.sh:266`, `:270-271`, `:293` (Jenkins is deprecated): `jq --arg jwt`, `--data`, `X-Vault-Token`.

Inside a pod the process list is the pod's own (no host PID namespace), so another tenant on the Mac cannot read these
with `ps`. A process in the same pod, a debug container, or a node-level reader can. Line numbers not checked one by one
by Claude.

## Fix options (for triage)

1. Same helpers as batches 2a–2c (secret header from a 600 file through `-H @file`, bodies through stdin), applied to the
   pod scripts.
2. Close as accepted risk for pods without shared PID namespace, recorded with the reason.

## Also found, 2026-12-27

The Slack webhook address is a credential and stands in arguments in all three rotators (part of the spec) and in `scripts/etc/ldap/ldap-password-rotator.yaml.tmpl:200`, `:206` (not part of it, open).
