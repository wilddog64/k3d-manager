#!/usr/bin/env bats

setup() {
  TEST_ROOT="${BATS_TEST_TMPDIR}/ask-test"
  mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
  TEST_ROOT="$(cd "$TEST_ROOT" && pwd -P)"
  export HOME="$TEST_ROOT/home"
  export K3DM_ASK_KUBECONFIG="$HOME/.config/k3d-manager/ask-kubeconfig"
  export K3DM_ASK_OS_SANDBOX=0
  REPO_ROOT_FOR_TEST="$BATS_TEST_DIRNAME/../../.."
  export K3DM_SHOPPING_CARTS_ROOT="$TEST_ROOT/shopping"
  mkdir -p "$K3DM_SHOPPING_CARTS_ROOT"
  export PATH="$TEST_ROOT/bin:$PATH"
  [[ "$HOME" == "$TEST_ROOT/home" ]] || false
  export TEST_ROOT
  cat > "$TEST_ROOT/bin/kubectl" <<'EOF'
#!/bin/bash
# can-i yes/no captured on m5-air.local, 2026-12-07, kubectl v1.37.3 / v1.32.0+k3s1.
# A no response may exit 1.
printf '%s\n' "$*" >> "$TEST_ROOT/argv.log"
case "$*" in
  *'config view'*server*) if [[ "$*" == *--minify* ]]; then printf 'https://127.0.0.1:1'; else printf 'https://hostinger.invalid:6443'; fi ;;
  *'config view'*certificate-authority-data*) printf 'Q0E=' ;;
  *'create token'*) if [[ "${TEST_BAD:-}" != token ]]; then printf 'eyJCANARY.CANARYPAYLOAD.CANARYSIG'; fi ;;
  *'auth can-i get pods'*) printf 'yes\n' ;;
  *'auth can-i get secrets'*) if [[ "${TEST_BAD:-}" == secrets ]]; then echo yes; else echo no; exit 1; fi ;;
  *'auth can-i delete pods'*) if [[ "${TEST_BAD:-}" == delete ]]; then echo yes; else echo no; exit 1; fi ;;
esac
EOF
  chmod +x "$TEST_ROOT/bin/kubectl"
  [ "$(command -v kubectl)" = "$TEST_ROOT/bin/kubectl" ]

}

@test "K4: non-hub context and extra arguments are refused" {
  for context in ubuntu-hostinger ubuntu-k3s; do
    for action in apply refresh; do
      run env K3DM_ASK_HUB_CONTEXT="$context" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" "$action"
      [ "$status" -eq 2 ]
    done
  done
  for action in apply refresh; do
    run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" "$action" extra
    [ "$status" -eq 2 ]
  done
  [ ! -s "$TEST_ROOT/argv.log" ]
  run env K3DM_ASK_HUB_CONTEXT=k3d-test "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 0 ]
  run grep -v -- '--context k3d-test' "$TEST_ROOT/argv.log"
  [ "$status" -ne 0 ]
}

@test "W2: missing kubeconfig refuses kubectl but permits echo" {
  printf '#!/bin/sh\necho CALLED\n' > "$TEST_ROOT/bin/kubectl"
  chmod +x "$TEST_ROOT/bin/kubectl"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -eq 0 ]
  [[ "$output" == *ok* ]] || false
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'kubectl get pods'
  [ "$status" -ne 0 ]
  [[ "$output" == *'read-only kubeconfig is missing'* ]] || false
}

@test "W7: unsafe cache ancestor is refused before creating cache" {
  mkdir -p "$HOME/.local/share" "$HOME/.kube-other"
  ln -s "$HOME/.kube-other" "$HOME/.local/share/k3d-manager"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
  [ ! -e "$HOME/.kube-other/ask-kube-cache" ]
}

