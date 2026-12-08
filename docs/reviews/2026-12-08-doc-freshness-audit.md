# Documentation freshness audit — 2026-12-08

**Scope:** every non-record doc: `docs/howto/`, `docs/guides/`, `docs/architecture/`, `docs/process/`,
`docs/security/`, `docs/api/`, `docs/providers/`, `docs/tests/` and smaller folders, the top-level `docs/*.md`, and
the root `README.md`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `CHANGELOG.md`, `CHANGE.md`, `NOTES.md`. Records
(`docs/bugs/`, `docs/plans/`, `docs/issues/`, `docs/retro/`, release-history rows) were not audited.

**Method:** five read-only agents, one per slice, checked each verifiable claim against the code on
`k3d-manager-v1.49.0` at 29e37453: paths, make targets, commands and flags, env vars, defaults, behaviour, and
status words. Claude re-checked every WRONG finding against the code before recording it here.

**Severity:** WRONG means following the doc gives a failing or unsafe action. STALE means the doc is outdated but
harmless. BROKEN means corrupted text or a dead path. About 125 findings in total; 46 WRONG.

**Status:** OPEN — findings recorded; fixes not started.

## WRONG

### Wrong namespaces and paths (commands look in the wrong place)
- `docs/argocd-setup.md`: the doc says the default namespace is `argocd` and uses `-n argocd` 28 times. The real
  default is `cicd` (`scripts/etc/argocd/vars.sh:4`).
- `docs/howto/keycloak.md:16,30-34,50-52`: these lines give namespace `keycloak`, Vault path
  `secret/k3d-manager/keycloak`, LDAP host `openldap.ldap`, and base DN `dc=example,dc=com`. The real values are
  `identity`, `secret/keycloak/admin`, `openldap.identity`, and `dc=home,dc=org` (`scripts/etc/keycloak/vars.sh`,
  `scripts/etc/ldap/vars.sh`).
- `docs/howto/ldap-password-rotation.md`: the commands use `-n directory` and Vault namespace `vault`. The real
  values are `identity` and `secrets`.
- `docs/howto/ldap-bulk-user-import.md:256-296`: the doc uses `-n directory`. It matches `bin/ldap-bulk-import:41,81`,
  whose default is also stale (code bug, captured separately).
- `docs/howto/jenkins-cli-ssl-trust.md:31,289`: the doc gives Vault namespace `vault`. The real namespace is `secrets`.
- `docs/howto/acg-credentials-flow.md:33-35,130-142`: the doc gives the profile as
  `~/.local/share/k3d-manager/profile`. The real profile is `pw-profile` (`.../acg/cdp.sh:139`), so the doc's "reset"
  step deletes the wrong folder. Lines 24 and 134 show the wrong `npm install` folder.
- `docs/howto/vault.md:18,39`: the doc runs `vault write pki_int/issue/k3d-manager` and describes an intermediate
  issuer. The real mount and role are `pki` and `jenkins-tls`, and the code creates no intermediate CA.
- `docs/howto/cert-manager.md`: the doc describes a `vault-issuer` ClusterIssuer that no code creates. It names
  `letsencrypt-prod`, but the real name is `letsencrypt-production`, which is created only with `--production`; the
  default is staging.

### Commands refused or silently ignored
- These deploy commands have no arguments and no `--confirm`, so the dispatcher refuses them
  (`scripts/k3d-manager:536-543`): `docs/argocd-setup.md:66,134`, `docs/howto/eso.md:13`,
  `docs/howto/argocd.md:21`, and `docs/howto/acg.md:58-59`.
- `docs/argocd-setup.md:83,91,137`: `deploy_argocd --enable-ldap --enable-vault`. Both flags are ignored, because
  option parsing is only a placeholder (`scripts/plugins/argocd.sh:361`). The doc also names
  `K3DMGR_NONINTERACTIVE`, which nothing reads.
