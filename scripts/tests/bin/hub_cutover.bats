#!/usr/bin/env bats

setup() {
  unset HUB_OLD_CLUSTER_DELETED
  REPO="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  WORK="$(mktemp -d "${BATS_TEST_TMPDIR}/hub-cutover.XXXXXX")"
  ROOT="$WORK/repo"
  mkdir -p "$WORK/stub" "$WORK/home/Library/LaunchAgents" "$WORK/home/Library/Logs" "$ROOT/bin" "$ROOT/scripts/etc/machine"
  cp "${HUB_CUTOVER_SOURCE:-$REPO/bin/hub-cutover}" "$ROOT/bin/hub-cutover"
  chmod +x "$ROOT/bin/hub-cutover"
  cp "$REPO/scripts/etc/machine/hub-push-forwards.list" "$ROOT/scripts/etc/machine/"
  cp "$REPO/scripts/etc/machine/hub-singletons.list" "$ROOT/scripts/etc/machine/"
  export HOME="$WORK/home" PATH="$WORK/stub:/opt/homebrew/bin:/usr/bin:/bin" CALLS="$WORK/calls"
  printf '%s\n' '{"records":[{"sensor":"argocd","status":"healthy","evidence":"29 applications healthy"}]}' > "$HOME/Library/Logs/k3dm-hermes.log"
  export HUB_CUTOVER_STATE_DIR="$WORK/state" HUB_NEW_STATE_DIR="$WORK/new-state" HUB_OLD_HOST=m4-air.local HUB_NEW_HOST=m5-air.local
  [[ "$HOME" == "$WORK/home" && "$HUB_CUTOVER_STATE_DIR" == "$WORK/state" ]]
  # Real read-only public-key format capture: ssh-keygen on cliang's workstation, 2026-11-06.
  ssh-keygen -q -t ed25519 -N '' -C k3dm-hub-forward -f "$WORK/captured-forward-key"
  STUB_FORWARD_PUBLIC_KEY="$(cat "$WORK/captured-forward-key.pub")"
  export STUB_FORWARD_PUBLIC_KEY
  export OLD_HOME="$WORK/old-home"
  mkdir -p "$OLD_HOME/Library/LaunchAgents"
  python3 - "$OLD_HOME" <<'PYCODE'
import os, plistlib, sys
for label in ("hub-pushgateway-port-forward", "hub-loki-port-forward"):
    with open(os.path.join(sys.argv[1], "Library/LaunchAgents/com.k3d-manager." + label + ".plist"), "wb") as f:
        plistlib.dump({"Label": "com.k3d-manager." + label, "ProgramArguments": ["kubectl"], "StandardOutPath": "/tmp/forward.log"}, f)
PYCODE
  export HUB_CUTOVER_CONTROLLER_WAIT_S=0
  export HUB_CUTOVER_TTY="$WORK/tty" HUB_CUTOVER_VERIFY_WAIT=0 HUB_CUTOVER_VERIFY_TRIES=3 HUB_CUTOVER_FORWARD_WAIT=0
  printf 'cutover\n' > "$HUB_CUTOVER_TTY"
  mkdir -p "$HUB_NEW_STATE_DIR"
  printf '{"status":"pass","timestamp":"%s","stages":[],"checks":{}}\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" > "$HUB_NEW_STATE_DIR/hub-new-report.json"
  cat > "$WORK/stub/launchctl" <<'STUB'
#!/usr/bin/env bash
if [[ "$HOME" == "$OLD_HOME" ]]; then
  printf 'remote-launchctl %s\n' "$*" >> "$CALLS"
  # Exit codes captured on m4-air 2026-10-31T11:57Z for an unloaded label: bootout 3, print 113.
  linger="$CALLS.linger"
  case "$1" in
    # Real read-only capture: m4-air.local, 2026-11-06; absent labels are enabled.
    print-disabled) cat "$OLD_DISABLED_FILE" 2>/dev/null || true ;;
    disable) [[ "${STUB_OLD_DISABLE_FAIL:-}" != "${2##*/}" ]] || exit 5; printf '\t\t\"%s\" => disabled\n' "${2##*/}" >> "$OLD_DISABLED_FILE" ;;
    enable) sed -i.bak "/\"${2##*/}\" => disabled/d" "$OLD_DISABLED_FILE"; rm -f "$OLD_DISABLED_FILE.bak" ;;
    bootout) [[ "${STUB_REMOTE_NOT_LOADED:-0}" == 0 ]] || { echo 'Boot-out failed: 3: No such process' >&2; exit 3; }
      echo "${STUB_REMOTE_LINGER:-0}" > "$linger" ;;
    print) n="$(cat "$linger" 2>/dev/null || echo 0)"; (( n > 0 )) || exit 113; echo $((n - 1)) > "$linger" ;;
    bootstrap) n="$(cat "$linger" 2>/dev/null || echo 0)"; (( n == 0 )) || { echo 'Bootstrap failed: 5: Input/output error' >&2; exit 5; } ;;
  esac
  exit 0
fi
printf 'launchctl %s\n' "$*" >> "$CALLS"
label="${*: -1}"
label="${label##*/}"
if [[ "$1" == print ]]; then
  if [[ -f "$LOADED_FILE" ]] && grep -Fxq "$label" "$LOADED_FILE"; then
    echo 'state = running'; exit 0
  fi
  echo "Could not find service \"$label\" in domain for user gui: 501" >&2; exit 113
fi
if [[ "$1" == bootstrap ]]; then label="${label##*/com.k3d-manager.}"; printf '%s\n' "${label%.plist}" >> "$LOADED_FILE"; fi
if [[ "$1" == bootout ]]; then sed -i.bak "/^${label##*/com.k3d-manager.}$/d" "$LOADED_FILE"; rm -f "$LOADED_FILE.bak"; fi
exit 0
STUB
  cat > "$WORK/stub/launchctl" <<'STUB'
#!/usr/bin/env bash
if [[ "$HOME" == "$OLD_HOME" ]]; then
  printf 'remote-launchctl %s\n' "$*" >> "$CALLS"
  linger="$CALLS.linger"
  case "$1" in
    bootout) [[ "${STUB_REMOTE_NOT_LOADED:-0}" == 0 ]] || { echo 'Boot-out failed: 3: No such process' >&2; exit 3; }
      echo "${STUB_REMOTE_LINGER:-0}" > "$linger" ;;
    print) n="$(cat "$linger" 2>/dev/null || echo 0)"; (( n > 0 )) || exit 113; echo $((n - 1)) > "$linger" ;;
    bootstrap) n="$(cat "$linger" 2>/dev/null || echo 0)"; (( n == 0 )) || exit 5 ;;
  esac
  exit 0
fi
printf 'launchctl %s\n' "$*" >> "$CALLS"
label="${*: -1}"
label="${label##*/}"
if [[ "$1" == print-disabled ]]; then cat "$NEW_DISABLED_FILE" 2>/dev/null || true; exit 0; fi
if [[ "$1" == print ]]; then grep -Fxq "$label" "$LOADED_FILE" 2>/dev/null && { echo 'state = running'; exit 0; }; exit 113; fi
if [[ "$1" == bootstrap ]]; then
  label="${label%.plist}"
  [[ "${STUB_NEW_BOOTSTRAP_FAIL:-}" != "$label" ]] || exit 5
  printf '%s\n' "$label" >> "$LOADED_FILE"
fi
if [[ "$1" == bootout ]]; then sed -i.bak "/^${label##*/com.k3d-manager.}$/d" "$LOADED_FILE"; rm -f "$LOADED_FILE.bak"; fi
if [[ "$1" == disable ]]; then [[ "${STUB_NEW_DISABLE_FAIL:-}" != "${label##*/com.k3d-manager.}" ]] || exit 5; printf '%s\n' "${label##*/com.k3d-manager.}" >> "$NEW_DISABLED_FILE"; fi
if [[ "$1" == enable ]]; then sed -i.bak "/^${label##*/com.k3d-manager.}$/d" "$NEW_DISABLED_FILE"; rm -f "$NEW_DISABLED_FILE.bak"; fi
STUB
  cat > "$WORK/stub/ssh" <<'STUB'
#!/usr/bin/env bash
opts=""
while [[ "$1" == -o ]]; do opts+="$2 "; shift 2; done
[[ "$opts" == *BatchMode=yes* && "$opts" == *ClearAllForwardings=yes* ]] || { echo "ssh without BatchMode/ClearAllForwardings" >&2; exit 97; }
[[ "${STUB_SSH_DENIED:-0}" == 0 ]] || exit 255
printf 'ssh host=%s command=%s\n' "$1" "$2" >> "$CALLS"
if [[ "$2" == *'cat "$HOME/.ssh/k3dm_hub_forward.pub"'* ]]; then
  mkdir -p "$OLD_HOME/.ssh"
  if [[ ! -f "$OLD_HOME/.ssh/k3dm_hub_forward" ]]; then printf 'private-key-placeholder\n' > "$OLD_HOME/.ssh/k3dm_hub_forward"; fi
  if [[ "${STUB_INVALID_FORWARD_KEY:-0}" == 1 ]]; then printf 'ssh-rsa invalid\n'; else printf '%s\n' "$STUB_FORWARD_PUBLIC_KEY"; fi
  exit 0
