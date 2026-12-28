# Bug: payment image carries 3 CRITICAL Tomcat CVEs that the latest Spring Boot BOM does not fix

**Filed:** 2026-10-02
**Status:** LIVE-VERIFIED 2026-12-24 21:34 PST — the recurrence of 2026-12-23 (CVE-2026-118028) is repaired by `docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md` (payment PR #108); this document was left open by mistake, found by Neon's classification of 2026-12-27
**Fix commit:** 66ef09a184cf167d3407539078774db4180e5027
**Live evidence:** 2026-12-24 · run cve-auto-1798175980 · env hostinger · scenario payment-image-rollout · commit 66ef09a184cf167d3407539078774db4180e5027 · proves fix
**Priority:** P2 (proposed; a security finding is never below P2)
**Classified:** P1 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — differs from P2: "Live CRITICAL Tomcat CVE on deployed payment service; automatic remediation cannot fix the stale version pin."
**Previous status:** FIXED payment `90e3052` on `fix/payment-cve-bom-overrides` (Codex; Claude-verified: pom.xml only, effective-pom re-run shows all 5 fixed versions, branch CI 37068823246 green, 139 unit + 139 integration tests = main); PR #81 MERGED `2d9ec91`; Rollout steps 1-3 done 2026-10-02, step 4 pending sync
**Repo (work):** `wilddog64/shopping-cart-payment` (`~/src/gitrepo/personal/shopping-carts/shopping-cart-payment`)
**Branch (work repo):** `fix/payment-cve-bom-overrides`, from `origin/main`
**Spec branch:** `k3d-manager-v1.41.0`
**Found by:** hub Grafana "Firing Alerts by Category": Trivy CRITICAL on `wilddog64/shopping-cart-payment`, cluster `ubuntu-hostinger`
**Related:** `docs/issues/2026-08-30-payment-cve-remediation.md` (the earlier BOM bump; this is a recurrence with new CVEs)

## Symptom

The hostinger trivy-operator VulnerabilityReport for `payment-service` (image `sha-cced344…@sha256:50253e83…`), 2026-10-02:

| Package | Installed | Severity | Fixed in |
|---|---|---|---|
| org.apache.tomcat.embed:tomcat-embed-core | 10.1.55 | 3 CRITICAL (CVE-2026-65182, -65905, -68525) | 10.1.58 |
| com.fasterxml.jackson.core:jackson-core / jackson-databind | 2.21.4 | 5 HIGH | 2.21.7 |
| com.rabbitmq:amqp-client | 5.25.0 | 4 HIGH | 5.34.0 |
| org.apache.httpcomponents.core5:httpcore5 (+h2) | 5.3.6 | 2 HIGH | 5.4.3 |
| org.postgresql:postgresql | 42.7.11 | 1 HIGH | 42.7.12 |

## Root cause

All five come from the Spring Boot BOM. `pom.xml` has not changed since `cced344`, and `spring-boot-starter-parent`
**3.5.16 is the latest 3.5.x** on Maven Central. Its BOM pins exactly the vulnerable versions:
`tomcat.version 10.1.55`, `jackson-bom.version 2.21.4`, `rabbit-amqp-client.version 5.25.0`,
`httpcore5.version 5.3.6`, `postgresql.version 42.7.11` (confirmed locally with `help:effective-pom`). Re-pinning
the image to a newer build therefore changes nothing; the fix is BOM override properties, which the 2026-08-30
remediation already allowed for.

Separately, hostinger runs `cced344` because its digest pin
(`k3d-manager: services/shopping-cart-payment/kustomization.yaml:34`) is updated by hand and was last moved in
v1.37.0. That re-pin is Claude's downstream step (see Rollout), not part of this spec.

## Fix (payment repo, `pom.xml` only)

In the `<properties>` block. Old:
```xml
        <testcontainers.version>1.21.4</testcontainers.version>
    </properties>
```
New:
```xml
        <testcontainers.version>1.21.4</testcontainers.version>
        <!-- CVE overrides: Spring Boot 3.5.16 BOM still ships these vulnerable versions (Trivy, 2026-10-02).
             Drop each one once the parent BOM reaches it. -->
        <tomcat.version>10.1.60</tomcat.version>
        <jackson-bom.version>2.21.7</jackson-bom.version>
        <rabbit-amqp-client.version>5.34.0</rabbit-amqp-client.version>
        <httpcore5.version>5.4.4</httpcore5.version>
        <postgresql.version>42.7.13</postgresql.version>
    </properties>
```

No other file changes. No parent version change (3.5.16 is already the latest 3.5.x).

## Gate (paste output)

Use JDK 21: `export JAVA_HOME=/opt/homebrew/opt/openjdk@21` (`/usr/bin/java` is the macOS stub). The full Maven
build can't run locally (the private `rabbitmq-client` package needs GitHub Packages auth), but the effective POM can.

1. `./mvnw -q -B help:effective-pom -Doutput="$TMPDIR/eff.xml"` exits 0, and
   `grep -A1 -E '<artifactId>(tomcat-embed-core|jackson-databind|amqp-client|httpcore5|postgresql)</artifactId>' "$TMPDIR/eff.xml" | grep -o '<version>[^<]*' | sort -u`
   shows `10.1.60`, `2.21.7`, `5.34.0`, `5.4.4` and `42.7.13`, and none of `10.1.55`, `2.21.4`, `5.25.0`, `5.3.6`, `42.7.11`.
2. `git diff --stat origin/main` shows only `pom.xml`.
3. Push the branch. `ci.yaml` runs on the push; **Build and Test**, **Integration Tests**, **Checkstyle & SpotBugs**
   and **Security Scan** must all succeed. Report the run id and the unit-test count from the Build and Test log
   (`Tests run: N, Failures: 0`).

If the build fails because of the `httpcore5` 5.4 line (the BOM's `httpclient5` 5.5.2 was built against core 5.3.6),
stop and report the failing test or compile error; do not swap in other versions on your own.

## Definition of Done

- [ ] Fix applied exactly; only `pom.xml` changed
- [ ] Gates 1–3 output pasted
- [ ] Commit message: `fix(deps): override Tomcat, Jackson, amqp-client, httpcore5 and PostgreSQL to clear CRITICAL/HIGH CVEs`
- [ ] Pushed to `origin/fix/payment-cve-bom-overrides`; report `git rev-parse origin/fix/payment-cve-bom-overrides`

## What NOT to Do

- Do NOT create a PR; do NOT merge
- Do NOT skip pre-commit hooks (`--no-verify`)
- Do NOT modify files other than `pom.xml`
- Do NOT commit to `main`, and do NOT build off `fix/payment-java-response-gateway-transaction-id` (PR #80)
- Do NOT change the Spring Boot parent version
- Do NOT edit the k3d-manager pins or the memory-bank

## Rollout (Claude, after merge)

1. Wait for the `main` image `sha-<merge>`; confirm the CI Trivy scan is clean of these CVEs.
2. Re-pin hostinger: `services/shopping-cart-payment/kustomization.yaml` `digest` → the new image digest.
3. Bump the e2e substrate pin `scripts/etc/e2e/kustomization.yaml` (shared with the PR #80 follow-up).
4. Confirm the hostinger VulnerabilityReport shows 0 CRITICAL for `payment-service` and the Trivy alert clears.

## Rollout done (2026-10-02)

1. Main CI 37070809364 built and pushed `sha-2d9ec91` (`sha256:b722319ec749aa0756b1c87306a2c2372d0950d6159b4dbf4713bc956e3eead3`).
   Its Trivy scan no longer lists Tomcat, Jackson, amqp-client, httpcore5 or PostgreSQL. It does list a **new** finding:
   `io.netty` 4.1.135.Final (the Spring Boot 3.5.16 BOM `netty.version`) carries CVE-2026-75595 CRITICAL (fixed 4.1.137)
   and CVE-2026-59901 HIGH (fixed 4.1.136). Same root cause (BOM lags); the fix is one more override,
   `<netty.version>4.1.138.Final</netty.version>` (latest 4.1.x on Central). Not part of this spec.
2. Hostinger digest re-pinned to `sha256:b722319e…`.
3. e2e `newTag` bumped to `sha-2d9ec91…` (it also carries #79; the Java `gatewayTransactionId` fix is PR #80, still open).
4. Pending: the hostinger VulnerabilityReport will show 1 CRITICAL (netty) until the netty override lands, so the Trivy alert will not clear yet.

### The git re-pin is shadowed by the CVE promoter's live override

After `eba1c0a8` synced, hostinger still ran `sha256:50253e83…`. `kubectl kustomize services/shopping-cart-payment`
renders the new digest, but the Application `ubuntu-hostinger-shopping-cart-payment` carries
`spec.source.kustomize.images: [ghcr.io/wilddog64/shopping-cart-payment=…:sha-cced344…@sha256:50253e83…]`.
The `kubectl-patch` manager wrote it on 2026-09-24 (`_promote_image` in `scripts/etc/argocd/platform-ops/app-cve-scan.sh`).
`services-git` lists `.spec.source.kustomize.images` in `ignoreApplicationDifferences`, so the AppSet never clears it.
The promoter will not replace it either, because `sha-2d9ec91` still has the netty CRITICAL.
A hard refresh does not help, and ArgoCD reports Synced/Healthy throughout.

Operator step (Claude's patch was denied): set the override to the new image, in the promoter's own format:
`kubectl -n cicd patch applications.argoproj.io ubuntu-hostinger-shopping-cart-payment --type merge -p '{"spec":{"source":{"kustomize":{"images":["ghcr.io/wilddog64/shopping-cart-payment=ghcr.io/wilddog64/shopping-cart-payment:sha-2d9ec91cd1dbcb7ed122a4e521fbe4d81675c700@sha256:b722319ec749aa0756b1c87306a2c2372d0950d6159b4dbf4713bc956e3eead3"]}}}}'`

Design gap, to be filed separately: any manual git digest re-pin is silent and inert while a promoter override exists.

## Recurrence 2026-12-23: CVE-2026-118028, the override itself is now the old version

- **Alert:** `TrivyCriticalVulnerabilityDetected`, `wilddog64/shopping-cart-payment`, cluster `ubuntu-hostinger`, firing 2026-12-23 (read-only, hub Prometheus, about 06:50 PST).
- **Finding:** VulnerabilityReport of 2026-12-23T09:07:25Z: `tomcat-embed-core` 11.0.26, CRITICAL CVE-2026-118028, fixed in 11.0.29. Deployed image `sha256:d7a1bc4a…`.
- **Cause:** `pom.xml:34` on payment `main` sets `<tomcat.version>11.0.26</tomcat.version>` (`61081202`, 2026-10-09, PR #86). A rebuild cannot change a pinned version.
- **Automatic remediation:** job `cve-auto-1798017864` found no better candidate (`reason=same-image`) and started a rebuild; the rebuild (CI run 51298896349, `22443bba`) passed at 2026-12-23T09:32Z, with the same pin. Its image was not scanned here.
- **Open PR #105** (Spring Boot 4.2.0) does not change the pin, and its build fails.
- **Versions on Maven Central, 2026-12-23:** Tomcat 11.0.29 and 11.0.30 exist. Spring Boot 4.1.4 manages Tomcat 11.0.30; 4.1.2 (in use), 4.1.3 and 4.2.0 manage 11.0.27, which is not fixed.
- **Fix options:** (1) set the override to 11.0.30; (2) move Spring Boot to 4.1.4 and remove the override, so that the pin cannot become old again. The Jackson override (`3.1.7`) needs the same check.