- `README.md:38-41`: the `acg_*` commands lack the `./scripts/k3d-manager` prefix.
- `docs/howto/slack-slash-commands.md:213,350`: the doc says `/argocd-upgrade <v> infra` works without `confirm`. The
  relay refuses it (`workers/slack-relay/index.js:600`).
- `docs/howto/slack-slash-commands.md:260-271`: the doc says `brew services restart cloudflared`. The tunnel is a
  LaunchAgent, so `make cloudflared-config APPLY=1` plus `launchctl kickstart` is the real route.
- `docs/howto/webhook-doctor.md:8,37`: the doc says to run on m4. `restart-webhook` is gated to the hub, m5
  (`Makefile:725`).
- `docs/howto/web-console-sshd.md` and `docs/howto/web-console-totp.md`: these docs give direct `make install-*` sudo
  installs. `verified-stage.md` requires `k3dm-verified-stage`. The Makefile targets don't use it either
  (security-track item).
- `docs/howto/launchd-daemons.md:28,169-174`: the doc names `acg_watch_install`, which doesn't exist. The real route is
  `acg_watch_start` / `make acg-watch`, run every 30 minutes, with its log in `/tmp`.
- `docs/guides/istio-ambient.md:9-10`: with `ARGOCD_APPSET_IGNORE_LIVE=1`, the istio-ambient set is skipped unless
  `ISTIO_AMBIENT_APPSET_ENABLE=1` (`argocd.sh:1524-1530`).
- `docs/api/functions.md:51`: documents `hub_snapshot_restore`, which doesn't exist. The real functions are
  `hub_recovery_restore` and `hub_data_restore`. Lines 272-296 document four `_antigravity_*` helpers that no longer
  exist.
- `docs/architecture/cloudflare-slack-relay.md:145`: documents `GET /api/v1/make`, which has no route.
- Jenkins docs give working-looking steps with no deprecation note. `deploy_jenkins` skips unless `ENABLE_JENKINS=1`.
  Affected: `docs/jenkins-job-dsl-setup.md`, `docs/guides/jenkins-authentication.md`, and
  `docs/howto/jenkins-k8s-agents-testing.md`.

### Behaviour described wrongly
- `docs/howto/slack-slash-commands.md`, the `/ask` sections:
  - The scope table lists `~/.kube`, `~/.cloudflared`, `/etc` and the LaunchDaemons folders, none of which are
    allowed (`bin/k3dm-ask-bash:205-212`).
  - Fix mode is described as making changes, but it now proposes `/k3dm make fix-…` for the operator.
  - "curl GET, dig" are listed, but both are blocked.
  - The blocked-commands table is old.
  - "Codex is not sandboxed" is wrong.
  - There is no mention of the command log, the env allowlist or the read-only kubeconfig.
  - The config example is corrupted (`expdocs/…ort`).
- `docs/guides/hermes.md:309-311`: the doc says an LLM is called on incidents. None is ever called
  (`bin/k3dm-hermes:272`).
- `docs/guides/hermes.md:6-7`: the doc says Hermes "never writes Git". It pushes bug-doc branches
  (`e2e_bugs.py:194`).
- `docs/guides/alerting.md:4-5,28`: the doc says unmatched warnings go to `null`. A catch-all warning route to
  `platform-warning` exists (`alertmanager.yaml.tmpl:31-33`).
- `docs/guides/grafana-dashboards/k3dm-deployments.md:31,37-39` and `shared-operations.md:141-143`: these say the hub
  Pushgateway gets no deployment metrics. The CLI pushes them there (`scripts/lib/deployment_metrics.sh:23`).
- `docs/architecture/shopping-cart-deployment.md:132-135`: says to reapply the ApplicationSets from the release branch.
  `appsets-reapply` pins `deploy/hub` (Makefile:539-540).
- `docs/architecture/webhook-server.md:339`: says `commands.py` doesn't exist. It exists, as the job ledger.
- `memory-bank/activeContext.md:11`: says "0 dispatches open". The egress dispatch is open.