fi
if [[ "$2" == *'ssh -F /dev/null'* ]]; then exit "${STUB_FORWARD_SSH_DENIED:-1}"; fi
if [[ "$2" == python3\ -* ]]; then HOME="$OLD_HOME" bash -c "$2"; exit $?; fi
if [[ "$2" == curl\ -* ]]; then
  if [[ "$2" == *19443* ]]; then
    if [[ -n "${STUB_FORWARD_FAIL_FIRST:-}" ]]; then
      n=$(( $(cat "$CALLS.forward-probes" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$CALLS.forward-probes"
      (( n <= STUB_FORWARD_FAIL_FIRST )) && { echo 000; exit 0; }
    fi
    default_body='{"error":"unauthorized"}'
    printf '%s\n%s\n' "${STUB_WEBHOOK_FORWARD_BODY-$default_body}" "${STUB_WEBHOOK_FORWARD_CODE:-401}"
    exit 0
  fi
  if [[ -n "${STUB_FORWARD_FAIL_FIRST:-}" ]]; then
    n=$(( $(cat "$CALLS.forward-probes" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$CALLS.forward-probes"
    (( n > STUB_FORWARD_FAIL_FIRST )) && echo OK || echo bad; exit 0
  fi
  echo "${STUB_FORWARD_BODY:-OK}"; exit 0
fi
if [[ "$2" == *'get statefulset'* ]]; then
  if [[ "$2" == *'get statefulset/argocd-application-controller'* && "${STUB_OLD_CONTEXT_MISSING:-0}" == 1 ]]; then
    # Read-only capture: m4-air.local, 2026-12-06; deleted k3d context.
    echo 'error: context "k3d-k3d-cluster" does not exist' >&2
    exit 1
  fi
  if [[ "$2" == *'get statefulset/argocd-application-controller'* && "${STUB_OLD_API_REFUSES:-0}" == 1 ]]; then
    echo 'The connection to the server 127.0.0.1:55730 was refused' >&2
    exit 1
  fi
  if [[ "$2" == *readyReplicas* ]]; then echo "${STUB_OLD_READY:-0}"; else cat "$WORK_OLD_REPLICAS"; fi
  exit 0
fi
if [[ "$2" == *'kubectl config get-contexts'* ]]; then
  [[ "${STUB_OLD_CONTEXTS_FAIL:-0}" == 0 ]] || exit 1
  default_contexts=$'k3d-k3d-cluster\nubuntu-hostinger'
  printf '%s\n' "${STUB_OLD_CONTEXTS-$default_contexts}"
  exit 0
fi
if [[ "$2" == *'k3d cluster list'* ]]; then
  [[ "${STUB_OLD_K3D_FAIL:-0}" == 0 ]] || exit 1
  # Read-only capture: m5-air.local, 2026-12-06, k3d v5.9.0.
  default_k3d='[{"name":"k3d-cluster"}]'
  printf '%s\n' "${STUB_OLD_K3D_JSON-$default_k3d}"
  exit 0
fi
if [[ "$2" == *'docker ps -a'* ]]; then
  [[ "${STUB_DOCKER_FAIL:-0}" == 0 ]] || exit 127
  # Captured old-host output, m4-air.local, 2026-11-06: both cluster containers exited.
  printf '%s\n' "${STUB_DOCKER_ALL-k3d-k3d-cluster-serverlb k3d-k3d-cluster-server-0}"
  exit 0
fi
if [[ "$2" == *'docker ps '* ]]; then
  [[ "${STUB_DOCKER_FAIL:-0}" == 0 ]] || exit 127
  printf '%s' "${STUB_DOCKER_RUNNING:-}"
  exit 0
fi
if [[ "$2" == *'get pods'* ]]; then [[ "${STUB_OLD_POD:-0}" == 0 ]] || echo pod/controller; exit 0; fi
if [[ "$2" == *'scale statefulset'* ]]; then echo "${2##*--replicas=}" > "$WORK_OLD_REPLICAS"; exit 0; fi
if [[ "$2" == *'test -f'* ]]; then exit 0; fi
if [[ "$2" == *'launchctl print'* ]]; then
  if [[ "$2" == *'print-disabled'* ]]; then cat "$OLD_DISABLED_FILE" 2>/dev/null || true; exit 0; fi
  label="${2##*com.k3d-manager.}"
  label="${label%\"*}"
  if [[ -f "$OLD_LOADED_FILE" ]] && grep -Fxq "$label" "$OLD_LOADED_FILE"; then echo 'state = running'; exit 0; fi
  exit 113
fi
if [[ "$2" == *'launchctl bootout'* ]]; then
  label="${2##*com.k3d-manager.}"; label="${label%\"*}"
  if [[ "${STUB_OLD_STUCK:-0}" != 1 ]]; then sed -i.bak "/^$label$/d" "$OLD_LOADED_FILE"; rm -f "$OLD_LOADED_FILE.bak"; fi
fi
if [[ "$2" == *'launchctl disable'* ]]; then
  label="${2##*com.k3d-manager.}"; label="${label%\"*}"
  [[ "${STUB_OLD_DISABLE_FAIL:-}" != "$label" ]] || exit 5
  printf '\t\t\"com.k3d-manager.%s\" => disabled\n' "$label" >> "$OLD_DISABLED_FILE"
fi
if [[ "$2" == *'launchctl enable'* ]]; then
  label="${2##*com.k3d-manager.}"; label="${label%\"*}"
  sed -i.bak "/\"com.k3d-manager.$label\" => disabled/d" "$OLD_DISABLED_FILE"; rm -f "$OLD_DISABLED_FILE.bak"
fi
if [[ "$2" == *'launchctl bootstrap'* ]]; then
  label="${2##*com.k3d-manager.}"; label="${label%.plist*}"
  printf '%s\n' "$label" >> "$OLD_LOADED_FILE"
fi
exit 0
STUB
  export WORK_OLD_REPLICAS="$WORK/old-replicas"
  echo 1 > "$WORK_OLD_REPLICAS"
  mkdir -p "$ROOT/scripts" "$HOME/.kube"
  cat > "$WORK/stub/kubectl" <<'STUB'
#!/usr/bin/env bash
printf 'kubectl %s\n' "$*" >> "$CALLS"
case "$*" in
  *'config get-contexts'*) exit "${STUB_NO_CONTEXT:-0}" ;;
  *'get statefulset'*readyReplicas*) echo "${STUB_NEW_READY:-0}" ;;
  *'get statefulset'*) echo 0 ;;
  *'get pods'*) [[ "${STUB_NEW_POD:-0}" == 0 ]] || echo pod/controller ;;
  *'get application'*) [[ "${STUB_BAD_ESO:-0}" == 0 ]] || exit 1; echo '{"status":{"sync":{"status":"Synced"},"health":{"status":"Healthy"}}}' ;;
  # Real kubectl, M5 hub 2026-10-30 hub-cutover verify: a name together with -l is refused.
  *'get secret '[a-z]*' -l '*) echo 'error: name cannot be provided when a selector is specified' >&2; exit 1 ;;
  *'get secret'*) [[ "${STUB_NO_REGISTRATION:-0}" == 0 ]] || { echo secret/ubuntu-k3s-app-cluster; exit 0; }; printf '%s\n' secret/cluster-ubuntu-hostinger secret/ubuntu-k3s-app-cluster ;;
esac
STUB
  cat > "$WORK/stub/scp" <<'STUB'
#!/usr/bin/env bash
printf 'scp %s\n' "$*" >> "$CALLS"
: > "${@: -1}"
STUB
  cat > "$ROOT/scripts/k3d-manager" <<'STUB'
#!/usr/bin/env bash
printf 'refresh_registration %s %s\n' "$CLUSTER_PROVIDER" "$*" >> "$CALLS"
STUB
  chmod +x "$ROOT/scripts/k3d-manager"
  for cmd in make curl cloudflared; do
    cat > "$WORK/stub/$cmd" <<STUB
#!/usr/bin/env bash
printf '$cmd %s\n' "\$*" >> "\$CALLS"
STUB
    if [[ "$cmd" == make ]]; then cat >> "$WORK/stub/$cmd" <<'STUB'
if [[ "$*" == webhook-doctor ]]; then
  if [[ -n "${STUB_WEBHOOK_REPORT:-}" ]]; then printf '%s\n' "$STUB_WEBHOOK_REPORT"; else printf '%s\n' '{"classification": "healthy"}'; fi
fi
STUB
    elif [[ "$cmd" == curl ]]; then cat >> "$WORK/stub/$cmd" <<'STUB'
if [[ "$*" == *frontend* ]]; then echo 200; else echo 401; fi
STUB
    elif [[ "$cmd" == cloudflared ]]; then cat >> "$WORK/stub/$cmd" <<'STUB'
n="$(grep -c '^cloudflared ' "$CALLS")"
echo 'NAME:     k3d-manager'
echo 'CONNECTOR ID                         CREATED              ARCHITECTURE VERSION   ORIGIN IP    EDGE'
echo '19340c68-85f8-4550-94a1-8b0012b69cd7 2026-10-30T01:32:57Z darwin_arm64 2026.10.3 216.9.31.189 1xsea01, 2xsea08, 1xsea10'
if (( n <= ${STUB_TWO_CONNECTORS_CALLS:-0} )); then
  echo '7a1c0e52-1111-4222-8333-944455556666 2026-10-30T20:01:02Z darwin_arm64 2026.10.6 10.0.0.2     1xsea02'
fi
echo '2026-10-30T19:56:45Z WRN Your version 2026.10.6 is outdated. We recommend upgrading it to 2026.10.7'
STUB
    fi
  done
  cat > "$ROOT/bin/k3dm-hermes" <<'STUB'
#!/usr/bin/env bash
printf 'hermes %s\n' "$*" >> "$CALLS"
if [[ -n "${STUB_HERMES_REPORT:-}" ]]; then printf '%s\n' "$STUB_HERMES_REPORT"; else printf '%s\n' '{"status":"healthy","sensor":"status_checks"}'; fi
exit 0
STUB
  chmod +x "$ROOT/bin/k3dm-hermes"
  cat > "$WORK/stub/hostname" <<'STUB'
