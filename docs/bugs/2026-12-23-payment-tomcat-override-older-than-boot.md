# Bug: payment image has a CRITICAL Tomcat CVE because our own version override is now the old version

**Status:** LIVE-VERIFIED 2026-12-24 21:34 PST — payment `main` `66ef09a1` (PR #108, merged by the operator 2026-12-23); PT-E1 passed (effective POM: Tomcat 11.0.30; the version check is red on the old `main`); PT-E2 passed (CI green on `ff3e8b6d`; Neon review of the PR: approve, `docs/reviews/2026-12-23-payment-pr108-neon.md`); the scan of the new image in the CI of `main` (run 51382896711) shows 0 CRITICAL and 0 in all Tomcat files; PT-E3 passed (see Live). Spec rev 2, reviewed by Neon (`docs/reviews/2026-12-23-payment-tomcat-neon.md`)
**Priority:** P2 (proposed; a security finding is never below P2)
**Introduced by:** payment `61081202` (PR #86, 2026-10-09): it sets `tomcat.version` to 11.0.26 by hand
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Fix commit:** 66ef09a184cf167d3407539078774db4180e5027
**Live evidence:** 2026-12-24 · run cve-auto-1798175980 · env hostinger · scenario payment-image-rollout · commit 66ef09a184cf167d3407539078774db4180e5027 · proves fix
**Live (PT-E3):** 2026-12-24 21:34 PST, Claude, read-only on the hub (m5): Hostinger runs `sha256:fd7fa3c71492…`, pod ready, 0 restarts; Trivy report of 05:28:41Z shows 0 CRITICAL and 1 HIGH (CVE-2026-59284, own bug doc); no `TrivyCriticalVulnerabilityDetected` alert names payment any more. The nightly scan of 12-24 01:00 had refused the image because the report it compared with was older; the scan of 21:19 promoted it.
**Intent approval words:** "yes" (operator, 2026-12-23, to the approval card: PT-E1, PT-E2, PT-E3, Luna starts and Claude opens the PR)
**Intent approved:** operator, 2026-12-23
**Prior art:** docs/bugs/2026-10-02-payment-image-tomcat-critical-cves-bom-lags.md (exact identifier) — recurrence recorded there; that fix added the overrides, this one removes them; similarity search not run
**Repo:** `wilddog64/shopping-cart-payment`, branch `fix/boot-4.1.4-drop-overrides` from `origin/main`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude; **Merge:** operator

## Facts (2026-12-23)

1. Hostinger VulnerabilityReport of 09:07:25Z: `tomcat-embed-core` 11.0.26, CRITICAL CVE-2026-118028, fixed in 11.0.29.
2. `pom.xml` on `main`: Spring Boot 4.1.2, and five overrides with two comments (lines 27-35; line 26, `testcontainers.version`, is not one of them and stays). A rebuild cannot change them, so the automatic remediation cannot fix this.
3. Maven Central, `spring-boot-dependencies`:

| Property | Override now | Boot 4.1.2 | Boot 4.1.4 |
|---|---|---|---|
| `tomcat.version` | 11.0.26 | 11.0.27 | 11.0.30 |
| `jackson-bom.version` | 3.1.7 | 3.1.7 | 3.1.9 |
| `jackson-2-bom.version` | 2.21.7 | 2.21.7 | 2.21.9 |
| `rabbit-amqp-client.version` | 5.34.0 | 5.30.0 | 5.37.1 |
| `httpcore5.version` | 5.4.4 | 5.4.4 | 5.4.4 |

4. Spring Boot 4.2 is not the fix now. Open PR #105 (Dependabot, 4.2.0) keeps `tomcat.version` 11.0.26, and the app does not start: `NoClassDefFoundError: org/springframework/amqp/rabbit/connection/ConnectionFactory` in `connectionManagerWithoutVault` of our library `rabbitmq-client` 1.1.0 (CI run 47317220663). 4.2.0 manages Tomcat 11.0.27; 4.2.1 manages 11.0.30. The move to 4.2 is a separate task that starts with `rabbitmq-client`.

## Change (`pom.xml` and `CHANGELOG.md` only)

1. Parent `spring-boot-starter-parent` 4.1.2 → 4.1.4.
2. Remove the five overrides of fact 3 and their two comments.
3. `CHANGELOG.md`: one line.

If a test or the build fails with 4.1.4, stop and report the error. Do not choose other versions.

## Files

| File | Change |
|---|---|
| `pom.xml` | points 1 and 2 |
| `CHANGELOG.md` | point 3 |

## Gate

The worker has no network, so it cannot run Maven: it makes the two edits and shows the diff. Claude runs points 1 and 2 on the host; CI runs point 4.

1. With JDK 21: `./mvnw -q -B help:effective-pom -Doutput="$TMPDIR/eff.xml"` (without `-Doutput` the command prints nothing). `eff.xml` has `tomcat.version` 11.0.30, `jackson-bom.version` 3.1.9, `jackson-2-bom.version` 2.21.9, `rabbit-amqp-client.version` 5.37.1 and `httpcore5.version` 5.4.4.
2. Compare each property that `pom.xml` sets with the property of the same name in `spring-boot-dependencies` of the parent version. None is lower. The same check on `main` is red: 11.0.26 < 11.0.27.
3. The diff has only the two files.
4. CI on the pushed branch is green, then CI on the PR is green, also **Image Build Check**: it runs only on a PR. The unit and integration test counts are not lower than on `main`.

## What NOT to do

- No other version change, no code change, no change of a workflow. No suppression of a CVE.
- Do not merge or change PR #105. Do not push to `main`. Do not skip hooks.

## Rollout

The operator merges. `main` builds the new image, and Trivy scans it. Claude reads the scan table right after the merge: if the new image has a finding that the current image does not have, the nightly job refuses it (`app-cve-scan.sh:1081`). The nightly `app-cve-scan` on the hub then deploys the cleaner image to Hostinger without a new approval, as it does today. Claude reads the new VulnerabilityReport. PR #105 waits for the separate 4.2 task (target 4.2.1).

## Acceptance

```yaml
must:
  - id: PT-M1
    text: The payment image has Tomcat 11.0.29 or higher and no CRITICAL CVE.
must_not:
  - id: PT-N1
    text: A hand-set version in pom.xml is lower than the version that Spring Boot manages.   # red on main today
evidence:
  - id: PT-E1
    proves: [PT-M1, PT-N1]
    mode: offline
    intent: "Claude makes a list of the versions that the build uses. Tomcat is 11.0.30. No version that we set by hand is older than the version of Spring Boot."
  - id: PT-E2
    proves: [PT-M1]
    mode: offline
    intent: "All payment tests pass on GitHub with the new versions, and the image builds."
  - id: PT-E3
    proves: [PT-M1]
    mode: live
    intent: "After you merge, Claude reads the scan report of the payment service on Hostinger. It shows no critical CVE, and the alert stops."
interface:
  - "ghcr.io/wilddog64/shopping-cart-payment image"
```