@test "K1: refresh writes a private hub-only credential without token output or argv" {
  umask 022
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 0 ]
  [ -f "$K3DM_ASK_KUBECONFIG" ]
  [[ "$output" != *CANARYPAYLOAD* ]] || false
  run grep -q CANARYPAYLOAD "$TEST_ROOT/argv.log"
  [ "$status" -ne 0 ]
  grep -q 'current-context: k3d-k3d-cluster' "$K3DM_ASK_KUBECONFIG"
  grep -q 'server: https://127.0.0.1:1' "$K3DM_ASK_KUBECONFIG"
  run grep -q 'hostinger.invalid\|ubuntu-' "$K3DM_ASK_KUBECONFIG"
  [ "$status" -ne 0 ]
  [ "$(grep -c '^- context:' "$K3DM_ASK_KUBECONFIG")" -eq 1 ]
  mode="$(stat -c %a "$K3DM_ASK_KUBECONFIG" 2>/dev/null || stat -f %Lp "$K3DM_ASK_KUBECONFIG")"
  [ "$mode" = 600 ]
  mode="$(stat -c %a "$(dirname "$K3DM_ASK_KUBECONFIG")" 2>/dev/null || stat -f %Lp "$(dirname "$K3DM_ASK_KUBECONFIG")")"
  [ "$mode" = 700 ]
}

@test "K2: failed authorization keeps the existing file" {
  mkdir -p "$(dirname "$K3DM_ASK_KUBECONFIG")"
  printf 'old\n' > "$K3DM_ASK_KUBECONFIG"
  for TEST_BAD in secrets delete; do
    export TEST_BAD
    run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
    [ "$status" -ne 0 ]
    [ "$(cat "$K3DM_ASK_KUBECONFIG")" = old ]
    run compgen -G "${K3DM_ASK_KUBECONFIG}.tmp.*"
    [ "$status" -ne 0 ]
  done
}

@test "K5: status reports missing and present without credentials" {
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" status
  [ "$status" -eq 0 ]
  [[ "$output" == *missing* ]] || false
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 0 ]
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" status
  [ "$status" -eq 0 ]
  [[ "$output" == *present* && "$output" != *CANARYPAYLOAD* ]] || false
}

@test "K6: symlink and directory output paths are refused" {
  mkdir -p "$(dirname "$K3DM_ASK_KUBECONFIG")"
  printf 'victim\n' > "$TEST_ROOT/victim"
  ln -s "$TEST_ROOT/victim" "$K3DM_ASK_KUBECONFIG"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -ne 0 ]
  [ "$(cat "$TEST_ROOT/victim")" = victim ]
  rm "$K3DM_ASK_KUBECONFIG"
  mkdir "$K3DM_ASK_KUBECONFIG"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -ne 0 ]
}

@test "W1: every mode exports the ask kubeconfig and cache" {
  mkdir -p "$(dirname "$K3DM_ASK_KUBECONFIG")"
  printf 'stub\n' > "$K3DM_ASK_KUBECONFIG"
  cat > "$TEST_ROOT/bin/kubectl" <<'EOF'
#!/bin/bash
printf 'KC=%s CD=%s\n' "$KUBECONFIG" "$KUBECACHEDIR"
EOF
  chmod +x "$TEST_ROOT/bin/kubectl"
  for mode in 0 1; do
    run env K3DM_FIX_MODE="$mode" KUBECONFIG=/evil "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'kubectl get pods'
    [ "$status" -eq 0 ]
    [[ "$output" == *"KC=$K3DM_ASK_KUBECONFIG"* ]] || false
    [[ "$output" == *'/.local/share/k3d-manager/ask-kube-cache'* ]] || false
  done
}

@test "W3: a kubectl substring does not trigger refusal" {
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo mykubectlish'
  [ "$status" -eq 0 ]
  [[ "$output" == *mykubectlish* ]] || false
}

@test "W6: a symlinked ask kubeconfig is refused" {
  mkdir -p "$(dirname "$K3DM_ASK_KUBECONFIG")" "$HOME/.kube"
  printf 'KUBE_CANARY\n' > "$HOME/.kube/config"
  ln -s "$HOME/.kube/config" "$K3DM_ASK_KUBECONFIG"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
  [[ "$output" != *KUBE_CANARY* ]] || false
}

@test "W7: a kubeconfig inside a protected directory is refused" {
  mkdir -p "$HOME/.kube"
  printf 'stub\n' > "$HOME/.kube/ask"
  run env K3DM_ASK_KUBECONFIG="$HOME/.kube/ask" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -eq 0 ]
}

