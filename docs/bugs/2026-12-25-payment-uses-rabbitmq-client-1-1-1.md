# Bug: payment still uses rabbitmq-client 1.1.0 (part B of the spring-cloud CVE)

**Status:** LANDED — `c06b79b`, https://github.com/wilddog64/shopping-cart-payment/pull/112, all checks green, Neon approves (`docs/reviews/2026-12-25-payment-pr112-neon.md`), merged by the operator as `c73069da`; SB-E1 and SB-E2 passed 2026-12-25 with the published library: 143 tests, `spring-cloud-context` 5.0.6 one time, 0 HIGH or CRITICAL; SB-E3 waits for the nightly rollout
**Priority:** P2 (as the parent)
**Introduced by:** rabbitmq-client-java `572b783` (1.1.0), see the parent
**Should have been caught by:** none (the CVE is newer than the change)
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-25
**Prior art:** `docs/bugs/2026-12-23-payment-image-high-cve-spring-cloud-context.md` — the parent; this is its second part
**Parent:** `docs/bugs/2026-12-23-payment-image-high-cve-spring-cloud-context.md` (CVE-2026-59284); part A is merged (`c0010912`)
**Repo:** `wilddog64/shopping-cart-payment`, branch `fix/rabbitmq-client-1.1.1` from `origin/main`
**Approval:** operator, 2026-12-25: "go ahead" to "Shall I start now on fixing CVE-2026-59284 in the payment service, up to a finished pull request for you to merge?"
**Intent approval words:** "go ahead" (operator, 2026-12-25, to the question in the Approval line; it covers SB-E1 and SB-E2; the merge and the live check stay with the operator)
**Intent approved:** operator, 2026-12-25
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude; **Merge:** operator

## Facts

1. `pom.xml:22` sets `rabbitmq-client.version` 1.1.0. It is the only place that chooses the version; `CHANGELOG.md:27` is history and stays.
2. Measured in a copy (2026-12-25): with 1.1.0 the finished jar has `spring-cloud-context` 5.0.2 and Trivy shows 1 HIGH; with 1.1.1 it has 5.0.6 and Trivy shows 0 HIGH and 0 CRITICAL. 143 tests passed.
3. Open pull requests #111 (Spring Boot 4.2.1) and #106 (Go) are not part of this change.

## Change

1. `pom.xml:22`: 1.1.0 to 1.1.1.
2. `CHANGELOG.md`, under `[Unreleased]`, `### Fixed`, first entry: `rabbitmq-client` 1.1.1, which brings `spring-cloud-context` 5.0.6 in place of 5.0.2 and clears CVE-2026-59284 (HIGH).

## Files

| File | Change |
|---|---|
| `pom.xml` | point 1 |
| `CHANGELOG.md` | point 2 |

## Gate

The worker has no network, so it makes the two edits and shows the diff. Claude runs the rest with JDK 21.

1. `mvn -B test` with the published 1.1.1: 143 tests, 0 failed.
2. The finished jar has `spring-cloud-context` 5.0.6 one time, and Trivy shows 0 HIGH and 0 CRITICAL.
3. CI of the pull request is green on its last commit, also Image Build Check.

## What NOT to do

- No other version, no code, no workflow. Do not touch #111 or #106. Do not push to `main`. Do not skip hooks.

## Rollout

The operator merges. `main` builds and scans the image. The nightly scan job rolls the cleaner image out to Hostinger as it does today; Claude reads the new report there.

## Acceptance

```yaml
must:
  - id: SB-M1
    text: The payment image has no HIGH or CRITICAL CVE that comes from spring-cloud-context.
must_not:
  - id: SB-N1
    text: The finished payment jar contains spring-cloud-context 5.0.2 or lower.   # red on main today
evidence:
  - id: SB-E1
    proves: [SB-M1, SB-N1]
    mode: offline
    intent: "Claude builds payment with the published library and looks into the finished package. The repaired version is in it, and the scan finds no high or critical hole."
  - id: SB-E2
    proves: [SB-M1]
    mode: offline
    intent: "All payment tests pass, and GitHub builds the image."
  - id: SB-E3
    proves: [SB-M1]
    mode: live
    intent: "After your merge and the nightly rollout, Claude reads the scan report of payment on Hostinger. The hole is gone."
interface:
  - "ghcr.io/wilddog64/shopping-cart-payment image"
```
