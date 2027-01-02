# Zero-trust track (standing, highest priority)

**Status:** ACTIVE — standing practice, not a release item (operator, 2026-12-07: "this is an on going practice not
limit to the release milestone. we treat security as highest pri")
**Rule:** [Security first — a standing track](../process/rules.md#security-first)
**Owner:** operator decides; Claude keeps this table current after every security change

Zero trust here means: never trust the network or the caller; every request is checked against an identity that has
only the access it needs, and every access leaves a record. We reach it in steps; each step becomes an ordinary spec
(Acceptance, intents, Neon high review, operator approval for live changes) when it starts.

**See also:** [Agent threat model](agent-threat-model.md) — the agents themselves (actor, channel, outcome, boundary,
and whether each boundary is a technical gate or discipline-only), beside this page's identities, networks and cluster.

## Status

| # | Step | Our equivalent of the AWS control | State | Current item |
|---|---|---|---|---|
| 1 | Trust inventory | (IAM Access Analyzer, third-party access inventory) | not started | 2026-12-09: secret scanning and push protection off on ~35 public repos ([bug](../bugs/2026-12-09-public-repos-secret-scanning-and-push-protection-off.md), ARTEX mines public GitHub for secrets); ideas row 2026-12-07 "Trust inventory and blast-radius review" — every token, key, trust path and kubeconfig context; presence only; revoke dormant ones (shopping-cart's at the freeze); SHA-pin GitHub Actions |
| 2 | Least-privilege identities for agents and workloads | IAM roles, short-lived credentials | in progress | **Next (2026-12-17, target v1.51.0):** agents cannot read browser sessions or token files (ideas row 2026-12-17). Demo site sessions (Cloudflare Access emailed code, Grafana cookies): stub (private `tw-stock-demo` repository, `docs/plans/tw-stock-demo-security-demo-site-sessions.md`). P1 `/ask` read-only hub kubeconfig LANDED 73614c69 ([spec](../plans/v1.49.0-fix-ask-readonly-kubeconfig.md), [bug](../bugs/2026-12-07-ask-bash-kubectl-write-deny-bypassed-by-quoting-no-readonly-credential.md)); `/ask` agent env allowlist LANDED 2341a5ce ([spec](../plans/v1.49.0-fix-ask-agent-env-allowlist.md), [bug](../bugs/2026-12-08-ask-agents-inherit-webhook-slack-bot-token-in-env.md)); deny-by-default `/ask` sandbox LANDED 5ba0937b ([spec](../plans/v1.49.0-fix-ask-sandbox-network-egress.md), [bug](../bugs/2026-12-08-ask-bash-denylist-bypassed-by-shell-reading-code-network-egress-open.md)); live 2026-12-09 on the hub (promote aac591fb): env allowlist and deny-by-default sandbox LIVE-VERIFIED, write and clipboard rules LIVE-VERIFIED, docker-socket sandbox rule and read-only kubeconfig E3 still owed; next: webhook, Hermes, CI identities; AWS sandbox keys and kubeconfig credentials are plain files ([bug](../bugs/2026-12-24-cloud-and-cluster-credentials-are-plain-files.md), captured 2026-12-24) |
| 3 | Private ingress | Verified Access, PrivateLink | planning, since 2026-12-25 | [Plan](../plans/zero-trust-3-private-ingress.md): [Prometheus first](../plans/zero-trust-3a-prometheus.md) (by 2027-01-10), then Alertmanager, Grafana and ArgoCD (by 2027-01-25), the shop, the Keycloak admin area; the operator accepts that they open only on devices with Tailscale (2026-12-25). **First of the not-started steps** (operator, 2026-12-14: "Yes", to planning it first after Thursday); ideas row 2026-12-06 "Split private and public ingress" — operator paths on Tailscale only, Cloudflare only for what must be public |
| 4 | Default-deny segmentation | VPC Lattice, micro-segmentation | not started | NetworkPolicy default deny + Istio AuthorizationPolicy, one namespace at a time (flagd's policy is the first example) |
| 5 | Policy as code in the cluster | Config Rules | not started | Kyverno or OPA Gatekeeper at admission, audit mode first (pinned images, no privileged pods, required labels); CI gates already exist. Groundwork exists: a Kyverno cosign `verifyImages` ClusterPolicy, Audit first (`scripts/etc/signing/cluster-policy-verify-images.yaml.tmpl`, `scripts/plugins/signing.sh`). General admission policy is still not started |
| 6 | Detection and response | GuardDuty, Security Hub, Macie | in progress | hidden AI instruction scanner landed in this slice: pre-commit, dispatch land and CI; `make check-hidden-text` sweeps tracked files. The private monitoring overlay loads hub probes and rules from the private repository; its marker has a 15-minute missing alert. Private probes use job names without `blackbox` to stay outside public endpoint alerts ([details](private-monitoring-overlay.md)). Follow-on: same check in t-rex and lib-foundation (slice 2); honeytoken credentials, target v1.50.0 ([stub](../plans/security-honeytoken-credentials.md), operator 2026-12-09); guard audit + change alerts, target v1.50.0 ([stub](../plans/security-guard-audit-and-change-alerts.md), operator 2026-12-09); k3s API audit log + Falco runtime alerts; feeds the Security Posture dashboard (MTTD, MTTR, time to contain, credential exposure window, escalation paths, logging coverage, third-party access) |
| 7 | Waiting period for new package versions | (supply chain, beside step 3) | planning starts after 2026-12-17 | Agent CLIs too (Codex, Claude Code, Gemini): pinned, tested versions (ideas row 2026-12-17). operator, 2026-12-14: "Yes": about 7 days before we take a new version, security fixes at once. Today `.github/dependabot.yml` covers GitHub Actions only and has no cooldown; to list first: npm, pip, brew, Helm charts, images. Where each tool supports a minimum age is to be proven before the spec. First part, before the wait: exact action commits and no leftover tokens in CI ([bug](../bugs/2026-12-14-ci-runs-movable-actions-and-hands-out-tokens.md)) |
| — | Cloudflare as code | (AWS Config, CloudFormation drift detection) | planned, landed by 2027-01-18 | Operator, groom 2026-12-20: "Security track (Recommended)". One repo file for Access apps, policies, tunnel routes and DNS; `check` (read-only token), `plan`, `apply` (short-lived scoped token, operator approves the plan). First user: web console part B `setup`/`check`/`revoke`. Ideas row 2026-12-18 "Cloudflare as code". Decide first: own Python or OpenTofu's Cloudflare provider. |
| — | AI-assisted attack surface and trust boundaries | — | planned | Moved from v1.54.0 on 2027-01-02 (operator: "yes"). Inventory of what can be reached from outside, and of who may give orders to the agents ([plan](../plans/security-ai-attack-surface-and-trust-boundaries.md)). The start date is set at the groom of 2027-01-03. |
| — | Certificates | ACM PCA | in place | Vault PKI (leaf TTL ≤ 720 h) + Istio workload certificates |

## Inputs

- 2026-12-17 video (operator): stolen login cookies bypass two-factor; agents on our Macs could read browser
  profiles and plain token files.
- 2026-12-07 `/ask` P1: an agent held the full three-context kubeconfig; the text deny list was the only barrier.
- Article (operator, 2026-12-07): https://dev.to/aws-builders/they-didnt-hack-aws-they-hacked-everything-you-trusted-1hlm
  — attackers go through what you trust (developer machines, vendors, pipelines), and the metric that matters is how
  long an attacker has.
- The same controls feed break-fix scenarios (`docs/plans/k8s-break-fix-first-slice.md`).

## Standing rules that already apply

`CLAUDE.md` Security Rules (injection, least privilege, crypto, secrets, misconfiguration, supply chain) and the layer-1
restrictions: never read or print a secret, never skip hooks, never weaken TLS or pins, live changes run or approved by
the operator.