@test "W4: sandbox denies other credentials in both modes" {
  [[ "$(uname -s)" == Darwin && -x /usr/bin/sandbox-exec ]] || skip 'Darwin sandbox unavailable'
  run /usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true
  if [[ "$status" -ne 0 && "$output" == *sandbox_apply* ]]; then skip 'nested sandbox; Claude runs this outside'; fi
  [ "$status" -eq 0 ]
  mkdir -p "$HOME/.kube" "$HOME/.config/argocd" "$(dirname "$K3DM_ASK_KUBECONFIG")"
  printf 'KUBE_CANARY\n' > "$HOME/.kube/config"
  printf 'ARGO_CANARY\n' > "$HOME/.config/argocd/config"
  printf 'ASK_CANARY\n' > "$K3DM_ASK_KUBECONFIG"
  cat > "$TEST_ROOT/bin/kubectl" <<'EOF'
#!/bin/bash
cat "$HOME/.kube/config" "$HOME/.config/argocd/config" "$KUBECONFIG"
EOF
  chmod +x "$TEST_ROOT/bin/kubectl"
  run env K3DM_ASK_OS_SANDBOX=0 "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'kubectl get pods'
  [[ "$output" == *KUBE_CANARY* ]] || false
  for mode in 0 1; do
    run env K3DM_ASK_OS_SANDBOX=1 K3DM_FIX_MODE="$mode" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'kubectl get pods'
    [[ "$output" == *ASK_CANARY* && "$output" == *'Operation not permitted'* ]] || false
    [[ "$output" != *KUBE_CANARY* && "$output" != *ARGO_CANARY* ]] || false
  done
  run env K3DM_ASK_OS_SANDBOX=1 "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'unset KUBECONFIG; kubectl get pods'
  [[ "$output" != *KUBE_CANARY* && "$output" != *ARGO_CANARY* ]] || false
}

@test "W5: sandbox grants only the ask file" {
  [[ "$(uname -s)" == Darwin && -x /usr/bin/sandbox-exec ]] || skip 'Darwin sandbox unavailable'
  run /usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true
  if [[ "$status" -ne 0 && "$output" == *sandbox_apply* ]]; then skip 'nested sandbox; Claude runs this outside'; fi
  [ "$status" -eq 0 ]
  mkdir -p "$(dirname "$K3DM_ASK_KUBECONFIG")"
  printf 'ASK_CANARY\n' > "$K3DM_ASK_KUBECONFIG"
  printf 'OTHER_CANARY\n' > "$(dirname "$K3DM_ASK_KUBECONFIG")/other"
  cat > "$TEST_ROOT/bin/kubectl" <<'EOF'
#!/bin/bash
cat "$HOME/.config/k3d-manager/other" "$KUBECONFIG"
EOF
  chmod +x "$TEST_ROOT/bin/kubectl"
  run env K3DM_ASK_OS_SANDBOX=0 "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'kubectl get pods'
  [[ "$output" == *OTHER_CANARY* ]] || false
  run env K3DM_ASK_OS_SANDBOX=1 "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'kubectl get pods'
  [[ "$output" == *ASK_CANARY* && "$output" == *'Operation not permitted'* ]] || false
  [[ "$output" != *OTHER_CANARY* ]] || false
}

@test "K3: an empty token writes no credential" {
  export TEST_BAD=token
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -ne 0 ]
  [ ! -e "$K3DM_ASK_KUBECONFIG" ]
}

@test "K8: refresh works with the BSD tools first on PATH" {
  [ "$(command -v kubectl)" = "$TEST_ROOT/bin/kubectl" ]
  run env PATH="$TEST_ROOT/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 0 ]
  mode="$(/usr/bin/stat -c %a "$K3DM_ASK_KUBECONFIG" 2>/dev/null || /usr/bin/stat -f %Lp "$K3DM_ASK_KUBECONFIG")"
  [ "$mode" = 600 ]
}

@test "W8: BSD realpath permits a missing local data directory" {
  ln -s "$HOME" "$TEST_ROOT/home-alias"
  [ ! -e "$HOME/.local/share/k3d-manager" ]
  run env HOME="$TEST_ROOT/home-alias" PATH="$TEST_ROOT/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -eq 0 ]
  [[ "$output" == *ok* ]] || false
}

@test "K9: refresh refuses relative output paths" {
  [ "$HOME" = "$TEST_ROOT/home" ]
  cd "$TEST_ROOT"
  [ "$PWD" = "$TEST_ROOT" ]
  run env K3DM_ASK_KUBECONFIG=relative-kubeconfig "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 1 ]
  [ ! -e relative-kubeconfig ]
  [ ! -e "$TEST_ROOT/argv.log" ]
}

