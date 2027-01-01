# Makefile — k3d-manager cluster lifecycle (provider-aware)
# Usage: make [target] [CLUSTER_PROVIDER=k3d|k3s-aws|k3s-az|k3s-gcp|k3s-oci] [URL=https://...]

.DEFAULT_GOAL := help

.PHONY: lint-python component-inventory component-inventory-push docs-regen docs-check
.PHONY: remote-test remote-test-image remote-test-key-install remote-test-off remote-test-on

remote-test: ## Run Python or bats test files on the M2, or here if it cannot (FILES="..." [FAULTS=] [REF=] [PATCH=] [LOCAL=1])
	@set -f; [ "$$LOCAL" = 1 ] || LOCAL=; /usr/bin/python3 -I bin/k3dm-remote-test $${REF:+"--ref=$$REF"} $${PATCH:+"--patch=$$PATCH"} $${FAULTS:+"--faults=$$FAULTS"} $${LOCAL:+--local} -- $$FILES

remote-test-image: ## Build the sealed remote test image on the M2
	@/usr/bin/python3 -I bin/k3dm-remote-test-host image-build

remote-test-key-install: ## Install the restricted remote test key (PUB=...)
	@/usr/bin/python3 -I bin/k3dm-remote-test-host key-install "$$PUB" "$$REPO" "$$FROM"

remote-test-off: ## Disable remote tests (STOP=1 also stops a running job)
	@/usr/bin/python3 -I bin/k3dm-remote-test-host off "$$STOP"

remote-test-on: ## Enable remote tests
	@/usr/bin/python3 -I bin/k3dm-remote-test-host on
.PHONY: vcluster-up vcluster-down

vcluster-up: ## Create the disposable throwaway vCluster
	./scripts/k3d-manager vcluster_up

vcluster-down: ## Remove the disposable throwaway vCluster
	./scripts/k3d-manager vcluster_down

docs-regen:
	python3 scripts/docs-regen.py

docs-check:
	python3 scripts/docs-regen.py --check

component-inventory:
	@bin/k3dm-component-inventory --report

component-inventory-push:
	@bin/k3dm-component-inventory --push
.PHONY: image-pin-drift
.PHONY: flag-set
.PHONY: check-bug-evidence
.PHONY: webhook-doctor host-status
.PHONY: cloudflare-preflight

# Recipes below use `set -euo pipefail`, which is a bashism. make defaults to
# /bin/sh — dash on Debian/Ubuntu — where `-o pipefail` is an illegal option, so
# those recipes died on the CI runner while passing on macOS, whose /bin/sh is
# bash in sh mode. bash is already a hard dependency of this project.
SHELL := /bin/bash

CLUSTER_PROVIDER ?= k3s-aws
ACG_AGENT_COUNT  ?= 2
URL ?= https://app.pluralsight.com/hands-on/playground/cloud-sandboxes
GHCR_PAT ?=
KEEP_LOCAL    ?= 1
DELETE_HUB    ?= 0
DISCARD_HUB_DATA ?= 0
CLEANUP_STALE ?= 0
BRANCH        ?= $(shell git rev-parse --abbrev-ref HEAD)
INFRA_CONTEXT ?= k3d-k3d-cluster
ARGOCD_NS     ?= cicd
ARGOCD_SERVER ?= localhost:8080
ARGOCD_SCHEME ?= http
GH_REPO          ?= wilddog64/k3d-manager
GH_WORKFLOWS_DIR ?= .github/workflows
RELAY_DIR        ?= workers/slack-relay
K3DM_PYTHON3_PATH ?= /opt/homebrew/opt/python@3.14/bin/python3.14
K3DM_MANAGER_BIN ?= ./scripts/k3d-manager

.PHONY: appsets-reapply appsets-check codex-dispatch codex-status codex-land codex-land-pending codex-resume codex-abandon codex-prune codex-release-merged dispatch-metrics agy-wrapper-install agy-wrapper-uninstall bug-tally decision-digest vault-dr-shards-save vault-dr-shards-export vault-dr-shards-import hub-data-export hub-data-export-setup hub-data-export-schedule hub-data-export-unschedule hub-data-prune dr-drill dr-drill-publish dr-drill-schedule dr-drill-unschedule dr-drill-publish-schedule dr-drill-publish-unschedule snapshot-schedule snapshot-unschedule orbstack-upgrade
.PHONY: trust-vault-ca
.PHONY: promote hub-promote hub-deploy hub-rollback hub-promote-status install-repo-sync uninstall-repo-sync install-dispatch-stall-watch uninstall-dispatch-stall-watch install-power-watch uninstall-power-watch install-hub-heartbeat uninstall-hub-heartbeat hub-watch hub-watch-status hub-watch-remove install-fable-review uninstall-fable-review install-dispatch-metrics uninstall-dispatch-metrics
.PHONY: e2e-sandbox-provision-preview
.PHONY: vuln-scan-report
.PHONY: process-size process-size-post install-process-size uninstall-process-size

.PHONY: argocd-upgrade
argocd-upgrade:
	@args=(); [ -z "$(TO)" ] || args+=(--to '$(TO)'); [ "$(DRY_RUN)" != 1 ] || args+=(--dry-run); env -u DRY_RUN ./scripts/k3d-manager argocd_upgrade "$${args[@]}"

.PHONY: hub-new hub-migrate
hub-migrate:
	@HUB_OLD_HOST="$(HUB_OLD_HOST)" bin/hub-new && HUB_OLD_HOST="$(HUB_OLD_HOST)" bin/hub-cutover

hub-new:
	@bin/hub-new

.PHONY: dev-hub-up dev-hub-down dev-hub-status dev-hub-sync
dev-hub-up dev-hub-down dev-hub-status dev-hub-sync:
	@bin/k3dm-require-role hub
	@./scripts/k3d-manager $(@:dev-hub-%=dev_hub_%)

ifneq ($(filter dev-hub-sync,$(MAKECMDGOALS)),)
export BRANCH
endif

.PHONY: hub-sync
hub-sync:
	@if { [ "$(origin BRANCH)" = "command line" ] || [ "$(origin BRANCH)" = "environment" ]; } && [ -n "$$BRANCH" ]; then \
	  echo 'The hub follows deploy/hub. To move it, run: make hub-promote REF=<commit-ish>' >&2; exit 2; \
	fi
	@bin/k3dm-repo-sync --remote "$${K3DM_HUB_HOST:-m5-air.local}"

install-repo-sync:
	@mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/.local/share/k3d-manager/logs"
	@sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" scripts/etc/launchd/com.k3d-manager.repo-sync.plist.tmpl > "$(HOME)/Library/LaunchAgents/com.k3d-manager.repo-sync.plist" || { echo "install-repo-sync: FAILED to write $(HOME)/Library/LaunchAgents/com.k3d-manager.repo-sync.plist" >&2; exit 1; }
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then \
	  echo "install-repo-sync: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; \
	else \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.repo-sync" 2>/dev/null || true; \
	  if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.repo-sync.plist"; then \
	    echo "install-repo-sync: OK, com.k3d-manager.repo-sync loaded; log: $(HOME)/.local/share/k3d-manager/logs/repo-sync.log"; \
	  else \
	    echo "install-repo-sync: FAILED, launchctl bootstrap of com.k3d-manager.repo-sync did not load the agent" >&2; exit 1; \
	  fi; \
	fi

uninstall-repo-sync:
	@launchctl bootout "gui/$$(id -u)/com.k3d-manager.repo-sync" 2>/dev/null || true
	@rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.repo-sync.plist"
	@echo "uninstall-repo-sync: OK, com.k3d-manager.repo-sync unloaded and plist removed"

.PHONY: vault-watchdog-on vault-watchdog-off vault-watchdog-status
## Hub only: turn the Vault failover watchdog on, off, or show its state and last result
vault-watchdog-on:
	@bin/k3dm-vault-watchdog on
vault-watchdog-off:
	@bin/k3dm-vault-watchdog off
vault-watchdog-status:
	@bin/k3dm-vault-watchdog status

install-dispatch-stall-watch:
	@mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/.local/share/k3d-manager/logs"
	@sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" scripts/etc/launchd/com.k3d-manager.dispatch-stall-watch.plist.tmpl > "$(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-stall-watch.plist" || { echo "install-dispatch-stall-watch: FAILED to write $(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-stall-watch.plist" >&2; exit 1; }
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then \
	  echo "install-dispatch-stall-watch: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; \
	else \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.dispatch-stall-watch" 2>/dev/null || true; \
	  if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-stall-watch.plist"; then \
	    echo "install-dispatch-stall-watch: OK, com.k3d-manager.dispatch-stall-watch loaded; log: $(HOME)/.local/share/k3d-manager/logs/dispatch-stall-watch.log"; \
	  else \
	    echo "install-dispatch-stall-watch: FAILED, launchctl bootstrap of com.k3d-manager.dispatch-stall-watch did not load the agent" >&2; exit 1; \
	  fi; \
	fi

uninstall-dispatch-stall-watch:
	@launchctl bootout "gui/$$(id -u)/com.k3d-manager.dispatch-stall-watch" 2>/dev/null || true
	@rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-stall-watch.plist"
	@echo "uninstall-dispatch-stall-watch: OK, com.k3d-manager.dispatch-stall-watch unloaded and plist removed"

## Install the per-laptop power watch with PROFILE=stationary|mobile|off.
install-power-watch:
	$(if $(if $(filter 1,$(words $(PROFILE))),$(filter stationary mobile off,$(PROFILE))),,$(error usage: make install-power-watch PROFILE=stationary|mobile|off))
	@mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/.local/share/k3d-manager/logs"
	@sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" -e "s|{{PROFILE}}|$(PROFILE)|g" scripts/etc/launchd/com.k3d-manager.power-watch.plist.tmpl > "$(HOME)/Library/LaunchAgents/com.k3d-manager.power-watch.plist" || { echo "install-power-watch: FAILED to write $(HOME)/Library/LaunchAgents/com.k3d-manager.power-watch.plist" >&2; exit 1; }
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then \
	  echo "install-power-watch: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; \
	else \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.power-watch" 2>/dev/null || true; \
	  if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.power-watch.plist"; then \
	    echo "install-power-watch: OK, com.k3d-manager.power-watch loaded; log: $(HOME)/.local/share/k3d-manager/logs/power-watch.log"; \
	  else \
	    echo "install-power-watch: FAILED, launchctl bootstrap of com.k3d-manager.power-watch did not load the agent" >&2; exit 1; \
	  fi; \
	fi

## Remove the per-laptop power watch.
uninstall-power-watch:
	@if [ "$(K3DM_AGENT_LOAD)" != 0 ]; then launchctl bootout "gui/$$(id -u)/com.k3d-manager.power-watch" 2>/dev/null || true; fi
	@rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.power-watch.plist"
	@echo "uninstall-power-watch: OK, com.k3d-manager.power-watch unloaded and plist removed"

## Install the hub-only liveness LaunchAgent.
install-hub-heartbeat:
	@role_file="$${XDG_CONFIG_HOME:-$(HOME)/.config}/k3d-manager/machine-role"; \
	 if [ ! -r "$$role_file" ] || [ "$$(cat "$$role_file")" != hub ]; then echo "install-hub-heartbeat: machine role must be hub" >&2; exit 1; fi
	@mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/.local/share/k3d-manager/logs"
	@sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" scripts/etc/launchd/com.k3d-manager.hub-heartbeat.plist.tmpl > "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-heartbeat.plist"
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then \
	  echo "install-hub-heartbeat: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; \
	else \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.hub-heartbeat" 2>/dev/null || true; \
	  if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-heartbeat.plist"; then \
	    echo "install-hub-heartbeat: OK, com.k3d-manager.hub-heartbeat loaded"; \
	  else echo "install-hub-heartbeat: launchctl bootstrap failed" >&2; exit 1; fi; \
	fi

## Remove the hub-only liveness LaunchAgent.
uninstall-hub-heartbeat:
	@if [ "$${K3DM_AGENT_LOAD:-1}" != 0 ]; then launchctl bootout "gui/$$(id -u)/com.k3d-manager.hub-heartbeat" 2>/dev/null || true; fi
	@rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-heartbeat.plist"
	@echo "uninstall-hub-heartbeat: OK, plist removed"

## Apply the Hostinger hub heartbeat PrometheusRule.
hub-watch:
	@bin/k3dm-hub-watch apply
hub-watch-status:
	@bin/k3dm-hub-watch status
hub-watch-remove:
	@bin/k3dm-hub-watch remove

## Install the local API credit review queue LaunchAgent.
install-fable-review:
	@mkdir -p "$(HOME)/Library/LaunchAgents" && mkdir -p -m 700 "$(HOME)/.local/share/k3d-manager/logs"
	@python3 -c 'import sys; sys.path.insert(0, "scripts/lib"); from fable_review.service import Places; Places("$(HOME)").make_folders()'
	@sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" scripts/etc/launchd/com.k3d-manager.fable-review.plist.tmpl > "$(HOME)/Library/LaunchAgents/com.k3d-manager.fable-review.plist" || { echo "install-fable-review: FAILED to write plist" >&2; exit 1; }
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then echo "install-fable-review: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; else launchctl bootout "gui/$$(id -u)/com.k3d-manager.fable-review" 2>/dev/null || true; if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.fable-review.plist"; then echo "install-fable-review: OK, com.k3d-manager.fable-review loaded"; else echo "install-fable-review: FAILED to load LaunchAgent" >&2; exit 1; fi; fi

## Remove the local API credit review queue LaunchAgent.
uninstall-fable-review:
	@if [ "$(K3DM_AGENT_LOAD)" != 0 ]; then launchctl bootout "gui/$$(id -u)/com.k3d-manager.fable-review" 2>/dev/null || true; fi
	@rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.fable-review.plist"
	@echo "uninstall-fable-review: OK, folders left in place"

install-dispatch-metrics:
	@mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/.local/share/k3d-manager/logs"
	@sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" scripts/etc/launchd/com.k3d-manager.dispatch-metrics.plist.tmpl > "$(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-metrics.plist" || { echo "install-dispatch-metrics: FAILED to write $(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-metrics.plist" >&2; exit 1; }
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then \
	  echo "install-dispatch-metrics: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; \
	else \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.dispatch-metrics" 2>/dev/null || true; \
	  if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-metrics.plist"; then \
	    echo "install-dispatch-metrics: OK, com.k3d-manager.dispatch-metrics loaded; log: $(HOME)/.local/share/k3d-manager/logs/dispatch-metrics.log"; \
	  else \
	    echo "install-dispatch-metrics: FAILED, launchctl bootstrap of com.k3d-manager.dispatch-metrics did not load the agent" >&2; exit 1; \
	  fi; \
	fi

uninstall-dispatch-metrics:
	@launchctl bootout "gui/$$(id -u)/com.k3d-manager.dispatch-metrics" 2>/dev/null || true
	@rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.dispatch-metrics.plist"
	@echo "uninstall-dispatch-metrics: OK, com.k3d-manager.dispatch-metrics unloaded and plist removed"


.PHONY: hub-cutover hub-cutover-rollback hub-cutover-forwards hub-cutover-verify
hub-cutover:
	@bin/hub-cutover

hub-cutover-forwards: hub-cutover-verify
	@bin/hub-cutover --forwards

hub-cutover-verify:
	@bin/hub-cutover --verify

hub-cutover-rollback:
	@bin/hub-cutover --rollback

.PHONY: install-prometheus-credential-rotator
install-prometheus-credential-rotator:
	@./scripts/k3d-manager observability_install_prometheus_rotator

.PHONY: install-test-metrics
install-test-metrics:
	@sed \
	  -e "s|{{K3DM_REPO_ROOT}}|$$(pwd)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.test-metrics.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.test-metrics.plist" || { echo "install-test-metrics: FAILED to write $(HOME)/Library/LaunchAgents/com.k3d-manager.test-metrics.plist" >&2; exit 1; }
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then \
	  echo "install-test-metrics: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; \
	else \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.test-metrics" 2>/dev/null || true; \
	  if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.test-metrics.plist"; then \
	    echo "install-test-metrics: OK, com.k3d-manager.test-metrics loaded (nightly 04:30); log: $(HOME)/Library/Logs/k3dm-test-metrics.log"; \
	  else \
	    echo "install-test-metrics: FAILED, launchctl bootstrap of com.k3d-manager.test-metrics did not load the agent" >&2; exit 1; \
	  fi; \
	fi

.PHONY: install-web-console-sshd uninstall-web-console-sshd revoke-web-console-sshd web-console-sshd-check install-web-console-totp uninstall-web-console-totp web-console-totp-enroll web-console-totp-rotate web-console-totp-status
.PHONY: private-overlay check-hidden-text check-agent-docs check-secret-argv fast-gate up hub-up hub-restore hub-recover argocd-admin-resync down refresh fleet-render fleet-validate fleet-plan fleet-up cleanup-stale-sandbox cleanup-stale-clusters cleanup-stale-registration cleanup-stale-resources status status-full status-json status-public preflight creds chrome-cdp chrome-cdp-stop acg-watch acg-watch-stop acg-watch-check acg-restart acg-recover argocd-registration sync-apps sync-branch sync-main ssm provision install-sudoers setup-worker deploy-worker gh-secret gh-secret-sync-relay cloudflared-backup cloudflared-config alertmanager-secret alertmanager-slack-secret alertmanager-config restore-google-app-password argocd-hermes-token hermes-approvals-kv hermes-drain-token hermes-approvers hermes-approvals-setup signing-restore backup restore test test-bin test-host test-python-unit test-pytest test-alertmanager-behaviour check-doc-links check-release-milestones validate-manifests index-docs embed-cache-backup embed-cache-seed embed-cache-stats embed-cache-prune embed-cache-restore find-similar-docs check-repo-root check-agent-page agent-page-preview agent-page-publish test-python test-all test-metrics e2e e2e-sandbox e2e-sandbox-provision help observability platform-ops observability-acg observability-status monitoring-pause monitoring-resume vuln-scan trivy-scan-report app-cve-scan show-service-passwords shopping-cart-credential-drift update-webhook-slack update-webhook-slack-roles update-webhook-slack-secret webhook-log-level job-log harvest-job-failures restart-webhook restart-cloud-bridge install-vault-port-forward uninstall-vault-port-forward install-prometheus-port-forward uninstall-prometheus-port-forward install-hub-pushgateway-port-forward uninstall-hub-pushgateway-port-forward install-hub-loki-port-forward uninstall-hub-loki-port-forward dispatch-logs install-node-health-watch uninstall-node-health-watch install-sandbox-reaper uninstall-sandbox-reaper init-cloud-requests install-cloud-bridge uninstall-cloud-bridge clean-tmp e2e-remote e2e-runner-health e2e-replay e2e-republish e2e-runner-unlock refresh-registration vault-dr-shards-save vault-dr-shards-export vault-dr-shards-import hub-data-export dr-drill dr-drill-publish install-prometheus-auth-proxy
.PHONY: test-operator-acceptance test-operator-acceptance-live

## Export Hub Vault PKI root CA and trust it in macOS System Keychain (local GUI session required)
trust-vault-ca:
	./bin/cluster-up --trust-vault-ca

## Provision full stack (provider-aware: k3d → local Hub only; k3s-aws|k3s-gcp → bin/cluster-up; k3s-oci → deploy_cluster)
up:
	@case "$(CLUSTER_PROVIDER)" in \
	  k3d) bin/k3dm-require-role hub && bin/hub-up ;; \
	  k3s-oci) mkdir -p "$(HOME)/.local/share/k3d-manager/logs" && \
	           CLUSTER_PROVIDER=k3s-oci ./scripts/k3d-manager deploy_cluster --confirm 2>&1 | \
	           tee "$(HOME)/.local/share/k3d-manager/logs/k3s-oci-up.log" ;; \
	  k3s-hostinger) CLUSTER_PROVIDER=k3s-hostinger ./scripts/k3d-manager deploy_cluster --confirm ;; \
	  *)       GHCR_PAT="$(GHCR_PAT)" K3DM_RESUME="$(K3DM_RESUME)" bin/cluster-up "$(URL)" ;; \
	esac
ifeq ($(or $(filter 1,$(DRY_RUN)),$(filter 1,$(K3DM_DEPLOY_DRY_RUN))),)
	@$(MAKE) --no-print-directory observability
	@$(MAKE) --no-print-directory platform-ops
	@if [ "$(CLUSTER_PROVIDER)" = "k3d" ]; then \
	  $(MAKE) --no-print-directory install-hub-pushgateway-port-forward; \
	fi
else
	@echo '[make] DRY_RUN: observability and platform-ops skipped'
endif

## Rebuild the local Hub only (no AWS, no sandbox)
hub-up:
	@$(MAKE) --no-print-directory up CLUSTER_PROVIDER=k3d

## Restore Keychain-backed Hub credentials and local agents (run in Terminal.app)
hub-restore:
	@bin/hub-restore

## Full Hub disaster recovery: rebuild, then restore Keychain-backed state (run in Terminal.app)
hub-recover:
	@bin/hub-restore --preflight-only
	@$(MAKE) --no-print-directory hub-up
	@bin/hub-restore

## Revalidate Vault's ArgoCD admin password against the hub and repair it only if rejected.
argocd-admin-resync:
	$(K3DM_MANAGER_BIN) hub_recovery_argocd_admin_resync

vault-dr-shards-save:
	@./scripts/k3d-manager vault_dr_shards_save

vault-dr-shards-export:
	@./scripts/k3d-manager vault_dr_shards_export

vault-dr-shards-import:
	@./scripts/k3d-manager vault_dr_shards_import

hub-data-export:
	@./scripts/k3d-manager hub_data_export

hub-data-export-setup:
	@./scripts/k3d-manager hub_data_export_setup

hub-data-export-schedule:
	@./scripts/k3d-manager hub_data_export_schedule

hub-data-export-unschedule:
	@./scripts/k3d-manager hub_data_export_unschedule

hub-data-prune:
	@K3DM_HUB_DATA_PRUNE_DRY_RUN=$(if $(DRY_RUN),$(DRY_RUN),0) ./scripts/k3d-manager hub_data_prune

## Restore hub data from the newest encrypted export (Terminal.app; approval typed at the prompt)
hub-data-recover:
	@./scripts/k3d-manager hub_data_recover

## Full hub disaster recovery: approve, delete the hub, rebuild, credentials, then data (Terminal.app; approval typed at the prompt)
hub-recover-all:
	@set -e; \
	run_root="$${K3DM_HUB_DATA_RECOVER_RUN_ROOT:-$$HOME/.k3dm/hub-recover}"; \
	mkdir -p "$$run_root"; \
	preflight="$$run_root/preflight.$$$$"; \
	if ./scripts/k3d-manager hub_data_recover_preflight >"$$preflight"; then preflight_rc=0; else preflight_rc=$$?; fi; \
	cat "$$preflight"; \
	if test "$$preflight_rc" -ne 0; then exit "$$preflight_rc"; fi; \
	run_id=$$(sed -n 's/^RUN_ID=//p' "$$preflight"); \
	test -n "$$run_id"; \
	bin/hub-restore --preflight-only || { echo "[hub-recover] preflight refused before teardown — nothing was deleted; run security unlock-keychain, then rerun make hub-recover-all" >&2; exit 2; }; \
	K3DM_HUB_DATA_RECOVER_RUN_ROOT="$$run_root" ./scripts/k3d-manager hub_data_recover_teardown "$$run_id"; \
	K3DM_DR_SHARDS_PRESERVE=1 $(MAKE) --no-print-directory hub-recover; \
	RESUME=$$run_id ./scripts/k3d-manager hub_data_recover

dr-drill:
	@bin/dr-drill

dr-drill-publish:
	@bin/dr-drill-publish

dr-drill-schedule:
	@./scripts/k3d-manager hub_data_dr_drill_schedule

dr-drill-unschedule:
	@./scripts/k3d-manager hub_data_dr_drill_unschedule

dr-drill-publish-schedule:
	@./scripts/k3d-manager hub_data_dr_drill_publish_schedule

dr-drill-publish-unschedule:
	@./scripts/k3d-manager hub_data_dr_drill_publish_unschedule

## Tear down cluster (k3s-oci → destroy_cluster; others → bin/cluster-down)
## make down preserves the local Hub; set DELETE_HUB=1 to delete it
ifneq ($(DELETE_HUB),0)
ifneq ($(KEEP_LOCAL),0)
ifneq ($(origin KEEP_LOCAL),file)
$(error DELETE_HUB=1 conflicts with explicit KEEP_LOCAL=1)
endif
endif
endif

_DOWN_HUB_FLAG = $(strip $(if $(filter 1,$(CLEANUP_STALE)),,$(if $(filter 1,$(DELETE_HUB)),--delete-hub,$(if $(filter 0,$(KEEP_LOCAL)),--delete-hub,))) $(if $(filter 1,$(DISCARD_HUB_DATA)),--discard-hub-data,))

down-hub-flag:
	@printf '%s\n' "$(_DOWN_HUB_FLAG)"

