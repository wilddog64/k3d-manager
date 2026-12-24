# Review brief: payment Tomcat CVE fix, Spring Boot 4.1.4 (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `shopping-cart-payment` `origin/main`, read only; the spec is in `k3d-manager` `k3d-manager-v1.51.1`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a version that stays unsafe, or a new version that can break the payment service, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md` against `origin/main` of `/Users/cliang/src/gitrepo/personal/shopping-carts/shopping-cart-payment` (read it with `git show origin/main:<file>`; the checkout is on another branch). Judge it as it stands. Every probe must end by itself. Change no file. Answer:

1. Are the facts and the version table true? Check Maven Central if you can; if you cannot, say so.
2. Does any other place set one of the five versions: a dependency with its own version, `dependencyManagement`, a plugin, the Dockerfile, the Go module?
3. Does the removal of an override lower a version? Which change from 4.1.2 to 4.1.4, or `amqp-client` 5.34 to 5.37, can break this code or `rabbitmq-client` 1.1.0?
4. Is each evidence item able to show the claim? Does PT-N1 fail on `main` today?
5. Is the rollout correct, also the statement that the nightly job deploys without a new approval (`scripts/etc/argocd/platform-ops/app-cve-scan.sh`)?

Report only findings that make the spec wrong, unsafe or not buildable, each with file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/bugs/2026-12-23-payment-tomcat-override-older-than-boot.md`
- `scripts/etc/argocd/platform-ops/app-cve-scan.sh`
