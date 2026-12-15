#!/usr/bin/env bats

DOC="${BATS_TEST_DIRNAME}/../../../docs/howto/slack-slash-commands.md"
WORKER="${BATS_TEST_DIRNAME}/../../../workers/slack-relay/index.js"

@test "slack commands doc lists the cluster-status slash commands" {
  run grep -F -- '/cluster-status' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '/cluster-diagnose' "${DOC}"
  [ "${status}" -eq 0 ]

  run head -n 4 "${DOC}"
  [ "${status}" -eq 0 ]
  [[ "${output}" != *'/hostinger-status'* ]]

  run grep -F -- '| `reader` |' "${DOC}"
  [ "${status}" -eq 0 ]
  [[ "${output}" != *'/hostinger-status'* ]]

  run grep -F -- '/cluster-refresh' "${DOC}"
  [ "${status}" -eq 0 ]
}

@test "slack commands doc manifest matches the relay command set" {
  run grep -F -- '"command": "/cluster-up"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"command": "/cluster-down"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"command": "/cluster-status"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"command": "/cluster-diagnose"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"command": "/cluster-refresh"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"command": "/cluster-resume"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"command": "/hostinger-status"' "${DOC}"
  [ "${status}" -ne 0 ]

  run grep -F -- '"usage_hint": "<aws|gcp|az|hostinger>  e.g. hostinger"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"usage_hint": "[hostinger|aws|gcp|az|hub] ...  e.g. hostinger pods shopping-cart-apps"' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '"usage_hint": "<chart_version> [acg|infra] [confirm]  e.g. 9.5.15 infra confirm"' "${DOC}"
  [ "${status}" -eq 0 ]
}

@test "cluster-up and cluster-down manifest hints name only the three sandbox clusters" {
  run awk '/"command": "\/cluster-up"/{found=1; next} found && /"usage_hint"/{print; exit}' "${DOC}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'"usage_hint": "<aws|gcp|az>  e.g. aws"'* ]]
  run awk '/"command": "\/cluster-down"/{found=1; next} found && /"usage_hint"/{print; exit}' "${DOC}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'"usage_hint": "<aws|gcp|az>  e.g. aws"'* ]]
}

@test "cluster-refresh manifest documents its required provider argument" {
  run awk '/"command": "\/cluster-refresh"/{found=1; next} found && /"usage_hint"/{print; exit}' "${DOC}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'"usage_hint": "<aws|gcp|az|hostinger>  e.g. hostinger"'* ]]
}