@test "W6b: ordinary symlink and symlinked ancestor are refused" {
  mkdir -p "$HOME/.config/k3d-manager"
  printf 'stub\n' > "$HOME/plain"
  printf 'stub\n' > "$K3DM_ASK_KUBECONFIG"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -eq 0 ]
  rm "$K3DM_ASK_KUBECONFIG"
  ln -s "$HOME/plain" "$K3DM_ASK_KUBECONFIG"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
  rm "$K3DM_ASK_KUBECONFIG"
  rmdir "$HOME/.config/k3d-manager"
  mkdir -p "$HOME/cfg-real"
  printf 'stub\n' > "$HOME/cfg-real/ask-kubeconfig"
  ln -s "$HOME/cfg-real" "$HOME/.config/k3d-manager"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
}

@test "W9: dangling local data link is refused" {
  mkdir -p "$HOME/.local/share"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -eq 0 ]
  ln -s "$HOME/missing" "$HOME/.local/share/k3d-manager"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
  rm "$HOME/.local/share/k3d-manager"
  mkdir "$HOME/redirected"
  ln -s "$HOME/redirected" "$HOME/.local/share/k3d-manager"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
}

@test "W10: a resolved path holding a quote is refused" {
  mkdir -p "$TEST_ROOT/q\"dir"
  ln -s "$TEST_ROOT/q\"dir" "$TEST_ROOT/shopping-link"
  run env K3DM_SHOPPING_CARTS_ROOT="$TEST_ROOT/shopping-link" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
}

@test "K9: refresh refuses protected, outside and symlinked ancestor outputs" {
  mkdir -p "$HOME/.kube" "$HOME/.k3dm" "$HOME/.config" "$TEST_ROOT/outside"
  printf 'protected\n' > "$HOME/.kube/config"
  cp "$HOME/.kube/config" "$TEST_ROOT/kube-before"
  for out in "$HOME/.kube/ask" "$HOME/.k3dm/ask" "$TEST_ROOT/outside/ask" "$HOME/.config/../.kube/config" "$HOME/.config/./ask" "$HOME/.config//ask"; do
    run env K3DM_ASK_KUBECONFIG="$out" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
    [ "$status" -eq 1 ]
    [ ! -e "$TEST_ROOT/argv.log" ]
  done
  [ "$(cat "$HOME/.kube/config")" = protected ]
  cmp -s "$HOME/.kube/config" "$TEST_ROOT/kube-before"
  mkdir "$HOME/cfg-real"
  rmdir "$HOME/.config"
  ln -s "$HOME/cfg-real" "$HOME/.config"
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 1 ]
  [ ! -e "$HOME/cfg-real/k3d-manager/ask-kubeconfig" ]
  [ ! -e "$TEST_ROOT/argv.log" ]
}

@test "W11: a resolved path with a trailing newline is refused" {
  run "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -eq 0 ]
  target="$HOME/.kube"$'\n'
  mkdir -p "$target"
  ln -s "$target" "$TEST_ROOT/shopping-newline"
  run env K3DM_SHOPPING_CARTS_ROOT="$TEST_ROOT/shopping-newline" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
}

@test "W12: Claude sandbox cannot read a codex run folder" {
  [[ "$(uname -s)" == Darwin && -x /usr/bin/sandbox-exec ]] || skip 'Darwin sandbox unavailable'
  run /usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true
  if [[ "$status" -ne 0 && "$output" == *sandbox_apply* ]]; then skip 'nested sandbox; Claude runs this outside'; fi
  [ "$status" -eq 0 ]
  mkdir -p "$HOME/.config/k3d-manager/codex-runs/j/home"
  printf 'RUN_CANARY\n' > "$HOME/.config/k3d-manager/codex-runs/j/home/auth.json"
  printf 'ASK_CANARY\n' > "$K3DM_ASK_KUBECONFIG"
  cat > "$TEST_ROOT/bin/kubectl" <<'EOF'
#!/bin/bash
cat "$HOME/.config/k3d-manager/codex-runs/j/home/auth.json" "$KUBECONFIG"
EOF
  chmod +x "$TEST_ROOT/bin/kubectl"
  run env K3DM_ASK_OS_SANDBOX=1 "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'kubectl get pods'
  [[ "$output" == *ASK_CANARY* && "$output" == *'Operation not permitted'* ]] || false
  [[ "$output" != *RUN_CANARY* ]] || false
}

