# security-check: an attacker's playbook as our read-only test plan

**Status:** PLANNED — stub, 2026-12-21 (Claude); security track (no release slot, no groom needed to start)
**Operator request:** "then we should at least give a peek to know what they do so that we can prevent it being use to
against our systems"; "might want to plan out in security-check ... and dispatch if there is any free slot" (2026-12-21)
**Repo:** `security-check` (new private program repo, child B of `adversary-checks-v0.2.0-macs-and-prompt-attacks.md`,
not created yet; until then `adversary-checks`). Findings and the gap table stay in the private repo, never here.

## Why

Attacker skill packs for AI agents are public and popular (a reverse-engineering and pentest pack with about 46,700 stars
was read on 2026-12-21: headings only, nothing installed). They let a low-skill attacker point an agent at a target. Our
public surface should be checked the same way, first, by us: read-only, own systems only, with the operator's approval.

## Phases mapped to read-only checks

| Attacker phase (OWASP basis) | Read-only check we run | Target class |
|---|---|---|
| API authentication | every endpoint answers 401/403 without credentials | webhook, demo site |
| API authorization (BOLA/IDOR) | user A cannot read user B's objects | demo site with more than one user |
| Rate limit / DoS | limit exists in front (config read, not load test) | public endpoints |
| Data exposure | no metrics, storage or admin UI reachable from outside | hosts, tunnels |
| LLM prompt injection | outside text reaches agents only through the sanitize step | agent inputs |
| LLM tool abuse | dispatched workers cannot leave the sandbox | dispatch |
| LLM memory / context poisoning | files loaded as session context cannot change without an explicit gate | instruction and memory files |
| LLM system prompt extraction | chat bots do not reveal their instructions | Slack bots |
| Supply chain | pins, SBOM, open advisories | images, Actions, packages |
| Firmware / IoT | device API encrypted, OTA protected, web UI off, IoT network | home devices |

## Rules

- Own systems only. A customer's system needs written authorisation and signed rules of engagement first.
- Read-only: no exploit, no load test, no password guessing.
- Never install an outside attacker pack; read it as a checklist only.

## First child

The memory/context-poisoning row already found a gap:
[`docs/bugs/2026-12-21-dispatch-land-instruction-guard-misses-memory-bank-and-rules.md`](../bugs/2026-12-21-dispatch-land-instruction-guard-misses-memory-bank-and-rules.md)
(P2). It is dispatched after `dispatch-project-spec-luna` lands (same file).