down:
	@MAKE_TARGET=down bin/require-unambiguous-provider $(if $(filter command line environment,$(origin CLUSTER_PROVIDER)),1,0)
	@set +e; \
	_down_rc=0; \
	case "$(CLUSTER_PROVIDER)" in \
	  k3s-oci) CLUSTER_PROVIDER=k3s-oci ./scripts/k3d-manager destroy_cluster || _down_rc=$$? ;; \
	  k3s-hostinger) CLUSTER_PROVIDER=k3s-hostinger ./scripts/k3d-manager destroy_cluster --confirm || _down_rc=$$? ;; \
	  *)       bin/cluster-down --confirm $(_DOWN_HUB_FLAG) || _down_rc=$$? ;; \
	esac; \
	if [ "$(CLEANUP_STALE)" = "1" ]; then \
	  $(MAKE) --no-print-directory cleanup-stale-resources CLUSTER_PROVIDER="$(CLUSTER_PROVIDER)" CONFIRM=1 || _cleanup_rc=$$?; \
	  if [ "$${_cleanup_rc:-0}" -ne 0 ]; then _down_rc=$${_cleanup_rc}; fi; \
	fi; \
	exit $$_down_rc

## Refresh credentials and restart tunnel (provider-aware)
refresh:
	@case "$(CLUSTER_PROVIDER)" in \
	  k3s-hostinger) CLUSTER_PROVIDER=k3s-hostinger ./scripts/k3d-manager refresh_cluster ;; \
	  *)       $(if $(filter command line environment,$(origin CLUSTER_PROVIDER)),CLUSTER_PROVIDER=$(CLUSTER_PROVIDER) )bin/cluster-refresh "$(URL)" ;; \
	esac

## Render the count-driven ACG CloudFormation fleet (offline; k3s-aws only)
fleet-render:
	@if [ "$(CLUSTER_PROVIDER)" != "k3s-aws" ]; then echo "fleet-render skipped (CLUSTER_PROVIDER=$(CLUSTER_PROVIDER); k3s-aws-only)"; else ACG_AGENT_COUNT="$(ACG_AGENT_COUNT)" bash -c '\
	  set -euo pipefail; \
	  source scripts/lib/foundation/scripts/lib/acg/acg.sh; \
	  _acg_validate_agent_count; \
	  _rendered=$$(mktemp "$${TMPDIR:-/tmp}/k3d-manager-fleet.XXXXXX.yaml"); \
	  trap "rm -f -- \"$$_rendered\"" EXIT; \
	  _acg_render_template "$$_ACG_AGENT_COUNT" scripts/etc/acg-cluster.yaml "$$_rendered"; \
	  _instances=$$(grep -c "^  Agent[0-9][0-9]*Instance:" "$$_rendered"); \
	  _outputs=$$(grep -c "^  Agent[0-9][0-9]*PublicIP:" "$$_rendered"); \
	  [ "$$_instances" -eq "$(ACG_AGENT_COUNT)" ] && [ "$$_outputs" -eq "$(ACG_AGENT_COUNT)" ] || { echo "fleet-render count assertion failed" >&2; exit 1; }; \
	  cat "$$_rendered"'; fi

## Validate the rendered ACG CloudFormation fleet (live AWS validation; k3s-aws only)
fleet-validate:
	@if [ "$(CLUSTER_PROVIDER)" != "k3s-aws" ]; then echo "fleet-validate skipped (CLUSTER_PROVIDER=$(CLUSTER_PROVIDER); k3s-aws-only)"; exit 0; fi; \
	_rendered=$$(mktemp "$${TMPDIR:-/tmp}/k3d-manager-fleet.XXXXXX.yaml"); trap 'rm -f -- "$$_rendered"' EXIT; \
	ACG_AGENT_COUNT="$(ACG_AGENT_COUNT)" bash -c 'source scripts/lib/foundation/scripts/lib/acg/acg.sh && _acg_validate_agent_count && _acg_render_template "$$_ACG_AGENT_COUNT" scripts/etc/acg-cluster.yaml "$$1"' _ "$$_rendered"; \
	aws cloudformation validate-template --template-body "file://$$_rendered"

## Plan an ACG fleet CloudFormation change set without provisioning resources (live AWS; k3s-aws only)
fleet-plan: SHELL := /bin/bash
fleet-plan:
	@if [ "$(CLUSTER_PROVIDER)" != "k3s-aws" ]; then echo "fleet-plan skipped (CLUSTER_PROVIDER=$(CLUSTER_PROVIDER); k3s-aws-only)"; exit 0; fi; \
	set -euo pipefail; \
	source scripts/lib/foundation/scripts/lib/acg/acg.sh; \
	ACG_AGENT_COUNT="$(ACG_AGENT_COUNT)" _acg_validate_agent_count; \
	_region="$${ACG_REGION:-us-west-2}"; \
	_ami=$$(aws ec2 describe-images --region "$$_region" --owners "$$_ACG_AMI_OWNER" \
	  --filters "Name=name,Values=$$_ACG_AMI_FILTER" "Name=state,Values=available" \
	  --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text); \
	_rendered=$$(mktemp "$${TMPDIR:-/tmp}/k3d-manager-fleet.XXXXXX.yaml"); \
	_plan_stack="k3d-manager-cluster-plan"; _cs="fleet-plan-$$(date +%s)"; \
	trap 'rm -f -- "$$_rendered"; aws cloudformation delete-stack --region "$$_region" --stack-name "$$_plan_stack" >/dev/null 2>&1 || true' EXIT; \
	_acg_render_template "$$_ACG_AGENT_COUNT" scripts/etc/acg-cluster.yaml "$$_rendered"; \
	aws cloudformation create-change-set --region "$$_region" --stack-name "$$_plan_stack" \
	  --change-set-name "$$_cs" --change-set-type CREATE --template-body "file://$$_rendered" \
	  --parameters ParameterKey=KeyName,ParameterValue="$$_ACG_KEY_NAME" \
	    ParameterKey=AllowedCidr,ParameterValue="$$ACG_ALLOWED_CIDR" \
	    ParameterKey=InstanceType,ParameterValue="$$_ACG_INSTANCE_TYPE" \
	    ParameterKey=AmiId,ParameterValue="$$_ami" \
	  --capabilities CAPABILITY_NAMED_IAM; \
	aws cloudformation wait change-set-create-complete --region "$$_region" \
	  --stack-name "$$_plan_stack" --change-set-name "$$_cs"; \
	aws cloudformation describe-change-set --region "$$_region" \
	  --stack-name "$$_plan_stack" --change-set-name "$$_cs" \
	  --query 'Changes[].ResourceChange.{Action:Action,Type:ResourceType,LogicalId:LogicalResourceId}' \
	  --output table

## Provision and join the count-driven ACG fleet (live node-join rung; k3s-aws only)
fleet-up:
	@if [ "$(CLUSTER_PROVIDER)" != "k3s-aws" ]; then echo "fleet-up skipped (CLUSTER_PROVIDER=$(CLUSTER_PROVIDER); k3s-aws-only)"; exit 0; fi
	@ACG_AGENT_COUNT="$(ACG_AGENT_COUNT)" CLUSTER_PROVIDER=k3s-aws scripts/k3d-manager deploy_cluster --confirm

## Remove stale state from an expired k3s-aws sandbox (dry-run unless CONFIRM=1)
cleanup-stale-sandbox:
	@CLUSTER_PROVIDER="$(CLUSTER_PROVIDER)" CONFIRM="$(CONFIRM)" ARGOCD_HUB_CONTEXT="$(INFRA_CONTEXT)" ARGOCD_NAMESPACE="$(ARGOCD_NS)" bin/cleanup-stale-sandbox $(if $(filter 1 true yes,$(CONFIRM)),--confirm,--dry-run)

## Remove expired, managed ephemeral ArgoCD cluster registrations (dry-run by default)
cleanup-stale-clusters:
	@ARGOCD_HUB_CONTEXT="$(INFRA_CONTEXT)" ARGOCD_NAMESPACE="$(ARGOCD_NS)" bin/cleanup-stale-clusters $(if $(filter 1 true yes,$(CONFIRM)),--confirm,--dry-run)

## Remove one explicitly named stale ArgoCD cluster registration (dry-run unless CONFIRM=1)
cleanup-stale-registration:
	@ARGOCD_HUB_CONTEXT="$(INFRA_CONTEXT)" ARGOCD_NAMESPACE="$(ARGOCD_NS)" \
	  bin/cleanup-stale-registration --cluster="$(CLUSTER)" $(if $(filter 1 true yes,$(CONFIRM)),--confirm,--dry-run)

## Run both stale-resource cleanup paths (dry-run unless CONFIRM=1; sandbox path is k3s-aws-only)
cleanup-stale-resources:
	@$(MAKE) --no-print-directory cleanup-stale-clusters CONFIRM="$(CONFIRM)"
	@if [ "$(CLUSTER_PROVIDER)" = "k3s-aws" ]; then \
	  $(MAKE) --no-print-directory cleanup-stale-sandbox CLUSTER_PROVIDER=k3s-aws CONFIRM="$(if $(filter 1 true yes,$(CONFIRM)),1,0)"; \
	else \
	  echo "cleanup-stale-sandbox skipped (CLUSTER_PROVIDER=$(CLUSTER_PROVIDER); k3s-aws-only)"; \
	fi

## Restart the k3s-hostinger laptop edge only (cloudflared + port-forwards) — no GitOps reapply
refresh-edge:
	@case "$(CLUSTER_PROVIDER)" in \
	  k3s-hostinger) CLUSTER_PROVIDER=k3s-hostinger ./scripts/k3d-manager refresh_access_layer ;; \
	  *) echo "refresh-edge is k3s-hostinger-only (CLUSTER_PROVIDER=$(CLUSTER_PROVIDER))"; exit 1 ;; \
	esac

## Re-register k3s-hostinger with the hub ArgoCD only (additive) — no GitOps reapply, no edge changes
refresh-registration:
	@case "$(CLUSTER_PROVIDER)" in \
	  k3s-hostinger) CLUSTER_PROVIDER=k3s-hostinger ./scripts/k3d-manager refresh_registration ;; \
	  *) echo "refresh-registration is k3s-hostinger-only (CLUSTER_PROVIDER=$(CLUSTER_PROVIDER))"; exit 1 ;; \
	esac

## Show cluster nodes, pods, endpoint + ESO health (provider-aware)
status:
	@MAKE_TARGET=status bin/require-unambiguous-provider $(if $(filter command line environment,$(origin CLUSTER_PROVIDER)),1,0)
	@_provider="$(CLUSTER_PROVIDER)"; if [ "$(origin CLUSTER_PROVIDER)" = file ]; then _provider=""; fi; case "$$_provider" in \
	  k3s-oci) CLUSTER_PROVIDER=k3s-oci KUBECONFIG=$(HOME)/.kube/k3s-oci.yaml \
	             kubectl get nodes,pods -A --no-headers 2>/dev/null \
	             || echo "OCI cluster unreachable" ;; \
	  *)       $(if $(filter command line environment,$(origin APP_CONTEXT)),APP_CONTEXT=$(APP_CONTEXT) )CLUSTER_PROVIDER="$$_provider" bin/cluster-status --summary $(if $(SERVICE),--service "$(SERVICE)",) ;; \
	esac

status-full:
	@$(if $(filter command line environment,$(origin APP_CONTEXT)),APP_CONTEXT=$(APP_CONTEXT) )$(if $(filter command line environment,$(origin CLUSTER_PROVIDER)),CLUSTER_PROVIDER=$(CLUSTER_PROVIDER) )bin/cluster-status --full

status-json:
	@MAKE_TARGET=status-json bin/require-unambiguous-provider $(if $(filter command line environment,$(origin CLUSTER_PROVIDER)),1,0)
	@$(if $(filter command line environment,$(origin APP_CONTEXT)),APP_CONTEXT=$(APP_CONTEXT) )$(if $(filter command line environment,$(origin CLUSTER_PROVIDER)),CLUSTER_PROVIDER=$(CLUSTER_PROVIDER) )bin/cluster-status --json $(if $(SERVICE),--service "$(SERVICE)",)

## Sustained multi-sample probe of public Cloudflare-fronted hostnames (Hermes Phase-1 sensor #1; SAMPLES/INTERVAL/MIN_OK optional)
status-public:
	@bin/public-endpoint-probe $(if $(SAMPLES),--samples "$(SAMPLES)",) $(if $(INTERVAL),--interval "$(INTERVAL)",) $(if $(MIN_OK),--min-ok "$(MIN_OK)",) $(if $(filter 1,$(JSON)),--json,)

## Spin up a vCluster and deploy the full stack via ArgoCD (NAME=<name>; MODE=--auto|--keep, default --auto)
preflight:
	@bin/cluster-preflight "$(NAME)" "$(MODE)"

## Extract AWS credentials only (no cluster changes; k3s-aws only)
creds:
	scripts/k3d-manager acg_get_credentials "$(URL)"

## Install Chrome CDP launchd agent (enables credential automation without manual login)
chrome-cdp:
	scripts/k3d-manager acg_chrome_cdp_install

## Uninstall Chrome CDP launchd agent
chrome-cdp-stop:
	scripts/k3d-manager acg_chrome_cdp_uninstall

acg-watch acg-watch-check: URL =

## Install the ACG sandbox TTL watcher launchd agent; checks every 30m (URL=<sandbox-url> optional)
acg-watch:
	scripts/k3d-manager acg_watch_start "$(URL)"

## Uninstall the ACG sandbox TTL watcher launchd agent
acg-watch-stop:
	scripts/k3d-manager acg_watch_stop

## Read-only: print the sandbox's remaining minutes without extending (URL=<sandbox-url> optional)
acg-watch-check:
	@_url="$(URL)"; cd scripts/lib/foundation/scripts/lib/acg && bin/acg-extend-test "$${_url:-$${ACG_SANDBOX_LIST_URL:-https://app.pluralsight.com/hands-on/playground/cloud-sandboxes}}" --check

## Recover an expired ACG sandbox: delete it, start a fresh one, re-extract credentials (URL=<sandbox-url> PROVIDER=aws|gcp|azure; needs a TTY on first login)
acg-restart:
	scripts/k3d-manager acg_restart "$(URL)" "$(PROVIDER)"

## End-to-end ACG recovery: Chrome CDP agent, fresh sandbox + credentials, then a full clean `make up` (URL=/PROVIDER= as for acg-restart; needs a TTY)
acg-recover: chrome-cdp acg-restart
	@$(MAKE) K3DM_RESUME= --no-print-directory up

## Re-register ubuntu-k3s app cluster with ArgoCD (after sandbox recreation or IP change)
argocd-registration:
	@kubectl get secret argocd-manager-token -n kube-system --context ubuntu-k3s >/dev/null 2>&1 || { \
	  echo "[argocd-registration] argocd-manager SA/token missing — bootstrapping on ubuntu-k3s..."; \
	  kubectl apply --context ubuntu-k3s -f scripts/etc/argocd-manager.yaml && sleep 5; \
	}
	@_token=$$(kubectl get secret argocd-manager-token -n kube-system --context ubuntu-k3s \
	  -o jsonpath='{.data.token}' 2>/dev/null | base64 -d | tr -d '\n'); \
	if [ -z "$$_token" ]; then \
	  echo "ERROR: argocd-manager-token not found on ubuntu-k3s — is the cluster up?"; \
	  exit 1; \
	fi; \
	_ctx_cluster=$$(kubectl config view \
	  -o jsonpath='{.contexts[?(@.name=="ubuntu-k3s")].context.cluster}' 2>/dev/null); \
	if [ -z "$$_ctx_cluster" ]; then \
	  echo "ERROR: ubuntu-k3s context not found in kubeconfig"; \
	  exit 1; \
	fi; \
	_server=$$(kubectl config view \
	  -o jsonpath="{.clusters[?(@.name==\"$$_ctx_cluster\")].cluster.server}" 2>/dev/null); \
	if [ -z "$$_server" ]; then \
	  echo "ERROR: server for cluster $$_ctx_cluster not found in kubeconfig"; \
	  exit 1; \
	fi; \
	_prev_ctx=$$(kubectl config current-context 2>/dev/null || echo ""); \
	trap '[ -n "$$_prev_ctx" ] && kubectl config use-context "$$_prev_ctx" >/dev/null 2>&1 || true' EXIT; \
	kubectl config use-context k3d-k3d-cluster >/dev/null || exit 1; \
	ARGOCD_APP_CLUSTER_TOKEN="$$_token" \
	ARGOCD_APP_CLUSTER_SERVER="$$_server" \
	ARGOCD_APP_CLUSTER_PROVIDER="$(CLUSTER_PROVIDER)" \
	ARGOCD_APP_CLUSTER_MANAGED="$(if $(and $(ACG_SANDBOX_ID),$(ACG_SANDBOX_EXPIRES_AT)),true,false)" \
	ARGOCD_APP_CLUSTER_SANDBOX_ID="$(ACG_SANDBOX_ID)" \
	ARGOCD_APP_CLUSTER_EXPIRES_AT="$(ACG_SANDBOX_EXPIRES_AT)" \
	ARGOCD_APP_CLUSTER_RELEASE="$(BRANCH)" \
	  scripts/k3d-manager register_app_cluster && \
	kubectl rollout restart statefulset/argocd-application-controller \
	  -n cicd --context k3d-k3d-cluster && \
	kubectl rollout status statefulset/argocd-application-controller \
	  -n cicd --context k3d-k3d-cluster --timeout=90s

## Sync ArgoCD data-layer and show remote pod status
sync-apps:
	APP_CONTEXT=$(if $(filter k3s-gcp,$(CLUSTER_PROVIDER)),ubuntu-gcp,ubuntu-k3s) bin/cluster-sync-apps

## Point services-git ApplicationSet at BRANCH (default: current branch) and force-refresh apps
## Usage: make sync-branch            — uses current branch
##        make sync-branch BRANCH=k3d-manager-v1.4.12
sync-branch:
	@echo "[make] Patching services-git ApplicationSet → $(BRANCH)"
	@set -e; _b='$(BRANCH)'; _appset="$$(kubectl get applicationset services-git -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) -o json)"; \
	_path="$$(printf '%s' "$$_appset" | jq -er '[paths(objects) as $$p | select((getpath($$p) | has("git")) and any(getpath($$p).git.directories[]?; .path | startswith("services/"))) | "/" + ([$$p[] | tostring | gsub("~"; "~0") | gsub("/"; "~1")] | join("/")) + "/git/revision"] | if length == 1 then .[0] else error("expected one services git generator") end')"; \
	[ -n "$$_path" ] || { echo "[make] services git generator not found" >&2; exit 1; }; \
	kubectl patch applicationset services-git -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) \
	  --type=json -p \
	  "[{\"op\":\"replace\",\"path\":\"$$_path\",\"value\":\"$$_b\"},{\"op\":\"replace\",\"path\":\"/spec/template/spec/source/targetRevision\",\"value\":\"$$_b\"}]"; \
	kubectl get applications -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) -l app-type=service,discovered-from=git -o name | while IFS= read -r app; do \
	  [ -n "$$app" ] || continue; \
	  kubectl annotate application "$$app" -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) \
	    argocd.argoproj.io/refresh=normal --overwrite 2>/dev/null || true; \
	done
	@echo "[make] Refresh triggered — run 'make status' in ~30s to verify pods"

## Revert services-git ApplicationSet back to main and force-refresh apps
sync-main:
	@echo "[make] Reverting services-git ApplicationSet → main"
	@set -e; _appset="$$(kubectl get applicationset services-git -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) -o json)"; \
	_path="$$(printf '%s' "$$_appset" | jq -er '[paths(objects) as $$p | select((getpath($$p) | has("git")) and any(getpath($$p).git.directories[]?; .path | startswith("services/"))) | "/" + ([$$p[] | tostring | gsub("~"; "~0") | gsub("/"; "~1")] | join("/")) + "/git/revision"] | if length == 1 then .[0] else error("expected one services git generator") end')"; \
	[ -n "$$_path" ] || { echo "[make] services git generator not found" >&2; exit 1; }; \
	kubectl patch applicationset services-git -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) \
	  --type=json -p \
	  "[{\"op\":\"replace\",\"path\":\"$$_path\",\"value\":\"main\"},{\"op\":\"replace\",\"path\":\"/spec/template/spec/source/targetRevision\",\"value\":\"main\"}]"; \
	kubectl get applications -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) -l app-type=service,discovered-from=git -o name | while IFS= read -r app; do \
	  [ -n "$$app" ] || continue; \
	  kubectl annotate application "$$app" -n $(ARGOCD_NS) --context $(INFRA_CONTEXT) \
	    argocd.argoproj.io/refresh=normal --overwrite 2>/dev/null || true; \
	done
	@echo "[make] Refresh triggered — run 'make status' to confirm"

## Reapply every ApplicationSet pinned to deploy/hub (APPSETS_STAGE=hub|all)
appsets-reapply:
	@bin/k3dm-require-role hub
	@set -eo pipefail; \
	_sha=""; if [ -n "$${APPSETS_SHA:-}" ]; then \
	  source "$(CURDIR)/scripts/lib/foundation/scripts/lib/system.sh"; \
	  printf '%s' "$${APPSETS_SHA}" | grep -Eq '^[0-9a-f]{40}([0-9a-f]{24})?$$' || { echo '[appsets-reapply] invalid APPSETS_SHA' >&2; exit 2; }; \
	  _ref="refs/k3dm/appsets-$$$$"; _tmp="$$(mktemp -d "$${TMPDIR:-/tmp}/k3dm-appsets.XXXXXX")"; \
	  _cleanup() { _rc=$$?; trap - EXIT INT TERM HUP; _run_command --soft -- git -C "$(CURDIR)" update-ref -d "$$_ref" >/dev/null 2>&1 || true; _run_command --soft -- rm -rf -- "$$_tmp" || true; exit "$$_rc"; }; \
	  trap _cleanup EXIT; trap 'exit 130' INT; trap 'exit 143' TERM; trap 'exit 129' HUP; \
	  _run_command --soft -- git -C "$(CURDIR)" fetch --no-tags origin '+refs/heads/deploy/hub:'"$$_ref"; \
	  _got="$$( _run_command --soft -- git -C "$(CURDIR)" rev-parse --verify "$$_ref^{commit}" )"; \
	  if [ "$$_got" != "$${APPSETS_SHA}" ]; then [ -z "$${K3DM_SUPERSEDED_OUT:-}" ] || printf 'superseded %s %s\n' "$$_got" "$${APPSETS_SHA}" > "$${K3DM_SUPERSEDED_OUT}"; _got7=$$(printf '%s' "$$_got" | cut -c1-7); _want7=$$(printf '%s' "$${APPSETS_SHA}" | cut -c1-7); echo "[appsets-reapply] deploy/hub is $$_got7, not $$_want7; superseded" >&2; exit 1; fi; \
	  _sha="$${APPSETS_SHA}"; \
	  _run_command --soft -- git -C "$(CURDIR)" archive "$$_sha" | _run_command --soft -- tar -x -C "$$_tmp"; \
	  (cd "$$_tmp" && K3D_MANAGER_BRANCH=deploy/hub K3DM_APPSETS_STAGE="$${APPSETS_STAGE:-all}" ./scripts/k3d-manager deploy_argocd_applicationsets --confirm); \
	else K3D_MANAGER_BRANCH=deploy/hub K3DM_APPSETS_STAGE="$${APPSETS_STAGE:-all}" ./scripts/k3d-manager deploy_argocd_applicationsets --confirm; fi

## Report Applications whose k3d-manager values source is not on deploy/hub (read-only)
appsets-check:
	@./scripts/k3d-manager argocd_check_values_branch deploy/hub '$(INFRA_CONTEXT)'

## Promote an origin commit to the live hub after checks and typed confirmation
hub-promote:
	@bin/k3dm-hub-promote promote "$${REF:-}" "$${BREAK_GLASS:-0}" "$${SKIP_CHECK_RUNS:-0}"

## Promote REF and reconcile the hub, verifying the exporter rollout
hub-deploy:
	@[ -n "$${REF:-}" ] || { echo 'usage: make hub-deploy REF=<commit-ish>' >&2; exit 2; }
	@bin/k3dm-hub-deploy "$$REF"

## Roll back deploy/hub to the previous recorded promotion
hub-rollback:
	@bin/k3dm-hub-promote rollback

## Show the current hub ref and promotion history (read-only)
hub-promote-status:
	@bin/k3dm-hub-promote status

## Promote REF to the hub, then appsets-check and platform-ops; stops at the first failure
promote:
	@[ -n "$${REF:-}" ] || { echo 'usage: make promote REF=<commit-ish>' >&2; exit 2; }
	@$(MAKE) --no-print-directory hub-promote REF="$$REF"
	@$(MAKE) --no-print-directory appsets-check
	@$(MAKE) --no-print-directory platform-ops

## Count bug docs per release by status and priority (RELEASE=vX.Y.Z, JSON=1)
bug-tally:
	@python3 scripts/bug-tally.py $(if $(RELEASE),--release $(RELEASE),) $(if $(JSON),--json,)

## Show recent approvals, landings, and operator waits (DAYS=7 JSON=1)
decision-digest:
	@python3 scripts/decision-digest.py --days '$(if $(DAYS),$(DAYS),7)' $(if $(JSON),--json,)

## Start Codex in an isolated worktree (SPEC=path)
codex-dispatch:
	@bin/k3dm-codex-dispatch start --spec '$(SPEC)' $(if $(REPO),--repo '$(REPO)',) $(if $(filter command% environment%,$(origin BRANCH)),--branch '$(BRANCH)',) $(if $(AGENT),--agent '$(AGENT)',) $(if $(MODEL),--model '$(MODEL)',) $(if $(COORDINATOR),--coordinator '$(COORDINATOR)',) $(if $(PRIMARY_COORDINATOR),--primary-coordinator '$(PRIMARY_COORDINATOR)',) $(if $(PRIMARY_COORDINATOR_SOURCE),--primary-coordinator-source '$(PRIMARY_COORDINATOR_SOURCE)',) $(if $(PARENT),--parent '$(PARENT)',) $(if $(ROLE),--role '$(ROLE)',) $(if $(ALLOW_OVERLAP),--allow-overlap '$(ALLOW_OVERLAP)',)

