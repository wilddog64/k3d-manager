# Neon review: payment PR 112, rabbitmq-client 1.1.1

**Status:** APPROVE, no faults, 2026-12-25 (`gemini-4-neon-medium`, blind, on `c06b79b`)

## Code Review: `shopping-cart-payment` `origin/fix/rabbitmq-client-1.1.1` (`c06b79b`)

**Target:** `/Users/cliang/src/gitrepo/personal/shopping-carts/shopping-cart-payment`, `origin/main..origin/fix/rabbitmq-client-1.1.1` (`71fbf6b..c06b79b`).

### 1. Does the change do what its CHANGELOG entry says, and only that?
**Yes.** The diff touches only two lines across two files:
- `pom.xml:22`: `<rabbitmq-client.version>1.1.0</rabbitmq-client.version>` -> `1.1.1` (consumed at `pom.xml:78`).
- `CHANGELOG.md:6`: adds the `### Fixed` bullet under `## [Unreleased]`.

Verified transitive resolution from `rabbitmq-client-java` (`origin/main`, `c001091`) and the cached POMs in `~/.m2/repository`:
- `rabbitmq-client:1.1.0` (`v1.1.0`) used `<spring-cloud.version>2025.1.3</spring-cloud.version>` -> `spring-cloud-starter-vault-config:5.0.2` -> `spring-cloud-starter:5.0.2` -> `spring-cloud-context:5.0.2`.
- `rabbitmq-client:1.1.1` (`c001091`) changes only the module version (`1.1.0` -> `1.1.1`) and `<spring-cloud.version>` (`2025.1.3` -> `2025.1.6`) -> `spring-cloud-starter-vault-config:5.0.5` -> `spring-cloud-starter:5.0.6` -> `spring-cloud-context:5.0.6` (and `spring-cloud-commons:5.0.6`, `spring-vault-core:4.0.5`).
- Bytecode diff of `spring-cloud-context` `5.0.3` -> `5.0.6` confirms `EnvironmentManager.setProperty` now enforces `management.endpoint.env.post.valid-keys-regex` (the CVE-2026-59284 fix).

### 2. Is another place missing that chooses the version of the library or of Spring Cloud?
**No.**
- In `shopping-cart-payment` (`origin/fix/rabbitmq-client-1.1.1`), `pom.xml:22` is the only build/runtime location specifying `rabbitmq-client`. There is no `<dependencyManagement>` block, no Spring Cloud BOM or property in `pom.xml`, and no hardcoded version in `Dockerfile`, `.github/workflows/{ci,pr-validation,release,dependabot-automerge}.yaml`, `Makefile`, or `k8s/base/*`. (Pre-existing stale doc mentions of `1.0.0` in `.clinerules:8` and `memory-bank/techContext.md:21` do not affect version resolution.)
- In `rabbitmq-client-java` (`origin/main`), the root `pom.xml:9,38` and all three submodules (`rabbitmq-client/pom.xml:10`, `rabbitmq-cli/pom.xml:10`, `rabbitmq-examples/pom.xml:10`) are consistently on `1.1.1` and `2025.1.6`; `rabbitmq-client/pom.xml:31-34` inherits `spring-cloud-starter-vault-config` from the parent BOM without a hardcoded version.

### 3. Can payment break at run time with this change (Spring Boot 4.1.4, Spring Cloud Vault 5.0.5, Spring Cloud 5.0.6) in a way that the tests do not show?
**No faults found.** Checked the main runtime failure modes that slice tests (`@WebMvcTest`) or Vault-disabled integration tests (`application-integration-test.yml:6-7`) might miss:
- **Spring Cloud Boot version compatibility check:** `javap` inspection of `CompatibilityVerifierProperties` and `SpringBootVersionVerifier` in `spring-cloud-commons-5.0.6.jar` confirms `compatibleBootVersions` defaults to `List.of("4.0.x", "4.1.x")` and `ACCEPTED_VERSIONS` includes `"4.1"`, so Spring Boot `4.1.4` passes startup verification.
- **CVE-2026-59284 behavioral change (`EnvironmentManager.setProperty`):** `shopping-cart-payment` does not expose the `env` actuator endpoint (`src/main/resources/application.yml:52`: `health,info,prometheus,metrics`) and has zero references to `EnvironmentManager` or `org.springframework.cloud.*` in `src/`.
- **Vault & RabbitMQ auto-configuration:** `rabbitmq-client` `1.1.0` -> `1.1.1` has zero Java code changes. `spring-cloud-context` `5.0.3` -> `5.0.6`, `spring-cloud-commons` `5.0.3` -> `5.0.6`, and `spring-cloud-vault-config` `5.0.2` -> `5.0.5` add/remove zero classes. `spring-vault-core` `4.0.3` -> `4.0.5` removes only `org.springframework.vault.core.PathUtil`, which is unreferenced in both `rabbitmq-client-java` and `shopping-cart-payment`. In production, `k8s/base/deployment.yaml:76-77` sets `SPRING_CLOUD_VAULT_ENABLED="false"` and `src/main/resources/application.yml:79` defaults `rabbitmq.vault.enabled` to `false`.
- **Transitive overrides:** `spring-cloud-starter:5.0.6` declares `bcprov-jdk18on:1.85.2`, which is cleanly overridden by `shopping-cart-payment`'s explicit `pom.xml:117` (`1.87`); Jackson (`3.1.9`) and Boot starters remain managed by `spring-boot-starter-parent:4.1.4`.

### Faults
None.

### Verdict
**APPROVE**
