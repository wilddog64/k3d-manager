# Review of rabbitmq-client-java PR 10 by Neon (blind), 2026-12-25

Commit `d58b84d`. Verdict: APPROVE. The answer as given:

### Review: `rabbitmq-client-java` PR #10 (`origin/fix/spring-cloud-2025.1.6` @ `d58b84d` vs `origin/main`)

**Machine:** `m4-air.local`

#### 1. Does the change do what its CHANGELOG entry says, and only that?
**Yes.** The diff touches only five files (`CHANGELOG.md`, `pom.xml`, `rabbitmq-client/pom.xml`, `rabbitmq-cli/pom.xml`, `rabbitmq-examples/pom.xml`):
- Bumps project and parent version `1.1.0` → `1.1.1` across the parent POM and all three module POMs.
- Bumps `<spring-cloud.version>` in `pom.xml:38` from `2025.1.3` to `2025.1.6`.
- Adds the `## [1.1.1] - 2026-12-25` entry in `CHANGELOG.md:14-18`.

Verified against the Maven POMs in `~/.m2/repository`:
- Under `2025.1.3`, `spring-cloud-starter-vault-config` resolved to `5.0.2`, whose own POM declares `spring-cloud-starter:5.0.2` (so a consumer without a Spring Cloud BOM inherits `spring-cloud-context:5.0.2` transitively).
- Under `2025.1.6`, `spring-cloud-starter-vault-config` resolves to `5.0.5`, whose POM declares `spring-cloud-starter:5.0.6` → `spring-cloud-context:5.0.6` and `spring-cloud-commons:5.0.6` (verified via offline `mvn dependency:tree -pl rabbitmq-client` on an archive of `d58b84d`).

#### 2. Is a place missing that names the old version, or does the publish job of `.github/workflows/java-ci.yml` do something wrong with the new one?
**No faults found.**
- `git grep` across `origin/fix/spring-cloud-2025.1.6` (excluding `memory-bank/` and `docs/{issues,plans}/`) shows no remaining `1.1.0`, `2025.1.3`, or `5.0.2` references outside historical `CHANGELOG.md` entries (`1.1.0` and the `1.1.1` "in place of 5.0.2" note). (Older `1.0.0`/`1.0.0-SNAPSHOT` strings in `README.md`, `Makefile`, `bin/*.sh`, `ConsumerCli.java`, `PublisherCli.java`, `.clinerules`, and `docs/guides/ci-cd.md` are pre-existing from before `1.1.0`.)
- `.github/workflows/java-ci.yml:48-76` (`publish` job) runs only on `push` to `refs/heads/main` (or legacy `fix/ci-stabilization`) after `build` succeeds, with `packages: write`, using `mvn -B deploy -DskipTests -s .github/maven-settings.xml` against `<id>github</id>` (`pom.xml:15-19`). Because `1.1.1` is a fresh release version (no `409 Conflict` with `1.1.0`) and all four modules compile cleanly (`mvn -o -B test-compile` succeeded across all 4 reactor modules), the publish job will publish `1.1.1` for `rabbitmq-client-parent`, `rabbitmq-client`, `rabbitmq-cli` (including `publisher`/`consumer` classifiers), and `rabbitmq-examples`.

#### 3. Can the library or a consumer break at run time with Spring Cloud 2025.1.6 (Vault 5.0.5) and Spring Boot 4.0.8 in a way that the unit tests do not show?
**No runtime breakage found for the upgrade.**
- The 73 unit tests do not start a Spring Boot `ApplicationContext` or exercise `VaultAutoConfiguration` / `spring-cloud-context`, so we verified runtime compatibility directly against the resolved Spring Boot `4.0.8` / Spring Framework `7.0.9` classpath:
  - `CompatibilityVerifierProperties` in `spring-cloud-commons:5.0.6` accepts `4.0.x` and `4.1.x` (checked via `javap`).
  - `jdeps --ignore-missing-deps -summary` on `spring-cloud-vault-config:5.0.5`, `spring-vault-core:4.0.5`, `spring-cloud-context:5.0.6`, and `spring-cloud-commons:5.0.6` against the `rabbitmq-client` classpath reported zero missing dependencies.
  - Booting a real Spring Boot `4.0.8` `SpringApplication` with `spring.config.import=optional:vault://`, `spring.cloud.vault.enabled=true`, and `spring.cloud.compatibility-verifier.enabled=true` started cleanly in 0.95 s, instantiating `VaultTemplate` (`spring-vault-core:4.0.5`), `ContextRefresher` (`spring-cloud-context:5.0.6`), `RabbitMQProperties`, and `VaultCredentialManager` with no `NoSuchMethodError`, `NoClassDefFoundError`, or compatibility verifier errors.
  - Note: `spring-vault-core:4.0.5` removed `org.springframework.vault.core.PathUtil`, and `spring-cloud-vault-config:5.0.5` / `spring-cloud-starter:5.0.6` were built against Boot `4.0.11` / Framework `7.0.12`; `rabbitmq-client` does not use `PathUtil` (only `VaultTemplate` and `VaultResponse`), and consumers using `spring-boot-starter-parent:4.0.8` or `spring-boot-dependencies:4.0.8` keep Boot at `4.0.8` cleanly.

#### Faults
None.

#### Verdict
**APPROVE**