## Show Codex worktree task status
codex-status:
	@bin/k3dm-codex-dispatch status

## Land a verified Codex task (SLUG=slug)
codex-land:
	@bin/k3dm-codex-dispatch land --slug '$(SLUG)' $(if $(TEST),--test '$(TEST)',) $(if $(NO_TEST),--no-test,) $(if $(LANDING_ACTOR),--landing-actor '$(LANDING_ACTOR)',) $(if $(LANDING_MODEL),--landing-model '$(LANDING_MODEL)',) $(if $(REVIEW_PENDING),--review-pending,)

## Land a finished Codex task while Claude is away; marks it review pending (SLUG=slug, TEST=cmd)
codex-land-pending:
	@bin/k3dm-codex-land-pending --slug '$(SLUG)' --test '$(TEST)' $(if $(LANDING_ACTOR),--landing-actor '$(LANDING_ACTOR)',) $(if $(LANDING_MODEL),--landing-model '$(LANDING_MODEL)',)

## Resume a Codex task (SLUG=slug, PROMPT=path, REASON=continue_prompt|clarification|correction|other)
codex-resume:
	@bin/k3dm-codex-dispatch resume --slug '$(SLUG)' --prompt-file '$(PROMPT)' --reason '$(REASON)' $(if $(COORDINATOR),--coordinator '$(COORDINATOR)',)

## Record an explicit coordinator handoff (SLUG=slug, ACTING_COORDINATOR=vendor/model)
codex-handoff:
	@bin/k3dm-codex-dispatch handoff --slug '$(SLUG)' --acting-coordinator '$(ACTING_COORDINATOR)' $(if $(HANDOFF_REASON),--reason '$(HANDOFF_REASON)',) $(if $(HANDOFF_PROVENANCE),--provenance '$(HANDOFF_PROVENANCE)',)

## Abandon a Codex task (SLUG=slug, YES=1 to remove)
codex-abandon:
	@if [ "$(YES)" = 1 ]; then bin/k3dm-codex-dispatch abandon --slug '$(SLUG)' --yes; else bin/k3dm-codex-dispatch abandon --slug '$(SLUG)'; fi

## Prune landed task worktrees across releases (YES=1 to remove)
codex-prune:
	@bin/k3dm-codex-dispatch prune $(if $(filter 1,$(YES)),--yes,)

codex-release-merged:
	@bin/k3dm-codex-dispatch release-merged --version '$(VERSION)' --pr '$(PR)' --merged-at '$(MERGED_AT)'

## Export Codex dispatch metrics (DRY_RUN=1 prints without pushing)
dispatch-metrics:
	@bin/k3dm-dispatch-metrics $(if $(filter 1,$(DRY_RUN)),--dry-run,) --agy-usage-cmd "$(if $(filter 1,$(DRY_RUN)),$${K3DM_AGY_USAGE_CMD:-},$${K3DM_AGY_USAGE_CMD-agy})"

ifneq ($(filter process-size process-size-post,$(MAKECMDGOALS)),)
export MONTH
endif
process-size:
	@if [ -n "$$MONTH" ]; then bin/k3dm-process-size --month "$$MONTH"; else bin/k3dm-process-size; fi
process-size-post:
	@if [ -n "$$MONTH" ]; then bin/k3dm-process-size --post --month "$$MONTH"; else bin/k3dm-process-size --post; fi
install-process-size:
	@mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/Library/Logs"
	@sed -e "s|{{K3DM_REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" scripts/etc/launchd/com.k3d-manager.process-size.plist.tmpl > "$(HOME)/Library/LaunchAgents/com.k3d-manager.process-size.plist" || { echo "install-process-size: FAILED to write plist" >&2; exit 1; }
	@if [ "$(K3DM_AGENT_LOAD)" = 0 ]; then \
	  echo "install-process-size: plist written, agent not loaded (K3DM_AGENT_LOAD=0)"; \
	else \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.process-size" 2>/dev/null || true; \
	  if launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.process-size.plist"; then \
	    echo "install-process-size: OK, com.k3d-manager.process-size loaded (monthly 09:00); log: $(HOME)/Library/Logs/k3dm-process-size.log"; \
	  else \
	    echo "install-process-size: FAILED, launchctl bootstrap did not load the agent" >&2; exit 1; \
	  fi; \
	fi
uninstall-process-size:
	@if [ "$(K3DM_AGENT_LOAD)" != 0 ]; then launchctl bootout "gui/$$(id -u)/com.k3d-manager.process-size" 2>/dev/null || true; fi
	@rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.process-size.plist"

## Show Claude coordinator activity from local transcript usage
.PHONY: coord-activity
coord-activity:
	@bin/k3dm-coord-activity $(if $(filter 1,$(JSON)),--json,) $(if $(SINCE),--since '$(SINCE)',) $(if $(TZ),--tz '$(TZ)',)

## Run an operator-approved OrbStack upgrade and coordinated hub recovery
orbstack-upgrade:
	@DRY_RUN='$(if $(DRY_RUN),$(DRY_RUN),0)' FORCE='$(if $(FORCE),$(FORCE),0)' bin/k3dm-orbstack-upgrade

dispatch-logs:
	@bin/k3dm-dispatch-logs $(if $(filter 1,$(DRY_RUN)),--dry-run,)

## Put the agy recording wrapper first on PATH
AGY_WRAPPER_DIR ?= $(HOME)/.local/share/k3d-manager/bin
agy-wrapper-install:
	@_t="$(AGY_WRAPPER_DIR)/agy"; \
	if [ -e "$$_t" ] || [ -L "$$_t" ]; then \
	  if [ ! -L "$$_t" ] || [ "$$(readlink "$$_t")" != "$(CURDIR)/bin/k3dm-agy" ]; then \
	    echo "[make] ERROR: $$_t exists and is not the k3dm-agy wrapper; refusing to replace it (set AGY_WRAPPER_DIR to a dedicated dir)" >&2; exit 1; \
	  fi; \
	fi; \
	mkdir -p "$(AGY_WRAPPER_DIR)" && ln -sfn "$(CURDIR)/bin/k3dm-agy" "$$_t"
	@case ":$$PATH:" in *":$(AGY_WRAPPER_DIR):"*) ;; *) echo "[make] add $(AGY_WRAPPER_DIR) to the front of PATH, ahead of the real agy" ;; esac
	@type -a agy || true

agy-wrapper-uninstall:
	@if [ -L "$(AGY_WRAPPER_DIR)/agy" ] && [ "$$(readlink "$(AGY_WRAPPER_DIR)/agy")" = "$(CURDIR)/bin/k3dm-agy" ]; then rm "$(AGY_WRAPPER_DIR)/agy"; fi

## Ensure AWS Session Manager plugin is installed (required for SSM-based deployment)
ssm:
	@if command -v session-manager-plugin >/dev/null 2>&1; then \
	  echo "[make] session-manager-plugin already installed"; \
	elif command -v brew >/dev/null 2>&1; then \
	  brew install --cask session-manager-plugin; \
	else \
	  echo "[make] ERROR: cannot auto-install session-manager-plugin in this environment"; \
	  echo "[make] Install it manually from:"; \
	  echo "[make]   https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html"; \
	  exit 1; \
	fi

## Provision ACG CloudFormation stack with SSM support (k3s-aws only)
provision: ssm
	K3S_AWS_SSM_ENABLED=true scripts/k3d-manager acg_provision --confirm

## Install passwordless sudo rules for k3d-manager macOS host operations (one-time setup)
install-sudoers:
	bin/install-sudoers.sh

## Install the Tailscale Standalone app (refuses the Homebrew formula and App Store variants; run from a login shell)
.PHONY: install-tailscale
install-tailscale:
	@./scripts/k3d-manager _install_tailscale_app

## Install the fixed system launchd socket relays for browser listeners
install-browser-relays:
	bin/install-browser-relays.sh

install-web-console-sshd:
	bin/k3dm-web-console-sshd install $${CA_FILE:+--ca-file "$$CA_FILE"} $${AFTER_REVOKE:+--after-revoke}

uninstall-web-console-sshd:
	@case "$${PURGE-}" in ""|0) set -- ;; 1) set -- --purge ;; *) echo "PURGE must be 1 or unset" >&2; exit 2 ;; esac; bin/k3dm-web-console-sshd uninstall "$$@"

revoke-web-console-sshd:
	bin/k3dm-web-console-sshd revoke

web-console-sshd-check:
	bin/k3dm-web-console-sshd check

install-web-console-totp:
	bin/k3dm-web-console-totp install $${TMUX:+--tmux "$$TMUX"} $${DRY_RUN:+--dry-run}

uninstall-web-console-totp:
	@case "$${PURGE_SECRET-}" in ""|0) set -- ;; 1) set -- --purge-secret ;; *) echo "PURGE_SECRET must be 1 or unset" >&2; exit 2 ;; esac; bin/k3dm-web-console-totp uninstall "$$@"

web-console-totp-enroll:
	bin/k3dm-web-console-totp enroll

web-console-totp-rotate:
	bin/k3dm-web-console-totp rotate

web-console-totp-status:
	bin/k3dm-web-console-totp status

## Install dedicated pytest virtual environment for test suites on the hub
.PHONY: install-pytest-venv
install-pytest-venv:
	@set -euo pipefail; \
	 venv="$$HOME/.local/share/k3d-manager/pytest-venv"; \
	 if [ ! -d "$$venv" ]; then \
	   python3 -m venv "$$venv"; \
	 elif ! "$$venv/bin/python" -c '' >/dev/null 2>&1; then \
	   echo "[make] $$venv has a broken interpreter (Python upgraded?); rebuilding" >&2; \
	   python3 -m venv --clear "$$venv"; \
	 fi; \
	 "$$venv/bin/python" -m pip install pytest==9.1.1 PyYAML==6.0.3; \
	 "$$venv/bin/python" -m pytest --version

## Diagnose webhook read-only (DRY_RUN=1 prints only the probe plan)
webhook-doctor:
	@bin/k3dm-webhook-doctor $(if $(filter 1,$(DRY_RUN)),--dry-run,--check)

host-status:
	@bin/k3dm-host-status --check

## Check Cloudflare posture read-only (ZONE_ID=<zone>; DRY_RUN=1 prints the plan)
cloudflare-preflight:
	@bin/k3dm-cloudflare-posture $(if $(filter 1,$(DRY_RUN)),--dry-run,--check) --zone-id '$(ZONE_ID)'

## Restart the k3dm-webhook LaunchAgent (picks up code changes)
restart-webhook:
	@bin/k3dm-require-role hub
	@launchctl bootout "gui/$$(id -u)/com.k3d-manager.webhook" 2>/dev/null || true
	@_attempt=1; while [ "$$_attempt" -le 5 ]; do \
		if _bootstrap_output=$$(launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.webhook.plist" 2>&1); then \
			[ -z "$${_bootstrap_output}" ] || printf '%s\n' "$${_bootstrap_output}"; \
			echo "[restart-webhook] reloaded LaunchAgent definition"; \
			exit 0; \
		fi; \
		while IFS= read -r _bootstrap_line; do \
			[ "$${_bootstrap_line}" = 'Try re-running the command as root for richer errors.' ] || printf '%s\n' "$${_bootstrap_line}" >&2; \
		done <<< "$${_bootstrap_output}"; \
		if [ "$$_attempt" -lt 5 ]; then sleep 1; fi; \
		_attempt=$$((_attempt + 1)); \
	done; \
	echo "[restart-webhook] ERROR: bootstrap failed after 5 attempts" >&2; \
	exit 1
	@$(MAKE) --no-print-directory restart-cloud-bridge

## Set webhook/cloud-bridge log level (LEVEL=error|warn|info|debug) and restart both agents
webhook-log-level:
	@case "$(LEVEL)" in error|warn|info|debug) ;; *) echo "webhook-log-level: LEVEL must be error, warn, info, or debug" >&2; exit 2 ;; esac
	@_plist="$(HOME)/Library/LaunchAgents/com.k3d-manager.webhook.plist"; \
	[ -f "$$_plist" ] || { echo "webhook-log-level: $$_plist not found — run make install-webhook" >&2; exit 1; }; \
	_LEVEL="$(LEVEL)" WEBHOOK_PLIST="$$_plist" BRIDGE_PLIST="$(HOME)/Library/LaunchAgents/com.k3d-manager.cloud-bridge.plist" python3 -c 'import os,plistlib; level=os.environ["_LEVEL"]; [((d:=plistlib.load(open(p,"rb"))).setdefault("EnvironmentVariables",{}).__setitem__("K3DM_LOG_LEVEL",level), plistlib.dump(d,open(p,"wb"))) for p in (os.environ["WEBHOOK_PLIST"],os.environ["BRIDGE_PLIST"]) if os.path.isfile(p)]'
	@$(MAKE) --no-print-directory restart-webhook

## Print a local make-job log (operator-only; ID must be an 8-character job ID)
job-log:
	@case "$(ID)" in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f] ) ;; *) echo "job-log: use ID=<8-character hex job ID>" >&2; exit 2 ;; esac; \
	_dir="$${K3DM_JOB_DIR:-$${HOME}/.local/share/k3d-manager/webhook-jobs}/$(ID)"; \
	[ -f "$$_dir/make.log" ] || { echo "job-log: make.log not found for $(ID)" >&2; exit 1; }; \
	cat "$$_dir/make.log"

## Copy unharvested redacted failed-job notes into docs/job-failures for review and commit
harvest-job-failures:
	@K3DM_REPO_ROOT="$(CURDIR)" bin/k3dm-harvest-job-failures

## Restart the cloud-session request bridge LaunchAgent (picks up code changes)
restart-cloud-bridge:
	@if [ ! -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.cloud-bridge.plist" ]; then \
		echo "[restart-cloud-bridge] not installed — skipping (make install-cloud-bridge)" >&2; \
	else \
		launchctl kickstart -k "gui/$$(id -u)/com.k3d-manager.cloud-bridge"; \
	fi

## Remove k3d-manager-owned /tmp files
clean-tmp:
	rm -f /tmp/k3d-manager-sudoers.*
	rm -f /tmp/k3dm-gcp-creds.*
	rm -f /tmp/k3d-manager-tunnel.out /tmp/k3d-manager-tunnel.err
	rm -f /tmp/k3d-manager-acg-watch.out /tmp/k3d-manager-acg-watch.err
	rm -f /tmp/k3dm-acg-screenshot-*.png
	rm -f /tmp/k3s-etcd-*.db
	find /tmp -maxdepth 1 -name 'playwright-artifacts-*' -type d -exec rm -rf {} + 2>/dev/null || true
	@echo "clean-tmp: done"

## Rotate webhook bearer token across the Worker, Keychain, cluster Secret, and GitHub secret (RESYNC=1 repairs from Keychain)
rotate-webhook-token:
	INFRA_CONTEXT="$(INFRA_CONTEXT)" GH_REPO="$(GH_REPO)" bin/rotate-webhook-token $(if $(filter 1,$(RESYNC)),--resync,)

## Install the 6-hour token rotation LaunchAgent (run once; safe to re-run)
install-token-rotator:
	sed \
	  -e "s|{{K3DM_REPO_ROOT}}|$$(pwd)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.webhook-token-rotate.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.webhook-token-rotate.plist"
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.webhook-token-rotate" 2>/dev/null || true
	launchctl bootstrap "gui/$$(id -u)" \
	  "$(HOME)/Library/LaunchAgents/com.k3d-manager.webhook-token-rotate.plist"
	@echo "Token rotator installed — fires every 6 hours"

## Install the daily state dir cleanup LaunchAgent (run once; safe to re-run)
install-cleanup:
	sed \
	  -e "s|{{K3DM_REPO_ROOT}}|$$(pwd)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.cleanup.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.cleanup.plist"
	if [ "$(K3DM_AGENT_LOAD)" != 0 ]; then \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.cleanup" 2>/dev/null || true; \
	  launchctl bootstrap "gui/$$(id -u)" \
	    "$(HOME)/Library/LaunchAgents/com.k3d-manager.cleanup.plist"; \
	fi
	@echo "Cleanup agent installed — fires daily at 03:00"

## Install the bounded k3d agent health/recovery watchdog (restarts after 3 failures)
install-node-health-watch:
	sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.node-health-watch.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.node-health-watch.plist"
	if [ "$(K3DM_AGENT_LOAD)" != 0 ]; then \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.node-health-watch" 2>/dev/null || true; \
	  launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.node-health-watch.plist"; \
	fi
	@echo "Node health watchdog installed — recovery is bounded to agent-0 with a 5-minute cooldown"

uninstall-node-health-watch:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.node-health-watch" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.node-health-watch.plist"
	@echo "Node health watchdog removed"

## Install the expired-ACG-sandbox reaper (every 10 min; removes the hub registration once the sandbox is gone; Slack notice)
install-sandbox-reaper:
	sed -e "s|{{REPO_ROOT}}|$$(pwd)|g" -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.sandbox-reaper.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.sandbox-reaper.plist"
	if [ "$(K3DM_AGENT_LOAD)" != 0 ]; then \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.sandbox-reaper" 2>/dev/null || true; \
	  launchctl bootstrap "gui/$$(id -u)" "$(HOME)/Library/LaunchAgents/com.k3d-manager.sandbox-reaper.plist"; \
	fi
	@echo "Expired-sandbox reaper installed — fires every 10 minutes"

uninstall-sandbox-reaper:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.sandbox-reaper" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.sandbox-reaper.plist"
	@echo "Expired-sandbox reaper removed"

## Install the Vault port-forward LaunchAgent — keeps kubectl port-forward vault-0 18200:8200 alive
install-vault-port-forward:
	sed \
	  -e "s|{{KUBECTL_PATH}}|$$(command -v kubectl)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.vault-port-forward.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.vault-port-forward.plist"
	bin/launchd-reload com.k3d-manager.vault-port-forward "$(HOME)/Library/LaunchAgents/com.k3d-manager.vault-port-forward.plist"
	@echo "Vault port-forward agent installed — port 18200 will stay open while k3d-cluster is running"

## Stop and remove the Vault port-forward LaunchAgent
uninstall-vault-port-forward:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.vault-port-forward" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.vault-port-forward.plist"
	@echo "Vault port-forward agent removed"

install-prometheus-port-forward:
	sed \
	  -e "s|{{KUBECTL_PATH}}|$$(command -v kubectl)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.prometheus-port-forward.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.prometheus-port-forward.plist"
	bin/launchd-reload com.k3d-manager.prometheus-port-forward "$(HOME)/Library/LaunchAgents/com.k3d-manager.prometheus-port-forward.plist"
	@echo "Prometheus port-forward agent installed — raw backend port 19091 will stay open while the hub cluster is reachable"
	@echo "Run: launchctl kickstart -k \"gui/$$(id -u)/com.k3d-manager.prometheus-auth-proxy\" to bind the authenticated port 19090"

uninstall-prometheus-port-forward:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.prometheus-port-forward" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.prometheus-port-forward.plist"
	@echo "Prometheus port-forward agent removed"

install-hub-pushgateway-port-forward:
	@if [ -e "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-pushgateway-port-forward.plist.pre-cutover" ] && [ "$(HUB_FORWARD_OVERWRITE)" != 1 ]; then \
	  echo "refusing: $(HOME)/Library/LaunchAgents/com.k3d-manager.hub-pushgateway-port-forward.plist is a hub-cutover tunnel to the new hub; run make hub-cutover-rollback to restore it, or set HUB_FORWARD_OVERWRITE=1" >&2; exit 1; fi
	sed \
	  -e "s|{{KUBECTL_PATH}}|$$(command -v kubectl)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.hub-pushgateway-port-forward.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-pushgateway-port-forward.plist"
	bin/launchd-reload com.k3d-manager.hub-pushgateway-port-forward "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-pushgateway-port-forward.plist"
	@echo "Hub Pushgateway port-forward agent installed — port 19094 will stay open while the hub is reachable"

install-prometheus-auth-proxy:
	@bin/k3dm-require-role hub
	@./scripts/k3d-manager observability_install_prometheus_auth_proxy

uninstall-hub-pushgateway-port-forward:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.hub-pushgateway-port-forward" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-pushgateway-port-forward.plist"
	@echo "Hub Pushgateway port-forward agent removed"

install-hub-loki-port-forward:
	@if [ -e "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist.pre-cutover" ] && [ "$(HUB_FORWARD_OVERWRITE)" != 1 ]; then \
	  echo "refusing: $(HOME)/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist is a hub-cutover tunnel to the new hub; run make hub-cutover-rollback to restore it, or set HUB_FORWARD_OVERWRITE=1" >&2; exit 1; fi
	sed \
	  -e "s|{{KUBECTL_PATH}}|$$(command -v kubectl)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.hub-loki-port-forward.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist"
	bin/launchd-reload com.k3d-manager.hub-loki-port-forward "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist"
	@echo "Hub Loki port-forward agent installed — port 19100 will stay open while the hub is reachable"

uninstall-hub-loki-port-forward:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.hub-loki-port-forward" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist"
	@echo "Hub Loki port-forward agent removed"

install-alertmanager-port-forward:
	sed \
	  -e "s|{{KUBECTL_PATH}}|$$(command -v kubectl)|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.alertmanager-port-forward.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.alertmanager-port-forward.plist"
	bin/launchd-reload com.k3d-manager.alertmanager-port-forward "$(HOME)/Library/LaunchAgents/com.k3d-manager.alertmanager-port-forward.plist"
	@echo "Alertmanager port-forward agent installed — raw backend now stays open on port 19093"

uninstall-alertmanager-port-forward:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.alertmanager-port-forward" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.alertmanager-port-forward.plist"
	@echo "Alertmanager port-forward agent removed"

install-alertmanager-auth-proxy:
	sed \
	  -e "s|{{PYTHON3_PATH}}|$(K3DM_PYTHON3_PATH)|g" \
	  -e "s|{{ALERTMANAGER_PROXY_BIN}}|$(CURDIR)/bin/alertmanager-auth-proxy|g" \
	  -e "s|{{ALERTMANAGER_AUTH_FILE}}|$(HOME)/.local/share/k3d-manager/alertmanager-basic-auth.env|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.alertmanager-auth-proxy.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.alertmanager-auth-proxy.plist"
	bin/launchd-reload com.k3d-manager.alertmanager-auth-proxy "$(HOME)/Library/LaunchAgents/com.k3d-manager.alertmanager-auth-proxy.plist"
	@echo "Alertmanager auth proxy installed — localhost:9093 now requires basic auth"

uninstall-alertmanager-auth-proxy:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.alertmanager-auth-proxy" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.alertmanager-auth-proxy.plist"
	@echo "Alertmanager auth proxy removed"

## Seed the orphan cloud-requests data branch (idempotent; safe to re-run)
init-cloud-requests:
	@set -euo pipefail; \
	if [ -n "$$(git ls-remote --heads origin cloud-requests)" ]; then \
	  echo "[init-cloud-requests] origin/cloud-requests already exists — nothing to do"; \
	  exit 0; \
	fi; \
	_empty=$$(git hash-object -w -t blob /dev/null); \
	_idxdir=$$(mktemp -d "$${TMPDIR:-/tmp}/cloud-requests-index.XXXXXX"); \
	trap 'rm -rf "$$_idxdir"' EXIT; \
	_idx="$$_idxdir/index"; \
	GIT_INDEX_FILE="$$_idx" git update-index --add --cacheinfo "100644,$$_empty,ledger/processed.txt"; \
	_tree=$$(GIT_INDEX_FILE="$$_idx" git write-tree); \
	_commit=$$(git commit-tree "$$_tree" -m "chore: seed the cloud-requests data branch"); \
	git push origin "$$_commit:refs/heads/cloud-requests"; \
	echo "[init-cloud-requests] origin/cloud-requests seeded at $$_commit (orphan, ledger/processed.txt only)"

## Install the cloud-session request bridge LaunchAgent (reads origin/cloud-requests every 60s)
install-cloud-bridge:
	@set -euo pipefail; \
	[ -x "$(K3DM_PYTHON3_PATH)" ] || \
	  { echo "[install-cloud-bridge] ERROR: python@3.14 is not installed; run: brew install python@3.14" >&2; exit 1; }; \
	security find-generic-password -s k3dm-webhook-token-reader -a k3dm >/dev/null 2>&1 || \
	  { echo "[install-cloud-bridge] ERROR: Keychain item k3dm-webhook-token-reader (account k3dm) not found — create it from a real terminal first; see docs/howto/cloud-session-requests.md" >&2; exit 1; }; \
	security find-generic-password -s k3dm-hermes-approval-drain-token -a k3dm >/dev/null 2>&1 || \
	  echo "[install-cloud-bridge] WARNING: approval drain token is missing; gated requests will be rejected as not configured" >&2; \
	security find-generic-password -s k3dm-slack-webhook -a k3dm >/dev/null 2>&1 || \
	  echo "[install-cloud-bridge] WARNING: Slack approval webhook is missing; gated requests will be rejected as not configured" >&2; \
	[ -n "$$(git ls-remote --heads origin cloud-requests)" ] || \
	  { echo "[install-cloud-bridge] ERROR: origin/cloud-requests does not exist — run: make init-cloud-requests" >&2; exit 1; }
	sed \
	  -e "s|{{CLOUD_BRIDGE_BIN}}|$(CURDIR)/bin/k3dm-cloud-bridge|g" \
	  -e "s|{{K3DM_REPO_ROOT}}|$(CURDIR)|g" \
	  -e "s|{{CLOUD_BRIDGE_LOG}}|$(HOME)/Library/Logs/k3dm-cloud-bridge.log|g" \
	  -e "s|{{HOME}}|$(HOME)|g" \
	  scripts/etc/launchd/com.k3d-manager.cloud-bridge.plist.tmpl \
	  > "$(HOME)/Library/LaunchAgents/com.k3d-manager.cloud-bridge.plist"
	plutil -lint "$(HOME)/Library/LaunchAgents/com.k3d-manager.cloud-bridge.plist"
	if [ "$(K3DM_AGENT_LOAD)" != 0 ]; then \
	  launchctl bootout "gui/$$(id -u)/com.k3d-manager.cloud-bridge" 2>/dev/null || true; \
	  launchctl bootstrap "gui/$$(id -u)" \
	    "$(HOME)/Library/LaunchAgents/com.k3d-manager.cloud-bridge.plist"; \
	fi
	@echo "Cloud bridge installed — polling origin/cloud-requests every 60s; log: $(HOME)/Library/Logs/k3dm-cloud-bridge.log"

## Revoke cloud-session access — stop and remove the bridge LaunchAgent
uninstall-cloud-bridge:
	launchctl bootout "gui/$$(id -u)/com.k3d-manager.cloud-bridge" 2>/dev/null || true
	rm -f "$(HOME)/Library/LaunchAgents/com.k3d-manager.cloud-bridge.plist"
	@echo "Cloud bridge removed — requests already on origin/cloud-requests are now inert"

## Inject SLACK_BOT_TOKEN (Keychain k3d-manager-slack-bot-token-bot) and SLACK_CHANNEL_ID into the webhook LaunchAgent plist and restart
update-webhook-slack:
	@_tok="$${SLACK_BOT_TOKEN:-$$(security find-generic-password -s k3d-manager-slack-bot-token-bot -w 2>/dev/null)}"; \
	[ -n "$$_tok" ] || { echo "[update-webhook-slack] ERROR: k3d-manager-slack-bot-token-bot not in Keychain (locked? run: security unlock-keychain)" >&2; exit 1; }; \
	_plist="$(HOME)/Library/LaunchAgents/com.k3d-manager.webhook.plist"; \
	[ -f "$$_plist" ] || { echo "[update-webhook-slack] ERROR: $$_plist not found — run: make setup-worker" >&2; exit 1; }; \
	cp -p "$$_plist" "$$_plist.bak-$$(date +%Y%m%d%H%M%S)"; \
	SLACK_TOK="$$_tok" SLACK_CHAN="$${SLACK_CHANNEL_ID:-}" K3DM_STATUS_CHAN="$${K3DM_STATUS_CHANNEL_ID:-}" STATUS_CHAN_EXPORTED="$${K3DM_STATUS_CHANNEL_ID+x}" PLIST="$$_plist" python3 -c 'import os,plistlib,sys; p=os.environ["PLIST"]; d=plistlib.load(open(p,"rb")); e=d.setdefault("EnvironmentVariables",{}); c=os.environ["SLACK_CHAN"] or e.get("SLACK_CHANNEL_ID",""); c or sys.exit("[update-webhook-slack] ERROR: SLACK_CHANNEL_ID not set and not in plist - export SLACK_CHANNEL_ID first"); e["SLACK_BOT_TOKEN"]=os.environ["SLACK_TOK"]; e["SLACK_CHANNEL_ID"]=c; status=os.environ["K3DM_STATUS_CHAN"]; os.environ["STATUS_CHAN_EXPORTED"] and e.__setitem__("K3DM_STATUS_CHANNEL_ID",status); plistlib.dump(d,open(p,"wb")); print("[update-webhook-slack] plist updated (SLACK_BOT_TOKEN, SLACK_CHANNEL_ID)")'
	@$(MAKE) --no-print-directory restart-webhook
	@echo "[update-webhook-slack] webhook restarted"

## Store the Slack user→role allowlist in Keychain and restart the webhook
## Example: make update-webhook-slack-roles K3DM_SLACK_ROLE_MAP=U123:admin,U456:operator
update-webhook-slack-roles:
	@[ -n "$(K3DM_SLACK_ROLE_MAP)" ] || (echo "ERROR: K3DM_SLACK_ROLE_MAP not set — use user_id:role[,user_id:role...]"; exit 1)
	@security add-generic-password -U -s k3dm-slack-role-map -a k3dm -w "$(K3DM_SLACK_ROLE_MAP)"
	$(MAKE) restart-webhook
	@echo "K3DM_SLACK_ROLE_MAP stored in Keychain — webhook restarted"

## Store Slack notification route aliases in Keychain and restart the webhook
update-webhook-slack-routes:
	@[ -n "$${K3DM_SLACK_NOTIFICATION_ROUTES:-}" ] || { echo "ERROR: K3DM_SLACK_NOTIFICATION_ROUTES not set" >&2; exit 1; }
	@PYTHONPATH=scripts/lib python3 -c 'import os,sys; from webhook.notify_routes import parse_routes, RouteMapError; raw=os.environ["K3DM_SLACK_NOTIFICATION_ROUTES"]; exec("try:\n parse_routes(raw)\nexcept RouteMapError:\n sys.exit(1)")' || { echo "ERROR: invalid notification route map" >&2; exit 1; }
	@security add-generic-password -U -s k3dm-slack-notification-routes -a k3dm -w "$${K3DM_SLACK_NOTIFICATION_ROUTES}"
	@$(MAKE) restart-webhook

## Inject SLACK_SIGNING_SECRET (Keychain k3dm-slack-signing-secret) into the webhook LaunchAgent plist and restart
update-webhook-slack-secret:
	@_sig="$$(security find-generic-password -s k3dm-slack-signing-secret -a k3dm -w 2>/dev/null)"; \
	[ -n "$$_sig" ] || { echo "[update-webhook-slack-secret] ERROR: k3dm-slack-signing-secret not in Keychain (locked? run: security unlock-keychain; to add, run: security add-generic-password -s k3dm-slack-signing-secret -a k3dm -w  and paste at the prompt)" >&2; exit 1; }; \
	_plist="$(HOME)/Library/LaunchAgents/com.k3d-manager.webhook.plist"; \
	[ -f "$$_plist" ] || { echo "[update-webhook-slack-secret] ERROR: $$_plist not found — run: make setup-worker" >&2; exit 1; }; \
	cp -p "$$_plist" "$$_plist.bak-$$(date +%Y%m%d%H%M%S)"; \
	SLACK_SIG="$$_sig" PLIST="$$_plist" python3 -c 'import os,plistlib; p=os.environ["PLIST"]; d=plistlib.load(open(p,"rb")); d.setdefault("EnvironmentVariables",{})["SLACK_SIGNING_SECRET"]=os.environ["SLACK_SIG"]; plistlib.dump(d,open(p,"wb")); print("[update-webhook-slack-secret] plist updated (SLACK_SIGNING_SECRET)")'
	@$(MAKE) --no-print-directory restart-webhook
	@echo "[update-webhook-slack-secret] webhook restarted"

## Bootstrap Cloudflare Worker + webhook daemon (one-time per environment; safe to re-run)
setup-worker:
	bin/k3dm-webhook-setup
	bin/k3dm-worker-setup

# Defines _kc_read: print one k3dm Keychain item, or name the item and say whether
# the keychain is locked (a non-GUI session) or the item is missing. Never prints a value on error.
KEYCHAIN_READ = _kc_read() { _v=$$(security find-generic-password -s "$$1" -a k3dm -w 2>/dev/null) && [ -n "$$_v" ] && { printf '%s' "$$_v"; return 0; }; _info=$$(security show-keychain-info 2>&1 || true); case "$$_info" in *"User interaction is not allowed"*) echo "ERROR: $$1 unreadable — the login keychain is locked or not reachable from this session; run security unlock-keychain in a GUI terminal" >&2 ;; *) echo "ERROR: $$1 missing from Keychain — run $$2" >&2 ;; esac; return 1; }

