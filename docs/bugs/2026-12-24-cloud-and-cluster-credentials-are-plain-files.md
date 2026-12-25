# AWS sandbox keys and cluster credentials are plain files that every program of the user can read

**Status:** OPEN — 2026-12-24, captured from the `security-checks` host check on m4 (reported by the security-checks session)
**Waiting on:** operator decision — since 2026-12-24
**Priority:** P2 (proposed; security, never below P2)
**Introduced by:** pre-existing
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Track:** zero trust, step 2 (least-privilege identities, short-lived credentials), [`zero-trust.md`](../security/zero-trust.md)
**Prior art:** [`2026-12-12-agent-sessions-inherit-shell-credentials.md`](2026-12-12-agent-sessions-inherit-shell-credentials.md) (score: none, exact-slug and word search only, retrieval had no key) — same class, environment instead of files; no duplicate

## Symptom

The host check reports the rule `plaintext-secrets` for `~/.aws/credentials` and `~/.kube/config`. Both have mode 0600, so other users cannot read them. Each program of the same user can: an agent, a test, an npm or pip install script.

## Facts

- `~/.aws/credentials` is written by `_aws_write_credentials` (`scripts/plugins/aws.sh:7`) and by the ACG sign-in of lib-foundation. The keys are for the throwaway sandbox and end with it (8 hours at most).
- `~/.kube/config` is written by the cluster providers. Client keys and tokens in it can live much longer than a sandbox. How long, per context, is not known yet.
- No value was read for this report.

## Possible direction (not decided)

1. AWS: a `credential_process` line in the AWS configuration that gets the keys from the Keychain. The file then says where the keys are, not what they are.
2. Clusters: an `exec` entry in the kubeconfig that gets a short-lived credential for each use.

To find out first: each reader and writer of the two files; what happens while the Keychain is locked (ssh sessions, launchd, the webhook); whether a Keychain item stops a program of the same user at all, or only a plain file read. Without an answer to the last point the change moves the secret but may not protect it.