#!/usr/bin/env bash
echo m5-air
STUB
  cat > "$WORK/stub/id" <<'STUB'
#!/usr/bin/env bash
echo 501
STUB
  for cmd in hostname id; do chmod +x "$WORK/stub/$cmd"; done
  chmod +x "$WORK/stub/"*
  export LOADED_FILE="$WORK/loaded" OLD_LOADED_FILE="$WORK/old-loaded" OLD_DISABLED_FILE="$WORK/old-disabled" NEW_DISABLED_FILE="$WORK/new-disabled"
  : > "$LOADED_FILE"; : > "$OLD_LOADED_FILE"
  : > "$OLD_DISABLED_FILE"; : > "$NEW_DISABLED_FILE"
  while IFS='|' read -r label _; do
    [[ -n "$label" && "$label" != \#* ]] || continue
    : > "$HOME/Library/LaunchAgents/com.k3d-manager.$label.plist"
  done < "$ROOT/scripts/etc/machine/hub-singletons.list"
}

@test "verify fails on rejected Hermes ArgoCD credential without minting or exposing a token" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  printf '%s\n' '{"records":[{"sensor":"argocd","status":"unknown","evidence":"ArgoCD status source unavailable: credential rejected; re-mint k3dm-hermes-argocd-token"}]}' > "$HOME/Library/Logs/k3dm-hermes.log"
  run env STUB_HERMES_REPORT='{"data":{"checks":[],"counts":{},"failed_ids":[],"warned_ids":[]},"evidence":"cluster status source unavailable","sampled_at":"2026-11-06T15:50:35Z","sensor":"status_checks","status":"unknown"}' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  [[ "$output" == *'Hermes ArgoCD credential was rejected; run make argocd-hermes-token'* ]]
  [[ "$output" != *'token='* ]]
  run grep -E 'security (add|find)-generic-password|argocd-hermes-token' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "verify accepts healthy and degraded Hermes ArgoCD sensor records" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  for sensor_status in healthy degraded; do
    printf '{"records":[{"sensor":"argocd","status":"%s","evidence":"credential accepted"}]}\n' "$sensor_status" > "$HOME/Library/Logs/k3dm-hermes.log"
    run "$ROOT/bin/hub-cutover" --verify
    [ "$status" -eq 0 ]
  done
}

@test "verify treats a missing Hermes argocd record as not verified" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  printf '%s\n' '{"records":[{"sensor":"status_checks","status":"healthy"}]}' > "$HOME/Library/Logs/k3dm-hermes.log"
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  [[ "$output" == *'argocd status not verified'* ]]
}

teardown() { rm -rf "$WORK"; }

@test "M6: retry preserves partial records and rollback restores both runs exactly once" {
  printf 'cloudflare-tunnel\nwebhook\nssh-tunnel\n' > "$OLD_LOADED_FILE"
  export STUB_OLD_DISABLE_FAIL=webhook
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  grep -Fxq com.k3d-manager.cloudflare-tunnel "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  grep -Fxq com.k3d-manager.webhook "$HUB_CUTOVER_STATE_DIR/disabled-on-old"
  export STUB_OLD_DISABLE_FAIL=''
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [ "$(sort "$HUB_CUTOVER_STATE_DIR/disabled-on-old" | uniq -d | wc -l | tr -d ' ')" -eq 0 ]
  [ "$(sort "$HUB_CUTOVER_STATE_DIR/stopped-on-old" | uniq -d | wc -l | tr -d ' ')" -eq 0 ]
  [ "$(wc -l < "$HUB_CUTOVER_STATE_DIR/stopped-on-old" | tr -d ' ')" -eq 3 ]
  cp "$HUB_CUTOVER_STATE_DIR/disabled-on-old" "$WORK/expected-disabled"
  cp "$HUB_CUTOVER_STATE_DIR/stopped-on-old" "$WORK/expected-stopped"
  : > "$CALLS"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  while IFS= read -r label; do
    [ "$(grep -Fc "command=launchctl enable \"gui/\$(id -u)/$label\"" "$CALLS")" -eq 1 ]
  done < "$WORK/expected-disabled"
  while IFS= read -r label; do
    [ "$(grep -Fc "command=launchctl bootstrap gui/\$(id -u) \"\$HOME/Library/LaunchAgents/$label.plist\"" "$CALLS")" -eq 1 ]
    grep -Fxq "${label#com.k3d-manager.}" "$OLD_LOADED_FILE"
  done < "$WORK/expected-stopped"
  [ -f "$HUB_CUTOVER_STATE_DIR/disabled-on-old" ] && [ ! -s "$HUB_CUTOVER_STATE_DIR/disabled-on-old" ]
  [ -f "$HUB_CUTOVER_STATE_DIR/stopped-on-old" ] && [ ! -s "$HUB_CUTOVER_STATE_DIR/stopped-on-old" ]
}

@test "M7: loaded pre-disabled agent is stopped with a warning and remains unrestored" {
  printf '\t\t"com.k3d-manager.cloud-bridge" => disabled\n' > "$OLD_DISABLED_FILE"
  printf 'cloud-bridge\nwebhook\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [[ "$output" == *'com.k3d-manager.cloud-bridge was disabled before cutover'* ]]
  run grep -Fxq cloud-bridge "$OLD_LOADED_FILE"
  [ "$status" -eq 1 ]
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  run grep -E 'command=launchctl (enable|bootstrap).*cloud-bridge' "$CALLS"
  [ "$status" -eq 1 ]
  grep -q 'command=launchctl enable.*webhook' "$CALLS"
  grep -q 'command=launchctl bootstrap.*webhook' "$CALLS"
  grep -Fxq webhook "$OLD_LOADED_FILE"
}