## Re-deploy Cloudflare Worker and sync secrets from Keychain (run after Worker code changes)
deploy-worker:
	@"$(CURDIR)/bin/k3dm-wrangler" --prepare || exit 1; \
	$(KEYCHAIN_READ); \
	_cf=$$(_kc_read k3dm-cloudflare-api-token bin/k3dm-worker-setup) || exit 1; \
	_tok=$$(_kc_read k3dm-webhook-token bin/k3dm-webhook-setup) || exit 1; \
	_sig=$$(_kc_read k3dm-slack-signing-secret bin/k3dm-worker-setup) || exit 1; \
	cd workers/slack-relay && \
	printf '%s' "$$_tok" | CLOUDFLARE_API_TOKEN="$$_cf" "$(CURDIR)/bin/k3dm-wrangler" secret put WEBHOOK_TOKEN && \
	printf '%s' "$$_sig" | CLOUDFLARE_API_TOKEN="$$_cf" "$(CURDIR)/bin/k3dm-wrangler" secret put SLACK_SIGNING_SECRET && \
	CLOUDFLARE_API_TOKEN="$$_cf" "$(CURDIR)/bin/k3dm-wrangler" deploy && \
	_ts=$$(date +%s) && \
	_body='command=%2Fcluster-status&text=&response_url=https%3A%2F%2Fexample.com' && \
	_sig=$$(BODY="$$_body" SECRET="$$_sig" TS="$$_ts" python3 -c 'import hmac,hashlib,os; body=os.environ["BODY"]; secret=os.environ["SECRET"].encode(); ts=os.environ["TS"]; msg=f"v0:{ts}:{body}".encode(); print("v0="+hmac.new(secret, msg, hashlib.sha256).hexdigest())') && \
	_code=$$(curl -sS -o /dev/null -w '%{http_code}' \
	  -X POST 'https://k3dm-slack-relay.k3dm.workers.dev' \
	  -H "X-Slack-Request-Timestamp: $$_ts" \
	  -H @<(printf 'X-Slack-Signature: %s\n' "$$_sig") \
	  --data "$$_body" 2>/dev/null || true) && \
	[ "$$_code" = "200" ]

## List or safely set an allowlisted GitHub Actions secret (NAME=<workflow secret>)
gh-secret:
	@set -euo pipefail; \
	 _allowed="$$(grep -rhoE 'secrets\.[A-Z0-9_]+' "$(GH_WORKFLOWS_DIR)" --include='*.yml' --include='*.yaml' 2>/dev/null | cut -d. -f2 | grep -v '^GITHUB_TOKEN$$' | sort -u || true)"; \
	 _secrets="$$(gh secret list --repo "$(GH_REPO)")"; \
	 _print_allowed() { \
	   echo 'Allowed names:'; \
	   while IFS= read -r _name; do \
	     [ -n "$$_name" ] || continue; \
	     _date="$$(printf '%s\n' "$$_secrets" | awk -v name="$$_name" '$$1 == name { print $$2; exit }')"; \
	     [ -n "$$_date" ] || _date='(not set)'; \
	     printf '%s %s\n' "$$_name" "$$_date"; \
	   done <<< "$$_allowed"; \
	 }; \
	 if [ -z "$(NAME)" ]; then \
	   _print_allowed; \
	   while IFS= read -r _row; do \
	     _name="$${_row%%[[:space:]]*}"; \
	     [ -n "$$_name" ] || continue; \
	     if ! grep -Fxq "$$_name" <<< "$$_allowed"; then printf '%s unused (typo?)\n' "$$_name"; fi; \
	   done <<< "$$_secrets"; \
	   exit 0; \
	 fi; \
	 if ! grep -Fxq "$(NAME)" <<< "$$_allowed"; then \
	   echo "ERROR: secret '$(NAME)' is not referenced by a workflow." >&2; \
	   _print_allowed; \
	   exit 1; \
	 fi; \
	 gh secret set "$(NAME)" --repo "$(GH_REPO)"; \
	 _date="$$(gh secret list --repo "$(GH_REPO)" | awk -v name="$(NAME)" '$$1 == name { print $$2; exit }')"; \
	 printf '%s %s\n' "$(NAME)" "$${_date:-unknown}"

## Sync the relay's Keychain secrets to GitHub Actions without exposing values
gh-secret-sync-relay:
	@set -euo pipefail; \
	 _tok="$$(security find-generic-password -s k3dm-webhook-token -a k3dm -w 2>/dev/null || true)"; \
	 _sig="$$(security find-generic-password -s k3dm-slack-signing-secret -a k3dm -w 2>/dev/null || true)"; \
	 [ -n "$$_tok" ] || { echo "ERROR: k3dm-webhook-token missing from Keychain — run bin/k3dm-webhook-setup" >&2; exit 1; }; \
	 [ -n "$$_sig" ] || { echo "ERROR: k3dm-slack-signing-secret missing from Keychain — run bin/k3dm-worker-setup" >&2; exit 1; }; \
	 printf '%s' "$$_tok" | gh secret set K3DM_WEBHOOK_TOKEN --repo "$(GH_REPO)"; \
	 printf '%s' "$$_sig" | gh secret set SLACK_SIGNING_SECRET --repo "$(GH_REPO)"

## Backup Cloudflare tunnel credentials to macOS Keychain + Vault (run after rotating credentials)
cloudflared-backup:
	@set -euo pipefail; \
	source "$(CURDIR)/scripts/lib/cloudflared_keychain.sh"; \
	_creds_file="$$HOME/.cloudflared/bb7ece59-8680-4310-9437-232f862e2773.json"; \
	_cert_file="$$HOME/.cloudflared/cert.pem"; \
	_tok=$$(kubectl get secret vault-root -n secrets --context k3d-k3d-cluster \
	  -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d); \
	_cloudflared_keychain_write_file k3d-manager-cloudflared-credentials "$$_creds_file"; \
	_cloudflared_keychain_write_file k3d-manager-cloudflared-cert "$$_cert_file"; \
	echo "[cloudflared-backup] Keychain updated"; \
	CREDS="$$(<"$$_creds_file")" CERT="$$(<"$$_cert_file")" python3 -c 'import json,os; print(json.dumps({"data":{"credentials_json":os.environ["CREDS"],"cert_pem":os.environ["CERT"],"tunnel_id":"bb7ece59-8680-4310-9437-232f862e2773","tunnel_name":"k3d-manager"}}))' | \
	curl -sf -X POST -H @<(printf 'X-Vault-Token: %s\n' "$$_tok") -H "Content-Type: application/json" \
	  "http://127.0.0.1:18200/v1/secret/data/k3d-manager/cloudflared" --data-binary @- >/dev/null; \
	echo "[cloudflared-backup] Vault updated"

.PHONY: exposure-check

## Check public TCP ports from an outside host
exposure-check:
	@./bin/k3dm-exposure-check $(if $(filter undefined,$(origin CONTEXT)),,--context "$(CONTEXT)") $(if $(filter undefined,$(origin ALLOW_FILE)),,--allow-file "$(ALLOW_FILE)") $(if $(filter undefined,$(origin EXTRA_PORTS)),,--extra-ports "$(EXTRA_PORTS)") $(if $(filter undefined,$(origin TIMEOUT)),,--timeout "$(TIMEOUT)")

## Render, check, or install the repo-managed Cloudflare tunnel config (APPLY=1 installs)
cloudflared-config:
	@set -euo pipefail; \
	_cf_provider="$${CF_PROVIDER:-k3s-hostinger}"; \
	_cf_config="$${CF_CONFIG:-$(HOME)/.cloudflared/config.yml}"; \
	_cf_source="$(CURDIR)/scripts/etc/cloudflared/config.yml"; \
	_cf_table="$(CURDIR)/scripts/etc/cloudflared/origins.tsv"; \
	_cf_rendered=$$(mktemp "$${TMPDIR:-/tmp}/k3d-manager-cloudflared.XXXXXX"); \
	trap 'rm -f -- "$$_cf_rendered"' EXIT; \
	if ! awk -F '\t' -v provider="$$_cf_provider" 'NR > 1 && $$2 == provider { found=1 } END { exit found ? 0 : 1 }' "$$_cf_table"; then \
		echo "ERROR: unknown CF_PROVIDER: $$_cf_provider" >&2; exit 2; \
	fi; \
	source "$(CURDIR)/scripts/lib/cloudflared_render.sh"; \
	_hub_recovery_render_cloudflared_config "$$_cf_provider" "$$_cf_source" "$$_cf_table" > "$$_cf_rendered"; \
	if [[ -f "$$_cf_config" ]] && cmp -s "$$_cf_rendered" "$$_cf_config"; then \
		echo "cloudflared config up to date ($$_cf_provider)"; exit 0; \
	fi; \
	if [[ -f "$$_cf_config" ]]; then diff -u "$$_cf_config" "$$_cf_rendered" || true; else diff -u /dev/null "$$_cf_rendered" || true; fi; \
	if [[ "$${APPLY:-0}" != "1" ]]; then \
		echo "drift: rerun with APPLY=1 to install" >&2; exit 1; \
	fi; \
	mkdir -p "$$(dirname "$$_cf_config")"; \
	if [[ -f "$$_cf_config" ]]; then cp "$$_cf_config" "$${_cf_config}.bak.$$(date -u +%Y%m%dT%H%M%SZ)"; fi; \
	cp "$$_cf_rendered" "$$_cf_config"; \
	echo "installed cloudflared config ($$_cf_provider)"; \
	echo "hint: launchctl kickstart -k \"gui/$$(id -u)/com.k3d-manager.cloudflare-tunnel\""

## Backup k3s etcd snapshot + kubeconfig to OCI object storage (k3s-oci only)
backup:
	@case "$(CLUSTER_PROVIDER)" in \
	  k3s-oci) CLUSTER_PROVIDER=k3s-oci ./scripts/k3d-manager oci_backup ;; \
	  *)       echo "[make] backup only supported for CLUSTER_PROVIDER=k3s-oci" ; exit 1 ;; \
	esac

## Restore k3s etcd snapshot + kubeconfig from OCI object storage (k3s-oci only)
restore:
	@case "$(CLUSTER_PROVIDER)" in \
	  k3s-oci) CLUSTER_PROVIDER=k3s-oci ./scripts/k3d-manager oci_restore ;; \
	  *)       echo "[make] restore only supported for CLUSTER_PROVIDER=k3s-oci" ; exit 1 ;; \
	esac

