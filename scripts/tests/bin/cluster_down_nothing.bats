#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  export HOME="${BATS_TEST_TMPDIR}/scratch-home"
  mkdir -p "${HOME}"
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  cat > "${BATS_TEST_TMPDIR}/bin/curl" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
  chmod +x "${BATS_TEST_TMPDIR}/bin/curl"
  export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
  [ "${HOME}" = "${BATS_TEST_TMPDIR}/scratch-home" ]
  [ -x "${BATS_TEST_TMPDIR}/bin/curl" ]
}

@test "GCP teardown with no project returns immediately before shared cleanup" {
  run env -u GCP_PROJECT CLUSTER_PROVIDER=k3s-gcp DRY_RUN=1 \
    bash -c 'bin/cluster-down --confirm --keep-hub 2>&1'

  [ "$status" -eq 0 ]
  grep -qxF 'cluster-down: nothing to tear down: k3s-gcp' <<< "$output"
  [ "${lines[$((${#lines[@]} - 1))]}" = 'cluster-down: nothing to tear down: k3s-gcp' ]
  [[ "$output" == *"clear active-provider marker for k3s-gcp"* ]]
  [[ "$output" != *"Tearing down GCP cluster"* ]]
  [[ "$output" != *"LaunchAgent"* ]]
  [[ "$output" != *"Stopping Vault port-forward"* ]]
  [[ "$output" != *"docker system prune"* ]]
  [ ! -e "${HOME}/.local/share/k3d-manager/gcp-service-account.json" ]
}

@test "GCP teardown with a project reaches the provider destroy path" {
  run env GCP_PROJECT=test-project CLUSTER_PROVIDER=k3s-gcp DRY_RUN=1 \
    bash -c 'bin/cluster-down --confirm --keep-hub 2>&1'

  [ "$status" -eq 0 ]
  [[ "$output" != *"cluster-down: nothing to tear down: k3s-gcp"* ]]
  [[ "$output" == *"Tearing down GCP cluster"* ]]
  [[ "$output" == *"Stopping Vault port-forward"* ]]
}

@test "GCP teardown rejects invalid service account JSON with its own error" {
  mkdir -p "${HOME}/.local/share/k3d-manager"
  [ "${HOME}" = "${BATS_TEST_TMPDIR}/scratch-home" ]
  printf '{invalid' > "${HOME}/.local/share/k3d-manager/gcp-service-account.json"
  run env -u GCP_PROJECT CLUSTER_PROVIDER=k3s-gcp DRY_RUN=1 \
    bash -c 'bin/cluster-down --confirm --keep-hub 2>&1'

  [ "$status" -eq 1 ]
  [[ "$output" == *"cluster-down: GCP service account file is not valid JSON"* ]]
  [[ "$output" != *"cluster-down: nothing to tear down: k3s-gcp"* ]]
  [[ "$output" != *"Stopping Vault port-forward"* ]]
}

@test "GCP teardown rejects service account JSON without a project_id" {
  mkdir -p "${HOME}/.local/share/k3d-manager"
  [ "${HOME}" = "${BATS_TEST_TMPDIR}/scratch-home" ]
  printf '{"client_email":"test@example.invalid"}' > "${HOME}/.local/share/k3d-manager/gcp-service-account.json"
  run env -u GCP_PROJECT CLUSTER_PROVIDER=k3s-gcp DRY_RUN=1 \
    bash -c 'bin/cluster-down --confirm --keep-hub 2>&1'

  [ "$status" -eq 1 ]
  [[ "$output" == *"cluster-down: GCP service account file has no project_id"* ]]
  [[ "$output" != *"cluster-down: nothing to tear down: k3s-gcp"* ]]
  [[ "$output" != *"Stopping Vault port-forward"* ]]
}

@test "GCP teardown rejects an unreadable service account file" {
  mkdir -p "${HOME}/.local/share/k3d-manager"
  [ "${HOME}" = "${BATS_TEST_TMPDIR}/scratch-home" ]
  printf '{"project_id":"test-project"}' > "${HOME}/.local/share/k3d-manager/gcp-service-account.json"
  chmod 000 "${HOME}/.local/share/k3d-manager/gcp-service-account.json"
  run env -u GCP_PROJECT CLUSTER_PROVIDER=k3s-gcp DRY_RUN=1 \
    bash -c 'bin/cluster-down --confirm --keep-hub 2>&1'

  [ "$status" -eq 1 ]
  [[ "$output" == *"cluster-down: GCP service account file cannot be read"* ]]
  [[ "$output" != *"cluster-down: nothing to tear down: k3s-gcp"* ]]
  [[ "$output" != *"Stopping Vault port-forward"* ]]
}

@test "a dangling link to the service account file is an error, not nothing" {
  mkdir -p "${HOME}/.local/share/k3d-manager"
  [ "${HOME}" = "${BATS_TEST_TMPDIR}/scratch-home" ]
  ln -s "${HOME}/gone.json" "${HOME}/.local/share/k3d-manager/gcp-service-account.json"
  run env -u GCP_PROJECT CLUSTER_PROVIDER=k3s-gcp DRY_RUN=1 \
    bash -c 'bin/cluster-down --confirm --keep-hub 2>&1'

  [ "$status" -eq 1 ]
  [[ "$output" != *"cluster-down: nothing to tear down: k3s-gcp"* ]]
}

@test "with --delete-hub a missing GCP project is still an error" {
  printf '#!/bin/sh\nexit 0\n' > "${BATS_TEST_TMPDIR}/bin/k3d"
  chmod +x "${BATS_TEST_TMPDIR}/bin/k3d"
  mkdir -p "${HOME}/.local/bin"
  cp "${BATS_TEST_TMPDIR}/bin/k3d" "${HOME}/.local/bin/k3d"
  run env -u GCP_PROJECT CLUSTER_PROVIDER=k3s-gcp DRY_RUN=1 \
    bash -c '[ "$(command -v k3d)" = "$1" ] || exit 77; bin/cluster-down --confirm --delete-hub 2>&1' _ "${BATS_TEST_TMPDIR}/bin/k3d"

  [ "$status" -ne 0 ]
  [ "$status" -ne 77 ]
  [[ "$output" == *"GCP_PROJECT is not set"* ]]
  [[ "$output" != *"cluster-down: nothing to tear down: k3s-gcp"* ]]
}