@test "M8: rollback disables all new agents after bootstrap failure including the enabled unloaded agent" {
  export STUB_NEW_BOOTSTRAP_FAIL=com.k3d-manager.webhook
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  grep -q '^launchctl enable .*com.k3d-manager.webhook$' "$CALLS"
  run grep -Fxq com.k3d-manager.webhook "$LOADED_FILE"
  [ "$status" -eq 1 ]
  run grep -Fxq com.k3d-manager.webhook "$NEW_DISABLED_FILE"
  [ "$status" -eq 1 ]
  : > "$CALLS"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  while IFS='|' read -r label _; do
    [[ -n "$label" && "$label" != \#* ]] || continue
    grep -Fxq "com.k3d-manager.$label" "$NEW_DISABLED_FILE"
    run grep -Fxq "com.k3d-manager.$label" "$LOADED_FILE"
    [ "$status" -eq 1 ]
  done < "$ROOT/scripts/etc/machine/hub-singletons.list"
}

@test "M9: plan states listed agents are disabled on the old host" {
  run env DRY_RUN=1 "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [[ "$output" == *'disable listed agents and stop loaded agents on m4-air.local'* ]]
}

@test "M10: records from another or missing old host are cleared before cutover" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  for previous in other-host absent; do
    printf 'stale-label\n' > "$HUB_CUTOVER_STATE_DIR/disabled-on-old"
    printf 'stale-label\n' > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
    if [[ "$previous" == absent ]]; then rm -f "$HUB_CUTOVER_STATE_DIR/old-host"; else printf '%s\n' "$previous" > "$HUB_CUTOVER_STATE_DIR/old-host"; fi
    : > "$OLD_DISABLED_FILE"
    printf 'webhook\n' > "$OLD_LOADED_FILE"
    run "$ROOT/bin/hub-cutover"
    [ "$status" -eq 0 ]
    [ "$(cat "$HUB_CUTOVER_STATE_DIR/old-host")" = "$HUB_OLD_HOST" ]
    run grep -Fxq stale-label "$HUB_CUTOVER_STATE_DIR/disabled-on-old" "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
    [ "$status" -eq 1 ]
    grep -Fxq com.k3d-manager.webhook "$HUB_CUTOVER_STATE_DIR/disabled-on-old"
    grep -Fxq com.k3d-manager.webhook "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  done
}

@test "M1/M3/N1: cutover disables every eligible old singleton before loading the new hub and aborts on disable failure" {
  printf 'webhook\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'command=launchctl disable' "$CALLS")" -eq "$(grep -vc '^#\|^$' "$ROOT/scripts/etc/machine/hub-singletons.list")" ]
  [ "$(grep -n '^launchctl bootstrap' "$CALLS" | head -1 | cut -d: -f1)" -gt "$(grep -n 'command=launchctl disable' "$CALLS" | tail -1 | cut -d: -f1)" ]
  [ "$(grep -n 'command=launchctl disable.*webhook' "$CALLS" | cut -d: -f1)" -lt "$(grep -n 'command=launchctl bootout.*webhook' "$CALLS" | cut -d: -f1)" ]
  : > "$CALLS"
  : > "$OLD_LOADED_FILE"
  : > "$OLD_DISABLED_FILE"
  printf 'cutover\n' > "$HUB_CUTOVER_TTY"
  export STUB_OLD_DISABLE_FAIL=webhook
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  run grep -q '^launchctl bootstrap' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "M4/N3: pre-disabled unloaded label remains untouched; newly disabled unloaded label is enabled without bootstrap on rollback" {
  printf '\t\t"com.k3d-manager.cloud-bridge" => disabled\n\t\t"com.k3d-manager.argocd-port-forward" => disabled\n' > "$OLD_DISABLED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  grep -Fxq com.k3d-manager.sandbox-reaper "$HUB_CUTOVER_STATE_DIR/disabled-on-old"
  run grep -Fxq com.k3d-manager.cloud-bridge "$HUB_CUTOVER_STATE_DIR/disabled-on-old"
  [ "$status" -eq 1 ]
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  grep -q 'command=launchctl enable.*sandbox-reaper' "$CALLS"
  run grep -q 'command=launchctl bootstrap.*sandbox-reaper' "$CALLS"
  [ "$status" -eq 1 ]
  run grep -q 'command=launchctl enable.*cloud-bridge' "$CALLS"
  [ "$status" -eq 1 ]
  run grep -q 'command=launchctl enable.*argocd-port-forward' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "M5: rollback disables the stopped new hub labels and cutover enables each before bootstrap" {
  printf 'com.k3d-manager.webhook\n' > "$LOADED_FILE"
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf 'com.k3d-manager.webhook\n' > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  grep -Fxq com.k3d-manager.webhook "$NEW_DISABLED_FILE"
  run grep -Fxq com.k3d-manager.webhook "$LOADED_FILE"
  [ "$status" -eq 1 ]
  [ "$(grep -n '^launchctl disable .*com.k3d-manager.webhook$' "$CALLS" | cut -d: -f1)" -lt "$(grep -n '^launchctl bootout .*com.k3d-manager.webhook$' "$CALLS" | cut -d: -f1)" ]
  : > "$CALLS"
  printf 'cutover\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [ "$(grep -n '^launchctl enable' "$CALLS" | head -1 | cut -d: -f1)" -lt "$(grep -n '^launchctl bootstrap' "$CALLS" | head -1 | cut -d: -f1)" ]
  while IFS='|' read -r label _; do
    [[ -n "$label" && "$label" != \#* ]] || continue
    enable_line="$(grep -n "^launchctl enable .*com.k3d-manager.$label$" "$CALLS" | cut -d: -f1)"
    bootstrap_line="$(grep -n "^launchctl bootstrap .*com.k3d-manager.$label.plist$" "$CALLS" | cut -d: -f1)"
    [ -n "$enable_line" ] && [ -n "$bootstrap_line" ] && [ "$enable_line" -lt "$bootstrap_line" ]
  done < "$ROOT/scripts/etc/machine/hub-singletons.list"
}

@test "M7: dry run prints full plan and changes nothing" {
  run env DRY_RUN=1 "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [[ "$output" == *cloudflare-tunnel* ]]
  run grep -Eq "scale statefulset|^scp |^refresh_registration |launchctl (bootout|bootstrap)" "$CALLS"
  [ "$status" -eq 1 ]
  [ ! -e "$HUB_CUTOVER_STATE_DIR" ]
}

@test "M7: wrong confirmation changes nothing" {
  printf 'nope\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 1 ]
  run grep -Eq "scale statefulset|^scp |^refresh_registration |launchctl (bootout|bootstrap)" "$CALLS"
  [ "$status" -eq 1 ]
  [ ! -e "$HUB_CUTOVER_STATE_DIR" ]
}

@test "M7: stale report refuses before changing anything" {
  printf '{"status":"pass","timestamp":"2000-01-01T00:00:00Z"}\n' > "$HUB_NEW_STATE_DIR/hub-new-report.json"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [ ! -s "$CALLS" ]
}

@test "M8/N6: old host not quiet blocks all M5 loading and offers rollback" {
  export STUB_OLD_STUCK=1
  printf 'webhook\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [[ "$output" == *'hub-cutover-rollback'* ]]
  run grep -q '^launchctl bootstrap' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "M8: happy cutover records remote bootout, then loads M5 in list order" {
  printf 'webhook\ncloudflare-tunnel\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  grep -q '^ssh host=m4-air.local command=.*launchctl bootout' "$CALLS"
  [ "$(sed -n '1p' "$HUB_CUTOVER_STATE_DIR/stopped-on-old")" = com.k3d-manager.cloudflare-tunnel ]
  [ "$(sed -n '2p' "$HUB_CUTOVER_STATE_DIR/stopped-on-old")" = com.k3d-manager.webhook ]
  [ "$(grep '^ssh host=m4-air.local command=.*launchctl bootout' "$CALLS" | sed -n '1p' | grep -c cloudflare-tunnel)" -eq 1 ]
  [ "$(grep '^ssh host=m4-air.local command=.*launchctl bootout' "$CALLS" | sed -n '2p' | grep -c webhook)" -eq 1 ]
  expected="$(cut -d'|' -f1 "$ROOT/scripts/etc/machine/hub-singletons.list" | sed '/^#/d;/^$/d' | sed 's|^|com.k3d-manager.|')"
  actual="$(sed -n '/^launchctl bootstrap/p' "$CALLS" | sed -E 's|.*com.k3d-manager.([^/ ]+).plist$|com.k3d-manager.\1|')"
  [ "$actual" = "$expected" ]
  [ "$(grep -n 'launchctl bootout' "$CALLS" | head -1 | grep -c 'cloudflare-tunnel')" -eq 1 ]
}

@test "M9: rollback reloads exactly recorded old labels" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf 'com.k3d-manager.webhook\ncom.k3d-manager.cloudflare-tunnel\n' > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf 'com.k3d-manager.webhook\ncom.k3d-manager.cloudflare-tunnel\n' > "$HUB_CUTOVER_STATE_DIR/disabled-on-old"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  [ "$(grep -c '^ssh host=m4-air.local command=launchctl bootstrap' "$CALLS")" -eq 2 ]
  run grep -q '^launchctl bootstrap' "$CALLS"
  [ "$status" -eq 1 ]
  [[ "$(grep '^ssh .*bootstrap' "$CALLS" | tr '\n' ' ')" == *'com.k3d-manager.webhook'*'com.k3d-manager.cloudflare-tunnel'* ]]
  [ "$(grep -c 'command=launchctl enable' "$CALLS")" -eq 2 ]
  [ "$(grep -n 'command=launchctl enable.*webhook' "$CALLS" | cut -d: -f1)" -lt "$(grep -n 'command=launchctl bootstrap.*webhook' "$CALLS" | cut -d: -f1)" ]
}

@test "M9: rollback unloads the M5 singletons in reverse order before reloading the old host" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf 'com.k3d-manager.webhook\n' > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf 'com.k3d-manager.ssh-tunnel\ncom.k3d-manager.ssh-tunnel-vault\ncom.k3d-manager.cloudflare-tunnel\n' > "$LOADED_FILE"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  [ ! -s "$LOADED_FILE" ]
  [ "$(grep '^launchctl bootout' "$CALLS" | head -1 | grep -c cloudflare-tunnel)" -eq 1 ]
  last_local="$(grep -n '^launchctl bootout' "$CALLS" | tail -1 | cut -d: -f1)"
  first_remote="$(grep -n '^ssh .*bootstrap' "$CALLS" | head -1 | cut -d: -f1)"
  [ "$last_local" -lt "$first_remote" ]
}

@test "verify: a second cloudflared connector that never clears fails and points at rollback" {
  export STUB_TWO_CONNECTORS_CALLS=99
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 1 ]
  [[ "$output" == *'expected one cloudflared connector, found 2'* ]]
  [[ "$output" == *'hub-cutover-rollback'* ]]
  [ "$(grep -c '^cloudflared ' "$CALLS")" -eq 3 ]
  grep -q '"verify": "verify-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "verify: an old connector that clears within the retry window passes" {
  export STUB_TWO_CONNECTORS_CALLS=1
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [[ "$output" == *'verify attempt 1/3 failed'* ]]
  grep -q '"verify": "pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "verify: a webhook that does not answer 401 fails" {
  cat > "$WORK/stub/curl" <<'STUB'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "$CALLS"
if [[ "$*" == *frontend* ]]; then echo 200; else echo 502; fi
STUB
  chmod +x "$WORK/stub/curl"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 1 ]
  [[ "$output" == *'webhook returned 502'* ]]
}

@test "verify: Hermes unknown fails with captured evidence; healthy status passes" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  export STUB_HERMES_REPORT='{"data":{"checks":[],"counts":{},"failed_ids":[],"warned_ids":[]},"evidence":"cluster status source unavailable","sampled_at":"2026-11-06T15:50:35Z","sensor":"status_checks","status":"unknown"}'
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  [[ "$output" == *'Hermes status is unknown: cluster status source unavailable'* ]]
  export STUB_HERMES_REPORT='{"status":"healthy","sensor":"status_checks"}'
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  [[ "$output" == *'Slack delivery was not tested.'* ]]
}

@test "verify: webhook Keychain denial is unverified and gives unlock command" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  export STUB_WEBHOOK_REPORT='{"classification": "keychain_interaction_required", "message": "HTTP health was not tested"}'
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  [[ "$output" == *'HTTP health was not verified'* ]]
  [[ "$output" == *'security unlock-keychain ~/Library/Keychains/login.keychain-db'* ]]
  export STUB_WEBHOOK_REPORT='{"classification": "healthy"}'
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
}

@test "verify does not claim Slack delivery was checked" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  [[ "$output" != *'confirm a Hermes message arrives in Slack'* ]]
}

@test "N6: source never deletes plists or mutates a cluster" {
  run grep -Eq 'rm[[:space:]]+.*plist|kubectl[[:space:]]+(delete|apply|patch)|k3d[[:space:]]+(delete|cluster[[:space:]]+delete)' "$ROOT/bin/hub-cutover"
  [ "$status" -eq 1 ]
}

@test "N7: cutover source never runs sudo" {
  run grep -Eq '(^|[;&|[:space:]])sudo[[:space:]]' "$ROOT/bin/hub-cutover"
  [ "$status" -eq 1 ]
}