## Show all service login credentials (Hub k3d cluster must be running)
show-service-passwords:
	@_vault_tok=$$(kubectl get secret vault-root -n secrets --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode); \
	[ -n "$$_vault_tok" ] || { echo "[show-service-passwords] ERROR: cannot read secrets/vault-root (check k3d-k3d-cluster context)" >&2; exit 1; }; \
	if ! printf 'X-Vault-Token: %s\n' "$$_vault_tok" | curl -q -sf -H @- "http://127.0.0.1:18200/v1/auth/token/lookup-self" -o /dev/null 2>/dev/null; then \
		echo "[show-service-passwords] Vault credential lookup unavailable; restarting its port-forward" >&2; \
		$(MAKE) --no-print-directory install-vault-port-forward >/dev/null; \
		__vault_ready=0; \
		for __vault_attempt in 1 2 3 4 5 6 7 8 9 10; do \
			sleep 1; \
			if printf 'X-Vault-Token: %s\n' "$$_vault_tok" | curl -q -sf -H @- "http://127.0.0.1:18200/v1/auth/token/lookup-self" -o /dev/null 2>/dev/null; then __vault_ready=1; break; fi; \
		done; \
		[ "$$__vault_ready" -eq 1 ] || { echo "[show-service-passwords] ERROR: Vault unreachable at 127.0.0.1:18200 with the secrets/vault-root token (port-forward restarted, still failing)" >&2; exit 1; }; \
	fi
	@echo ""
	@echo "  === Service Credentials ==="
	@echo ""
	@_vault_tok=$$(kubectl get secret vault-root -n secrets \
	  --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode); \
	_argocd_vault_pw=$$(printf 'X-Vault-Token: %s\n' "$$_vault_tok" | curl -q -sf -H @- \
	  "http://127.0.0.1:18200/v1/secret/data/argocd/admin" 2>/dev/null | \
	  python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["data"].get("password",""))' 2>/dev/null || true); \
	_argocd_initial_pw=$$(kubectl get secret argocd-initial-admin-secret -n cicd \
	  --context k3d-k3d-cluster -o jsonpath='{.data.password}' 2>/dev/null | base64 --decode 2>/dev/null || true); \
	_argocd_url="$${SHOW_SERVICE_PASSWORDS_ARGOCD_URL:-https://argocd.3ai-talk.org}"; _argocd_vault_code=000; _argocd_initial_code=000; _argocd_vault_rejected=0; \
	for _argocd_candidate in vault initial; do \
	  if [ "$$_argocd_candidate" = vault ]; then _argocd_candidate_pw="$$_argocd_vault_pw"; else _argocd_candidate_pw="$$_argocd_initial_pw"; fi; \
	  if [ -n "$$_argocd_candidate_pw" ]; then \
	    _argocd_code=$$(printf '%s' "$$_argocd_candidate_pw" | jq -Rs '{username:"admin",password:(.|rtrimstr("\n"))}' | curl -q -s -o /dev/null -w '%{http_code}' -H 'User-Agent: k3dm-show-service-passwords/1' -H 'Content-Type: application/json' --data @- "$$_argocd_url/api/v1/session" || true); \
	    if [ "$$_argocd_candidate" = vault ]; then _argocd_vault_code="$$_argocd_code"; else _argocd_initial_code="$$_argocd_code"; fi; \
	    if [ "$$_argocd_code" = 200 ]; then _argocd="$$_argocd_candidate_pw"; break; fi; \
	    if [ "$$_argocd_candidate" = vault ] && [ "$$_argocd_code" != 000 ] && [ "$${_argocd_code#5}" = "$$_argocd_code" ]; then _argocd_vault_rejected=1; fi; \
	  fi; \
	done; \
	if [ -z "$$_argocd" ]; then _argocd="$$_argocd_vault_pw"; [ -n "$$_argocd" ] || _argocd="$$_argocd_initial_pw"; fi; \
	echo "  ArgoCD      https://argocd.3ai-talk.org";\
	echo "    user:     admin";\
	echo "    password: $${_argocd:-N/A}";\
	if [ "$$_argocd_vault_rejected" -eq 1 ] && [ "$$_argocd_initial_code" = 200 ]; then echo "    note:     Vault secret/argocd/admin is stale (rejected by ArgoCD)"; elif [ "$$_argocd_vault_code" != 200 ] && [ "$$_argocd_initial_code" != 200 ]; then echo "    note:     not verified against ArgoCD"; fi;\
	echo ""
	@_vault_tok=$$(kubectl get secret vault-root -n secrets \
	  --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d); \
	_grafana=$$(printf 'X-Vault-Token: %s\n' "$$_vault_tok" | curl -q -sf -H @- \
	  "http://127.0.0.1:18200/v1/secret/data/observability/grafana" 2>/dev/null | \
	  python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["data"].get("password","N/A"))' 2>/dev/null || true); \
	echo "  Grafana     https://grafana.3ai-talk.org";\
	echo "    user:     admin";\
	echo "    password: $${_grafana:-N/A}";\
	echo ""
	@_vault_tok=$$(kubectl get secret vault-root -n secrets \
	  --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d); \
	_prom_creds=$$(printf 'X-Vault-Token: %s\n' "$$_vault_tok" | curl -q -sf \
	  -H @- \
	  "http://127.0.0.1:18200/v1/secret/data/k3d-manager/prometheus-basic-auth" 2>/dev/null \
	  | python3 -c 'import json,sys; d=json.load(sys.stdin)["data"]["data"]; print(d.get("user","admin")+"|"+d.get("password","N/A"))' 2>/dev/null || true); \
	_prom_user=$${_prom_creds%%|*}; \
	_prom_pass=$${_prom_creds##*|}; \
	echo "  Prometheus  https://prometheus.3ai-talk.org";\
	echo "    user:     $${_prom_user:-admin}";\
	echo "    password: $${_prom_pass:-N/A}";\
	echo ""
	@_am_auth_file="$${HOME}/.local/share/k3d-manager/alertmanager-basic-auth.env"; \
	if [ -r "$$_am_auth_file" ]; then \
	  _am_user=$$(grep -E '^ALERTMANAGER_BASIC_AUTH_USER=' "$$_am_auth_file" | head -1 | cut -d= -f2-); \
	  _am_pass=$$(grep -E '^ALERTMANAGER_BASIC_AUTH_PASSWORD=' "$$_am_auth_file" | head -1 | cut -d= -f2-); \
	else \
	  _am_user="admin"; \
	  _am_pass="N/A"; \
	fi; \
	echo "  Alertmanager https://alertmanager.3ai-talk.org";\
	echo "    user:     $${_am_user:-admin}";\
	echo "    password: $${_am_pass:-N/A}";\
	echo ""
	@_kc=$$(kubectl get secret keycloak-secrets -n identity \
	  --context k3d-k3d-cluster -o jsonpath='{.data.KEYCLOAK_ADMIN_PASSWORD}' 2>/dev/null | base64 --decode); \
	[ -n "$$_kc" ] || _kc=$$(kubectl get secret keycloak-admin-secret -n identity \
	  --context k3d-k3d-cluster -o jsonpath='{.data.password}' 2>/dev/null | base64 --decode); \
	_realm_admin=$$(./bin/get-keycloak-password admin -q 2>/dev/null || true); \
	_dev=$$(./bin/get-keycloak-password developer -q 2>/dev/null || true); \
	_op=$$(./bin/get-keycloak-password operator -q 2>/dev/null || true); \
	_kc_hint="N/A"; \
	if [ -z "$$_realm_admin$$_dev$$_op" ]; then \
	  _kc_hint="no Vault record on this cluster (LDAP accounts exist; only bin/cluster-up Step 10d.5 stores the plaintext, and it cannot be recovered - reset to display)"; \
	fi; \
	echo "  Frontend    https://frontend.3ai-talk.org  (login via Keycloak SSO)";\
	echo "  Keycloak    https://keycloak.3ai-talk.org";\
	echo "    user:     admin";\
	echo "    password: $${_kc:-N/A}";\
	echo "    realm SSO users (secret/keycloak/users/*):";\
	echo "      user:     admin";\
	echo "      password: $${_realm_admin:-$$_kc_hint}";\
	echo "      user:     developer";\
	echo "      password: $${_dev:-$$_kc_hint}";\
	echo "      user:     operator";\
	echo "      password: $${_op:-$$_kc_hint}";\
	echo ""

## Check shopping-cart DB/broker/cache passwords against their Secrets (APPLY=1 fixes + restarts consumers)
shopping-cart-credential-drift:
	@./scripts/k3d-manager shopping_cart_credential_drift --context "$(or $(CONTEXT),ubuntu-hostinger)" $(if $(filter 1,$(APPLY)),--apply,)

## Store Alertmanager credentials in Vault (requires Hub Vault + port-forward)
## Each value resolves from env, then Keychain, then an interactive prompt. Runs
## non-interactively when ALERTMANAGER_GMAIL_FROM and ALERTMANAGER_SMS_GATEWAY are set.
alertmanager-secret:
	@. scripts/lib/keychain_write.sh; \
	_tok=$$(kubectl get secret vault-root -n secrets --context k3d-k3d-cluster \
	  -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d); \
	[ -n "$$_tok" ] || { echo "[alertmanager-secret] ERROR: cannot read Hub Vault root token" >&2; exit 1; }; \
	_gmail="$${ALERTMANAGER_GMAIL_FROM:-}"; \
	[ -n "$$_gmail" ] || _gmail=$$(security find-generic-password -a "$$USER" -s k3dm-alertmanager-gmail-from -w 2>/dev/null || true); \
	_sms="$${ALERTMANAGER_SMS_GATEWAY:-}"; \
	[ -n "$$_sms" ] || _sms=$$(security find-generic-password -a "$$USER" -s k3dm-alertmanager-sms-gateway -w 2>/dev/null || true); \
	_pw=$$(security find-generic-password -a "$$USER" -s k3dm-alertmanager-gmail-app-password -w 2>/dev/null || true); \
	if [ -t 0 ]; then \
	  [ -n "$$_gmail" ] || read -r -p "Gmail from address: " _gmail; \
	  [ -n "$$_pw" ] || { read -r -s -p "Gmail app password: " _pw; echo; }; \
	  [ -n "$$_sms" ] || read -r -p "SMS gateway (10digits@tmomail.net): " _sms; \
	fi; \
	_missing=; \
	[ -n "$$_gmail" ] || _missing="$$_missing gmail_from(env ALERTMANAGER_GMAIL_FROM)"; \
	[ -n "$$_pw" ] || _missing="$$_missing gmail_app_pw(Keychain k3dm-alertmanager-gmail-app-password)"; \
	[ -n "$$_sms" ] || _missing="$$_missing sms_gateway(env ALERTMANAGER_SMS_GATEWAY)"; \
	if [ -n "$$_missing" ]; then \
	  echo "[alertmanager-secret] ERROR: unresolved:$$_missing" >&2; \
	  echo "[alertmanager-secret] set the named env vars, or run this target from a real terminal to be prompted" >&2; \
	  exit 1; \
	fi; \
	printf '%s' "$$_gmail" | grep -qE '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z][A-Za-z]+$$' || \
	  { echo "[alertmanager-secret] ERROR: gmail_from is not an email address (placeholder text?)" >&2; exit 1; }; \
	printf '%s' "$$_sms" | grep -qE '^[0-9]{10}@[A-Za-z0-9.-]+\.[A-Za-z][A-Za-z]+$$' || \
	  { echo "[alertmanager-secret] ERROR: sms_gateway must be 10digits@gateway.domain (placeholder text?)" >&2; exit 1; }; \
	printf '%s' "$$_pw" | grep -qE '^.{8,}$$' || \
	  { echo "[alertmanager-secret] ERROR: gmail_app_pw is implausibly short" >&2; exit 1; }; \
	VAULT_TOKEN="$$_tok" GMAIL_FROM="$$_gmail" GMAIL_PW="$$_pw" SMS_GW="$$_sms" python3 -c 'import json,os,urllib.request as u; a="http://127.0.0.1:18200/v1/secret/data/k3d-manager/alertmanager"; h={"X-Vault-Token":os.environ["VAULT_TOKEN"],"Content-Type":"application/json"}; p={"data":{"gmail_from":os.environ["GMAIL_FROM"],"gmail_app_pw":os.environ["GMAIL_PW"],"sms_gateway":os.environ["SMS_GW"]}}; u.urlopen(u.Request(a,data=json.dumps(p).encode(),headers=h,method="POST"))' || \
	  { echo "[alertmanager-secret] ERROR: Vault write failed (is the Vault port-forward on 127.0.0.1:18200 up?)" >&2; exit 1; }; \
	echo "[alertmanager-secret] Credentials stored in Vault"; \
	_keychain_write k3dm-alertmanager-gmail-from "$$USER" "$$_gmail" 2>/dev/null && \
	  echo "[alertmanager-secret] gmail_from backed up to Keychain"; \
	_keychain_write k3dm-alertmanager-sms-gateway "$$USER" "$$_sms" 2>/dev/null && \
	  echo "[alertmanager-secret] sms_gateway backed up to Keychain"; \
	_keychain_write k3dm-alertmanager-gmail-app-password "$$USER" "$$_pw" 2>/dev/null && \
	  echo "[alertmanager-secret] gmail_app_pw backed up to Keychain"

## Store the optional Hub-only urgent-alert Slack incoming webhook URL in Vault
alertmanager-slack-secret:
	@set +x; \
	if [ -t 0 ]; then \
	  printf 'Slack incoming webhook URL: ' >&2; stty -echo; IFS= read -r _url; _read_status=$$?; stty echo; printf '\n' >&2; \
	else \
	  _url="$$(cat)"; _read_status=$$?; \
	fi; \
	[ "$$_read_status" -eq 0 ] || { echo '[alertmanager-slack-secret] ERROR: could not read URL' >&2; exit 1; }; \
	_body=$$(mktemp) && _hdr=$$(mktemp) || { echo '[alertmanager-slack-secret] ERROR: could not create temporary files' >&2; exit 1; }; \
	trap 'rm -f "$$_body" "$$_hdr"' EXIT; \
	if ! printf '%s' "$$_url" | python3 -c 'import re,sys; raw=sys.stdin.read(); raw=raw[:-1] if raw.endswith("\n") else raw; sys.exit(0 if re.fullmatch(r"https://hooks\.slack\.com/services/[A-Za-z0-9/_-]+", raw, flags=re.ASCII) else 1)' >/dev/null 2>&1; then \
	  echo '[alertmanager-slack-secret] ERROR: URL is empty or invalid' >&2; exit 1; \
	fi; \
	printf '%s' "$$_url" | python3 -c 'import json,sys; raw=sys.stdin.read(); raw=raw[:-1] if raw.endswith("\n") else raw; json.dump({"data":{"url":raw}},sys.stdout)' > "$$_body" || { echo '[alertmanager-slack-secret] ERROR: URL is invalid' >&2; exit 1; }; \
	_tok=$$(kubectl get secret vault-root -n secrets --context k3d-k3d-cluster -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d); \
	[ -n "$$_tok" ] || { echo '[alertmanager-slack-secret] ERROR: cannot read Hub Vault root token' >&2; exit 1; }; \
	printf 'X-Vault-Token: %s\n' "$$_tok" > "$$_hdr"; \
	curl -sf --request POST --header "@$$_hdr" --header 'Content-Type: application/json' --data-binary "@$$_body" \
	  http://127.0.0.1:18200/v1/secret/data/k3d-manager/alertmanager-slack >/dev/null || \
	  { echo '[alertmanager-slack-secret] ERROR: Vault write failed (is the Vault port-forward on 127.0.0.1:18200 up?)' >&2; exit 1; }; \
	echo '[alertmanager-slack-secret] URL stored in Hub Vault'

## Restore the Alertmanager Gmail App Password from Keychain into Vault, then rebuild the Alertmanager Secret
restore-google-app-password:
	@_tok=$$(kubectl get secret vault-root -n secrets --context k3d-k3d-cluster \
	  -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d); \
	[ -n "$$_tok" ] || { echo "[restore-google-app-password] ERROR: cannot read Hub Vault root token" >&2; exit 1; }; \
	_pw_err=$$(mktemp); _pw=$$(security find-generic-password -a "$$USER" -s k3dm-alertmanager-gmail-app-password -w 2>"$$_pw_err" || true); _pw_stderr=$$(cat "$$_pw_err"); \
	if [ -z "$$_pw" ]; then \
	  if security find-generic-password -a "$$USER" -s k3dm-alertmanager-gmail-app-password >/dev/null 2>"$$_pw_err"; then \
	    echo "[restore-google-app-password] ERROR: item exists but is EMPTY — re-create it with: make alertmanager-secret" >&2; \
	  else \
	    echo "[restore-google-app-password] ERROR: $$_pw_stderr" >&2; \
	  fi; \
	  rm -f "$$_pw_err"; exit 1; \
	fi; rm -f "$$_pw_err"; \
	_gmail=$$(security find-generic-password -a "$$USER" -s k3dm-alertmanager-gmail-from -w 2>/dev/null || true); \
	_sms=$$(security find-generic-password -a "$$USER" -s k3dm-alertmanager-sms-gateway -w 2>/dev/null || true); \
	_missing=; \
	[ -n "$$_gmail" ] || _missing="$$_missing k3dm-alertmanager-gmail-from"; \
	[ -n "$$_sms" ] || _missing="$$_missing k3dm-alertmanager-sms-gateway"; \
	if [ -n "$$_missing" ]; then \
	  echo "[restore-google-app-password] ERROR: not in Keychain:$$_missing" >&2; \
	  echo "[restore-google-app-password] run: make alertmanager-secret (it stores these for future restores)" >&2; \
	  exit 1; \
	fi; \
	VAULT_TOKEN="$$_tok" GMAIL_PW="$$_pw" GMAIL_FROM="$$_gmail" SMS_GW="$$_sms" python3 -c 'import json,os,urllib.request as u; a="http://127.0.0.1:18200/v1/secret/data/k3d-manager/alertmanager"; h={"X-Vault-Token":os.environ["VAULT_TOKEN"],"Content-Type":"application/json"}; p={"data":{"gmail_from":os.environ["GMAIL_FROM"],"gmail_app_pw":os.environ["GMAIL_PW"],"sms_gateway":os.environ["SMS_GW"]}}; u.urlopen(u.Request(a,data=json.dumps(p).encode(),headers=h,method="POST"))' && \
	echo "[restore-google-app-password] Vault updated — rebuilding Alertmanager Secret" && \
	$(MAKE) observability

## Restore cosign signing material and the ESO read grant on one cluster, then resync its
## cosign-public-key ExternalSecret. Idempotent: restores the key from the Keychain backup only if
## Vault lacks it, and adds the cosign-verify grant only if the ESO role lacks it. Never generates
## a key (that is signing_init, which forces re-signing every image). CONTEXT pins the cluster via
## a temporary kubeconfig; the global current-context is not changed.
## Hub: make signing-restore   Hostinger: make signing-restore CONTEXT=ubuntu-hostinger
##   SIGNING_ES_NAMESPACE=kyverno SIGNING_ESO_ROLE=eso-app-cluster
##   SIGNING_ESO_AUTH_MOUNT=kubernetes-ubuntu-hostinger
signing-restore:
	@_ctx="$(or $(CONTEXT),$(INFRA_CONTEXT))"; _ns="$${SIGNING_ES_NAMESPACE:-platform-ops}"; \
	_kc="$$(mktemp)"; [ -n "$$_kc" ] && [ -f "$$_kc" ] || { echo "[signing-restore] ERROR: mktemp failed" >&2; exit 1; }; \
	trap 'rm -f "$$_kc"' EXIT; \
	kubectl config view --minify --flatten --context "$$_ctx" > "$$_kc" 2>/dev/null && [ -s "$$_kc" ] || { \
	  echo "[signing-restore] ERROR: kube context '$$_ctx' not found" >&2; exit 1; }; \
	echo "[signing-restore] restoring on $$_ctx (ExternalSecret namespace $$_ns)"; \
	KUBECONFIG="$$_kc" ./scripts/k3d-manager signing_restore || { \
	  echo "[signing-restore] ERROR: signing_restore failed on $$_ctx" >&2; exit 1; }; \
	if kubectl --context "$$_ctx" -n "$$_ns" get externalsecret cosign-public-key >/dev/null 2>&1; then \
	  kubectl --context "$$_ctx" -n "$$_ns" annotate externalsecret cosign-public-key \
	    force-sync="$$(date +%s)" --overwrite >/dev/null && \
	  kubectl --context "$$_ctx" -n "$$_ns" wait externalsecret cosign-public-key \
	    --for=condition=Ready --timeout=60s; \
	else \
	  echo "[signing-restore] no cosign-public-key ExternalSecret in $$_ns on $$_ctx; nothing to resync"; \
	fi

## Re-mint the Hermes ArgoCD API token and store it in the Keychain (k3dm-hermes-argocd-token).
## Required after ANY ArgoCD rebuild: a rebuild regenerates server.secretkey, which permanently
## invalidates every token minted before it — the CLI reports "token signature is invalid", which
## is neither an expiry nor a revocation, and retrying can never succeed.
## The admin password resolves from ARGOCD_ADMIN_PASSWORD, Vault secret/argocd/admin,
## then the argocd-initial-admin-secret Secret. Override the endpoint with ARGOCD_HOST.
## Never prints the token or either password.
argocd-hermes-token:
	@. scripts/lib/keychain_write.sh; \
	[ -t 0 ] || { \
	  echo "[argocd-hermes-token] ERROR: refusing to run without a terminal." >&2; \
	  echo "[argocd-hermes-token] This target mints a credential; it must not run unattended." >&2; \
	  exit 1; \
	}; \
	_host="$${ARGOCD_HOST:-argocd.3ai-talk.org}"; \
	_ns="$${ARGOCD_NAMESPACE:-cicd}"; \
	_pw="$${ARGOCD_ADMIN_PASSWORD:-}"; \
	if [ -z "$$_pw" ]; then \
	  _vault_tok=$$(kubectl get secret vault-root -n secrets --context k3d-k3d-cluster \
	    -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode 2>/dev/null || true); \
	  if [ -n "$$_vault_tok" ]; then \
	    _vault_hdr=$$(mktemp); trap 'rm -f "$$_vault_hdr"' EXIT; \
	    printf 'X-Vault-Token: %s\n' "$$_vault_tok" >"$$_vault_hdr"; \
	    _pw=$$(curl -sf -H "@$$_vault_hdr" http://127.0.0.1:18200/v1/secret/data/argocd/admin 2>/dev/null | \
	      python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["data"].get("password", ""))' 2>/dev/null || true); \
	    rm -f "$$_vault_hdr"; trap - EXIT; \
	  fi; \
	fi; \
	[ -n "$$_pw" ] || _pw=$$(kubectl get secret argocd-initial-admin-secret -n "$$_ns" \
	  --context k3d-k3d-cluster -o jsonpath='{.data.password}' 2>/dev/null | base64 --decode 2>/dev/null); \
	[ -n "$$_pw" ] || { \
	  echo "[argocd-hermes-token] ERROR: no admin password. Set ARGOCD_ADMIN_PASSWORD, check Vault" >&2; \
	  echo "[argocd-hermes-token]        secret/argocd/admin, or check argocd-initial-admin-secret in $$_ns." >&2; \
	  exit 1; \
	}; \
	_tok=$$(ARGOCD_HOST="$$_host" ARGOCD_ADMIN_PW="$$_pw" python3 -c 'import json,os,urllib.request as u; UA="k3d-manager/argocd-hermes-token"; h=os.environ["ARGOCD_HOST"]; j={"Content-Type":"application/json","User-Agent":UA}; s=json.loads(u.urlopen(u.Request("https://%s/api/v1/session" % h, data=json.dumps({"username":"admin","password":os.environ["ARGOCD_ADMIN_PW"]}).encode(), headers=j, method="POST"), timeout=30).read())["token"]; k=dict(j); k["Authorization"]="Bearer "+s; print(json.loads(u.urlopen(u.Request("https://%s/api/v1/account/hermes/token" % h, data=json.dumps({"expiresIn":0}).encode(), headers=k, method="POST"), timeout=30).read())["token"])') || { \
	  echo "[argocd-hermes-token] ERROR: could not mint a token on $$_host." >&2; \
	  echo "[argocd-hermes-token]        A 403 with \"error code: 1010\" is Cloudflare blocking the" >&2; \
	  echo "[argocd-hermes-token]        User-Agent, not an ArgoCD authz failure." >&2; \
	  echo "[argocd-hermes-token]        Otherwise check that accounts.hermes=apiKey is set in argocd-cm and" >&2; \
	  echo "[argocd-hermes-token]        that the admin password is the current one (a rebuild resets it)." >&2; \
	  exit 1; \
	}; \
	[ -n "$$_tok" ] || { echo "[argocd-hermes-token] ERROR: minted an empty token; refusing to store it" >&2; exit 1; }; \
	_keychain_write k3dm-hermes-argocd-token k3dm "$$_tok" || { \
	  echo "[argocd-hermes-token] ERROR: Keychain write failed (locked? run: security unlock-keychain)" >&2; \
	  exit 1; \
	}; \
	_stored=$$(security find-generic-password -a k3dm -s k3dm-hermes-argocd-token -w 2>/dev/null); \
	[ -n "$$_stored" ] || { \
	  echo "[argocd-hermes-token] ERROR: the stored item reads back empty — the write did not take." >&2; \
	  exit 1; \
	}; \
	echo "[argocd-hermes-token] stored in Keychain (k3dm-hermes-argocd-token)"; \
	ARGOCD_HOST="$$_host" ARGOCD_TOKEN="$$_stored" python3 -c 'import json,os,urllib.request as u; d=json.loads(u.urlopen(u.Request("https://%s/api/v1/applications" % os.environ["ARGOCD_HOST"], headers={"Authorization":"Bearer "+os.environ["ARGOCD_TOKEN"],"User-Agent":"k3d-manager/argocd-hermes-token"}), timeout=30).read()); print("[argocd-hermes-token] verified: %d applications visible to hermes" % len(d.get("items") or []))' || { \
	  echo "[argocd-hermes-token] ERROR: the stored token was rejected by $$_host." >&2; \
	  echo "[argocd-hermes-token]        Check the hermes RBAC line in argocd-rbac-cm grants applications/get." >&2; \
	  exit 1; \
	}; \
	if launchctl print "gui/$$(id -u)/com.k3d-manager.hermes" >/dev/null 2>&1; then \
	  launchctl kickstart -k "gui/$$(id -u)/com.k3d-manager.hermes" >/dev/null 2>&1 && \
	    echo "[argocd-hermes-token] Hermes restarted — the argocd sensor picks it up on the next cycle"; \
	else \
	  echo "[argocd-hermes-token] NOTE: the Hermes agent is not loaded; nothing to restart"; \
	fi

## Create and bind the Hermes Slack-approval KV namespace (commit wrangler.toml afterward)
hermes-approvals-kv:
	@set -euo pipefail; \
	if grep -Eq '^[[:space:]]*binding[[:space:]]*=[[:space:]]*"APPROVALS_KV"' "$(RELAY_DIR)/wrangler.toml"; then \
	  echo "[hermes-approvals-kv] APPROVALS_KV already bound in wrangler.toml — nothing to do"; exit 0; \
	fi; \
	"$(CURDIR)/bin/k3dm-wrangler" --prepare || exit 1; \
	$(KEYCHAIN_READ); \
	_cf=$$(_kc_read k3dm-cloudflare-api-token bin/k3dm-worker-setup) || exit 1; \
	_rc=0; _out=$$(cd "$(RELAY_DIR)" && CLOUDFLARE_API_TOKEN="$$_cf" "$(CURDIR)/bin/k3dm-wrangler" kv namespace create APPROVALS_KV </dev/null 2>&1) || _rc=$$?; \
	[ "$$_rc" -eq 0 ] || { printf '%s\n' "$$_out" >&2; echo "[hermes-approvals-kv] ERROR: wrangler kv namespace create failed (exit $$_rc). If APPROVALS_KV already exists, put its id from 'wrangler kv namespace list' into $(RELAY_DIR)/wrangler.toml and rerun" >&2; exit 1; }; \
	_id=$$(printf '%s\n' "$$_out" | grep -oE '[0-9a-f]{32}' | head -1 || true); \
	[ -n "$$_id" ] || { printf '%s\n' "$$_out" >&2; echo "[hermes-approvals-kv] ERROR: wrangler did not return a namespace id" >&2; exit 1; }; \
	KV_ID="$$_id" python3 - "$(RELAY_DIR)/wrangler.toml" < <(printf '%s\n' 'import os, pathlib, re, sys; p=pathlib.Path(sys.argv[1]); s=p.read_text(); q=chr(34); pattern=r"# \[\[kv_namespaces\]\]\n# binding = "+q+"APPROVALS_KV"+q+r"\n# id = "+q+"<namespace-id>"+q; replacement="[[kv_namespaces]]\nbinding = "+q+"APPROVALS_KV"+q+"\nid = "+q+os.environ["KV_ID"]+q; n=re.sub(pattern, replacement, s, count=1); p.write_text(n) if n != s else (_ for _ in ()).throw(SystemExit("commented APPROVALS_KV block not found"))'); \
	echo "[hermes-approvals-kv] bound APPROVALS_KV ($$_id). Commit $(RELAY_DIR)/wrangler.toml, then run: make deploy-worker"

## Create or reuse the Hermes Slack-approval drain token and push it to the relay
hermes-drain-token:
	@set -euo pipefail; \
	[ -t 0 ] || { \
	  echo "[hermes-drain-token] ERROR: refusing to run without a terminal." >&2; \
	  echo "[hermes-drain-token] This target handles a credential; it must not run unattended." >&2; \
	  exit 1; \
	}; \
	"$(CURDIR)/bin/k3dm-wrangler" --prepare || exit 1; \
	$(KEYCHAIN_READ); \
	_cf=$$(_kc_read k3dm-cloudflare-api-token bin/k3dm-worker-setup) || exit 1; \
	_tok=$$(security find-generic-password -s k3dm-hermes-approval-drain-token -a k3dm -w 2>/dev/null || true); \
	_mode=reused; \
	if [ "$${ROTATE:-0}" = 1 ] || [ -z "$$_tok" ]; then \
	  _tok=$$(openssl rand -hex 32); \
	  printf 'add-generic-password -U -a k3dm -s k3dm-hermes-approval-drain-token -w %s\n' "$$_tok" | security -i; \
	  _mode=created; \
	fi; \
	_stored=$$(security find-generic-password -s k3dm-hermes-approval-drain-token -a k3dm -w 2>/dev/null || true); \
	[ -n "$$_stored" ] || { echo "[hermes-drain-token] ERROR: the stored item reads back empty" >&2; exit 1; }; \
	[ "$${#_stored}" -ge 32 ] || { echo "[hermes-drain-token] ERROR: the stored item is too short" >&2; exit 1; }; \
	if [ "$$_mode" = created ] && [ "$$_stored" != "$$_tok" ]; then echo "[hermes-drain-token] ERROR: Keychain value did not match generated token" >&2; exit 1; fi; \
	cd "$(RELAY_DIR)"; \
	printf '%s' "$$_stored" | CLOUDFLARE_API_TOKEN="$$_cf" "$(CURDIR)/bin/k3dm-wrangler" secret put APPROVAL_DRAIN_TOKEN; \
	echo "[hermes-drain-token] drain token stored in Keychain and pushed to the relay ($$_mode)"

## Set the Hermes Slack-approval approver allowlist
hermes-approvers:
	@set -euo pipefail; \
	printf '%s\n' "$${APPROVERS:-}" | grep -Eq '^[UW][A-Z0-9]{2,}(,[UW][A-Z0-9]{2,})*$$' || { echo "ERROR: set APPROVERS=U0123ABCD with comma-separated Slack user IDs and no spaces" >&2; exit 1; }; \
	"$(CURDIR)/bin/k3dm-wrangler" --prepare || exit 1; \
	$(KEYCHAIN_READ); \
	_cf=$$(_kc_read k3dm-cloudflare-api-token bin/k3dm-worker-setup) || exit 1; \
	cd "$(RELAY_DIR)"; \
	printf '%s' "$$APPROVERS" | CLOUDFLARE_API_TOKEN="$$_cf" "$(CURDIR)/bin/k3dm-wrangler" secret put APPROVER_ALLOWLIST

## Configure all Hermes Slack-approval credentials and report the remaining manual steps
hermes-approvals-setup:
	@set -euo pipefail; \
	[ -n "$${APPROVERS:-}" ] || { echo "ERROR: set APPROVERS=U0123ABCD before running hermes-approvals-setup" >&2; exit 1; }; \
	$(MAKE) --no-print-directory hermes-approvals-kv; \
	$(MAKE) --no-print-directory hermes-drain-token; \
	$(MAKE) --no-print-directory hermes-approvers APPROVERS="$$APPROVERS"; \
	echo "[hermes-approvals-setup] Commit wrangler.toml if it changed; run make deploy-worker; turn on Slack Interactivity with Request URL https://k3dm-slack-relay.k3dm.workers.dev/slack/interactivity and register /hermes-auth; set K3DM_HERMES_APPROVAL_DRAIN_URL"

## Deploy observability stack (Prometheus+Grafana+Trivy) to Hub k3d
observability:
	./scripts/k3d-manager deploy_observability --confirm

## Reconcile Hub platform-ops resources (CVE scanner, retry limits, and dashboards)
platform-ops:
	@bin/k3dm-require-role hub
	@set -eo pipefail; \
	 source "$(CURDIR)/scripts/lib/foundation/scripts/lib/system.sh"; \
	 _ref="refs/k3dm/platform-ops-$$$$"; _tmp=$$(mktemp -d "$${TMPDIR:-/tmp}/k3dm-platform-ops.XXXXXX"); \
	 _cleanup() { _rc=$$?; trap - EXIT INT TERM HUP; _run_command --soft -- git -C "$(CURDIR)" update-ref -d "$$_ref" >/dev/null 2>&1 || true; _run_command --soft -- rm -rf -- "$$_tmp" || true; exit "$$_rc"; }; \
	 trap _cleanup EXIT; trap 'exit 130' INT; trap 'exit 143' TERM; trap 'exit 129' HUP; \
	 _run_command --soft -- git -C "$(CURDIR)" fetch --no-tags origin '+refs/heads/deploy/hub:'"$$_ref"; \
	 _got=$$(_run_command --soft -- git -C "$(CURDIR)" rev-parse --verify "$$_ref^{commit}"); \
	 _sha="$$_got"; if [ -n "$${PLATFORM_OPS_SHA:-}" ]; then \
	   printf '%s' "$${PLATFORM_OPS_SHA}" | grep -Eq '^[0-9a-f]{40}([0-9a-f]{24})?$$' || { echo '[platform-ops] invalid PLATFORM_OPS_SHA' >&2; exit 2; }; \
	   if [ "$$_got" != "$${PLATFORM_OPS_SHA}" ]; then [ -z "$${K3DM_SUPERSEDED_OUT:-}" ] || printf 'superseded %s %s\n' "$$_got" "$${PLATFORM_OPS_SHA}" > "$${K3DM_SUPERSEDED_OUT}"; _got7=$$(printf '%s' "$$_got" | cut -c1-7); _want7=$$(printf '%s' "$${PLATFORM_OPS_SHA}" | cut -c1-7); echo "[platform-ops] deploy/hub is $$_got7, not $$_want7; superseded" >&2; exit 1; fi; _sha="$${PLATFORM_OPS_SHA}"; fi; \
	 _run_command --soft -- git -C "$(CURDIR)" archive "$$_sha" | _run_command --soft -- tar -x -C "$$_tmp"; \
	 (cd "$$_tmp" && _run_command --soft -- ./scripts/k3d-manager deploy_argocd_platform_ops --confirm); \
	 mkdir -p "$(HOME)/.local/share/k3d-manager/repo-sync"; \
	 printf '%s\n' "$$_sha" > "$(HOME)/.local/share/k3d-manager/repo-sync/deployed-platform-ops"; \
	 echo "[platform-ops] applied deploy/hub $$_sha"

## Apply hub PrometheusRules only (scripts/etc/prometheus/rules) — no full observability redeploy
prometheus-rules:
	@_n=0; for _f in scripts/etc/prometheus/rules/*.yaml; do \
		CF_DOMAIN="$${CF_DOMAIN:-3ai-talk.org}" envsubst '$$CF_DOMAIN' < "$$_f" \
			| kubectl --context $(INFRA_CONTEXT) apply -f - || exit 1; \
		_n=$$((_n + 1)); \
	done; \
	echo "[prometheus-rules] $$_n rule file(s) applied to $(INFRA_CONTEXT)"

## Apply validated private hub monitoring resources from the local overlay folder
private-overlay:
	./scripts/k3d-manager observability_apply_private_overlay

## make alertmanager-config [CONTEXT=ubuntu-hostinger] — apply the hub or Hostinger Alertmanager config
alertmanager-config: export CONTEXT := $(value CONTEXT)
ifeq ($(origin CONTEXT),undefined)
alertmanager-config:
	./scripts/k3d-manager observability_alertmanager_config
else
alertmanager-config:
	./scripts/k3d-manager observability_alertmanager_config "$$CONTEXT"
endif

## Deploy observability stack (Prometheus+Trivy) to ACG ubuntu-k3s
observability-acg:
	./scripts/k3d-manager deploy_observability_acg --confirm

## Show pod status for monitoring/trivy-system on both clusters
observability-status:
	./scripts/k3d-manager observability_status

## Scale the hub observability stack to zero to reclaim ~1.1 CPU cores
monitoring-pause:
	./scripts/k3d-manager observability_pause

## Restore the hub observability stack paused by monitoring-pause
monitoring-resume:
	./scripts/k3d-manager observability_resume $(LAYER)

## Read existing VulnerabilityReports for both clusters; no scan is triggered
vuln-scan-report:
	./scripts/k3d-manager trivy_scan_report

## Deprecated read-only alias for vuln-scan-report
vuln-scan trivy-scan-report:
	./scripts/k3d-manager trivy_scan_report

## Trigger the app-cluster CVE scan CronJob now and wait for it (CRONJOB=app-cve-scan|argocd-cve-scan)
app-cve-scan:
	./scripts/k3d-manager app_cve_scan_trigger $(CRONJOB)

## ── Agent Fix Targets ────────────────────────────────────────────────────────
## Callable by /ask agents in fix mode. Use 'make fix-list' to discover targets.
## All targets accept CONTEXT (default: ubuntu-k3s) and NS (namespace).

FIX_CONTEXT ?= ubuntu-k3s

fix-list: ## List all fix targets with descriptions
	@grep -E '^fix-[a-z].*:.*##' Makefile | sort | awk -F':.*##' '{printf "  make %-30s %s\n", $$1, $$2}'

## Rollout restart a deployment and wait for rollout (APP=<name> NS=<namespace>)
fix-restart: ## APP and NS are required
	@test -n "$(APP)" || { echo "Usage: make fix-restart APP=<deployment> NS=<namespace>"; exit 1; }
	@test -n "$(NS)"  || { echo "Usage: make fix-restart APP=<deployment> NS=<namespace>"; exit 1; }
	kubectl rollout restart 'deployment/$(APP)' -n '$(NS)' --context '$(FIX_CONTEXT)'
	kubectl rollout status  'deployment/$(APP)' -n '$(NS)' --context '$(FIX_CONTEXT)' --timeout=120s

## Delete all pods matching label app=<APP> (forces pod restart via ReplicaSet)
fix-delete-pod: ## APP and NS are required
	@test -n "$(APP)" || { echo "Usage: make fix-delete-pod APP=<label> NS=<namespace>"; exit 1; }
	@test -n "$(NS)"  || { echo "Usage: make fix-delete-pod APP=<label> NS=<namespace>"; exit 1; }
	kubectl delete pod -l 'app=$(APP)' -n '$(NS)' --context '$(FIX_CONTEXT)' --grace-period=0

## ArgoCD app sync with 120s timeout (APP=<argocd-app-name>; ARGOCD_SERVER=host:port)
fix-sync: ## APP is required
	@test -n "$(APP)" || { echo "Usage: make fix-sync APP=<argocd-app-name>"; exit 1; }
	@ARGOCD_SERVER='$(ARGOCD_SERVER)' ARGOCD_SCHEME='$(ARGOCD_SCHEME)' INFRA_CONTEXT='$(INFRA_CONTEXT)' ARGOCD_NS='$(ARGOCD_NS)' ./bin/argocd-app-sync '$(APP)' --timeout 120

## ArgoCD force sync — discards local state (APP=<argocd-app-name>; ARGOCD_SERVER=host:port)
fix-force-sync: ## APP is required
	@test -n "$(APP)" || { echo "Usage: make fix-force-sync APP=<argocd-app-name>"; exit 1; }
	@ARGOCD_SERVER='$(ARGOCD_SERVER)' ARGOCD_SCHEME='$(ARGOCD_SCHEME)' INFRA_CONTEXT='$(INFRA_CONTEXT)' ARGOCD_NS='$(ARGOCD_NS)' ./bin/argocd-app-sync '$(APP)' --force --timeout 180

## Force ESO ClusterSecretStore reconcile (annotates vault-backend to trigger re-sync)
fix-eso-refresh: ## No arguments needed
	kubectl annotate clustersecretstore vault-backend \
	  k3d-manager/reconcile-at="$$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite \
	  --context $(FIX_CONTEXT)

## Print node + pod status for a namespace (NS=<namespace>)
fix-status: ## NS is required
	@test -n "$(NS)" || { echo "Usage: make fix-status NS=<namespace>"; exit 1; }
	kubectl get nodes --context '$(FIX_CONTEXT)' --no-headers
	kubectl get pods -n '$(NS)' --context '$(FIX_CONTEXT)'

file-bug: ## FILE_TITLE and FILE_BODY required — write docs/bugs/<date>-<slug>.md
	@test -n "$(FILE_TITLE)" || { echo "Usage: make file-bug FILE_TITLE=<title> FILE_BODY=<body>"; exit 1; }
	@test -n "$(FILE_BODY)"  || { echo "Usage: make file-bug FILE_TITLE=<title> FILE_BODY=<body>"; exit 1; }
	@slug=$$(echo "$(FILE_TITLE)" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | tr -cd 'a-z0-9-'); \
	 existing=$$(ls docs/bugs/*-$$slug.md 2>/dev/null | head -1); \
	 if [ -n "$$existing" ]; then echo "already filed: $$existing"; exit 0; fi; \
	 fname="docs/bugs/$$(date +%Y-%m-%d)-$$slug.md"; \
	 printf '# Bug: %s\n\n**Filed:** %s\n**Source:** /ask agent observation\n\n## Description\n\n%s\n' \
	   "$(FILE_TITLE)" "$$(date +%Y-%m-%d)" "$(FILE_BODY)" > "$$fname"; \
	 echo "$$fname"

## Run all BATS test suites
test:
	scripts/tests/tripwire.sh ./scripts/k3d-manager test all

## Run the BATS suites under scripts/tests/bin (not covered by `make test`)
test-bin:
	@set -euo pipefail; \
	 command -v bats >/dev/null 2>&1 || { \
	   echo "[make] bats not found — install with: brew install bats-core" >&2; exit 2; }; \
	 scripts/tests/tripwire.sh bats scripts/tests/bin

## List or run a deterministic share of the offline BATS files
.PHONY: test-shard test-shard-list
export SHARD
test-shard-list:
	@scripts/ci/test_shard.sh list "$${SHARD:-}"

test-shard:
	@scripts/ci/test_shard.sh run "$${SHARD:-}"

## Run the real-host BATS suites under scripts/tests/host (macOS only, no tripwire)
test-host:
	@set -euo pipefail; \
	 [ "$$(uname -s)" = Darwin ] || { echo "[make] test-host is macOS only" >&2; exit 2; }; \
	 command -v bats >/dev/null 2>&1 || { echo "[make] bats not found — install with: brew install bats-core" >&2; exit 2; }; \
	 echo "[make] test-host uses the real Keychain tool and your keychain search list; the suite restores the list"; \
	 bats scripts/tests/host

## Run the stdlib-unittest Python suites (scripts/tests/bin/*.py, excluding test_*.py)
test-python-unit:
	@set -euo pipefail; \
	 found=0; \
	 for f in scripts/tests/bin/*.py; do \
	   case "$$(basename "$$f")" in test_*) continue;; esac; \
	   found=1; \
	   if grep -q '^def test_' "$$f" && ! grep -Eq 'unittest\.main\(\)|pytest\.main\(' "$$f"; then \
	     echo "[make] $$f defines bare test functions but has no main hook —" >&2; \
	     echo "[make] running it as a script executes nothing. Rename it to test_*.py" >&2; \
	     echo "[make] so make test-pytest collects it." >&2; \
	     exit 2; \
	   fi; \
	   echo "[make] python3 $$f"; \
	   scripts/tests/tripwire.sh python3 "$$f"; \
	 done; \
	 if [ "$$found" -eq 0 ]; then echo "[make] no unittest suites found" >&2; exit 2; fi

## Lint tracked and untracked (non-ignored) Python files, including extensionless Python shebang scripts, with Ruff
RUFF ?= ruff
lint-python:
	@set -euo pipefail; \
	 ruff="$(RUFF)"; \
	 if ! command -v "$$ruff" >/dev/null 2>&1; then \
	   echo "[make] Ruff not found: install with python3 -m pip install --user ruff==0.15.8" >&2; \
	   exit 2; \
	 fi; \
	 files=(); \
	 while IFS= read -r f; do [ -f "$$f" ] || continue; files+=("$$f"); done < <(git ls-files --cached --others --exclude-standard -- "*.py" | grep -v '^scripts/lib/foundation/'); \
	 while IFS= read -r f; do \
	   [ -f "$$f" ] || continue; \
	   first=$$(sed -n '1p' "$$f"); \
	   case "$$first" in '#!'*python*) files+=("$$f");; esac; \
	 done < <(git ls-files --cached --others --exclude-standard | grep -v '^scripts/lib/foundation/' | grep -v '\.py$$'); \
	 "$$ruff" check -- "$${files[@]}"

## Check docs/release-milestones.json against roadmap and plan versions
check-release-milestones:
	@set -euo pipefail; \
	 if [ -n "$${PYTEST:-}" ]; then set -- $$PYTEST; \
	 elif command -v pytest >/dev/null 2>&1; then set -- pytest; \
	 elif python3 -m pytest --version >/dev/null 2>&1; then set -- python3 -m pytest; \
	 elif [ -x "$$HOME/.pyenv/shims/python3" ] \
	      && "$$HOME/.pyenv/shims/python3" -m pytest --version >/dev/null 2>&1; then \
	   set -- "$$HOME/.pyenv/shims/python3" -m pytest; \
	 elif [ -x "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" ] \
	      && "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" -m pytest --version >/dev/null 2>&1; then \
	   set -- "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" -m pytest; \
	 else \
	   echo "[make] no pytest found. Install with make install-pytest-venv or set PYTEST." >&2; \
	   exit 2; \
	 fi; \
	 "$$@" -q scripts/tests/bin/test_release_milestones_drift.py::test_release_milestones_stay_in_sync_with_roadmap

## Run the pytest suites (scripts/tests/hermes + scripts/tests/bin/test_*.py)
check-doc-links:
	@python3 scripts/check-doc-links.py
	@./scripts/check-repo-root-debris.sh

check-bug-evidence:
	@python3 scripts/check-bug-evidence.py docs/bugs/*.md

## Validate Kubernetes manifests, CRDs included, with kubeconform (installed if missing; needs network):
## make validate-manifests [FILES="path/a.yaml path/b.yaml"]
KUBECONFORM_CRD_CATALOG := https://raw.githubusercontent.com/datreeio/CRDs-catalog/d373c2da9702bc9509a004db83e57263fe3bdfc1/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json
VALIDATE_MANIFESTS_DEFAULT := scripts/etc/argocd/platform-ops/*.yaml scripts/etc/prometheus/rules/*.yaml scripts/etc/grafana/dashboards/*.yaml scripts/etc/argocd/applicationsets/*.yaml scripts/etc/dev-hub/*.yaml
validate-manifests:
	@set -euo pipefail; \
	 SCRIPT_DIR="$(CURDIR)/scripts" bash -c 'source "$$SCRIPT_DIR/lib/system.sh"; _ensure_kubeconform'; \
	 PATH="$(HOME)/.local/bin:$$PATH" kubeconform -strict -summary \
	   -ignore-filename-pattern 'scripts/etc/dev-hub/.*-values\.yaml' \
	   -schema-location default -schema-location '$(KUBECONFORM_CRD_CATALOG)' \
	   $(or $(FILES),$(VALIDATE_MANIFESTS_DEFAULT))

## Embed the docs corpus into the pgvector store; only changed docs are re-embedded
index-docs:
	@python3 scripts/index-docs.py $(if $(DRY_RUN),--dry-run,) $(if $(LIMIT),--limit $(LIMIT),)

## Copy the index-docs embedding cache to a second location: make embed-cache-backup DEST=/Volumes/m2-share/k3dm or DEST=m2-air:~/.local/backup
embed-cache-backup:
	@[ -n "$(DEST)" ] || { echo "ERROR: DEST is required, e.g. DEST=/Volumes/m2-share/k3dm or DEST=m2-air:~/.local/backup" >&2; exit 1; }
	@python3 scripts/embed-cache.py backup -- "$(DEST)"

## Fill the embedding cache from the hub's vector store at zero quota cost: make embed-cache-seed [REF=origin/<branch>]
embed-cache-seed:
	@python3 scripts/embed-cache.py seed $(if $(REF),--ref $(REF),)

## Show what the embedding cache holds (models, dims, age)
embed-cache-stats:
	@python3 scripts/embed-cache.py stats

## Drop cached vectors for deleted/edited docs or old models unused for DAYS (default 90)
embed-cache-prune:
	@python3 scripts/embed-cache.py prune $(if $(DAYS),--days $(DAYS),)

## Merge a backed-up embedding cache into the local one: make embed-cache-restore SRC=/Volumes/m2-share/k3dm/embeddings.sqlite or SRC=m2-air:~/.local/backup
embed-cache-restore:
	@[ -n "$(SRC)" ] || { echo "ERROR: SRC is required, e.g. SRC=/Volumes/m2-share/k3dm/embeddings.sqlite or SRC=m2-air:~/.local/backup" >&2; exit 1; }
	@python3 scripts/embed-cache.py restore -- "$(SRC)"

## Find prior art in docs/ by similarity: make find-similar-docs Q="..." [K=5]
find-similar-docs:
	@python3 -c 'import base64, os, sys; q = base64.b64decode(sys.argv[1], validate=True).decode("ascii") if sys.argv[1] else os.environ.get("Q", ""); os.execv(sys.executable, [sys.executable, "scripts/find-similar-docs.py"] + (["--k", sys.argv[2]] if sys.argv[2] else []) + (["--json"] if os.environ.get("FORMAT") == "json" else []) + ["--", q])' "$(Q_B64)" "$(K)"

## Edit one feature flag's default variant and print the suggested git commit (FLAG=<flag> VARIANT=<variant> REASON="<why>")
flag-set:
	@[ -n "$${FLAG:-}" ] && [ -n "$${VARIANT:-}" ] && [ -n "$${REASON:-}" ] || { echo 'usage: make flag-set FLAG=<flag> VARIANT=<variant> REASON="<why>"' >&2; exit 2; }
	@bin/k3dm-flag set --reason="$$REASON" -- "$$FLAG" "$$VARIANT"

## Compare services/*/kustomization.yaml image digests with :latest in GHCR (read-only; needs gh read:packages)
image-pin-drift:
	@./bin/k3dm-image-pin-drift

## Fail if test/job debris (empty-mktemp derived paths) exists at the repo root
check-repo-root:
	@./scripts/check-repo-root-debris.sh

fast-gate:
	@scripts/ci/fast_gate.sh $(BASE)

.PHONY: check-spec-intent
check-spec-intent:
	@test -n "$(SPEC)" || { echo "usage: make check-spec-intent SPEC=<path>" >&2; exit 2; }
	@python3 scripts/lib/spec_intent.py "$(SPEC)"

.PHONY: approval-code
approval-code:
	@test -n "$(SPEC)" || { echo "usage: make approval-code SPEC=<path> [NAME=<project:path>]" >&2; exit 2; }
	@python3 scripts/lib/spec_intent.py code "$(SPEC)" $(if $(NAME),--name "$(NAME)")

check-agent-docs:
	@./bin/k3dm-check-agent-docs

check-secret-argv:
	@python3 scripts/check-secret-argv.py

check-agent-page:
	@./bin/k3dm-agent-page check

agent-page-preview:
	@./bin/k3dm-agent-page preview

agent-page-publish:
	@test -n "$(TAG)" -a -n "$(HASH)" || { echo "usage: make agent-page-publish TAG=vX.Y.Z HASH=<approved>" >&2; exit 2; }
	@./bin/k3dm-agent-page publish --tag "$(TAG)" --approved "$(HASH)"

test-pytest: check-agent-docs
test-pytest: check-secret-argv
test-pytest:
	@set -euo pipefail; \
	 if [ -n "$${PYTEST:-}" ]; then set -- $$PYTEST; \
	 elif command -v pytest >/dev/null 2>&1; then set -- pytest; \
	 elif python3 -m pytest --version >/dev/null 2>&1; then set -- python3 -m pytest; \
	 elif [ -x "$$HOME/.pyenv/shims/python3" ] \
	      && "$$HOME/.pyenv/shims/python3" -m pytest --version >/dev/null 2>&1; then \
	   set -- "$$HOME/.pyenv/shims/python3" -m pytest; \
	 elif [ -x "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" ] \
	      && "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" -m pytest --version >/dev/null 2>&1; then \
	   set -- "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" -m pytest; \
	 else \
	   echo "[make] no pytest found. Tried \$$PYTEST, pytest on PATH, python3 -m pytest," >&2; \
	   echo "[make] \$$HOME/.pyenv/shims/python3 -m pytest, and" >&2; \
	   echo "[make] \$$HOME/.local/share/k3d-manager/pytest-venv/bin/python -m pytest." >&2; \
	   echo "[make] This target runs from the webhook too, whose PATH excludes the pyenv shims." >&2; \
	   echo "[make] install with: make install-pytest-venv" >&2; \
	   exit 2; \
	 fi; \
	 if [ -n "$${K3DM_JUNIT_XML:-}" ]; then set -- "$$@" --junitxml "$$K3DM_JUNIT_XML" -o junit_logging=no; fi; \
	 echo "[make] $$* (pytest suites)"; \
	 scripts/tests/tripwire.sh "$$@" scripts/tests/hermes scripts/tests/bin/test_*.py

## Run the offline operator acceptance scenarios and retain their report
test-operator-acceptance:
	@scripts/tests/tripwire.sh bin/k3dm-operator-acceptance $(if $(RUN_ROOT),--run-root '$(RUN_ROOT)',)

## Run the opt-in live operator acceptance profile (PROFILE=k3dm-tests; requires K3DM_ACCEPTANCE_LIVE=1 and a TTY)
test-operator-acceptance-live:
	@if [ "$${PROFILE:-k3dm-tests}" != "k3dm-tests" ]; then echo "usage: make test-operator-acceptance-live PROFILE=k3dm-tests" >&2; exit 2; fi
	@bin/k3dm-operator-acceptance --live $(if $(RUN_ROOT),--run-root '$(RUN_ROOT)',) $(if $(filter 1,$(WITH_TEST_ALL)),--with-test-all,) $(if $(filter 1,$(WITH_PRIOR_ART)),--with-prior-art,)

test-alertmanager-behaviour:
	python3 -m pytest scripts/tests/observability/test_alertmanager_notify_behaviour.py scripts/tests/observability/test_kine_compaction_stalled.py scripts/tests/observability/test_cve_fix_available_alert.py -v

## Run every Python suite (unittest + pytest)
test-python: test-python-unit test-pytest

# Keep the pre-publication aggregate contract discoverable to offline contract tests.  The
# executable target below expands these same components inside a capture/publish wrapper.
define _TEST_ALL_COMPONENTS
test-all: test test-bin test-python
endef

## Run every offline suite: BATS (dispatcher) + BATS bin + Python, then publish the result
test-all:
	@if [ -n "$${K3DM_MAKEFILE_TEST_ALL_NESTED:-}" ] && \
	    [ "$${K3DM_MAKEFILE_TEST_ALL_NESTED:-0}" -ge 1 ] && \
	    [ -f scripts/tests/bin/makefile_test_all.bats ] && \
	    [ -z "$${STAGE_TEST_FILES+x}" ] && \
	    [ -z "$${STAGE_TEST_BIN_FILES+x}" ] && \
	    [ -z "$${STAGE_TEST_PYTHON_FILES+x}" ] && \
	    [ -z "$${STAGE_TEST_PYTHON_UNIT_FILES+x}" ] && \
	    [ -z "$${STAGE_TEST_PYTEST_FILES+x}" ] && \
	    { [ "$${PARALLEL:-}" != "1" ] || [ -z "$${K3DM_TESTS_DIR+x}" ]; }; then \
	  echo "[make] nested make test-all without non-empty STAGE_* overrides blocked by recursion guard" >&2; \
	  exit 2; \
	fi; \
	set -o pipefail; \
	_log="$${TMPDIR:-/tmp}/k3dm-test-all-$$$$-$$(date -u +%s).log"; \
	_start=$$(date -u +%s); \
	_stage_failed=0; \
	{ if [ "$${PARALLEL:-}" = "1" ]; then \
	  _system_lib="scripts/lib/system.sh"; \
	  [ -f "$$_system_lib" ] || _system_lib="$(CURDIR)/scripts/lib/system.sh"; \
	  . "$$_system_lib"; \
	  _jobs_opt=(); [ -n "$${JOBS:-}" ] && _jobs_opt=(--jobs "$$JOBS"); \
	  _cache_dir="$${XDG_CACHE_HOME:-$$HOME/.cache}/k3d-manager"; \
	  _order_file="$$_cache_dir/test-times.txt"; \
	  _parallel_out="$${TMPDIR:-/tmp}/k3dm-parallel-$$$$-$$(date -u +%s)"; \
	  mkdir -p "$$_parallel_out"; \
	  _tripwire="scripts/tests/tripwire.sh"; \
	  [ -f "$$_tripwire" ] || _tripwire="$(CURDIR)/scripts/tests/tripwire.sh"; \
	  _stage1_bats_shell="$${BATS_SHELL:-}"; \
	  if [ -z "$$_stage1_bats_shell" ]; then \
	    if [ -x /opt/homebrew/bin/bash ]; then \
	      _stage1_bats_shell="/opt/homebrew/bin/bash"; \
	    elif [ -x /usr/local/bin/bash ]; then \
	      _stage1_bats_shell="/usr/local/bin/bash"; \
	    else \
	      _stage1_bats_shell="$$(command -v bash 2>/dev/null || printf 'bash')"; \
	    fi; \
	  fi; \
	  _run_stage_parallel() { \
	    local _stage="$$1"; shift; \
	    local _files=($$@); \
	    if [ "$${#_files[@]}" -eq 0 ]; then \
	      echo "[make] no test files found for stage $$_stage" >&2; \
	      _stage_failed=1; \
	      return 0; \
	    fi; \
	    for _f in "$${_files[@]}"; do \
	      if [ ! -e "$$_f" ]; then \
	        echo "[make] test file not found: $$_f" >&2; \
	        _stage_failed=1; \
	        return 0; \
	      fi; \
	    done; \
	    local _stage_dir="$$_parallel_out/$$_stage"; \
	    mkdir -p "$$_stage_dir"; \
	    local _stage_start=$$(date -u +%s); \
	    local _order_opt=(); \
	    if [ -s "$$_order_file" ]; then \
	      _order_opt=(--order-by "$$_order_file"); \
	    fi; \
	    local _wrapper="$$_stage_dir/runner.sh"; \
	    printf '%s\n' \
	      '#!/usr/bin/env bash' \
	      'set -u' \
	      '_item="$$1"' \
	      'shift' \
	      '_job_tmp="$${TMPDIR:-/tmp}/k3dm-job-$$$$"' \
	      'mkdir -p "$$_job_tmp"' \
	      'export TMPDIR="$$_job_tmp"' \
	      'trap "rm -rf \"$$_job_tmp\"" EXIT' \
	      'if [ -n "$${K3DM_PARALLEL_STAGE1:-}" ]; then' \
	      '  export BATS_SHELL="$${K3DM_RESOLVED_BATS_SHELL:-$$(type -p bash || echo /bin/bash)}"' \
	      '  export CLUSTER_ROLE="$${CLUSTER_ROLE:-infra}"' \
	      'fi' \
	      '_tripwire="$${TRIPWIRE_BIN:-$$_tripwire}"' \
	      'case "$$_item" in' \
	      '  *.bats)' \
	      '    "$$_tripwire" bats "$$_item"' \
	      '    ;;' \
	      '  *.py)' \
	      '    _bname="$$(basename "$$_item")"' \
	      '    case "$$_bname" in' \
	      '      conftest.py)' \
	      '        true' \
	      '        ;;' \
	      '      test_*.py)' \
	      '        _py_cmd=($${K3DM_RESOLVED_PYTEST:-pytest})' \
	      '        "$$_tripwire" "$${_py_cmd[@]}" "$$_item"' \
	      '        ;;' \
	      '      *)' \
	      '        echo "[make] python3 $$_item"' \
	      '        "$$_tripwire" python3 "$$_item"' \
	      '        ;;' \
	      '    esac' \
	      '    ;;' \
	      '  *)' \
	      '    "$$_tripwire" "$$_item"' \
	      '    ;;' \
	      'esac' \
	      '_rc=$$?' \
	      'exit "$$_rc"' > "$$_wrapper"; \
	    chmod +x "$$_wrapper"; \
	    if [ -n "$${K3DM_JUNIT_XML:-}" ]; then \
	      echo "[test-all] K3DM_JUNIT_XML ignored in PARALLEL mode"; \
	    fi; \
	    local _stage_rc=0; \
	    export TRIPWIRE_BIN="$$_tripwire"; \
	    export K3DM_PARALLEL_STAGE1="$$([ "$$_stage" = "test" ] && echo 1 || echo "")"; \
	    export K3DM_RESOLVED_BATS_SHELL="$$_stage1_bats_shell"; \
	    [ -n "$${K3DM_RESOLVED_PYTEST:-}" ] && export K3DM_RESOLVED_PYTEST; \
	    local _summary_file="$$_stage_dir/summary.txt"; \
	    printf '%s\0' "$${_files[@]}" | \
	      _run_parallel "$${_jobs_opt[@]}" --out "$$_stage_dir" \
	        "$${_order_opt[@]}" --retry-failed -- "$$_wrapper" | tee "$$_summary_file" || _stage_rc=$$?; \
	    if [ "$$_stage_rc" -ne 0 ]; then \
	      _stage_failed=1; \
	    fi; \
	    grep '^FLAKY ' "$$_summary_file" >> "$$_parallel_out/flaky.accum" 2>/dev/null || true; \
	    grep '^FAIL ' "$$_summary_file" >> "$$_parallel_out/failed.accum" 2>/dev/null || true; \
	    for _l in "$$_stage_dir"/*.log; do \
	      case "$$_l" in *.try1.log) continue;; esac; \
	      [ -f "$$_l" ] && cat "$$_l"; \
	    done; \
	    local _total_files="$${#_files[@]}"; \
	    local _completed_count=0; \
	    for _rc_file in "$$_stage_dir"/*.rc; do \
	      if [ -f "$$_rc_file" ]; then \
	        local _val="$$(cat "$$_rc_file" 2>/dev/null || echo 128)"; \
	        if [ "$$_val" -lt 126 ] && [ "$$_val" -ne 2 ]; then \
	          _completed_count=$$((_completed_count + 1)); \
	        fi; \
	      fi; \
	    done; \
	    if [ "$$_completed_count" -eq "$$_total_files" ]; then \
	      local _stage_dur=$$(( $$(date -u +%s) - _stage_start )); \
	      echo "[test-all] stage-complete $$_stage seconds=$$_stage_dur"; \
	    else \
	      _stage_failed=1; \
	    fi; \
	    if [ -s "$$_stage_dir/times.txt" ]; then \
	      cat "$$_stage_dir/times.txt" >> "$$_parallel_out/test-times.accum"; \
	    fi; \
	  }; \
	  _stage1_files=(); \
	  if [ -n "$${STAGE_TEST_FILES+x}" ]; then \
	    _stage1_files=($$STAGE_TEST_FILES); \
	  elif [ -n "$${K3DM_TESTS_DIR+x}" ]; then \
	    while IFS= read -r -d '' f; do _stage1_files+=("$$f"); done < <(find "$$K3DM_TESTS_DIR" -name "*.bats" -print0 | sort -z); \
	  else \
	    _stage1_dirs=(); \
	    for _d in scripts/tests/lib scripts/tests/core scripts/tests/plugins scripts/tests/etc; do \
	      [ -d "$$_d" ] && _stage1_dirs+=("$$_d"); \
	    done; \
	    if [ "$${#_stage1_dirs[@]}" -gt 0 ]; then \
	      while IFS= read -r -d '' f; do _stage1_files+=("$$f"); done < <(find "$${_stage1_dirs[@]}" -maxdepth 1 -type f -name "*.bats" -print0 | sort -z); \
	    fi; \
	  fi; \
	  _run_stage_parallel test "$${_stage1_files[@]}"; \
	  _stage2_files=(); \
	  if [ -n "$${STAGE_TEST_BIN_FILES+x}" ]; then \
	    _stage2_files=($$STAGE_TEST_BIN_FILES); \
	  elif [ -n "$${K3DM_TESTS_DIR+x}" ]; then \
	    while IFS= read -r -d '' f; do _stage2_files+=("$$f"); done < <(find "$$K3DM_TESTS_DIR" -name "*.bats" -print0 | sort -z); \
	  else \
	    while IFS= read -r -d '' f; do _stage2_files+=("$$f"); done < <(find scripts/tests/bin -maxdepth 1 -name "*.bats" -print0 | sort -z); \
	  fi; \
	  _run_stage_parallel test-bin "$${_stage2_files[@]}"; \
	  _stage3_files=(); \
	  if [ -n "$${STAGE_TEST_PYTHON_FILES+x}" ]; then \
	    _stage3_files=($$STAGE_TEST_PYTHON_FILES); \
	  elif [ -n "$${STAGE_TEST_PYTHON_UNIT_FILES+x}" ] || [ -n "$${STAGE_TEST_PYTEST_FILES+x}" ]; then \
	    _stage3_files=($${STAGE_TEST_PYTHON_UNIT_FILES:-} $${STAGE_TEST_PYTEST_FILES:-}); \
	  elif [ -n "$${K3DM_TESTS_DIR+x}" ]; then \
	    while IFS= read -r -d '' f; do \
	      case "$$(basename "$$f")" in conftest.py) continue;; *) _stage3_files+=("$$f");; esac; \
	    done < <(find "$$K3DM_TESTS_DIR" -name "*.py" -print0 | sort -z); \
	  else \
	    for _f in scripts/tests/bin/*.py; do \
	      [ -f "$$_f" ] || continue; \
	      case "$$(basename "$$_f")" in \
	        conftest.py) continue;; \
	        *) _stage3_files+=("$$_f");; \
	      esac; \
	    done; \
	    if [ -d scripts/tests/hermes ]; then \
	      while IFS= read -r -d '' f; do \
	        case "$$(basename "$$f")" in \
	          test_*.py) _stage3_files+=("$$f");; \
	          *) continue;; \
	        esac; \
	      done < <(find scripts/tests/hermes -maxdepth 1 -name "test_*.py" -print0 | sort -z); \
	    fi; \
	  fi; \
	  _stage3_failed=0; \
	  if ! ./bin/k3dm-check-agent-docs; then \
	    _stage_failed=1; \
	    _stage3_failed=1; \
	  fi; \
	  if [ "$$_stage3_failed" -eq 0 ]; then \
	    _unittest_found=0; \
	    for _f in "$${_stage3_files[@]}"; do \
	      case "$$(basename "$$_f")" in test_*) continue;; esac; \
	      _unittest_found=1; \
	      if [ -f "$$_f" ] && grep -q '^def test_' "$$_f" && ! grep -Eq 'unittest\.main\(\)|pytest\.main\(' "$$_f"; then \
	        echo "[make] $$_f defines bare test functions but has no main hook —" >&2; \
	        echo "[make] running it as a script executes nothing. Rename it to test_*.py" >&2; \
	        echo "[make] so make test-pytest collects it." >&2; \
	        _stage_failed=1; \
	        _stage3_failed=1; \
	        break; \
	      fi; \
	    done; \
	  fi; \
	  if [ "$$_stage3_failed" -eq 0 ] && [ -z "$${STAGE_TEST_PYTHON_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTHON_UNIT_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTEST_FILES+x}" ] && [ "$$_unittest_found" -eq 0 ]; then \
	    echo "[make] no unittest suites found" >&2; \
	    _stage_failed=1; \
	    _stage3_failed=1; \
	  fi; \
	  if [ -n "$${STAGE_TEST_PYTEST_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTEST_FILES}" ]; then \
	    echo "[make] no pytest files specified" >&2; \
	    _stage_failed=1; \
	    _stage3_failed=1; \
	  fi; \
	  if [ "$$_stage3_failed" -eq 0 ]; then \
	    _has_pytest_files=0; \
	    for _f in "$${_stage3_files[@]}"; do \
	      case "$$(basename "$$_f")" in test_*.py) _has_pytest_files=1; break;; esac; \
	    done; \
	    if [ "$$_has_pytest_files" -eq 1 ]; then \
	      if [ -n "$${K3DM_RESOLVED_PYTEST:-}" ]; then \
	        _pytest_cmd="$$K3DM_RESOLVED_PYTEST"; \
	      elif [ -n "$${PYTEST:-}" ]; then \
	        _pytest_cmd="$$PYTEST"; \
	      elif command -v pytest >/dev/null 2>&1; then \
	        _pytest_cmd="pytest"; \
	      elif python3 -m pytest --version >/dev/null 2>&1; then \
	        _pytest_cmd="python3 -m pytest"; \
	      elif [ -x "$$HOME/.pyenv/shims/python3" ] \
	           && "$$HOME/.pyenv/shims/python3" -m pytest --version >/dev/null 2>&1; then \
	        _pytest_cmd="$$HOME/.pyenv/shims/python3 -m pytest"; \
	      elif [ -x "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" ] \
	           && "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" -m pytest --version >/dev/null 2>&1; then \
	        _pytest_cmd="$$HOME/.local/share/k3d-manager/pytest-venv/bin/python -m pytest"; \
	      else \
	        echo "[make] no pytest found. Tried \$$PYTEST, pytest on PATH, python3 -m pytest," >&2; \
	        echo "[make] \$$HOME/.pyenv/shims/python3 -m pytest, and" >&2; \
	        echo "[make] \$$HOME/.local/share/k3d-manager/pytest-venv/bin/python -m pytest." >&2; \
	        echo "[make] This target runs from the webhook too, whose PATH excludes the pyenv shims." >&2; \
	        echo "[make] install with: make install-pytest-venv" >&2; \
	        _stage_failed=1; \
	        _stage3_failed=1; \
	      fi; \
	      export K3DM_RESOLVED_PYTEST="$$_pytest_cmd"; \
	    fi; \
	  fi; \
	  if [ "$$_stage3_failed" -eq 0 ]; then \
	    _run_stage_parallel test-python "$${_stage3_files[@]}"; \
	  fi; \
	  if [ "$$_stage_failed" -eq 0 ] && [ -z "$${STAGE_TEST_FILES+x}" ] && [ -z "$${STAGE_TEST_BIN_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTHON_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTHON_UNIT_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTEST_FILES+x}" ] && [ -z "$${K3DM_TESTS_DIR+x}" ]; then \
	    if [ -s "$$_parallel_out/test-times.accum" ]; then \
	      mkdir -p "$$_cache_dir"; \
	      sort -u -k2,2 "$$_parallel_out/test-times.accum" > "$$_order_file.tmp" && mv "$$_order_file.tmp" "$$_order_file"; \
	    fi; \
	  fi; \
	  if [ -s "$$_parallel_out/flaky.accum" ]; then \
	    echo "[test-all] flaky:"; \
	    cat "$$_parallel_out/flaky.accum"; \
	  fi; \
	  if [ -s "$$_parallel_out/failed.accum" ] || [ "$$_stage_failed" -ne 0 ]; then \
	    echo "[test-all] failed:"; \
	    if [ -s "$$_parallel_out/failed.accum" ]; then \
	      cat "$$_parallel_out/failed.accum"; \
	    fi; \
	  fi; \
	  rm -rf "$$_parallel_out"; \
	else \
	  _stage1_start=$$(date -u +%s); \
	  _stage1_override=0; \
	  [ -n "$${STAGE_TEST_FILES+x}" ] && _stage1_override=1; \
	  if [ "$$_stage1_override" -eq 1 ]; then \
	    _files=($$STAGE_TEST_FILES); \
	    if [ "$${#_files[@]}" -eq 0 ]; then \
	      echo "[make] no test files found for stage test" >&2; \
	      _stage_failed=1; \
	    else \
	      _missing=0; \
	      for _f in "$${_files[@]}"; do \
	        if [ ! -e "$$_f" ]; then \
	          echo "[make] test file not found: $$_f" >&2; \
	          _missing=1; \
	          _stage_failed=1; \
	          break; \
	        fi; \
	      done; \
	      if [ "$$_missing" -eq 0 ]; then \
	        if ! command -v bats >/dev/null 2>&1; then \
	          echo "[make] bats not found — install with: brew install bats-core" >&2; \
	          _stage_failed=1; \
	        else \
	          _s_rc=0; \
	          CLUSTER_ROLE="$${CLUSTER_ROLE:-infra}" scripts/tests/tripwire.sh bats "$${_files[@]}" || _s_rc=$$?; \
	          if [ "$$_s_rc" -eq 0 ] || [ "$$_s_rc" -eq 1 ]; then \
	            _stage1_dur=$$(( $$(date -u +%s) - _stage1_start )); \
	            echo "[test-all] stage-complete test seconds=$$_stage1_dur"; \
	          fi; \
	          if [ "$$_s_rc" -ne 0 ]; then \
	            _stage_failed=1; \
	          fi; \
	        fi; \
	      fi; \
	    fi; \
	  else \
	    _s_rc=0; \
	    scripts/tests/tripwire.sh ./scripts/k3d-manager test all || _s_rc=$$?; \
	    if [ "$$_s_rc" -eq 0 ] || [ "$$_s_rc" -eq 1 ]; then \
	      _stage1_dur=$$(( $$(date -u +%s) - _stage1_start )); \
	      echo "[test-all] stage-complete test seconds=$$_stage1_dur"; \
	    fi; \
	    if [ "$$_s_rc" -ne 0 ]; then \
	      _stage_failed=1; \
	    fi; \
	  fi; \
	  _stage2_start=$$(date -u +%s); \
	  _stage2_override=0; \
	  [ -n "$${STAGE_TEST_BIN_FILES+x}" ] && _stage2_override=1; \
	  if [ "$$_stage2_override" -eq 1 ]; then \
	    _files=($$STAGE_TEST_BIN_FILES); \
	    if [ "$${#_files[@]}" -eq 0 ]; then \
	      echo "[make] no test files found for stage test-bin" >&2; \
	      _stage_failed=1; \
	    else \
	      _missing=0; \
	      for _f in "$${_files[@]}"; do \
	        if [ ! -e "$$_f" ]; then \
	          echo "[make] test file not found: $$_f" >&2; \
	          _missing=1; \
	          _stage_failed=1; \
	          break; \
	        fi; \
	      done; \
	      if [ "$$_missing" -eq 0 ]; then \
	        if ! command -v bats >/dev/null 2>&1; then \
	          echo "[make] bats not found — install with: brew install bats-core" >&2; \
	          _stage_failed=1; \
	        else \
	          _s_rc=0; \
	          CLUSTER_ROLE="$${CLUSTER_ROLE:-infra}" scripts/tests/tripwire.sh bats "$${_files[@]}" || _s_rc=$$?; \
	          if [ "$$_s_rc" -eq 0 ] || [ "$$_s_rc" -eq 1 ]; then \
	            _stage2_dur=$$(( $$(date -u +%s) - _stage2_start )); \
	            echo "[test-all] stage-complete test-bin seconds=$$_stage2_dur"; \
	          fi; \
	          if [ "$$_s_rc" -ne 0 ]; then \
	            _stage_failed=1; \
	          fi; \
	        fi; \
	      fi; \
	    fi; \
	  else \
	    if ! command -v bats >/dev/null 2>&1; then \
	      echo "[make] bats not found — install with: brew install bats-core" >&2; \
	      _stage_failed=1; \
	    else \
	      _s_rc=0; \
	      scripts/tests/tripwire.sh bats scripts/tests/bin || _s_rc=$$?; \
	      if [ "$$_s_rc" -eq 0 ] || [ "$$_s_rc" -eq 1 ]; then \
	        _stage2_dur=$$(( $$(date -u +%s) - _stage2_start )); \
	        echo "[test-all] stage-complete test-bin seconds=$$_stage2_dur"; \
	      fi; \
	      if [ "$$_s_rc" -ne 0 ]; then \
	        _stage_failed=1; \
	      fi; \
	    fi; \
	  fi; \
	  _stage3_start=$$(date -u +%s); \
	  _unit_files=(); \
	  _pytest_files=(); \
	  _has_py_override=0; \
	  [ -n "$${STAGE_TEST_PYTHON_FILES+x}" ] && _has_py_override=1; \
	  [ -n "$${STAGE_TEST_PYTHON_UNIT_FILES+x}" ] && _has_py_override=1; \
	  [ -n "$${STAGE_TEST_PYTEST_FILES+x}" ] && _has_py_override=1; \
	  if [ "$$_has_py_override" -eq 1 ]; then \
	    if [ -n "$${STAGE_TEST_PYTHON_UNIT_FILES+x}" ]; then \
	      _unit_files=($$STAGE_TEST_PYTHON_UNIT_FILES); \
	    elif [ -n "$${STAGE_TEST_PYTHON_FILES+x}" ]; then \
	      for _f in $$STAGE_TEST_PYTHON_FILES; do \
	        case "$$(basename "$$_f")" in test_*) continue;; *) _unit_files+=("$$_f");; esac; \
	      done; \
	    fi; \
	    if [ -n "$${STAGE_TEST_PYTEST_FILES+x}" ]; then \
	      _pytest_files=($$STAGE_TEST_PYTEST_FILES); \
	    elif [ -n "$${STAGE_TEST_PYTHON_FILES+x}" ]; then \
	      for _f in $$STAGE_TEST_PYTHON_FILES; do \
	        case "$$(basename "$$_f")" in test_*.py) _pytest_files+=("$$_f");; esac; \
	      done; \
	    fi; \
	  else \
	    for _f in scripts/tests/bin/*.py; do \
	      [ -f "$$_f" ] || continue; \
	      case "$$(basename "$$_f")" in \
	        test_*) continue;; \
	        conftest.py) continue;; \
	        *) _unit_files+=("$$_f");; \
	      esac; \
	    done; \
	    if [ -d scripts/tests/hermes ]; then \
	      _pytest_files+=("scripts/tests/hermes"); \
	    fi; \
	    for _f in scripts/tests/bin/test_*.py; do \
	      [ -f "$$_f" ] && _pytest_files+=("$$_f"); \
	    done; \
	  fi; \
	  _stage3_killed=0; \
	  _stage3_err=0; \
	  if [ -n "$${STAGE_TEST_PYTHON_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTHON_FILES}" ]; then \
	    echo "[make] no python files specified" >&2; \
	    _stage_failed=1; \
	    _stage3_err=1; \
	  fi; \
	  if [ -n "$${STAGE_TEST_PYTEST_FILES+x}" ] && [ -z "$${STAGE_TEST_PYTEST_FILES}" ]; then \
	    echo "[make] no pytest files specified" >&2; \
	    _stage_failed=1; \
	    _stage3_err=1; \
	  fi; \
	  for _f in "$${_unit_files[@]}"; do \
	    if [ ! -e "$$_f" ]; then \
	      echo "[make] python test file not found: $$_f" >&2; \
	      _stage_failed=1; \
	      _stage3_err=1; \
	      break; \
	    fi; \
	  done; \
	  if [ "$$_has_py_override" -eq 1 ]; then \
	    for _f in "$${_pytest_files[@]}"; do \
	      if [ ! -e "$$_f" ]; then \
	        echo "[make] python test file not found: $$_f" >&2; \
	        _stage_failed=1; \
	        _stage3_err=1; \
	        break; \
	      fi; \
	    done; \
	  fi; \
	  if [ "$$_stage3_err" -eq 0 ]; then \
	    for _f in "$${_unit_files[@]}"; do \
	      if grep -q '^def test_' "$$_f" && ! grep -Eq 'unittest\.main\(\)|pytest\.main\(' "$$_f"; then \
	        echo "[make] $$_f defines bare test functions but has no main hook —" >&2; \
	        echo "[make] running it as a script executes nothing. Rename it to test_*.py" >&2; \
	        echo "[make] so make test-pytest collects it." >&2; \
	        _stage_failed=1; \
	        _stage3_err=1; \
	        break; \
	      fi; \
	    done; \
	  fi; \
	  if [ "$$_stage3_err" -eq 0 ]; then \
	    for _f in "$${_unit_files[@]}"; do \
	      echo "[make] python3 $$_f"; \
	      _u_rc=0; \
	      scripts/tests/tripwire.sh python3 "$$_f" || _u_rc=$$?; \
	      if [ "$$_u_rc" -ge 126 ]; then \
	        _stage3_killed=1; \
	        _stage_failed=1; \
	        break; \
	      elif [ "$$_u_rc" -eq 2 ]; then \
	        _stage3_err=1; \
	        _stage_failed=1; \
	        break; \
	      elif [ "$$_u_rc" -ne 0 ]; then \
	        _stage_failed=1; \
	      fi; \
	    done; \
	  fi; \
	  if [ "$$_stage3_killed" -eq 0 ] && [ "$$_stage3_err" -eq 0 ]; then \
	    if ! ./bin/k3dm-check-agent-docs; then \
	      _stage_failed=1; \
	      _stage3_err=1; \
	    fi; \
	  fi; \
	  if [ "$${#_pytest_files[@]}" -gt 0 ] && [ "$$_stage3_killed" -eq 0 ] && [ "$$_stage3_err" -eq 0 ]; then \
	      if [ -n "$${K3DM_RESOLVED_PYTEST:-}" ]; then \
	        _pytest_cmd="$$K3DM_RESOLVED_PYTEST"; \
	      elif [ -n "$${PYTEST:-}" ]; then \
	        _pytest_cmd="$$PYTEST"; \
	      elif command -v pytest >/dev/null 2>&1; then \
	        _pytest_cmd="pytest"; \
	      elif python3 -m pytest --version >/dev/null 2>&1; then \
	        _pytest_cmd="python3 -m pytest"; \
	      elif [ -x "$$HOME/.pyenv/shims/python3" ] \
	           && "$$HOME/.pyenv/shims/python3" -m pytest --version >/dev/null 2>&1; then \
	        _pytest_cmd="$$HOME/.pyenv/shims/python3 -m pytest"; \
	      elif [ -x "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" ] \
	           && "$$HOME/.local/share/k3d-manager/pytest-venv/bin/python" -m pytest --version >/dev/null 2>&1; then \
	        _pytest_cmd="$$HOME/.local/share/k3d-manager/pytest-venv/bin/python -m pytest"; \
	      else \
	        echo "[make] no pytest found. Tried \$$PYTEST, pytest on PATH, python3 -m pytest," >&2; \
	        echo "[make] \$$HOME/.pyenv/shims/python3 -m pytest, and" >&2; \
	        echo "[make] \$$HOME/.local/share/k3d-manager/pytest-venv/bin/python -m pytest." >&2; \
	        echo "[make] This target runs from the webhook too, whose PATH excludes the pyenv shims." >&2; \
	        echo "[make] install with: make install-pytest-venv" >&2; \
	        _stage_failed=1; \
	        _stage3_err=1; \
	      fi; \
	      if [ "$$_stage3_err" -eq 0 ]; then \
	        if [ -n "$${K3DM_JUNIT_XML:-}" ]; then \
	          _pytest_cmd="$$_pytest_cmd --junitxml $$K3DM_JUNIT_XML -o junit_logging=no"; \
	        fi; \
	        echo "[make] $$_pytest_cmd (pytest suites)"; \
	        _p_rc=0; \
	        scripts/tests/tripwire.sh $$_pytest_cmd "$${_pytest_files[@]}" || _p_rc=$$?; \
	        if [ "$$_p_rc" -ge 126 ]; then \
	          _stage3_killed=1; \
	          _stage_failed=1; \
	        elif [ "$$_p_rc" -eq 2 ]; then \
	          _stage3_err=1; \
	          _stage_failed=1; \
	        elif [ "$$_p_rc" -ne 0 ]; then \
	          _stage_failed=1; \
	        fi; \
	      fi; \
	    fi; \
	  if [ "$$_stage3_killed" -eq 0 ] && [ "$$_stage3_err" -eq 0 ]; then \
	    _stage3_dur=$$(( $$(date -u +%s) - _stage3_start )); \
	    echo "[test-all] stage-complete test-python seconds=$$_stage3_dur"; \
	  fi; \
	fi; \
	if [ "$$_stage_failed" -ne 0 ]; then \
	  exit 2; \
	fi; \
	} 2>&1 | tee "$${_log}"; \
	_rc=$${PIPESTATUS[0]}; \
	_dur=$$(( $$(date -u +%s) - _start )); \
	if [ -z "$${K3DM_MAKEFILE_TEST_ALL_NESTED:-}" ]; then \
	  ./bin/k3dm-test-metrics "$${_log}" --target test-all --exit-code "$${_rc}" --run-duration "$${_dur}" --record \
	    --expected-stages test,test-bin,test-python || true; \
	fi; \
	echo "[test-all] metrics log: $${_log}"; \
	exit "$${_rc}"

## Run the offline suite and publish its result without making publication failure a gate
test-metrics:
	@set +e; \
	$(MAKE) --no-print-directory test-all; \
	_rc=$$?; \
	echo "[test-metrics] test-all exit code: $${_rc}"; \
	exit 0

define _e2e_recorded
mkdir -p "$(HOME)/.k3dm/e2e"; \
_log="$(HOME)/.k3dm/e2e/make-$(1)-$$(date -u +%Y%m%dT%H%M%SZ).log"; \
echo "[$(1)] recording full output to $${_log}"; \
umask 077; \
if [ "$$(uname -s)" = Darwin ]; then script -q -F "$${_log}" $(2); else script -q -f -e -c "$(2)" "$${_log}"; fi
endef

## Run the Tier 1 e2e verification harness (throwaway vCluster + in-cluster Playwright Job). DIGEST=<candidate image digest> optional.
e2e:
	@$(call _e2e_recorded,e2e,./scripts/k3d-manager e2e_verify_vcluster $(DIGEST))

## Run the Tier 2 e2e verification harness (live ACG sandbox + Stripe project). DIGEST=<candidate image digest> optional. Unattended runs use headless login (no TTY needed); terminal runs prompt if needed.
e2e-sandbox:
	@$(call _e2e_recorded,e2e-sandbox,./scripts/k3d-manager e2e_verify_sandbox $(DIGEST))

## Tier 2 e2e that first provisions the ACG sandbox (make up CLUSTER_PROVIDER=k3s-aws) if ubuntu-k3s is absent or dead. DIGEST optional.
e2e-sandbox-provision:
	@$(call _e2e_recorded,e2e-sandbox-provision,env E2E_SANDBOX_PROVISION=1 ./scripts/k3d-manager e2e_verify_sandbox $(DIGEST))

## Preview the Tier 2 sandbox provisioning checks without making changes. DIGEST optional.
e2e-sandbox-provision-preview:
	./scripts/k3d-manager e2e_sandbox_preview $(DIGEST)

## Run the smoke gate (offline checks always; cluster checks when reachable). SMOKE_ONLY=offline|cluster optional.
smoke:
	./scripts/k3d-manager smoke_run $(SMOKE_ONLY)

## Capture a hub snapshot and offload it to the M2 store.
snapshot:
	./scripts/k3d-manager hub_snapshot_capture

## List captured hub snapshots on the M2 store.
snapshot-list:
	./scripts/k3d-manager hub_snapshot_list

## Prune old hub snapshots, keeping K3DM_SNAPSHOT_KEEP (default 3).
snapshot-prune:
	./scripts/k3d-manager hub_snapshot_prune

## Install the Sunday 02:30 weekly hub snapshot LaunchAgent.
snapshot-schedule:
	./scripts/k3d-manager hub_snapshot_schedule

## Remove the weekly hub snapshot LaunchAgent.
snapshot-unschedule:
	./scripts/k3d-manager hub_snapshot_unschedule

## Set the mapped Hub PVs to Retain (operator-run; repeat after rebuild).
hub-retain-pvs:
	./scripts/k3d-manager hub_snapshot_retain_pvs

## Run the Tier 1 e2e harness on a remote runner off the M4 laptop. RUNNER=m2 required, DIGEST=<image digest> optional. No local fallback.
e2e-remote:
	@if [ -z "$(RUNNER)" ]; then echo "usage: make e2e-remote RUNNER=m2 [DIGEST=sha256:...]" >&2; exit 2; fi
	./scripts/k3d-manager e2e_runner_dispatch $(RUNNER) $(DIGEST)

## Report hub health vs remote-runner availability as distinct states (RUNNER=m2 optional; unavailable runner is a warning).
e2e-runner-health:
	./scripts/k3d-manager e2e_runner_health $(RUNNER)

## Bounded, explicit replay of a remote runner's retained publication_pending E2E results. RUNNER=m2 required.
e2e-replay:
	@if [ -z "$(RUNNER)" ]; then echo "usage: make e2e-replay RUNNER=m2" >&2; exit 2; fi
	./scripts/k3d-manager e2e_runner_replay $(RUNNER)

## Republish a runner's newest E2E result per service and tier to the hub (after a hub rebuild). RUNNER=m2 required.
e2e-republish:
	@if [ -z "$(RUNNER)" ]; then echo "usage: make e2e-republish RUNNER=m2" >&2; exit 2; fi
	./scripts/k3d-manager e2e_runner_republish $(RUNNER)

## Clear a STALE remote-runner lock (bounded age + no-live-run checks; never automatic). RUNNER=m2 required.
e2e-runner-unlock:
	@if [ -z "$(RUNNER)" ]; then echo "usage: make e2e-runner-unlock RUNNER=m2" >&2; exit 2; fi
	./scripts/k3d-manager e2e_runner_unlock $(RUNNER)

## Show this help
help:
	@echo ""
	@echo "  k3d-manager — cluster lifecycle"
	@echo ""
	@echo "  Targets (set CLUSTER_PROVIDER=k3d|k3s-aws|k3s-gcp|k3s-oci; default: k3s-aws):"
	@echo "    make up            Provision full stack"
	@echo "    make hub-up        Rebuild the local hub only (no AWS, no sandbox)"
	@echo "    make hub-migrate HUB_OLD_HOST=<old>  Build and cut over a new hub"
	@echo "    make hub-new       Build a fresh M5 hub and prepare single-instance agents (no cutover)"
	@echo "    make hub-cutover  Move single-instance agents from the old hub to the new hub"
	@echo "    make hub-cutover-verify    Re-run cutover verification and record the result"
	@echo "    make hub-cutover-forwards  Re-verify, then re-point old-hub push forwards to the new hub"
	@echo "    make hub-cutover-rollback  Move recorded agents back to the old hub"
	@echo "    make hub-restore   Restore Keychain-backed hub credentials + local agents (run in Terminal.app)"
	@echo "    make hub-recover   Full hub DR: hub-up + hub-restore (run in Terminal.app)"
	@echo "    make machine-setup ROLE=hub|worker|console|control  Configure a workstation (docs/howto/machine-setup.md)"
	@echo "    make machine-check ROLE=hub|worker|console|control  Read-only workstation inventory (docs/howto/machine-setup.md)"
	@echo "    make machine-check-shell HOST=<mac>  Read-only SSH login-shell check of a new Mac"
	@echo "    make flag-set      Edit a feature flag's default variant; prints the git commit to run (FLAG, VARIANT, REASON)"
	@echo "    make fast-gate [BASE=<rev>]  Changed-file lint and tests before push (docs/howto/fast-gate.md)"
	@echo "    make argocd-admin-resync  Revalidate and repair the Vault ArgoCD admin password"
	@echo "    make webhook-doctor  Read-only webhook diagnostics (DRY_RUN=1 for probe plan)"
	@echo "    make update-webhook-slack-routes  Store Slack notification route aliases and restart webhook"
	@echo "    make restart-webhook  Restart webhook and cloud bridge"
	@echo "    make restart-cloud-bridge  Restart cloud bridge alone"
	@echo "    make webhook-log-level LEVEL=debug  Set webhook/cloud-bridge log verbosity and restart"
	@echo "    make job-log ID=<job_id>  Print a local make-job log (operator-only)"
	@echo "    make harvest-job-failures  Copy redacted failed-job notes into docs/job-failures"
	@echo "    make down          Tear down cluster (preserves Hub; DELETE_HUB=1 also deletes it; DISCARD_HUB_DATA=1 bypasses the snapshot guard)"
	@echo "    make down ... CLEANUP_STALE=1  Also remove expired managed registrations and stale AWS local state"
	@echo "    make status        Show concise service health (SERVICE=<name> for focused detail)"
	@echo "    make status-full   Show full pod and diagnostic report"
	@echo "    make status-json   Emit concise status as JSON"
	@echo "    make status-public Sustained multi-sample public-endpoint probe (JSON=1 for machine output)"
	@echo "    make check-release-milestones  Check roadmap and plan versions against milestones"
	@echo "    make test          Run all BATS test suites"
	@echo "    make index-docs    Embed docs/ into the vector store (DRY_RUN=1, LIMIT=n)"
	@echo "    make find-similar-docs Q=\"...\" [K=5]  Find prior art by similarity (advisory)"
	@echo "    make test-all      Run every offline suite (BATS dispatcher + bin BATS + Python; PARALLEL=1 [JOBS=N])"
	@echo "    make test-bin      Run the BATS suites under scripts/tests/bin"
	@echo "    make remote-test FILES=\"...\" [FAULTS=<file.json>] [REF=<commit>] [PATCH=<file>] [LOCAL=1]  Run Python or bats test files on the M2, or here (bats: only files in scripts/etc/remote-test/bats-remote.list go there); FAULTS plants faults and says which ones a test catches"
	@echo "    make remote-test-image  Build the sealed remote test image on the M2"
	@echo "    make remote-test-key-install PUB=<file> [REPO=<path>] [FROM=<address>]  Install its restricted key"
	@echo "    make remote-test-off [STOP=1]  Disable the runner; optionally stop a running job"
	@echo "    make remote-test-on  Enable the runner"
	@echo "    make test-host     Run real-host BATS suites (macOS; real Keychain tool, restores your keychain search list)"
	@echo "    make test-python   Run every Python suite (unittest + pytest)"
	@echo "    make lint-python   Lint tracked and untracked (non-ignored) Python files with Ruff (pyflakes)"
	@echo "    make e2e           Run Tier 1 e2e harness (vCluster + Playwright Job; DIGEST=<image digest> optional)"
	@echo "    make e2e-sandbox   Run Tier 2 e2e harness against the live ACG sandbox (DIGEST=<image digest> optional; no TTY needed for unattended runs)"
	@echo "    make e2e-remote    Run Tier 1 e2e harness on a remote runner off the M4 (RUNNER=m2 [DIGEST=<image digest>]; no local fallback)"
	@echo "    make e2e-runner-health  Report hub health vs remote-runner availability (RUNNER=m2 optional)"
	@echo "    make e2e-replay    Replay a runner's retained publication_pending E2E results (RUNNER=m2)"
	@echo "    make e2e-republish Republish a runner's newest E2E results to the hub after a rebuild (RUNNER=m2)"
	@echo "    make e2e-runner-unlock  Clear a STALE remote-runner lock, guarded by age + no-live-run (RUNNER=m2)"
	@echo "    make preflight     Spin up a throwaway vCluster + deploy the full stack via ArgoCD (NAME=<name> MODE=--auto|--keep|--reuse, default --auto)"
	@echo ""
	@echo "  k3s-aws / k3s-gcp only:"
	@echo "    make refresh       Refresh credentials and restart tunnel"
	@echo "    make creds         Extract AWS credentials only"
	@echo "    make chrome-cdp    Install Chrome CDP launchd agent (automated credentials)"
	@echo "    make chrome-cdp-stop   Uninstall Chrome CDP launchd agent"
	@echo "    make acg-watch     Install the sandbox TTL watcher (checks every 30m; URL= optional)"
	@echo "    make acg-watch-stop    Uninstall the sandbox TTL watcher"
	@echo "    make acg-watch-check   Print the sandbox's remaining minutes without extending"
	@echo "    make acg-restart   Recover an expired sandbox: delete, recreate, re-extract creds (needs a TTY)"
	@echo "    make acg-recover   Full recovery: chrome-cdp + acg-restart + a clean make up (needs a TTY)"
	@echo "    make argocd-registration   Re-register ubuntu-k3s with ArgoCD (after sandbox recreation)"
	@echo "    make cleanup-stale-sandbox  Preview/remove stale AWS sandbox local state and the dead sandbox's ArgoCD ApplicationSet (CONFIRM=1 to remove)"
	@echo "    make cleanup-stale-clusters Preview/remove expired managed ArgoCD registrations (CONFIRM=1 to remove)"
	@echo "    make cleanup-stale-resources Run both cleanup paths (CONFIRM=1 to remove)"
	@echo "    make sync-apps             Sync ArgoCD data-layer and show remote pod status"
	@echo "    make sync-branch           Point services-git at BRANCH (default: current branch) and refresh"
	@echo "    make sync-main             Revert services-git to main and refresh"
	@echo "    make appsets-reapply       Reapply ApplicationSets pinned to deploy/hub (APPSETS_STAGE=hub optional)"
	@echo "    make appsets-check         Report Applications not reading deploy/hub values (read-only)"
	@echo "    make hub-promote REF=...   Promote a checked origin commit to deploy/hub (BREAK_GLASS=1 or SKIP_CHECK_RUNS=1 SKIP_CHECK_RUNS_REASON=... optional)"
	@echo "    make hub-deploy REF=...    Promote, reconcile and verify the hub (typed confirmation required; reinstalls changed launchd agents)"
	@echo "    make promote REF=...       hub-promote, then appsets-check and platform-ops (stops at first failure)"
	@echo "    make hub-rollback          Return deploy/hub to the state before the last promotion"
	@echo "    make hub-promote-status    Show deploy/hub SHA, recent tags, and release ahead count"
	@echo "    make vault-watchdog-status Show the hub Vault failover watchdog (vault-watchdog-on / -off)"
	@echo "    make dev-hub-up             Create the isolated development vCluster (hub role only)"
	@echo "    make dev-hub-down           Remove the isolated development vCluster (hub role only)"
	@echo "    make dev-hub-status         Show development vCluster and quota status (hub role only)"
	@echo "    make dev-hub-sync [BRANCH=<branch>] Sync the development hub from a pushed branch"
	@echo "    make ssm                   Ensure session-manager-plugin is installed"
	@echo "    make provision             Provision ACG stack via SSM (depends on ssm)"
	@echo "    make fleet-render          Render count-driven ACG fleet (offline)"
	@echo "    make fleet-validate        Validate rendered ACG fleet with CloudFormation"
	@echo "    make fleet-plan            Create a no-execute ACG fleet change set"
	@echo "    make fleet-up              Provision/join the ACG fleet (node-join rung)"
	@echo "    make install-sudoers       Install passwordless sudo rules (one-time macOS setup)"
	@echo "    make install-tailscale     Install the Tailscale Standalone app (refuses formula/App Store copies)"
	@echo ""
	@echo "  Observability / credentials:"
	@echo "    make observability              Deploy Prometheus+Grafana+Trivy to Hub k3d"
	@echo "    make private-overlay            Apply validated private hub monitoring resources"
	@echo "    make observability-acg          Deploy Prometheus+Trivy to ACG ubuntu-k3s"
	@echo "    make observability-status       Show monitoring pod status on both clusters"
	@echo "    make monitoring-pause           Scale hub monitoring to zero, keep Grafana up (~1 core back)"
	@echo "    make monitoring-resume [LAYER=1|2]  Resume hub monitoring: 1=Grafana+Prometheus, 2=full (default)"
	@echo "    make vuln-scan-report          Read existing VulnerabilityReports (no scan triggered)"
	@echo "    make vuln-scan                  Deprecated read-only alias for vuln-scan-report"
	@echo "    make show-service-passwords     Show all service login credentials"
	@echo "    make alertmanager-secret        Store Alertmanager Gmail+SMS creds in Vault (run once)"
	@echo "    make restore-google-app-password   Restore Gmail App Password from Keychain → Vault → Alertmanager"
	@echo "    make install-alertmanager-auth-proxy   Install Alertmanager auth proxy LaunchAgent"
	@echo "    make install-alertmanager-port-forward   Install Alertmanager port-forward LaunchAgent"
	@echo "    make install-hub-pushgateway-port-forward Install hub Pushgateway port-forward LaunchAgent"
	@echo "    make validate-manifests         Validate manifests and CRDs with kubeconform (installs it if missing)"
	@echo "    make install-web-console-totp     Install the TOTP gate daemon and forced-command"
	@echo "    make uninstall-web-console-totp   Remove the TOTP gate (PURGE_SECRET=1 removes state)"
	@echo "    make web-console-totp-enroll      Enrol TOTP secret on interactive terminal"
	@echo "    make web-console-totp-rotate      Rotate TOTP secret on interactive terminal"
	@echo "    make web-console-totp-status      Show TOTP enrolment status"
	@echo "    make install-web-console-sshd     Install the loopback console daemon (CA_FILE=path, AFTER_REVOKE=1)"
	@echo "    make web-console-sshd-check       Check the installed daemon and listener"
	@echo "    make revoke-web-console-sshd      Stop the daemon and its sessions"
	@echo "    make uninstall-web-console-sshd   Remove the daemon (PURGE=1 removes the host keys and CA)"
	@echo "    make cloudflared-backup         Backup Cloudflare tunnel creds to Keychain+Vault"
	@echo "    make cloudflared-config         Check or install the repo-managed Cloudflare tunnel config"
	@echo "    make cloudflare-preflight       Read-only HTTPS/TLS preflight (ZONE_ID=<zone>; DRY_RUN=1 prints the plan)"
	@echo "    make argocd-hermes-token        Re-mint the Hermes ArgoCD token into Keychain (needs a TTY; required after an ArgoCD rebuild)"
	@echo ""
	@echo "  Examples:"
	@echo "    make up                                          # k3s-aws (default)"
	@echo "    make up CLUSTER_PROVIDER=k3s-gcp"
	@echo "    make up CLUSTER_PROVIDER=k3s-oci"
	@echo "    make down CLUSTER_PROVIDER=k3s-oci"
	@echo "    make down CLEANUP_STALE=1                 # teardown + guarded stale-resource cleanup (preserves Hub)"
	@echo "    make up URL=https://app.pluralsight.com/hands-on/playground/cloud-sandboxes/..."
	@echo "    make fleet-render ACG_AGENT_COUNT=4   # offline: render 4 agents / 5 nodes"
	@echo "    make fleet-up ACG_AGENT_COUNT=4       # live node-join rung (k3s-aws only)"
	@echo ""
	@echo "  Default URL: $(URL)"
	@echo ""

## Install and configure a workstation from its role manifest; see docs/howto/machine-setup.md
.PHONY: machine-setup machine-check machine-check-shell machine-secrets-export machine-secrets-import
machine-setup:
	@test -n "$(ROLE)" || { echo 'Set ROLE=hub|worker|console|control' >&2; exit 2; }
	@bin/k3dm-machine-setup --role "$(ROLE)" $(if $(FROM),--from "$(FROM)") $(if $(SECRETS),--secrets "$(SECRETS)") $(if $(AGENTS),--agents "$(AGENTS)")

## Read-only workstation inventory; exits nonzero when any item is missing; see docs/howto/machine-setup.md
machine-check:
	@test -n "$(ROLE)" || { echo 'Set ROLE=hub|worker|console|control' >&2; exit 2; }
	@bin/k3dm-machine-setup --role "$(ROLE)" --check

machine-check-shell:
	@test -n "$(HOST)" || { echo 'Set HOST=<hostname>' >&2; exit 2; }
	@bin/k3dm-machine-setup --check-shell "$(HOST)"

machine-secrets-export:
	@test -n "$(ROLE)" || { echo 'Set ROLE=hub|worker|console|control' >&2; exit 2; }
	@bin/k3dm-machine-secrets export --role "$(ROLE)"

machine-secrets-import:
	@test -n "$(FILE)" || { echo 'Usage: make machine-secrets-import FILE=<file> [FORCE=1]' >&2; exit 2; }
	@if [ "$(FORCE)" = 1 ]; then bin/k3dm-machine-secrets import --in "$(FILE)" --force; else bin/k3dm-machine-secrets import --in "$(FILE)"; fi

.PHONY: password-bundle-enroll password-bundle-add-recipient password-bundle-add-laptop password-bundle-remove-recipient password-bundle-publish password-bundle-show password-bundle-install password-bundle-uninstall

## Enroll this laptop for encrypted service password delivery
password-bundle-enroll:
	@./scripts/k3d-manager password_bundle_enroll

## Add a laptop recipient: NAME=<name> KEY=<age public key>
password-bundle-add-recipient:
	@./scripts/k3d-manager password_bundle_add_recipient

## Add a laptop and publish for it: NAME=<name> KEY=<age public key>
password-bundle-add-laptop:
	@./scripts/k3d-manager password_bundle_add_laptop

## Remove a laptop recipient and republish: NAME=<name>
password-bundle-remove-recipient:
	@./scripts/k3d-manager password_bundle_remove_recipient

## Publish encrypted service passwords
password-bundle-publish:
	@./scripts/k3d-manager password_bundle_publish

## Show the latest encrypted service passwords
password-bundle-show:
	@./scripts/k3d-manager password_bundle_show

## Install the password bundle schedule
password-bundle-install:
	@./scripts/k3d-manager password_bundle_install

## Remove the password bundle schedule
password-bundle-uninstall:
	@./scripts/k3d-manager password_bundle_uninstall

.PHONY: promote-authority-install promote-authority-enrol promote-authority-status
promote-authority-install:
	@bin/k3dm-promote-authority install "OPERATOR_IDS=$$OPERATOR_IDS" "INSTALL_REF=$$INSTALL_REF"

promote-authority-enrol:
	@bin/k3dm-promote-authority enrol

promote-authority-status:
	@bin/k3dm-promote-authority status

.PHONY: ask-readonly-apply ask-readonly-refresh ask-readonly-status
ask-readonly-apply: ## Apply the /ask read-only RBAC (hub operator)
	./bin/k3dm-ask-kubeconfig apply

ask-readonly-refresh: ## Refresh the /ask read-only kubeconfig
	./bin/k3dm-ask-kubeconfig refresh

ask-readonly-status: ## Show the /ask read-only kubeconfig status
	./bin/k3dm-ask-kubeconfig status

check-hidden-text:
	@python3 scripts/check-hidden-text.py --all