@test "slack commands doc gives a concrete example for each command" {
  run grep -F -- '`/cluster-up <aws\|gcp\|az>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-up aws`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make up CLUSTER_PROVIDER=k3s-hostinger' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-down <aws\|gcp\|az>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-down aws`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make down CLUSTER_PROVIDER=k3s-hostinger' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make down CLUSTER_PROVIDER=k3d' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-up hostinger`' "${DOC}"
  [ "${status}" -ne 0 ]
  run grep -F -- '`/cluster-down hostinger`' "${DOC}"
  [ "${status}" -ne 0 ]

  run grep -F -- '| `/cluster-status [aws\|gcp\|az\|hostinger]` | Check cluster health | `/cluster-status hostinger` |' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/cluster-diagnose [hostinger\|aws\|gcp\|az\|hub] ...` | Run read-only diagnostics | `/cluster-diagnose hostinger pods shopping-cart-apps` |' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/cluster-refresh <aws\|gcp\|az\|hostinger>` | Restore tunnel + credentials | `/cluster-refresh hostinger` |' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/cluster-resume <aws\|gcp\|az>` | Resume provision from last checkpoint | `/cluster-resume aws` |' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/hostinger-status` | Check Hostinger app cluster status | `/hostinger-status` |' "${DOC}"
  [ "${status}" -ne 0 ]
  run grep -F -- 'Hostinger status: `/cluster-status hostinger` (`/hostinger-status` was retired 2026-11-08).' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/claude <question>` | Multi-agent cluster troubleshooting | `/claude why is frontend degraded?` |' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/gemini <question>` | Multi-agent cluster troubleshooting | `/gemini why is data-layer out of sync?` |' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/codex <question>` | Multi-agent cluster troubleshooting | `/codex explain this ArgoCD drift` |' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '| `/argocd-upgrade <chart-version> [acg\|infra] [confirm]` | Upgrade the ArgoCD Helm chart | `/argocd-upgrade 7.9.1 acg` |' "${DOC}"
  [ "${status}" -eq 0 ]
}

@test "slack commands doc fix mode names the real FIX_CONTEXT override" {
  run grep -F -- '`FIX_CONTEXT` defaults to `ubuntu-k3s`. Override with `make fix-restart APP=x NS=y FIX_CONTEXT=k3d-k3d-cluster`.' "${DOC}"
  [ "${status}" -eq 0 ]
}

@test "slack relay allowlist includes cluster-status without hostinger-status" {
  run grep -F -- 'const ALLOWED_COMMANDS = new Set([' "${WORKER}"
  [ "${status}" -eq 0 ]

  local _allowlist
  _allowlist="$(grep -m1 -F -- 'const ALLOWED_COMMANDS = new Set([' "${WORKER}")"

  local _cmd
  for _cmd in /cluster-up /cluster-down /cluster-status /cluster-diagnose \
              /cluster-refresh /cluster-resume /ask /claude \
              /gemini /codex /argocd-upgrade; do
    if [[ "${_allowlist}" != *"'${_cmd}'"* ]]; then
      echo "ALLOWED_COMMANDS is missing ${_cmd}: ${_allowlist}"
      return 1
    fi
  done

  [[ "${_allowlist}" != *"'/hostinger-status'"* ]]

  run grep -F -- "'/hostinger-status': 'reader'" "${WORKER}"
  [ "${status}" -ne 0 ]
}

@test "the hostinger-status API stays while protected webhook files remain unchanged" {
  local _repo _expected
  _repo="$(git -C "${BATS_TEST_DIRNAME}/../../.." rev-parse --show-toplevel)"
  _expected="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd -P)"
  [ "${_repo}" = "${_expected}" ]

  run grep -F -- '"/api/v1/hostinger-status": {"handler": "hostinger_status", "min_role": "reader"' "${_repo}/bin/k3dm-webhook"
  [ "${status}" -eq 0 ]

  run git -C "${_repo}" diff --name-only -- bin/k3dm-webhook scripts/lib/webhook/policy.py scripts/lib/webhook/cloud_actions.py scripts/lib/webhook/status.py
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "relay architecture allowlist omits hostinger-status and API route stays documented" {
  local _architecture="${BATS_TEST_DIRNAME}/../../../docs/architecture/cloudflare-slack-relay.md"
  run grep -F -- "'/cluster-resume'" "${_architecture}"
  [ "${status}" -eq 0 ]
  [[ "${output}" != *'/hostinger-status'* ]]
  run grep -F -- '/api/v1/hostinger-status' "${_architecture}"
  [ "${status}" -eq 0 ]
}

@test "slack relay assigns remote-operator roles to cluster commands" {
  run grep -Eq 'COMMAND_ROLES\s*=\s*Object\.freeze\(\{' "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -F -- "'/cluster-status': 'reader'" "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -F -- "'/cluster-diagnose': 'reader'" "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -F -- "'/cluster-refresh': 'operator'" "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -F -- "'/cluster-up': 'admin'" "${WORKER}"
  [ "${status}" -eq 0 ]
}

@test "slack relay allows /papercut with the admin role and the docs list it" {
  run grep -F -- "'/papercut'" "${WORKER}"
  [ "${status}" -eq 0 ]
  run grep -F -- "'/papercut': 'admin'" "${WORKER}"
  [ "${status}" -eq 0 ]
  run grep -F -- '/papercut' "${BATS_TEST_DIRNAME}/../../../docs/howto/slack-slash-commands.md"
  [ "${status}" -eq 0 ]
  run grep -F -- '/api/v1/papercut' "${BATS_TEST_DIRNAME}/../../../docs/architecture/cloudflare-slack-relay.md"
  [ "${status}" -eq 0 ]
  run grep -F -- "'/ask-docs': 'reader'" "${WORKER}"
  [ "${status}" -eq 0 ]
}

@test "slack relay forwards remote-operator metadata headers" {
  run grep -F -- "'X-K3DM-Role': meta.role || 'reader'" "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -F -- "'X-K3DM-Actor': meta.actor || 'slack:unknown'" "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -F -- "'X-K3DM-Source-Command': meta.sourceCommand || 'unknown'" "${WORKER}"
  [ "${status}" -eq 0 ]
}

@test "slack relay parses cluster-diagnose payloads" {
  run grep -Eq 'function parseClusterDiagnose\(' "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -Eq "provider: target.*action: 'get-pods'.*namespace" "${WORKER}"
  [ "${status}" -eq 0 ]

  run grep -Eq "relay\('/api/v1/diagnostics',\s*payload,\s*meta" "${WORKER}"
  [ "${status}" -eq 0 ]
}
