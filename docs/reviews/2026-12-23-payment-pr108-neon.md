# Neon review: shopping-cart-payment PR #108

Reviewer: `gemini-4-neon-high`, blind, 2026-12-23. PR head after the `main` update: `ff3e8b6d`. Links to local files removed.

### Review: `shopping-cart-payment` PR #108 (`origin/fix/boot-4.1.4-drop-overrides` / `623da65`, merged with `origin/main` at `ff3e8b6`)

Reviewed `git diff origin/main...origin/fix/boot-4.1.4-drop-overrides` in `/Users/cliang/src/gitrepo/personal/shopping-carts/shopping-cart-payment` against the local `spring-boot-dependencies:4.1.4` and `spring-boot-starter-parent:4.1.4` BOMs, `rabbitmq-client:1.1.0`, `src/`, `application.yml`, and `Dockerfile`.

---

#### 1. Does the change do what its CHANGELOG line says, and only that?

Yes.

- `git diff origin/main...origin/fix/boot-4.1.4-drop-overrides` touches only `CHANGELOG.md` (+1 line) and `pom.xml` (+1 / -10 lines).
- `CHANGELOG.md:6` states:
  > Upgrade Spring Boot to 4.1.4 and use its managed dependency versions, including Tomcat 11.0.30, to clear the critical Tomcat CVE.
- `pom.xml:10` bumps `org.springframework.boot:spring-boot-starter-parent` from `4.1.2` to `4.1.4`.
- `pom.xml` drops the five hand-set CVE override properties (and their two explanatory comments), all of which are matched or exceeded by `spring-boot-dependencies:4.1.4` (verified in `spring-boot-dependencies-4.1.4.pom`):
  - `tomcat.version`: `11.0.26` -> `11.0.30` (`spring-boot-dependencies-4.1.4.pom:215`)
  - `jackson-bom.version` (Jackson 3): `3.1.7` -> `3.1.9` (`spring-boot-dependencies-4.1.4.pom:83`)
  - `jackson-2-bom.version` (Jackson 2): `2.21.7` -> `2.21.9` (`spring-boot-dependencies-4.1.4.pom:82`)
  - `rabbit-amqp-client.version`: `5.34.0` -> `5.37.1` (`spring-boot-dependencies-4.1.4.pom:181`)
  - `httpcore5.version`: `5.4.4` -> `5.4.4` (`spring-boot-dependencies-4.1.4.pom:79`)
- None of the five dropped overrides regresses in version. (Pre-existing `<testcontainers.version>2.0.5</testcontainers.version>` at `pom.xml:26` is test-scoped and equals Boot 4.1.4's managed `2.0.5`, so it causes no mismatch or fault here.)

---

#### 2. Can a dependency in this `pom.xml` need one of the removed properties, or does something else in the repo use them?

No.

- **Repo references:** `git grep` across `origin/fix/boot-4.1.4-drop-overrides` (excluding `memory-bank/`) finds zero references to `rabbit-amqp-client.version`, `httpcore5.version`, `jackson-2-bom.version`, `tomcat.version`, or `jackson-bom.version` anywhere in `pom.xml`, `Dockerfile`, `Makefile`, `.github/workflows/`, `k8s/`, `src/`, or `go/`. The only occurrences are historical notes in `CHANGELOG.md:34,36,37`.
- **Dependency needs:** All five properties remain defined by `spring-boot-dependencies:4.1.4`, so dropping them from `pom.xml` only removes the overrides. Checking every dependency in `pom.xml`:
  - `com.shoppingcart:rabbitmq-client:1.1.0` depends on `spring-boot-starter-amqp` (Boot 4.1.4 manages `spring-amqp` `4.1.4` and `com.rabbitmq:amqp-client` `5.37.1` together), `com.fasterxml.jackson.core:jackson-databind` (resolved via Boot 4.1.4's `jackson-2-bom.version` = `2.21.9`, a patch bump from `2.21.7`), and `spring-cloud-starter-vault-config` (Spring Cloud `2025.1.3`, which supports Spring Boot `4.1.x` since `2025.1.2`; `httpcore5` remains `5.4.4`).
  - `spring-boot-starter-webmvc` gets patch upgrades for Tomcat (`11.0.26 -> 11.0.30`) and Jackson 3 (`3.1.7 -> 3.1.9`).
  - `com.stripe:stripe-java:34.1.0` and `com.paypal.sdk:checkout-sdk:2.0.0` (via `paypalhttp:2.0.0`) use Gson, not Jackson or `httpcore5`.
  - `com.bucket4j:bucket4j-core:8.10.1` has no runtime dependencies.

---

#### 3. Can the code or the configuration (`src/`, `application.yml`, `Dockerfile`) break at run time with Spring Boot 4.1.4 in a way that the tests do not show?

No real faults found for the `4.1.2 -> 4.1.4` patch upgrade + dropping the five overrides.

- **`Dockerfile`:** Already migrated to `-Djarmode=tools -jar target/*.jar extract --layers --launcher --destination extracted` (`Dockerfile:33`) with the four standard Boot 4.1 layer directories (`Dockerfile:48-51`) and `org.springframework.boot.loader.launch.JarLauncher` (`Dockerfile:72`). `eclipse-temurin:21-{jdk,jre}-alpine` matches `<java.version>21</java.version>`, and `spring-boot-starter-parent:4.1.4` adds no newer Maven version prerequisite. Tomcat's temp directory uses `/tmp`, which is mounted writable (`emptyDir`) in `k8s/base/deployment.yaml:160-166`.
- **`src/main/resources/application.yml`:** All Spring Boot properties (`spring.rabbitmq.*`, `spring.datasource.*`, `spring.jpa.hibernate.ddl-auto: validate`, `spring.jpa.properties.hibernate.dialect: org.hibernate.dialect.PostgreSQLDialect`, `spring.flyway.*` with Flyway `12.4.0`, `spring.security.oauth2.resourceserver.jwt.{issuer-uri,jwk-set-uri}`, `server.shutdown: graceful`, `management.endpoint.health.{show-details,probes.enabled}`, `management.health.{livenessstate,readinessstate}.enabled`, `management.prometheus.metrics.export.enabled`) remain valid in Spring Boot 4.1.4.
- **`src/main/java/`:** Production sources have no direct Jackson 2/3, Tomcat, `amqp-client`, or `httpcore5` API calls; they use standard Spring WebMVC, Spring Security 7.1.4 (`SecurityFilterChain`, `JwtAuthenticationConverter`, `@PreAuthorize`), JPA/Hibernate 7.4.18, Lombok (`1.18.48`), and `java.crypto` APIs. `RabbitMQClientAutoConfiguration` in `rabbitmq-client:1.1.0` already uses Boot 4's `org.springframework.boot.health.contributor.HealthIndicator`.

---

#### Faults Found

None.

---

### Verdict

**APPROVE**

---

### Completion Summary

- **Machine verified:** `m4-air.local`
- **Files changed:** None (read-only review per `review-2026-12-23-payment-pr108.md`)
- **Gates / working tree verification:** The spec defines no Rules gates (`## Files`: "Read only; the review writes nothing."). Clean working tree verified in both repositories (`git status --short` produced empty output with exit code `0`).
- **Shellcheck / tests / secrets:** No `.sh` files or source files were modified, no tests were deleted or weakened, and no credentials, tokens, or secrets were introduced. `memory-bank/` and `K3DM_*` / `TMPDIR` were left untouched.
