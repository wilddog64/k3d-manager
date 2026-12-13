# Secret scanning and push protection are off on about 35 of our public GitHub repos

**Status:** VERIFIED — read 2026-12-13: scanning and push protection are on for all 12 public repos, 0 open alerts
**Priority:** P2 (proposed; Neon classifies) — no known leak, but nothing has ever scanned these repos' history, and autonomous attackers now mine public GitHub for live secrets within minutes
**Introduced by:** pre-existing (repo defaults; scanning was turned on repo by repo, never across the account)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** none needed, already fixed (corrected 2026-12-13)
**Prior art:** none by exact slug (`*secret-scan*`, `*push-protection*`); related: ideas row 2026-12-07 "Trust inventory and blast-radius review" (zero-trust step 1). Similarity pass not run (embeddings credential rc 36).
**Category:** security, OWASP A02 / A05; zero-trust track step 1

## What happened

2026-12-09: GitGuardian (6 Nov 2026, relaying Microsoft Threat Intelligence, Censys and Check Point reports) describes
ARTEX, an agentic penetration-testing framework used by threat actors that searches public GitHub for leaked
secrets; in one Microsoft-observed case it went from a GitHub search to Azure Key Vault data exfiltration in about five
minutes. Over 1,400 exposed instances were counted in early November; the tool was pulled from GitHub on 8 Oct 2026.

Claude read `security_and_analysis` for every public `wilddog64` repo (read-only, 2026-12-09): secret scanning and push
protection are **enabled** on k3d-manager, tw-stock-demo, hoverfocus and ten older repos (all with 0 open alerts;
types-only query, no values read) and **disabled** on the rest, including active or credential-adjacent ones:
lib-foundation (subtree of k3d-manager), lib-acg (AWS sandbox credential extraction), all eight shopping-cart-*,
terraform-eks-code, terraform-infra, terraform-aws-vpc, aws2tf, ansible, helm-charts. A leaked secret in their history
would be found by an attacker first: enabling scanning also scans full history.

## Fix (proposed)

1. Operator approves; Claude enables `secret_scanning` and `secret_scanning_push_protection` on every public repo
   (`gh api -X PATCH repos/wilddog64/<repo> -f 'security_and_analysis[...]'`), reading each back.
2. Wait for the history scan; list open alerts by type and validity only (never the value).
3. Any alert: treat as compromised — revoke or rotate first, then investigate use; deleting the commit fixes nothing.
4. Archive public repos that are dead (old provisioning/puppet/packer repos) or make them private, shrinking the surface.
5. Make it a standing check: a scheduled job (or `make` target) that flags any public repo with scanning off.

## Visibility reduction (operator, 2026-12-09)

Operator: "we only need k3d-manager and related repos to be public; others we should turn off public". Done the same day:
- **39 own repos made private** (all not needed public; none hosted Pages; `lib-acg` unarchived, made private,
  re-archived). Machine setup already clones private repos through each machine's git credential helper, so
  `rigor-cli`, `windows-base` and `pyjenkinsapi` in `scripts/etc/machine/repos.list` keep working.
- **62 public forks deleted** (GitHub cannot make a public fork private). Checked first: 47 had no commits by the
  operator; 15 had a few (3 Snyk auto-fix merges only; the rest small 2014–2019 edits), none upstream; operator
  approved deleting all 62 ("go ahead to delete those 62 repos"). Each delete re-checked fork + public + owner first.
- **Public now: 11** — k3d-manager, lib-foundation, the 5 shopping-cart apps, shopping-cart-infra (ArgoCD pulls it),
  shopping-cart-e2e-tests, tw-stock-demo (hub ApplicationSet pulls it), rabbitmq-client-java (order and payment pull
  its GitHub Packages artifact). Secret scanning and push protection are on for all 11.
- The `delete_repo` scope was added to Claude's `gh` login for this step only; operator removes it afterwards.

## Update — 2026-12-13 (Claude, m4)

Read-only `gh api` on every public repo of the account: `secret_scanning` and `secret_scanning_push_protection` are `enabled` on
all 12, and none has an open alert (types only, no values read). A standing check that flags a repo with scanning off (fix step 5)
is not built.