@test "N1: a running old controller pod blocks registration and singleton loading" {
  export STUB_OLD_POD=1
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  run grep -Eq '^refresh_registration |^launchctl bootstrap' "$CALLS"
  [ "$status" -eq 1 ]
  grep -q '"verify": "old-controller-not-stopped"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "N3: rollback cannot restore old controller while the new pod remains" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 1 > "$HUB_CUTOVER_STATE_DIR/old-argocd-controller-replicas"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  export STUB_NEW_POD=1
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -ne 0 ]
  run grep -q '^ssh .*scale statefulset.*--replicas=1' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "M5: rollback stops the new controller before restoring the recorded old count" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 1 > "$HUB_CUTOVER_STATE_DIR/old-argocd-controller-replicas"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  new_stop="$(grep -n '^kubectl .*scale statefulset/argocd-application-controller --replicas=0' "$CALLS" | head -1 | cut -d: -f1)"
  old_start="$(grep -n '^ssh .*scale statefulset/argocd-application-controller --replicas=1' "$CALLS" | head -1 | cut -d: -f1)"
  [ -n "$new_stop" ] && [ -n "$old_start" ] && [ "$new_stop" -lt "$old_start" ]
}

@test "M5: rollback without a recorded handoff warns, leaves both controllers alone and still rolls back" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  [[ "$output" == *'no recorded controller handoff'* ]]
  run grep -q 'scale statefulset' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "M6/N5: dry run prints the handoff plan and makes no handoff change" {
  export STUB_NO_CONTEXT=1 DRY_RUN=1
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [[ "$output" == *'Old controller replicas: 1'* ]]
  [[ "$output" == *'Hostinger kubeconfig source: m4-air.local:'* ]]
  [[ "$output" == *'Handoff plan:'* ]]
  run grep -Eq 'scale statefulset|^scp |^refresh_registration |launchctl (bootstrap|bootout)' "$CALLS"
  [ "$status" -eq 1 ]
  [ ! -e "$HOME/.kube/hostinger.config" ]
}

@test "handoff scales and waits before copying and registration, then loads" {
  export STUB_NO_CONTEXT=1
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [ "$(cat "$HUB_CUTOVER_STATE_DIR/old-argocd-controller-replicas")" = 1 ]
  old_scale="$(grep -n 'ssh .*scale statefulset.*--replicas=0' "$CALLS" | head -1 | cut -d: -f1)"
  old_wait="$(grep -n 'ssh .*get pods' "$CALLS" | head -1 | cut -d: -f1)"
  copy="$(grep -n '^scp ' "$CALLS" | cut -d: -f1)"
  register="$(grep -n '^refresh_registration k3s-hostinger' "$CALLS" | cut -d: -f1)"
  load="$(grep -n '^launchctl bootstrap' "$CALLS" | head -1 | cut -d: -f1)"
  [ "$old_scale" -lt "$old_wait" ] && [ "$old_wait" -lt "$copy" ] && [ "$copy" -lt "$register" ] && [ "$register" -lt "$load" ]
  [ "$(stat -c %a "$HOME/.kube/hostinger.config" 2>/dev/null || stat -f %Lp "$HOME/.kube/hostinger.config")" = 600 ]
}

@test "verify mode: re-verifies a recorded cutover and unblocks forwards" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  [[ "$output" == *'no recorded cutover'* ]]
  [ ! -s "$CALLS" ]
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  printf '[{"verify":"verify-failed"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 1 ]
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  grep -q '"verify": "pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  run grep -q 'launchctl bootout\|launchctl bootstrap\|command=python3 -' "$CALLS"
  [ "$status" -eq 1 ]
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  grep -q '"verify": "forwards-pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "verify mode: a failing check records verify-failed and keeps forwards blocked" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  echo 0 > "$WORK_OLD_REPLICAS"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  export STUB_NO_REGISTRATION=1
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  [[ "$output" == *'verify attempt 1/3 failed'* ]]
  [[ "$output" == *'hub-cutover-rollback'* ]]
  grep -q '"verify": "verify-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  run grep -q 'bootout\|bootstrap\|scale statefulset' "$CALLS"
  [ "$status" -eq 1 ]
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 1 ]
}

@test "verify accepts a refusing old API only when captured cluster containers are all stopped" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  export STUB_OLD_API_REFUSES=1
  : > "$CALLS"
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  [[ "$output" == *'old cluster on m4-air.local is stopped; old controller cannot act'* ]]
  grep -q '"verify": "pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  grep -q "docker ps -a" "$CALLS"
  grep -q "docker ps --format" "$CALLS"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
}

@test "verify fails closed for reachable replicas, running cluster, missing containers, and Docker failure" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  export STUB_DOCKER_ALL='k3d-k3d-cluster-server-0' STUB_DOCKER_RUNNING=''
  echo 2 > "$WORK_OLD_REPLICAS"
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  grep -q '"verify": "verify-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"

  export STUB_OLD_API_REFUSES=1 STUB_DOCKER_RUNNING='k3d-k3d-cluster-server-0'
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  export STUB_DOCKER_RUNNING='' STUB_DOCKER_ALL=''
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  export STUB_DOCKER_ALL='k3d-k3d-cluster-server-0' STUB_DOCKER_FAIL=1
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]

  export STUB_DOCKER_FAIL=0 STUB_SSH_DENIED=1
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
}

@test "verify fallback makes no old-host start, stop, scale, or kubectl calls" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
  export STUB_OLD_API_REFUSES=1
  : > "$CALLS"
  run "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  run grep -E 'docker (start|stop)|k3d |kubectl .*scale' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "verify requires the labeled registration and healthy ESO application" {
  export STUB_NO_REGISTRATION=1
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  grep -q '"verify": "verify-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  export STUB_NO_REGISTRATION=0 STUB_BAD_ESO=1
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
}

@test "an old host that needs a password stops cutover and rollback before any change" {
  export STUB_SSH_DENIED=1
  : > "$CALLS"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [[ "$output" == *'cannot ssh to m4-air.local without a password'* ]]
  run grep -Eq 'scale statefulset|^scp |^refresh_registration |launchctl (bootstrap|bootout)' "$CALLS"
  [ "$status" -eq 1 ]
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *'cannot ssh to m4-air.local without a password'* ]]
  run grep -q 'scale statefulset' "$CALLS"
  [ "$status" -eq 1 ]
}

clean_deleted_stubs() {
  export STUB_OLD_CONTEXT_MISSING=1 STUB_DOCKER_ALL='' STUB_OLD_CONTEXTS=$'ubuntu-hostinger\nubuntu-k3s' STUB_OLD_K3D_JSON='[]'
}

prepare_deleted_verify() {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]] || false
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  printf '%s\n' com.k3d-manager.ssh-tunnel com.k3d-manager.ssh-tunnel-vault > "$LOADED_FILE"
}

last_verify() {
  jq -r '.[-1].verify' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "deleted old cluster passes only with explicit opt-in and allows forwards" {
  prepare_deleted_verify
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  [[ "$output" == *'is deleted (HUB_OLD_CLUSTER_DELETED=1'* ]] || false
  [ "$(last_verify)" = pass ]
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run env HUB_OLD_CLUSTER_DELETED=1 "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
}

@test "deleted old cluster fails without exact opt-in" {
  prepare_deleted_verify
  clean_deleted_stubs
  for value in unset '' 0 yes other; do
    if [[ "$value" == unset ]]; then
      run env -u HUB_OLD_CLUSTER_DELETED "$ROOT/bin/hub-cutover" --verify
    else
      run env "HUB_OLD_CLUSTER_DELETED=$value" "$ROOT/bin/hub-cutover" --verify
    fi
    [ "$status" -eq 1 ]
    [ "$(last_verify)" = verify-failed ]
    [[ "$output" != *'is deleted'* ]] || false
  done
}

@test "deleted proof checks exact context lines and accepts near matches" {
  prepare_deleted_verify
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_OLD_CONTEXTS=$'ubuntu-hostinger\nk3d-k3d-cluster\nubuntu-k3s' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_OLD_CONTEXTS=$'ubuntu-hostinger\nk3d-k3d-cluster-2' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
}

@test "deleted proof checks all k3d entries by exact name" {
  prepare_deleted_verify
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_OLD_K3D_JSON='[{"name":"other"},{"name":"k3d-cluster"}]' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_OLD_K3D_JSON='[{"name":"k3d-cluster-2"},{"name":"other"}]' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
}

@test "deleted proof fails closed for bad commands, schemas, and context names" {
  prepare_deleted_verify
  clean_deleted_stubs
  for envvar in STUB_OLD_CONTEXTS_FAIL=1 STUB_OLD_K3D_FAIL=1 STUB_DOCKER_FAIL=1; do
    clean_deleted_stubs
    run env HUB_OLD_CLUSTER_DELETED=1 "$envvar" "$ROOT/bin/hub-cutover" --verify
    [ "$status" -eq 1 ]
  done
  for value in 'not json' '{}' null '[null]' '["k3d-cluster"]' '[{}]' '[{"Name":"k3d-cluster"}]' '[{"name":null}]' '[{"name":"other"},{"name":123}]'; do
    clean_deleted_stubs
    run env HUB_OLD_CLUSTER_DELETED=1 "STUB_OLD_K3D_JSON=$value" "$ROOT/bin/hub-cutover" --verify
    [ "$status" -eq 1 ]
  done
  for value in hub-cluster k3d- "k3d-a'b" 'k3d-a b'; do
    clean_deleted_stubs
    run env HUB_OLD_CLUSTER_DELETED=1 "HUB_CUTOVER_CONTEXT=$value" "$ROOT/bin/hub-cutover" --verify
    [ "$status" -eq 1 ]
    [[ "$output" == *'HUB_CUTOVER_CONTEXT is not a k3d context name'* ]] || false
  done
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_SSH_DENIED=1 "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
}

@test "deleted opt-in does not override reachable or present old clusters" {
  prepare_deleted_verify
  clean_deleted_stubs
  echo 2 > "$WORK_OLD_REPLICAS"
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_OLD_CONTEXT_MISSING=0 STUB_OLD_API_REFUSES=0 STUB_DOCKER_ALL='' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_OLD_API_REFUSES=1 STUB_DOCKER_ALL='k3d-k3d-cluster-server-0' STUB_DOCKER_RUNNING='k3d-k3d-cluster-server-0' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 1 ]
  clean_deleted_stubs
  run env HUB_OLD_CLUSTER_DELETED=1 STUB_OLD_API_REFUSES=1 STUB_DOCKER_ALL='k3d-k3d-cluster-server-0' STUB_DOCKER_RUNNING='' "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  [[ "$output" == *'is stopped; old controller cannot act'* ]] || false
  [[ "$output" != *'is deleted'* ]] || false
}

