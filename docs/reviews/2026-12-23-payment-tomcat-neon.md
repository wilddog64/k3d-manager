# Review: payment Tomcat fix spec, Neon, 2026-12-23

### Review: [2026-12-23-payment-tomcat-override-older-than-boot.md](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md)

**Host verified:** `m4-air.local` (`hostname && uname -n`).  
**Files changed:** none (read-only review; `git status --short` is empty). No credentials/tokens added; no tests deleted or weakened.

---

### Findings (spec defects to fix before dispatch)

#### 1. Blocking — Gate 1 command prints 0 bytes because `-q` suppresses stdout without `-Doutput`
- **Location:** [2026-12-23-payment-tomcat-override-older-than-boot.md:33](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md) (`## Gate`, item 1)
- **Defect:** Gate 1 specifies `./mvnw -q -B help:effective-pom` (JDK 21) to show the Boot 4.1.4 versions. Because `maven-help-plugin:effective-pom` emits the effective POM via `INFO` logging when `output` is omitted, `-q` suppresses the entire output and exits `0` with **empty stdout**.
- **How to show it:** Run with JDK 21 against `origin/main:pom.xml` (tested in a scratch dir using `/opt/homebrew/opt/openjdk@21` and `mvn -o -q -B -Daether.syncContext.named.factory=noop help:effective-pom` -> `RC=0`, 0 bytes; adding `-Doutput="$SCRATCH/eff.xml"` -> `RC=0`, 364,512 bytes containing `<properties>` and `<dependencyManagement>`). Compare with the prior-art spec [2026-10-02-payment-image-tomcat-critical-cves-bom-lags.md:54](../../docs/bugs/2026-10-02-payment-image-tomcat-critical-cves-bom-lags.md), which passed `-Doutput="$TMPDIR/eff.xml"`.
- **Fix:** Add `-Doutput="$TMPDIR/eff.xml"` (and state the `grep` on `$TMPDIR/eff.xml`), or drop `-q`.

#### 2. Blocking — Fact 2 line range (`lines 26-35`) includes `<testcontainers.version>`
- **Location:** [2026-12-23-payment-tomcat-override-older-than-boot.md:15](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md) (`## Facts`, item 2)
- **Defect:** Fact 2 states `five overrides (lines 26-35)`, but on `shopping-cart-payment` `origin/main:pom.xml`, line 26 is `<testcontainers.version>2.0.5</testcontainers.version>` (referenced explicitly at `pom.xml:162,168,174`), which is not one of the five overrides in Fact 3. The two CVE comments and five overrides are **lines 27-35** (`pom.xml:27-35`). Following `26-35` literally would remove `<testcontainers.version>` contrary to `## Change` item 2 and `## What NOT to do`.
- **How to show it:** `git -C /Users/cliang/src/gitrepo/personal/shopping-carts/shopping-cart-payment show origin/main:pom.xml | nl -ba | sed -n '25,36p'` shows line 26 is `<testcontainers.version>2.0.5</testcontainers.version>` and lines 27-35 are the two comments and five overrides (`rabbit-amqp-client.version`, `httpcore5.version`, `jackson-2-bom.version`, `tomcat.version`, `jackson-bom.version`).
- **Fix:** Change `(lines 26-35)` to `(lines 27-35)`. (Note: `spring-boot-dependencies:4.1.4` also manages `testcontainers.version` at `2.0.5`, so keeping line 26 does not violate `PT-N1` on 4.1.4.)

#### 3. Blocking — Acceptance (`PT-E1` / `PT-E2`) and Gate 3 wording/coverage gaps
- **Location:** [2026-12-23-payment-tomcat-override-older-than-boot.md:35](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md) (`## Gate`, item 3) and [lines 54-66](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md) (`## Acceptance`)
- **Defects:**
  1. **`PT-E1` intent contradicts Fact 3 on `httpcore5.version`:** `PT-E1` says `"Tomcat is 11.0.30, and the five old versions are gone."` ([line 60](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md)). Per Fact 3 ([line 24](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md)), `httpcore5.version` is `5.4.4` both before and after, so `5.4.4` is not gone — only the five *override entries* in `pom.xml` (and the four older versions `11.0.26`, `3.1.7`, `2.21.7`, `5.34.0`) are gone. Reword `PT-E1` to match Gate 1's precision.
  2. **`PT-E1` does not specify how `PT-N1` is checked (including red on `main`):** `PT-N1` is `"A hand-set version in pom.xml is lower than the version that Spring Boot manages"`. Checking only the five resolved versions in `effective-pom` does not compare every remaining hand-set property in `pom.xml` (such as `testcontainers.version`) against the parent Boot BOM, nor show `PT-N1` red on `main` (which requires comparing `pom.xml` against `spring-boot-dependencies:4.1.2`, where `11.0.26 < 11.0.27`). Add an explicit check comparing `pom.xml` properties against `spring-boot-dependencies` to `PT-E1` / Gate 1.
  3. **Gate 3 ("CI on the pushed branch") skips `image-build-check`:** In `origin/main:.github/workflows/ci.yaml:172-175`, `image-build-check` is gated by `if: github.event_name == 'pull_request'`. A branch push only runs `lint`, `build`, `integration-test`, and `security-scan` (which has `continue-on-error: true`, `ci.yaml:161`), and skips the Alpine `Dockerfile` build (`mvn package` + `-Djarmode=tools`, `Dockerfile:10,18,29,33`). Gate 3 / `PT-E2` should require `image-build-check` to be green on the PR before merge (not just the branch push).

