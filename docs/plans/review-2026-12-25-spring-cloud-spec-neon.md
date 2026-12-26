# Review: spec "payment image has a HIGH CVE in spring-cloud-context", part A

**Status:** review brief, 2026-12-25
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Type:** review only. Change no file.

Read-only review. Change no file. You have not seen this spec before; do not trust its claims, check them.

## Task

Read `docs/bugs/2026-12-23-payment-image-high-cve-spring-cloud-context.md`. Answer:

1. Does fact 4 hold in Maven's rules: does an imported BOM in the POM of a library not count for a project that uses the library? Is there a case where payment still gets the old version after this change?
2. Is a file missing that names the version 1.1.0 of the library, or a reader of the library that breaks?
3. Can the gate be green while the CVE is still in the payment image?
4. Is 1.1.1 the right version number for this change?
5. Is there anything in the text that helps an attacker of a running service?

Answer with: verdict READY or NOT READY, then each finding with severity, the place, and the smallest fix. Say what you could not check.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-23-payment-image-high-cve-spring-cloud-context.md` | read only |