@test "deleted proof uses read-only fixed old-host commands" {
  prepare_deleted_verify
  clean_deleted_stubs
  : > "$CALLS"
  run env HUB_OLD_CLUSTER_DELETED=1 "$ROOT/bin/hub-cutover" --verify
  [ "$status" -eq 0 ]
  grep -F 'PATH=/opt/homebrew/bin:$HOME/.local/bin:$PATH kubectl config get-contexts -o name' "$CALLS"
  grep -F 'PATH=/opt/homebrew/bin:$HOME/.local/bin:$PATH k3d cluster list -o json' "$CALLS"
  run grep -E 'kubectl config get-contexts.*k3d-k3d-cluster|k3d cluster list.*k3d-k3d-cluster' "$CALLS"
  [ "$status" -eq 1 ]
  run grep -E 'k3d cluster (create|start|delete|stop)|docker (start|rm|stop)|scale statefulset|config (set-context|use-context)' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "forwards: passing cutover installs both tunnels and preserves original backups" {
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  python3 - "$OLD_HOME" <<'PYCODE'
import os, plistlib, sys
for label, port in (("hub-pushgateway-port-forward", "19094"), ("hub-loki-port-forward", "19100")):
    path = os.path.join(sys.argv[1], "Library/LaunchAgents/com.k3d-manager." + label + ".plist")
    with open(path, 'rb') as f: current = plistlib.load(f)
    with open(path + '.pre-cutover', 'rb') as f: original = plistlib.load(f)
    assert original['ProgramArguments'] == ['kubectl']
    args = current['ProgramArguments']
    assert args[:14] == ['/usr/bin/ssh', '-F', '/dev/null', '-N', '-i', os.path.join(sys.argv[1], '.ssh/k3dm_hub_forward'), '-o', 'IdentitiesOnly=yes', '-o', 'IdentityAgent=none', '-o', 'BatchMode=yes', '-o', 'ExitOnForwardFailure=yes']
    assert args[14:] == ['-o', 'ServerAliveInterval=30', '-o', 'ServerAliveCountMax=3', '-L', '127.0.0.1:' + port + ':127.0.0.1:' + port, 'm5-air.local']
    assert args[5].startswith('/') and os.environ['STUB_FORWARD_PUBLIC_KEY'].split()[1] not in ' '.join(args)
    assert 'private-key-placeholder' not in open(path, 'rb').read().decode('latin1')
    assert current['KeepAlive'] and current['StandardOutPath'] == '/tmp/forward.log'
PYCODE
  grep -q '"verify": "forwards-pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "forwards: dedicated key is authorized once with forward-only restrictions" {
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  local authorized="$HOME/.ssh/authorized_keys"
  [ "$(grep -c 'k3dm-hub-forward' "$authorized")" -eq 1 ]
  grep -Fq 'command="/usr/bin/false",restrict,port-forwarding,permitopen="127.0.0.1:19094",permitopen="127.0.0.1:19100",permitopen="127.0.0.1:7443",permitlisten="127.0.0.1:1"' "$authorized"
  grep -Fq 'env -u SSH_AUTH_SOCK ssh -F /dev/null -i ~/.ssh/k3dm_hub_forward -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes' "$CALLS"
  run grep -Fq "$STUB_FORWARD_PUBLIC_KEY" "$CALLS"
  [ "$status" -eq 1 ]
  run grep -Fq "$STUB_FORWARD_PUBLIC_KEY" "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  [ "$status" -eq 1 ]
  run grep -Fq private-key-placeholder "$CALLS"
  [ "$status" -eq 1 ]
  [ "$(stat -c %a "$HOME/.ssh" 2>/dev/null || stat -f %Lp "$HOME/.ssh")" = 700 ]
  [ "$(stat -c %a "$authorized" 2>/dev/null || stat -f %Lp "$authorized")" = 600 ]
  local original_inode
  original_inode="$(stat -c %i "$authorized" 2>/dev/null || stat -f %i "$authorized")"
  cp "$authorized" "$WORK/authorized-before"
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  [ "$(grep -c 'k3dm-hub-forward' "$authorized")" -eq 1 ]
  [ "$(stat -c %i "$authorized" 2>/dev/null || stat -f %i "$authorized")" = "$original_inode" ]
  cmp "$WORK/authorized-before" "$authorized"
  [ "$(cat "$OLD_HOME/.ssh/k3dm_hub_forward")" = private-key-placeholder ]
}

@test "forwards: existing authorized keys retain their bytes and an unterminated last line is separated" {
  [[ "$HOME" == "$WORK/home" ]]
  mkdir -p "$HOME/.ssh"
  printf 'first existing line\nlast existing line' > "$HOME/.ssh/authorized_keys"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  python3 - "$HOME/.ssh/authorized_keys" <<'PYCODE'
import os, sys
contents = open(sys.argv[1], 'rb').read()
prefix = b'first existing line\nlast existing line\n'
assert contents.startswith(prefix)
assert contents[len(prefix):].endswith(os.environ['STUB_FORWARD_PUBLIC_KEY'].encode() + b'\n')
assert contents.count(b'k3dm-hub-forward') == 1
PYCODE
}

@test "forwards: failed atomic replacement preserves authorized keys and a retry succeeds" {
  [[ "$HOME" == "$WORK/home" ]]
  mkdir -p "$HOME/.ssh" "$WORK/injection"
  printf 'existing key without newline' > "$HOME/.ssh/authorized_keys"
  cp "$HOME/.ssh/authorized_keys" "$WORK/authorized-before"
  local original_inode
  original_inode="$(stat -c %i "$HOME/.ssh/authorized_keys" 2>/dev/null || stat -f %i "$HOME/.ssh/authorized_keys")"
  cat > "$WORK/injection/sitecustomize.py" <<'PYCODE'
import os
original_replace = os.replace
def fail_authorized_replace(source, destination, *args, **kwargs):
    if destination == os.path.join(os.environ['HOME'], '.ssh', 'authorized_keys'):
        with open(source, 'wb') as target:
            target.write(b'partial temporary write')
        raise OSError('injected replacement failure')
    return original_replace(source, destination, *args, **kwargs)
os.replace = fail_authorized_replace
PYCODE
  run env PYTHONPATH="$WORK/injection${PYTHONPATH:+:$PYTHONPATH}" "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [[ "$output" == *'injected replacement failure'* ]]
  [ "$(stat -c %i "$HOME/.ssh/authorized_keys" 2>/dev/null || stat -f %i "$HOME/.ssh/authorized_keys")" = "$original_inode" ]
  cmp "$WORK/authorized-before" "$HOME/.ssh/authorized_keys"
  [ "$(find "$HOME/.ssh" -name '.authorized_keys.*' | wc -l | tr -d ' ')" -eq 0 ]
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  grep -Fq "$STUB_FORWARD_PUBLIC_KEY" "$HOME/.ssh/authorized_keys"
}

@test "forwards: each manifest port is authorized, including a third forward" {
  printf 'extra-forward|19101|fixture\n' >> "$ROOT/scripts/etc/machine/hub-push-forwards.list"
  python3 - "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.extra-forward.plist" <<'PYCODE'
import plistlib, sys
with open(sys.argv[1], 'wb') as target:
    plistlib.dump({'ProgramArguments': ['kubectl']}, target)
PYCODE
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  grep -Fq 'permitopen="127.0.0.1:19094",permitopen="127.0.0.1:19100",permitopen="127.0.0.1:7443",permitopen="127.0.0.1:19101"' "$HOME/.ssh/authorized_keys"
}

@test "forwards: an empty manifest is refused before authorization" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  printf '# no forwards\n' > "$ROOT/scripts/etc/machine/hub-push-forwards.list"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [[ "$output" == *'empty hub forwards manifest'* ]]
  [ ! -e "$HOME/.ssh/authorized_keys" ]
}

@test "forwards: failed plist install reports how to retry" {
  printf 'invalid plist bytes' > "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [[ "$output" == *'rerun make hub-cutover-forwards'* ]]
  grep -q '"verify": "forwards-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "forwards: invalid tunnel public key fails before authorization" {
  export STUB_INVALID_FORWARD_KEY=1
  # Fixture proves both destinations are isolated before running the program.
  [[ "$HOME" == "$WORK/home" && "$OLD_HOME" == "$WORK/old-home" ]]
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [[ "$output" == *'invalid public key'* ]]
  [ ! -e "$HOME/.ssh/authorized_keys" ]
}

@test "forwards: failed batch login skips changes after a passing cutover" {
  export STUB_FORWARD_SSH_DENIED=255
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 1 ]
  [[ "$output" == *'tunnel key ~/.ssh/k3dm_hub_forward on m4-air.local cannot authenticate to m5-air.local without an agent'* ]]
  grep -q '"verify": "forwards-skipped"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  [ ! -e "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist.pre-cutover" ]
  run grep -q 'command=python3 -' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "forwards: failed readiness reports failure without rollback" {
  export STUB_FORWARD_BODY=bad
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 1 ]
  [[ "$output" == *'cutover itself passed'* ]]
  grep -q '"verify": "forwards-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  run grep -q '"verify": "rollback-pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  [ "$status" -eq 1 ]
}

