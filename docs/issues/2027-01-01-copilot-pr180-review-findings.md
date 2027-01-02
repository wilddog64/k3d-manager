# Review findings of PR #180 (v1.52.1)

Copilot, once, and CodeQL, both on `0f3c54af`, 2027-01-01.

| Finding | Where | Result |
|---|---|---|
| A renamed file is not checked for a private project | `scripts/check-private-projects.py:46` | Not a defect: wanted. The approved plan says that a rename of an old document must not count as new (`docs/plans/private-projects-keep-their-own-documents.md`, `must_not` 2), and `test_rename_of_old_document_is_not_new` holds it. The text was public before. |
| The approval code leaves out fields of the evidence, and `interface` (two comments) | `scripts/lib/approval_source.py:46`, `scripts/lib/spec_intent.py:557` | Right. Captured: [`docs/bugs/2027-01-01-the-approval-code-does-not-cover-what-the-evidence-proves.md`](../bugs/2027-01-01-the-approval-code-does-not-cover-what-the-evidence-proves.md) |
| CodeQL 54: a header made from the request | `scripts/tests/bin/test_hub_heartbeat.py:214` | Repaired in `fd044bdd`. Test server on the own machine only; the test still catches a followed redirect (planted). |

**Root cause of the second one:** the plan named the parts that the operator reads, and the tests check each of these. No test asked which parts of Acceptance are missing.

**For next time:** a test for "covers exactly this" also lists what is not covered, and why.

Also red on the PR: `test-python`, step "Agent page release check", because the two agent pages still had the version 1.52.0. Repaired in `0c046f1d`. The check runs only on a pull request, so the branch was green before.
