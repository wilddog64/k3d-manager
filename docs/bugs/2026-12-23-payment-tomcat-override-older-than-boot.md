# Bug: payment image has a CRITICAL Tomcat CVE because our own version override is now the old version

**Status:** OPEN — spec rev 1, 2026-12-23 (Claude); Neon review, then the operator's intents
**Priority:** P2 (proposed; a security finding is never below P2)
**Introduced by:** payment `61081202` (PR #86, 2026-10-09): it sets `tomcat.version` to 11.0.26 by hand
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-23
**Prior art:** docs/bugs/2026-10-02-payment-image-tomcat-critical-cves-bom-lags.md (exact identifier) — recurrence recorded there; that fix added the overrides, this one removes them; similarity search not run
**Repo:** `wilddog64/shopping-cart-payment`, branch `fix/boot-4.1.4-drop-overrides` from `origin/main`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude; **Merge:** operator

## Facts (2026-12-23)

1. Hostinger VulnerabilityReport of 09:07:25Z: `tomcat-embed-core` 11.0.26, CRITICAL CVE-2026-118028, fixed in 11.0.29.
2. `pom.xml` on `main`: Spring Boot 4.1.2, and five overrides (lines 26-35). A rebuild cannot change them, so the automatic remediation cannot fix this.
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

## Gate

1. `./mvnw -q -B help:effective-pom` (JDK 21) shows the versions of the Boot 4.1.4 column, and not one version of the override column that is different.
2. The diff has only the two files.
3. CI on the pushed branch: every job green; the unit and integration test counts are not lower than on `main`.

## What NOT to do

- No other version change, no code change, no change of a workflow. No suppression of a CVE.
- Do not merge or change PR #105. Do not push to `main`. Do not skip hooks.

## Rollout

The operator merges. `main` builds the new image, and Trivy scans it. The nightly `app-cve-scan` on the hub then deploys the cleaner image to Hostinger without a new approval, as it does today. Claude reads the new VulnerabilityReport. PR #105 waits for the separate 4.2 task (target 4.2.1).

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
    intent: "Claude makes a list of the versions that the build uses. Tomcat is 11.0.30, and the five old versions are gone."
  - id: PT-E2
    proves: [PT-M1]
    mode: offline
    intent: "All payment tests pass on GitHub with the new versions."
  - id: PT-E3
    proves: [PT-M1]
    mode: live
    intent: "After you merge, Claude reads the scan report of the payment service on Hostinger. It shows no critical CVE, and the alert stops."
interface:
  - "ghcr.io/wilddog64/shopping-cart-payment image"
```