@test "forwards: a tunnel that needs a moment to connect passes after retrying" {
  export STUB_FORWARD_FAIL_FIRST=3
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  grep -q '"verify": "forwards-pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  [ "$(cat "$CALLS.forward-probes")" -gt 3 ]
}

@test "forwards: waits for a lingering job to unload before bootstrapping it" {
  export STUB_REMOTE_LINGER=2
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  grep -q '"verify": "forwards-pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  [ "$(grep -c '^remote-launchctl print' "$CALLS")" -ge 3 ]
}

@test "forwards: a forward that is not loaded is still installed" {
  export STUB_REMOTE_NOT_LOADED=1
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  grep -q '"verify": "forwards-pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  [ "$(grep -c '^remote-launchctl bootstrap' "$CALLS")" -ge 2 ]
}

@test "forwards: standalone gate, confirmation, retry and backup preservation" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 1 ]
  [ ! -s "$CALLS" ]
  printf '[{"verify":"verify-failed"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 1 ]
  [ ! -s "$CALLS" ]
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf 'wrong\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 1 ]
  run grep -q 'command=python3 -' "$CALLS"
  [ "$status" -eq 1 ]
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  export STUB_FORWARD_BODY=bad
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 1 ]
  export STUB_FORWARD_BODY=OK
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  run grep -Eq 'scale statefulset|^launchctl bootout|^refresh_registration' "$CALLS"
  [ "$status" -eq 1 ]
  python3 - "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist.pre-cutover" <<'PYCODE'
import plistlib, sys
with open(sys.argv[1], 'rb') as f: assert plistlib.load(f)['ProgramArguments'] == ['kubectl']
PYCODE
}

@test "forwards: rollback restores backups before singleton reload" {
  printf 'webhook\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  : > "$CALLS"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  [ ! -e "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist.pre-cutover" ]
  python3 - "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist" <<'PYCODE'
import plistlib, sys
with open(sys.argv[1], 'rb') as f: assert plistlib.load(f)['ProgramArguments'] == ['kubectl']
PYCODE
  [ "$(grep -n 'command=python3 -.*restore' "$CALLS" | tail -1 | cut -d: -f1)" -lt "$(grep -n '^ssh .*command=launchctl bootstrap' "$CALLS" | head -1 | cut -d: -f1)" ]
}

@test "old host: report host is recorded and reused by recovery modes" {
  python3 - "$HUB_NEW_STATE_DIR/hub-new-report.json" <<'PY'
import json, sys
p = sys.argv[1]
r = json.load(open(p)); r['old_host'] = 'old.example'
open(p, 'w').write(json.dumps(r))
PY
  unset HUB_OLD_HOST
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]; [ "$(cat "$HUB_CUTOVER_STATE_DIR/old-host")" = old.example ]
  for mode in --verify --forwards --rollback; do
    : > "$CALLS"
    run "$ROOT/bin/hub-cutover" "$mode"
    [[ "$output" != *'set HUB_OLD_HOST'* ]]
    grep -q '^ssh host=old.example ' "$CALLS"
    if grep -q '^ssh host=m4-air.local ' "$CALLS"; then false; fi
  done
}
@test "old host: absent host refuses before external commands" {
  unset HUB_OLD_HOST
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 2 ]; [[ "$output" == *'set HUB_OLD_HOST'* ]]; [ ! -s "$CALLS" ]
  for mode in --verify --forwards --rollback; do
    run "$ROOT/bin/hub-cutover" "$mode"
    [ "$status" -eq 2 ]; [ ! -s "$CALLS" ]
  done
}
@test "old host: conflicting report refuses before external commands" {
  python3 - "$HUB_NEW_STATE_DIR/hub-new-report.json" <<'PY'
import json, sys
p = sys.argv[1]
r = json.load(open(p)); r['old_host'] = 'different.example'
open(p, 'w').write(json.dumps(r))
PY
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 2 ]; [[ "$output" == *differs* ]]; [ ! -s "$CALLS" ]
}

@test "recovery modes use last cutover report host when old-host is absent" {
  unset HUB_OLD_HOST
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf '[{"old_host":"stale.example","verify":"pass"},{"old_host":"recorded.example","verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  for mode in --verify --forwards --rollback; do
    printf '[{"old_host":"stale.example","verify":"pass"},{"old_host":"recorded.example","verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
    : > "$CALLS"
    run "$ROOT/bin/hub-cutover" "$mode"
    grep -q '^ssh host=recorded.example ' "$CALLS"
    if grep -q '^ssh host=stale.example ' "$CALLS"; then false; fi
  done
  [ ! -e "$HUB_CUTOVER_STATE_DIR/old-host" ]
}

@test "recovery modes reject invalid report host before ssh" {
  unset HUB_OLD_HOST
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf '[{"old_host":"bad host;touch /tmp/pwned","verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  for mode in --verify --forwards --rollback; do
    : > "$CALLS"
    run "$ROOT/bin/hub-cutover" "$mode"
    [ "$status" -eq 2 ]; [[ "$output" == *'set HUB_OLD_HOST'* ]]; [ ! -s "$CALLS" ]
  done
}

@test "recovery modes with no old host source refuse before ssh" {
  unset HUB_OLD_HOST
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  for mode in --verify --forwards --rollback; do
    : > "$CALLS"
    run "$ROOT/bin/hub-cutover" "$mode"
    [ "$status" -eq 2 ]; [[ "$output" == *'set HUB_OLD_HOST'* ]]; [ ! -s "$CALLS" ]
  done
}

@test "recovery host precedence is environment then old-host then report" {
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf '[{"old_host":"report.example","verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf 'file.example\n' > "$HUB_CUTOVER_STATE_DIR/old-host"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  run "$ROOT/bin/hub-cutover" --rollback
  grep -q '^ssh host=m4-air.local ' "$CALLS"
  [ "$(cat "$HUB_CUTOVER_STATE_DIR/old-host")" = file.example ]
  rm -f "$HUB_CUTOVER_STATE_DIR/old-host"
  : > "$CALLS"
  unset HUB_OLD_HOST
  run "$ROOT/bin/hub-cutover" --rollback
  grep -q '^ssh host=report.example ' "$CALLS"
}

@test "recovery modes refuse a report that is valid JSON but not a list" {
  unset HUB_OLD_HOST
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf '{}\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  : > "$HUB_CUTOVER_STATE_DIR/stopped-on-old"
  for mode in --verify --forwards --rollback; do
    : > "$CALLS"
    run "$ROOT/bin/hub-cutover" "$mode"
    [ "$status" -eq 2 ]; [[ "$output" == *'set HUB_OLD_HOST'* ]]; [ ! -s "$CALLS" ]
  done
}

@test "forwards M1: creates the webhook forward and marker with the requested plist" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  local label='com.k3d-manager.hub-webhook-port-forward'
  local plist="$OLD_HOME/Library/LaunchAgents/$label.plist"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  [ -f "$plist" ]
  [ -f "$plist.created-by-cutover" ]
  [ ! -e "$plist.pre-cutover" ]
  [ "$(stat -c %a "$plist" 2>/dev/null || stat -f %Lp "$plist")" = 644 ]
  python3 - "$plist" "$label" <<'PYCODE'
import os, plistlib, sys
path, label = sys.argv[1:]
with open(path, 'rb') as source: data = plistlib.load(source)
assert data['Label'] == label
assert data['KeepAlive'] is True and data['RunAtLoad'] is True
for key in ('StandardOutPath', 'StandardErrorPath'):
    assert os.path.isabs(data[key]) and data[key].endswith('Library/Logs/' + label + '.log')
assert data['ProgramArguments'][-3:] == ['-L', '127.0.0.1:19443:127.0.0.1:7443', 'm5-air.local']
PYCODE
  grep -q '"verify": "forwards-pass"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "forwards N3: rerunning a created forward does not create a backup" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  local plist="$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-webhook-port-forward.plist"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  [ -f "$plist.created-by-cutover" ]
  [ ! -e "$plist.pre-cutover" ]
}

@test "forwards N3: orphaned backup prevents creating a missing forward" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  local plist="$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist"
  rm "$plist"
  printf 'original backup\n' > "$plist.pre-cutover"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [ -f "$plist.pre-cutover" ]
  [ ! -e "$plist.created-by-cutover" ]
  grep -q '"verify": "forwards-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
}

@test "forwards M3/N3: rollback renames a created forward and restores originals" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  local webhook="$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-webhook-port-forward.plist"
  local loki="$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist"
  local push="$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-pushgateway-port-forward.plist"
  printf 'webhook\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  export STUB_REMOTE_NOT_LOADED=1
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  [ ! -e "$webhook" ]
  [ -f "$webhook.disabled-by-rollback" ]
  [ ! -e "$webhook.created-by-cutover" ]
  python3 - "$loki" "$push" <<'PYCODE'
import plistlib, sys
for path in sys.argv[1:]:
    with open(path, 'rb') as source: assert plistlib.load(source)['ProgramArguments'] == ['kubectl']
PYCODE
  [ ! -e "$loki.pre-cutover" ]
  [ ! -e "$push.pre-cutover" ]
}

@test "forwards N3: rollback restores a backup before clearing a creation marker" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  local webhook="$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-webhook-port-forward.plist"
  printf 'webhook\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  cp "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist.pre-cutover" "$webhook.pre-cutover"
  : > "$webhook.created-by-cutover"
  printf 'rollback\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --rollback
  [ "$status" -eq 0 ]
  [ ! -e "$webhook.created-by-cutover" ]
  python3 - "$webhook" <<'PYCODE'
