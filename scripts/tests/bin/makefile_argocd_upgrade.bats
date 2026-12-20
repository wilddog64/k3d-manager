#!/usr/bin/env bats

MAKEFILE="${MAKEFILE_OVERRIDE:-${BATS_TEST_DIRNAME}/../../../Makefile}"

setup() {
  WORK="${BATS_TEST_TMPDIR}/work"
  [[ "${WORK}" == "${BATS_TEST_TMPDIR}/"* ]] || false
  mkdir -p "${WORK}/scripts/lib/foundation/scripts/lib" "${WORK}/bin"
  cp "${MAKEFILE}" "${WORK}/Makefile"
  cp "${BATS_TEST_DIRNAME}/../../lib/system.sh" "${WORK}/scripts/lib/system.sh"
  cp "${BATS_TEST_DIRNAME}/../../lib/system_overrides.sh" "${WORK}/scripts/lib/system_overrides.sh"
  cp "${BATS_TEST_DIRNAME}/../../lib/foundation/scripts/lib/system.sh" "${WORK}/scripts/lib/foundation/scripts/lib/system.sh"
  export LOG="${BATS_TEST_TMPDIR}/calls"
  export KUBECONFIG=/dev/null
  cat > "${WORK}/scripts/k3d-manager" <<'STUB'
#!/usr/bin/env bash
[[ "${KUBECONFIG:-}" == /dev/null ]] || exit 90
if [[ "${DRY_RUN:-}" == 1 && " ${*} " == *' --dry-run '* ]]; then exit 91; fi
printf 'args=%s\n' "$*" >> "$LOG"
if [[ "${1:-}" == runner-check || "${RUNNER_CHECK:-0}" == 1 ]]; then
  SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
  source "$SCRIPT_DIR/lib/system.sh"
  source "$SCRIPT_DIR/lib/system_overrides.sh"
  _kubectl --no-exit config current-context
fi
STUB
  chmod +x "${WORK}/scripts/k3d-manager"
  cat > "${WORK}/bin/kubectl" <<'KUBECTL'
#!/usr/bin/env bash
printf 'fake-hub\n'
KUBECTL
  chmod +x "${WORK}/bin/kubectl"
}

@test "preview passes --dry-run and strips DRY_RUN but keeps other make variables" {
  run env KUBECONFIG=/dev/null make --no-print-directory -C "$WORK" argocd-upgrade DRY_RUN=1 TO=10.10.6
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = 'args=argocd_upgrade --to 10.10.6 --dry-run' ]
  run env KUBECONFIG=/dev/null DRY_RUN=1 make --no-print-directory -C "$WORK" argocd-upgrade
  [ "$status" -eq 0 ]
  [ "$(tail -n 1 "$LOG")" = 'args=argocd_upgrade --dry-run' ]
}

@test "real upgrade passes no dry run when DRY_RUN is unset, zero, or empty" {
  for setting in unset zero empty; do
    case "$setting" in
      unset) run env -u DRY_RUN KUBECONFIG=/dev/null make --no-print-directory -C "$WORK" argocd-upgrade ;;
      zero) run env DRY_RUN=0 KUBECONFIG=/dev/null make --no-print-directory -C "$WORK" argocd-upgrade ;;
      empty) run env DRY_RUN= KUBECONFIG=/dev/null make --no-print-directory -C "$WORK" argocd-upgrade ;;
    esac
    [ "$status" -eq 0 ]
    [ "$(tail -n 1 "$LOG")" = 'args=argocd_upgrade' ]
  done
}

@test "preview reads cluster through real runner while direct shared dry run prints command" {
  run env -u DRY_RUN RUNNER_CHECK=1 KUBECONFIG=/dev/null PATH="$WORK/bin:$PATH" make --no-print-directory -C "$WORK" argocd-upgrade DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *fake-hub* ]]
  [[ "$output" != *'[dry-run]'* ]]
  run env DRY_RUN=1 KUBECONFIG=/dev/null PATH="$WORK/bin:$PATH" "$WORK/scripts/k3d-manager" runner-check
  [ "$status" -eq 0 ]
  [[ "$output" == *'[dry-run] kubectl config current-context'* ]]
}