## STALE (grouped)
- **Hub host:** docs still name m4 or the M2 as the hub: `tunnel.md:3`, `vcluster.md:109`, `slack-slash-commands.md:405`,
  and `machine-setup.md:62,74` (allowed until the 7-day window ends).
- **Status words:**
  - `roadmap.md`: the current milestone says v1.43.8; the arc ends there; OCI is still in the vision.
  - `hub-rebuild-from-gitops-vault.md:322-331`: says the DR drill is "planned", but it is built.
  - `security/06-image-signing…` and `security/README.md`: say "designed, not shipped", but it shipped in v1.27.0.
  - `zero-trust.md:20`: says policy as code is "not started", but Kyverno verifyImages exists. `zero-trust.md:17`:
    the kubeconfig fix has landed, and the env allowlist is missing.
  - `configuration-driven-design.md:270`: says GCP/Azure are "planned".
  - `vcluster-e2e-harness.md:150`: says the exporter and dashboard are "plan #2", but they exist.
  - `cloud-session-requests.md:9,31-36`: says the work is not yet on main.
  - `argocd-cli-port-forward-issue.md`: the fix is already done.
  - `process-metrics.md`: the review promised after v1.44 was never recorded.
  - `prompt-debt-audit-2026-11-15.md:62`: T1's archive half is done.
- **Counts and tables:**
  - `webhook-server.md`: 6 modules missing from the table, line counts drifted, the entry script is now 3,476 lines,
    and `/api/v1/test-runs/latest` is missing from the routes.
  - `cloudflare-slack-relay.md`: there are 33 targets (not 31), `_ACTION_POLICY` is in `policy.py`, Pushgateway is on
    9092, there are 8 diagnostic actions, and health/status require role reader.
  - `slack-slash-commands.md`:
    - the `/k3dm` table is missing 11 targets;
    - the command list and manifest leave out `/ask` and `/hermes-auth`;
    - the Hostinger smoke probes are listed wrong;
    - the manifest gives the wrong `/cluster-resume` hint;
    - the bot scopes are unverified.
  - `app-cluster-registration.md`: there are 6 ApplicationSets, not 4.
  - Hermes sensor lists (`hermes.md`, `shared-operations.md:173`): there are 14 sensors.
  - `hermes.md:217`: the PR-checks publisher covers 9 repos.
  - `k3dm-tests.md:38`: there are 7 rules.
  - `vector-store.md:427`: there are 32 positives.
  - `grafana-dashboards.md:24`: the tests dashboard is hub-only.
  - `alerting.md:16`: `E2EResultsMissing` is not in the allowlist.
  - `rotate-service-credentials.md`: LDAP rotation is missing from the table.
  - `vcluster-e2e-harness.md:46-58`: 3 services are missing; redis now takes its password from a secret.
  - `vcluster.md`: the limits are 1 CPU / 1Gi; list uses `VCLUSTER_NAMESPACE`; destroy also deregisters from ArgoCD.
- **Pins and defaults:**
  - `app-cve-scan-auth.md:15`: alpine/k8s is 1.33.13, and cosign is downloaded at runtime.
  - `vector-store.md:35`: the image is pinned by digest.
  - `ldap-password-rotation.md:37`: the example uses `:latest`.
  - `makefile.md:314`: `GHCR_PAT` falls back to Vault.
  - `gemini.md`: the doc names Flash models and the old playground URL.
  - `security/03-llm-assisted-cve-triage.md:65`: names a Flash ID.
  - `k3dm-agent-cost.md:159`: the Argon price date has passed.
  - `k3dm-agent-cost.md:121`: says two metrics are "removed next release", but they are still present.
  - `README.md`: the provider table is missing `k3s-az`, `make vuln-scan` is deprecated, and the sample help output is
    old.
  - `eso.md`: the namespace is `secrets`.
  - `acg.md`: CloudFormation creates 1+2 nodes.