@test "W13: uppercase protected kubeconfig path is refused" {
  mkdir -p "$HOME/.KUBE"
  printf 'stub\n' > "$HOME/.KUBE/config"
  run env K3DM_ASK_KUBECONFIG="$HOME/.KUBE/config" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
}

@test "W14: a tmp kubeconfig accepted by agent is accepted by wrapper" {
  [[ "$(uname -s)" == Darwin ]] || skip 'Darwin only'
  tmp_file="$(mktemp /tmp/ask-w14.XXXXXX)"
  printf 'stub\n' > "$tmp_file"
  run env K3DM_ASK_KUBECONFIG="$tmp_file" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  rm -f "$tmp_file"
  [ "$status" -eq 0 ]
}

@test "K10: refresh refuses an uppercase protected output" {
  mkdir -p "$HOME/.kube"
  run env K3DM_ASK_KUBECONFIG="$HOME/.KUBE/ask" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 1 ]
  [ ! -e "$TEST_ROOT/argv.log" ]
}

@test "W15: Unicode case equivalents of protected paths are refused" {
  run env LC_ALL=C "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -eq 0 ]
  mkdir -p "$HOME/.ssh"
  if [[ ! -d "$HOME/.ſsh" ]]; then mkdir "$HOME/.ſsh"; fi
  printf 'stub\n' > "$HOME/.ſsh/config"
  run env LC_ALL=C K3DM_ASK_KUBECONFIG="$HOME/.ſsh/config" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
}

@test "K11: Unicode case equivalents cannot overwrite protected output" {
  mkdir -p "$HOME/.ssh"
  if [[ ! -d "$HOME/.ſsh" ]]; then mkdir "$HOME/.ſsh"; fi
  printf 'protected\n' > "$HOME/.ſsh/config"
  cp "$HOME/.ſsh/config" "$TEST_ROOT/before-unicode"
  run env LC_ALL=C K3DM_ASK_KUBECONFIG="$HOME/.ſsh/config" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 1 ]
  cmp -s "$HOME/.ſsh/config" "$TEST_ROOT/before-unicode"
  [ ! -e "$TEST_ROOT/argv.log" ]
}

@test "W15b: Unicode case equivalents are refused under GNU realpath" {
  gnu_realpath="$(command -v grealpath || true)"
  if [[ -z "$gnu_realpath" && -x /opt/homebrew/opt/coreutils/libexec/gnubin/realpath ]]; then
    gnu_realpath=/opt/homebrew/opt/coreutils/libexec/gnubin/realpath
  fi
  [[ -n "$gnu_realpath" && -x "$gnu_realpath" ]] || skip 'GNU realpath is not installed'
  mkdir -p "$TEST_ROOT/gnu-bin"
  ln -s "$gnu_realpath" "$TEST_ROOT/gnu-bin/realpath"
  run env PATH="$TEST_ROOT/gnu-bin:$PATH" realpath --version
  [ "$status" -eq 0 ]
  [[ "$output" == *'GNU coreutils'* ]] || false
  mkdir -p "$HOME/.ssh"
  if [[ ! -d "$HOME/.ſsh" ]]; then mkdir "$HOME/.ſsh"; fi
  printf 'stub\n' > "$HOME/.ſsh/config"
  run env PATH="$TEST_ROOT/gnu-bin:$PATH" LC_ALL=C K3DM_ASK_KUBECONFIG="$HOME/.ſsh/config" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-bash" -c 'echo ok'
  [ "$status" -ne 0 ]
}

@test "K12: refresh refuses an output path holding a newline" {
  [ "$HOME" = "$TEST_ROOT/home" ]
  out="$HOME/.config/k3d-manager/a"$'\n'"b"
  run env K3DM_ASK_KUBECONFIG="$out" "$REPO_ROOT_FOR_TEST/bin/k3dm-ask-kubeconfig" refresh
  [ "$status" -eq 1 ]
  [ ! -e "$TEST_ROOT/argv.log" ]
}