import plistlib, sys
with open(sys.argv[1], 'rb') as source: assert plistlib.load(source)['ProgramArguments'] == ['kubectl']
PYCODE
}

@test "forwards M2/N2: rewrites only a stale key line and leaves canonical bytes untouched" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  mkdir -p "$HOME/.ssh"
  local body="$(awk '{print $2}' "$WORK/captured-forward-key.pub")"
  printf 'unrelated key\ncommand="/usr/bin/false",restrict,port-forwarding,permitopen="127.0.0.1:19094",permitopen="127.0.0.1:19100",permitlisten="127.0.0.1:1" ssh-ed25519 %s k3dm-hub-forward\nunterminated final line' "$body" > "$HOME/.ssh/authorized_keys"
  cp "$HOME/.ssh/authorized_keys" "$WORK/authorized-seed"
  mkdir -p "$HUB_CUTOVER_STATE_DIR"
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  python3 - "$HOME/.ssh/authorized_keys" "$WORK/authorized-seed" "$body" <<'PYCODE'
import sys
path, seed, body = sys.argv[1:]
actual = open(path, 'rb').read(); original = open(seed, 'rb').read()
old = ('command="/usr/bin/false",restrict,port-forwarding,permitopen="127.0.0.1:19094",permitopen="127.0.0.1:19100",permitlisten="127.0.0.1:1" ssh-ed25519 ' + body + ' k3dm-hub-forward').encode()
new = ('command="/usr/bin/false",restrict,port-forwarding,permitopen="127.0.0.1:19094",permitopen="127.0.0.1:19100",permitopen="127.0.0.1:7443",permitlisten="127.0.0.1:1" ssh-ed25519 ' + body + ' k3dm-hub-forward').encode()
assert actual == original.replace(old, new)
assert actual.endswith(b'unterminated final line')
PYCODE
  [ "$(stat -c %a "$HOME/.ssh/authorized_keys" 2>/dev/null || stat -f %Lp "$HOME/.ssh/authorized_keys")" = 600 ]
  local inode
  inode="$(stat -c %i "$HOME/.ssh/authorized_keys" 2>/dev/null || stat -f %i "$HOME/.ssh/authorized_keys")"
  cp "$HOME/.ssh/authorized_keys" "$WORK/authorized-canonical"
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  [ "$(stat -c %i "$HOME/.ssh/authorized_keys" 2>/dev/null || stat -f %i "$HOME/.ssh/authorized_keys")" = "$inode" ]
  cmp "$WORK/authorized-canonical" "$HOME/.ssh/authorized_keys"
}

@test "forwards N2: ignores commented key lines and rejects duplicate active lines" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  mkdir -p "$HOME/.ssh"
  local body="$(awk '{print $2}' "$WORK/captured-forward-key.pub")"
  local active="command=\"/usr/bin/false\",restrict,port-forwarding,permitopen=\"127.0.0.1:19094\" ssh-ed25519 $body k3dm-hub-forward"
  printf '# %s\n' "$active" > "$HOME/.ssh/authorized_keys"
  cp "$HOME/.ssh/authorized_keys" "$WORK/commented-before"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  cmp "$WORK/commented-before" <(head -n 1 "$HOME/.ssh/authorized_keys")
  [ "$(grep -c 'k3dm-hub-forward' "$HOME/.ssh/authorized_keys")" -eq 2 ]
  printf '%s\n%s\n' "$active" "$active" > "$WORK/duplicates"
  cp "$WORK/duplicates" "$HOME/.ssh/authorized_keys"
  cp "$HOME/.ssh/authorized_keys" "$WORK/duplicates-before"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  [[ "$output" == *'duplicate forward key in authorized_keys'* ]]
  cmp "$WORK/duplicates-before" "$HOME/.ssh/authorized_keys"
}

@test "forwards N2: preserves CRLF on a rewritten key line" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  mkdir -p "$HOME/.ssh"
  local body="$(awk '{print $2}' "$WORK/captured-forward-key.pub")"
  printf 'command="/usr/bin/false",restrict,port-forwarding,permitopen="127.0.0.1:19094" ssh-ed25519 %s k3dm-hub-forward\r\n' "$body" > "$HOME/.ssh/authorized_keys"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  python3 - "$HOME/.ssh/authorized_keys" <<'PYCODE'
import sys
data = open(sys.argv[1], 'rb').read()
assert b'127.0.0.1:7443' in data and data.endswith(b'\r\n')
assert data.count(b'\n') == data.count(b'\r\n')
PYCODE
}

@test "forwards N4: requires the exact tokenless webhook probe response" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  python3 - "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-webhook-port-forward.plist" <<'PYCODE'
import plistlib, sys
with open(sys.argv[1], 'wb') as target: plistlib.dump({'ProgramArguments': ['kubectl']}, target)
PYCODE
  export STUB_WEBHOOK_FORWARD_CODE=000
  run "$ROOT/bin/hub-cutover"
  [ "$status" -ne 0 ]
  grep -q '"verify": "forwards-failed"' "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  export STUB_WEBHOOK_FORWARD_CODE=200
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -ne 0 ]
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  export STUB_WEBHOOK_FORWARD_BODY='{"ok":true}' STUB_WEBHOOK_FORWARD_CODE=401
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -ne 0 ]
  unset STUB_WEBHOOK_FORWARD_BODY STUB_WEBHOOK_FORWARD_CODE
  printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
  printf 'forwards\n' > "$HUB_CUTOVER_TTY"
  run "$ROOT/bin/hub-cutover" --forwards
  [ "$status" -eq 0 ]
  grep -E 'curl .*19443' "$CALLS"
  if grep -Ei 'curl .*Authorization|curl .*Bearer|curl .*security' "$CALLS"; then false; fi
}

@test "forwards N5: rejects malformed rows before key or plist changes" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  for row in 'five|7443|x|19443|extra' 'bad label|7443|x|19443'; do
    cp "$REPO/scripts/etc/machine/hub-push-forwards.list" "$ROOT/scripts/etc/machine/hub-push-forwards.list"
    printf '%s\n' "$row" >> "$ROOT/scripts/etc/machine/hub-push-forwards.list"
    : > "$CALLS"
    mkdir -p "$HUB_CUTOVER_STATE_DIR"
    printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
    printf 'forwards\n' > "$HUB_CUTOVER_TTY"
    run "$ROOT/bin/hub-cutover" --forwards
    [ "$status" -ne 0 ]
    [[ "$output" == *'invalid forward manifest'* ]]
    [ ! -e "$HOME/.ssh/authorized_keys" ]
    if grep -q 'k3dm_hub_forward' "$CALLS"; then false; fi
  done
}

@test "forwards N5: rollback rejects invalid local ports before controller or plist changes" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  printf 'webhook\n' > "$OLD_LOADED_FILE"
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  local backup="$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-pushgateway-port-forward.plist.pre-cutover"
  [ -f "$backup" ]
  for local_port in x '１２３'; do
    cp "$REPO/scripts/etc/machine/hub-push-forwards.list" "$ROOT/scripts/etc/machine/hub-push-forwards.list"
    sed 's/hub-loki-port-forward|19100|Loki/hub-loki-port-forward|19100|Loki|'"$local_port"'/' "$ROOT/scripts/etc/machine/hub-push-forwards.list" > "$WORK/forwards-mutated"
    cp "$WORK/forwards-mutated" "$ROOT/scripts/etc/machine/hub-push-forwards.list"
    cp "$CALLS" "$WORK/calls-before-rollback"
    printf 'rollback\n' > "$HUB_CUTOVER_TTY"
    run "$ROOT/bin/hub-cutover" --rollback
    [ "$status" -ne 0 ]
    [[ "$output" == *'invalid forward manifest'* ]]
    [ -f "$backup" ]
    tail -n +"$(( $(wc -l < "$WORK/calls-before-rollback") + 1 ))" "$CALLS" > "$WORK/rollback-calls"
    if grep -Eq 'scale statefulset|launchctl bootout' "$WORK/rollback-calls"; then false; fi
  done
}

@test "forwards N5: rejects out-of-range ports" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  for port in 0 65536; do
    cp "$REPO/scripts/etc/machine/hub-push-forwards.list" "$ROOT/scripts/etc/machine/hub-push-forwards.list"
    printf 'bad-port|%s|x\n' "$port" >> "$ROOT/scripts/etc/machine/hub-push-forwards.list"
    mkdir -p "$HUB_CUTOVER_STATE_DIR"
    printf '[{"verify":"pass"}]\n' > "$HUB_CUTOVER_STATE_DIR/hub-cutover-report.json"
    printf 'forwards\n' > "$HUB_CUTOVER_TTY"
    run "$ROOT/bin/hub-cutover" --forwards
    [ "$status" -ne 0 ]
    [[ "$output" == *'invalid forward manifest'* ]]
    [ ! -e "$HOME/.ssh/authorized_keys" ]
  done
}

@test "forwards N6/M4: a row without local_port keeps the remote port as local port" {
  [[ "$HOME" == "$WORK/home" && "$ROOT" == "$WORK/repo" ]]
  run "$ROOT/bin/hub-cutover"
  [ "$status" -eq 0 ]
  python3 - "$OLD_HOME/Library/LaunchAgents/com.k3d-manager.hub-loki-port-forward.plist" <<'PYCODE'
import plistlib, sys
with open(sys.argv[1], 'rb') as source: args = plistlib.load(source)['ProgramArguments']
assert args[-3:] == ['-L', '127.0.0.1:19100:127.0.0.1:19100', 'm5-air.local']
PYCODE
}