- **Function names:**
  - `acg-credentials-flow.md:31-37` and `gemini.md`: `_antigravity_*` is now `_browser_launch` / `_cdp_browser_ready`.
  - `launchd-daemons.md:20-75`: `argocd_install` and `keycloak_install` don't exist.
  - `codex-dispatch.md` (architecture): the doc predates `agy` workers, the ladder marks and `close`/`open`/`gate-*`.
  - `hermes-phase2-repair-scope.md:87`: R9 pins `deploy/hub`.
- **Other:**
  - `argocd-alerts.md:15,85`: `ProgressingStuck` is not routed.
  - `web-console-b-captures.md:17`: the refusal text has changed.
  - `promote-authority.md:34`: `/hermes-totp` is not found in this repo (unverified).
  - `service-password-travel-bundle.md:3`: the caveat looks resolved.
  - `dispatch-first-pass-trial.md`: the trial's outcome is unrecorded.
  - `hub-dr-drill.md:166`: the checks now include V9.
  - The shared bug-priority block in `CLAUDE.md`, `AGENTS.md` and `GEMINI.md` still names Argon.
  - `operator-attention.md`: the escape table drifts daily.
  - `memory-bank/activeContext.md`: the heading and the "rev 4" label are stale.

## BROKEN
- Dead paths:
  - `docs/argocd-setup.md:280,307`: `bin/get-argocd-password.sh` and `bin/setup-argocd-cli-ssl.sh`.
  - `docs/howto/jenkins-cli-ssl-trust.md:257-290`: `bin/setup-jenkins-cli-ssl.sh`, deleted in 9e504a4b.
  - `docs/api/vault-pki.md:22,69`: `jenkins-vars.sh`; `scripts/plugins/jenkins.sh:644` also points to it.
  - `docs/ad-integration-status.md`: `bin/test-jenkins-auth.sh` and `directory-service-interface.md` never existed.
  - `docs/debug/2026-03-19-…:51`: the issue moved to `docs/issues/archive/`.
- Rendering:
  - `docs/howto/gemini.md:90-94`: a code fence closes too early.
  - `docs/howto/makefile.md:36-44`: a table has no header.
  - `docs/howto/makefile.md:94-103`: rows sit under the wrong heading.
  - `docs/howto/jenkins-k8s-agents-testing.md:18,33`: a literal `$(cat …)` appears inside Groovy blocks.
  - `docs/howto/cloud-session-requests.md:475`: the text says "three targets" but lists two.
- `CHANGELOG.md:3-28`: v1.49.0 appears as a bare heading, an `[Unreleased]` entry and a dated entry, although it is
  untagged.
- Abandoned files that look live: `CHANGE.md` (last entry v1.4.4), `NOTES.md` (v1.1.0), and
  `docs/ad-integration-status.md` (2025).

## Code issues found (not doc fixes; to capture under docs/bugs/)
- `bin/ldap-bulk-import:41,81`: the default namespace is `directory`, but LDAP runs in `identity`.
- `Makefile:671-684`: the web-console sudo installs bypass `k3dm-verified-stage` (security track).
- `scripts/plugins/argocd.sh:361`: `deploy_argocd` has a placeholder option parser that silently ignores flags.
- `scripts/etc/agent/codex-model-prices.json:13`: Argon still has its old price after the 2026-12-01 change.
- `scripts/plugins/jenkins.sh:644`: points to the missing `jenkins-vars.sh`.

## Clean
`docs/process/rules.md`, `verification-and-review.md`, `cloud-bridge.md`, `hub-dr-drill.md` (architecture),
`ask-readonly-kubeconfig.md`, `slack-corpus-qa.md`, `alert-delivery.md`, `plugin-development.md`, `hub-promote.md`,
`hub-snapshots.md`, `verified-stage.md`, `m5-hub-migration.md`, `webhook-operations.md`, about 40 other guides and
how-tos, and the agent-docs shared-block check (passes).