---

### Answers to the five review questions

1. **Facts and version table (checked directly against Maven Central `repo1.maven.org`):**
   - **Table in Fact 3 is 100% accurate.** Verified directly from `spring-boot-dependencies-4.1.2.pom` and `spring-boot-dependencies-4.1.4.pom` on Maven Central:
     - `tomcat.version`: override `11.0.26` (`pom.xml:34`), Boot 4.1.2 `11.0.27`, Boot 4.1.4 `11.0.30` (latest `11.0.x` on Central; fixes CVE-2026-118028, which affects `<= 11.0.27` and is fixed in `11.0.29`).
     - `jackson-bom.version`: override `3.1.7` (`pom.xml:35`), Boot 4.1.2 `3.1.7`, Boot 4.1.4 `3.1.9`.
     - `jackson-2-bom.version`: override `2.21.7` (`pom.xml:31`), Boot 4.1.2 `2.21.7`, Boot 4.1.4 `2.21.9`.
     - `rabbit-amqp-client.version`: override `5.34.0` (`pom.xml:29`), Boot 4.1.2 `5.30.0`, Boot 4.1.4 `5.37.1`.
     - `httpcore5.version`: override `5.4.4` (`pom.xml:30`), Boot 4.1.2 `5.4.4`, Boot 4.1.4 `5.4.4`.
   - Boot `4.1.4` is the latest `4.1.x` on Maven Central. Fact 4 is also verified on Maven Central: Boot `4.2.0` manages Tomcat `11.0.27`, `4.2.1` manages `11.0.30`, and `spring-boot-amqp:4.2.0` replaced `spring-rabbit` with AMQP 1.0 (`spring-amqp-client` + `protonj2-client`), explaining the `NoClassDefFoundError` for `org/springframework/amqp/rabbit/connection/ConnectionFactory` in `rabbitmq-client:1.1.0`.
   - Introducing commit `61081202` (PR #86, 2026-10-09) verified via `git show 61081202`.
   - Only factual error: Fact 2's line range `26-35` (Finding 2; should be `27-35`). Live Hostinger VulnerabilityReport timestamp/contents in Fact 1 cannot be queried offline.

2. **Any other place setting one of the five versions:**
   - **No.** Checked `origin/main` across `pom.xml` (no `<dependencyManagement>`; no `<dependency>` or `<plugin>` pins any of the five), `Dockerfile`, `go/go.mod`, `go/Dockerfile`, `.github/workflows/*`, and `k8s/*`.
   - Transitive declarations (`spring-cloud-starter-vault-config:5.0.2` via `rabbitmq-client:1.1.0` declaring `httpcore5:5.3.6`/`httpclient5:5.5.2`, and `amqp-client:5.37.1` declaring optional `jackson-databind:2.22.4`) are overridden by parent `spring-boot-dependencies:4.1.4` `<dependencyManagement>` (`httpcore5:5.4.4`, `httpclient5:5.6.5`, `jackson-2-bom:2.21.9`).

3. **Does dropping an override lower a version, and can Boot 4.1.2 -> 4.1.4 or `amqp-client` 5.34 -> 5.37 break this code or `rabbitmq-client:1.1.0`?**
   - **No version is lowered:** all five either increase (`11.0.26 -> 11.0.30`, `3.1.7 -> 3.1.9`, `2.21.7 -> 2.21.9`, `5.34.0 -> 5.37.1`) or stay equal (`httpcore5` `5.4.4 -> 5.4.4`).
   - **No breaking change found for 4.1.2 -> 4.1.4 or `amqp-client` 5.34.0 -> 5.37.1:**
     - Boot 4.1.2 -> 4.1.4 is patch-only across Spring Framework (`7.0.10 -> 7.0.12`), Spring Security (`7.1.2 -> 7.1.4`), Spring AMQP/Rabbit (`4.1.2 -> 4.1.4`), Spring Data (`2026.0.2 -> 2026.0.4`), Hibernate (`7.4.13 -> 7.4.18.Final`), Micrometer (`1.17.2 -> 1.17.4`), Netty (`4.2.19 -> 4.2.22.Final`), and PostgreSQL (`42.7.14 -> 42.7.15`); Flyway (`12.4.0`), HttpClient5 (`5.6.5`), and Testcontainers (`2.0.5`) are unchanged.
     - `spring-boot-starter-amqp:4.1.4` -> `spring-boot-amqp:4.1.4` still depends on `spring-rabbit:4.1.4`, which itself declares `com.rabbitmq:amqp-client:5.37.1`.
     - `rabbitmq-client:1.1.0` (`rabbitmq-client-java` tag `v1.1.0`) has zero direct `com.rabbitmq.*` imports (it goes through Spring AMQP `CachingConnectionFactory`/`RabbitTemplate`/`SimpleMessageListenerContainer` and Jackson 2 `ObjectMapper`), and connects over plain AMQP port `5672` (`application.yml:7`, `k8s/base/deployment.yaml:75`) with no SSL configuration — so `amqp-client` 5.35–5.37 (security fixes CVE-2026-106123 / CVE-2026-106122 and TLS 1.3 preference in 5.37; breaking changes only start in `5.38.0`) does not break it.

4. **Can each evidence item prove its claim? Does `PT-N1` fail on `main` today?**
   - **`PT-N1` fails (is red) on `main` today:** `origin/main:pom.xml:10` uses Boot `4.1.2` (which manages `tomcat.version=11.0.27`), while `origin/main:pom.xml:34` pins `tomcat.version=11.0.26` (`11.0.26 < 11.0.27`).
   - **Evidence gaps:** see Findings 1 and 3 (`PT-E1` uses broken Gate 1 command, misstates `"five old versions are gone"`, and does not specify the `pom.xml`-vs-BOM check for `PT-N1`; `PT-E2`/Gate 3 on a pushed branch skips `image-build-check`; `PT-E3` is the live Hostinger VulnerabilityReport + alert check that actually proves `PT-M1`'s `"no CRITICAL CVE"` on the deployed image).

5. **Rollout and automatic deployment without a new approval ([app-cve-scan.sh](../../scripts/etc/argocd/platform-ops/app-cve-scan.sh)):**
   - **Verified accurate.** On merge to `main`, `ci.yaml:196-211` calls `build-push-deploy.yml@542bb011...`, which builds, scans with Trivy (`76-84`), pushes `:sha-<merge>` and `:latest` (`93-108`), and cosign-signs + attests by digest (`113-155`).
   - Nightly at `01:00 America/Los_Angeles` ([app-cve-scan-cronjob.yaml:40-41](../../scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml)), [app-cve-scan.sh](../../scripts/etc/argocd/platform-ops/app-cve-scan.sh) sees `_report_total > 0` (`:1016-1020`), resolves `:latest` -> `sha-<merge>` (`:532-563, 1022`), scans with Trivy `--ignore-unfixed` (`:206, 1042`), passes `_promotion_gates` (`COSIGN_VERIFY=1`, `:352-383`), and calls `_promote_image` (`:934-952`) -> `_pin_transaction write` (`:760-820`), which commits and pushes the new digest directly to `cve-pins/hub:pins.json` with no PR or approval gate, then triggers a hard refresh on `ubuntu-hostinger-shopping-cart-payment` (RBAC granted in [rbac.yaml:22-24,36](../../scripts/etc/argocd/platform-ops/rbac.yaml)). ArgoCD ApplicationSet [services-git.yaml:27-33,89-109](../../scripts/etc/argocd/applicationsets/services-git.yaml) then auto-syncs the new digest to Hostinger (confirmed live in `origin/cve-pins/hub:pins.json`, which already holds the 2026-12-20 pin for `shopping-cart-payment`).
   - **Operational note (non-blocking):** If the new image has `> 0` fixable HIGH/CRITICAL CVEs *and* any CVE ID not present in the currently deployed image, [app-cve-scan.sh:1081-1091](../../scripts/etc/argocd/platform-ops/app-cve-scan.sh) will refuse promotion (`reason=new-finding`); checking the post-merge CI Trivy table immediately after merge detects this without waiting for 01:00 PT.

---

### Verdict

**READY WITH FIXES** — fix Findings 1, 2, and 3 in [2026-12-23-payment-tomcat-override-older-than-boot.md](../../docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md) before sending intents to the operator and dispatching Luna.

