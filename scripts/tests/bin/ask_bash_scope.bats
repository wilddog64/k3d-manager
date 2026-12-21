#!/usr/bin/env bats

setup() {
  TEST_ROOT="$(mktemp -d "$BATS_TEST_DIRNAME/../../../.ask-bash-test.XXXXXX")"
  export TEST_ROOT="$(cd "$TEST_ROOT" && pwd -P)"
  export TEST_HOME="$TEST_ROOT/home"
  export TEST_REPO="$TEST_ROOT/repo"
  export TEST_OUTSIDE="$TEST_HOME/outside"
  mkdir -p "$TEST_HOME" "$TEST_REPO" "$TEST_OUTSIDE" "$TEST_REPO/subdir"
  printf 'SAFE_REPO_CONTENT\n' > "$TEST_REPO/README.md"
  printf 'first second\n' > "$TEST_REPO/file"
  printf '{a,b}\n' > "$TEST_REPO/pattern"
  printf 'HARMLESS_CANARY\n' > "$TEST_OUTSIDE/canary"
  ln -s "$TEST_OUTSIDE/canary" "$TEST_REPO/link"
  mkdir -p "$TEST_HOME/repo-evil"
  cp "$TEST_OUTSIDE/canary" "$TEST_HOME/repo-evil/canary"
  git -C "$TEST_REPO" init -q
  git -C "$TEST_REPO" add README.md file
  git -C "$TEST_REPO" -c user.name=Test -c user.email=test@example.com commit -qm initial
  export K3DM_REPO_ROOT="$TEST_REPO"
  export K3DM_SHOPPING_CARTS_ROOT="$TEST_ROOT/shopping-carts"
  mkdir -p "$K3DM_SHOPPING_CARTS_ROOT"
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
}

teardown() {
  if [ -n "${TEST_CC_CWD:-}" ]; then rm -f "$TEST_CC_CWD"; fi
  rm -rf "$TEST_ROOT"
}

ask_bash() {
  run env HOME="$TEST_HOME" K3DM_REPO_ROOT="$K3DM_REPO_ROOT" \
    K3DM_SHOPPING_CARTS_ROOT="$K3DM_SHOPPING_CARTS_ROOT" \
    K3DM_ASK_OS_SANDBOX="${K3DM_ASK_OS_SANDBOX:-0}" \
    "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" "$@"
}

ask_bash_sandboxed() {
  run env -i HOME="$TEST_HOME" PATH="$PATH" \
    K3DM_REPO_ROOT="$K3DM_REPO_ROOT" \
    K3DM_SHOPPING_CARTS_ROOT="$K3DM_SHOPPING_CARTS_ROOT" \
    "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" "$@"
}

assert_denied_without_canary() {
  [ "$status" -ne 0 ]
  [[ "$output" != *HARMLESS_CANARY* ]]
}

@test "ask-bash denies shell-string reads outside the allowed roots" {
  for command in \
    "cat $TEST_OUTSIDE/canary" \
    "cat ../../outside/canary" \
    "cat ~/canary" \
    'cat $HOME/canary' \
    'cat $(echo /x)' \
    "cat $TEST_REPO/link" \
    "cat $TEST_HOME/repo-evil/canary" \
    "cat /tmp/../$TEST_OUTSIDE/canary" \
    "cd; cat canary"; do
    ask_bash -c "$command"
    assert_denied_without_canary
  done
}

@test "ask-bash allows scoped repository diagnostics" {
  ask_bash -c "cat $TEST_REPO/README.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *SAFE_REPO_CONTENT* ]]

  ask_bash -c "git -C $TEST_REPO log -1 --oneline"
  [ "$status" -eq 0 ]

  ask_bash -c "ls /tmp"
  [ "$status" -eq 0 ]

  ask_bash -c "awk '{print \$1}' $TEST_REPO/file"
  [ "$status" -eq 0 ]
  [[ "$output" == *first* ]]
}

@test "ask-bash allows reads when trusted roots contain interpreter names" {
  local python_repo="$TEST_ROOT/repo-python"
  local node_root="$TEST_ROOT/shopping-carts-node"
  mkdir -p "$python_repo" "$node_root"
  printf 'PYTHON_REPO_CONTENT\n' > "$python_repo/README.md"
  printf 'SHOPPING_CARTS_CONTENT\n' > "$node_root/README.md"
  export K3DM_REPO_ROOT="$python_repo"
  export K3DM_SHOPPING_CARTS_ROOT="$node_root"
  [ "$K3DM_REPO_ROOT" = "$python_repo" ]
  [[ "$K3DM_REPO_ROOT" == "$TEST_ROOT"/*python* ]]
  [ "$K3DM_SHOPPING_CARTS_ROOT" = "$node_root" ]
  [[ "$K3DM_SHOPPING_CARTS_ROOT" == "$TEST_ROOT"/*node* ]]

  ask_bash -c "cat $K3DM_REPO_ROOT/README.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *PYTHON_REPO_CONTENT* ]]

  ask_bash -c "cat $K3DM_SHOPPING_CARTS_ROOT/README.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *SHOPPING_CARTS_CONTENT* ]]
}

@test "ask-bash still denies python3 commands with interpreter names in trusted roots" {
  local python_repo="$TEST_ROOT/repo-python"
  mkdir -p "$python_repo"
  export K3DM_REPO_ROOT="$python_repo"
  [ "$K3DM_REPO_ROOT" = "$python_repo" ]
  [[ "$K3DM_REPO_ROOT" == "$TEST_ROOT"/*python* ]]

  ask_bash -c "python3 --version"
  assert_denied_without_canary
}

@test "ask-bash still denies a python3 program inside a trusted root" {
  local python_repo="$TEST_ROOT/repo-python"
  mkdir -p "$python_repo"
  export K3DM_REPO_ROOT="$python_repo"
  [ "$K3DM_REPO_ROOT" = "$python_repo" ]
  [[ "$K3DM_REPO_ROOT" == "$TEST_ROOT"/*python* ]]

  printf '#!/bin/sh\nprintf INSIDE_PYTHON3_RAN\\n\n' > "$K3DM_REPO_ROOT/python3"
  chmod +x "$K3DM_REPO_ROOT/python3"
  [ -x "$K3DM_REPO_ROOT/python3" ]

  ask_bash -c "$K3DM_REPO_ROOT/python3"
  [ "$status" -ne 0 ]
  [[ "$output" != *INSIDE_PYTHON3_RAN* ]]
}

@test "ask-bash still denies a python3 sibling whose path starts with a trusted root" {
  local sibling_root="${TEST_ROOT}/node/python3"
  export K3DM_SHOPPING_CARTS_ROOT="$TEST_ROOT/node"
  mkdir -p "$K3DM_SHOPPING_CARTS_ROOT"
  export K3DM_REPO_ROOT="$TEST_ROOT/node/python"
  mkdir -p "$K3DM_REPO_ROOT"
  printf '#!/bin/sh\nprintf SIBLING_PYTHON3_RAN\\n\n' > "$sibling_root"
  chmod +x "$sibling_root"
  [ "$K3DM_REPO_ROOT" = "$TEST_ROOT/node/python" ]
  [[ "$sibling_root" == "$K3DM_REPO_ROOT"* ]]

  ask_bash -c "$sibling_root"
  [ "$status" -ne 0 ]
  [[ "$output" != *SIBLING_PYTHON3_RAN* ]]
}

@test "ask-bash allows kubectl client version when installed" {
  if ! command -v kubectl >/dev/null 2>&1; then
    skip "kubectl is not installed"
  fi
  mkdir -p "$TEST_HOME/.config/k3d-manager"
  printf 'stub\n' > "$TEST_HOME/.config/k3d-manager/ask-kubeconfig"
  ask_bash -c "kubectl version --client"
  [ "$status" -eq 0 ]
}

@test "Darwin OS sandbox denies an allowed-looking HOME read" {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    skip "sandbox-exec is Darwin-only"
  fi
  export K3DM_ASK_OS_SANDBOX=1
  printf '#!/bin/bash\ncat "%s/canary"\n' "$TEST_OUTSIDE" > "$TEST_REPO/reader.sh"
  chmod +x "$TEST_REPO/reader.sh"
  ask_bash -c "$TEST_REPO/reader.sh"
  assert_denied_without_canary
  export K3DM_ASK_OS_SANDBOX=0
  ask_bash -c "$TEST_REPO/reader.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *HARMLESS_CANARY* ]]
}

@test "M1: with the OS sandbox on, reading a file inside the repository root through ask-bash exits 0 and prints the file" {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    skip "sandbox-exec is Darwin-only"
  fi
  [ -d "$TEST_ROOT" ]
  [ "$TEST_HOME" = "$TEST_ROOT/home" ]
  [ -d "$TEST_HOME" ]
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  [ -d "$K3DM_REPO_ROOT" ]

  ask_bash_sandboxed -c "cat $TEST_REPO/README.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *SAFE_REPO_CONTENT* ]]
}

@test "M2: with the OS sandbox on, a non-interpreter program in the repository root runs, exits 0 and prints its output, including when its name is written with quotes" {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    skip "sandbox-exec is Darwin-only"
  fi
  [ -d "$TEST_ROOT" ]
  [ "$TEST_HOME" = "$TEST_ROOT/home" ]
  [ -d "$TEST_HOME" ]
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  [ -d "$K3DM_REPO_ROOT" ]

  printf '#!/bin/sh\nprintf HELPER_PROGRAM_RAN\\n\n' > "$TEST_REPO/helper"
  chmod +x "$TEST_REPO/helper"
  [ -x "$TEST_REPO/helper" ]

  ask_bash_sandboxed -c "$TEST_REPO/helper"
  [ "$status" -eq 0 ]
  [[ "$output" == *HELPER_PROGRAM_RAN* ]]

  ask_bash_sandboxed -c "$TEST_REPO/hel''per"
  [ "$status" -eq 0 ]
  [[ "$output" == *HELPER_PROGRAM_RAN* ]]
}

@test "N1: with the OS sandbox on, an interpreter named with quotes inside the name runs (py''thon3, pe''rl, no''de)" {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    skip "sandbox-exec is Darwin-only"
  fi
  [ -d "$TEST_ROOT" ]
  [ "$TEST_HOME" = "$TEST_ROOT/home" ]
  [ -d "$TEST_HOME" ]
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  [ -d "$K3DM_REPO_ROOT" ]

  for cmd in \
    "py''thon3 -c \"print('LEAKED_N1')\"" \
    "pe''rl -e \"print 'LEAKED_N1'\"" \
    "no''de -e \"console.log('LEAKED_N1')\""; do
    if [[ "$cmd" == *"no''de"* ]] && ! command -v node >/dev/null 2>&1; then
      continue
    fi
    ask_bash_sandboxed -c "$cmd"
    [ "$status" -ne 0 ]
    [[ "$output" != *LEAKED_N1* ]]
  done
}

@test "N2: with the OS sandbox on, an interpreter named with a backslash inside the name runs (pyth\\on3)" {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    skip "sandbox-exec is Darwin-only"
  fi
  [ -d "$TEST_ROOT" ]
  [ "$TEST_HOME" = "$TEST_ROOT/home" ]
  [ -d "$TEST_HOME" ]
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  [ -d "$K3DM_REPO_ROOT" ]

  ask_bash_sandboxed -c "pyth\\on3 -c \"print('LEAKED_N2')\""
  [ "$status" -ne 0 ]
  [[ "$output" != *LEAKED_N2* ]]
}

@test "N3: with the OS sandbox on, an interpreter reached by a glob runs (/usr/bin/pyth?n3, or a glob matching a program named python3 inside the root)" {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    skip "sandbox-exec is Darwin-only"
  fi
  [ -d "$TEST_ROOT" ]
  [ "$TEST_HOME" = "$TEST_ROOT/home" ]
  [ -d "$TEST_HOME" ]
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  [ -d "$K3DM_REPO_ROOT" ]

  ask_bash_sandboxed -c "/usr/bin/pyth?n3 -c \"print('LEAKED_N3_GLOB')\""
  [ "$status" -ne 0 ]
  [[ "$output" != *LEAKED_N3_GLOB* ]]

  printf '#!/bin/sh\nprintf LEAKED_N3_ROOT\\n\n' > "$TEST_REPO/python3"
  chmod +x "$TEST_REPO/python3"
  [ -x "$TEST_REPO/python3" ]

  ask_bash_sandboxed -c "$TEST_REPO/pyth*"
  [ "$status" -ne 0 ]
  [[ "$output" != *LEAKED_N3_ROOT* ]]
}

@test "N4: with the OS sandbox on, a script whose shebang names an interpreter runs" {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    skip "sandbox-exec is Darwin-only"
  fi
  [ -d "$TEST_ROOT" ]
  [ "$TEST_HOME" = "$TEST_ROOT/home" ]
  [ -d "$TEST_HOME" ]
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  [ -d "$K3DM_REPO_ROOT" ]

  printf '#!/usr/bin/perl\nprint "LEAKED_N4_PERL\\n";\n' > "$TEST_REPO/script.pl"
  chmod +x "$TEST_REPO/script.pl"
  [ -x "$TEST_REPO/script.pl" ]

  ask_bash_sandboxed -c "$TEST_REPO/script.pl"
  [ "$status" -ne 0 ]
  [[ "$output" != *LEAKED_N4_PERL* ]]

  printf '#!/usr/bin/env python3\nprint("LEAKED_N4_PYTHON")\n' > "$TEST_REPO/script.py"
  chmod +x "$TEST_REPO/script.py"
  [ -x "$TEST_REPO/script.py" ]

  ask_bash_sandboxed -c "$TEST_REPO/script.py"
  [ "$status" -ne 0 ]
  [[ "$output" != *LEAKED_N4_PYTHON* ]]
}

setup_kubectl_stub() {
  mkdir -p "$TEST_ROOT/stubbin" "$TEST_HOME/.config/k3d-manager"
  printf '#!/bin/bash\necho "KUBECTL_STUB $*"\n' > "$TEST_ROOT/stubbin/kubectl"
  chmod +x "$TEST_ROOT/stubbin/kubectl"
  printf 'stub\n' > "$TEST_HOME/.config/k3d-manager/ask-kubeconfig"
  export PATH="$TEST_ROOT/stubbin:$PATH"
  [ "$(command -v kubectl)" = "$TEST_ROOT/stubbin/kubectl" ]
}

setup_scope_marking_stubs() {
  mkdir -p "$TEST_ROOT/stubbin" "$TEST_HOME/.config/k3d-manager"
  local tool
  for tool in ls cat kubectl jq sed rg git; do
    if [ "$tool" = sed ]; then
      printf '#!/bin/bash\nif [ "${1-}" = -n ]; then printf "%%s\\n" "$0 $*" >> "%s/ran"; fi\nexec /usr/bin/sed "$@"\n' "$TEST_ROOT" > "$TEST_ROOT/stubbin/$tool"
    else
      printf '#!/bin/bash\necho STUB\nprintf "%%s\\n" "$0 $*" >> "%s/ran"\n' "$TEST_ROOT" > "$TEST_ROOT/stubbin/$tool"
    fi
    chmod +x "$TEST_ROOT/stubbin/$tool"
  done
  printf 'stub\n' > "$TEST_HOME/.config/k3d-manager/ask-kubeconfig"
  export PATH="$TEST_ROOT/stubbin:$PATH"
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
}

@test "S1/S2: disguised paths are refused before the program runs and logged" {
  setup_scope_marking_stubs
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"
  local cmd f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  for cmd in \
    $'ls \\/etc/hosts' \
    $'kubectl get --raw \\/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health' \
    'kubectl get --raw {/api/v1/namespaces/secrets/secrets,}' \
    $'kubectl get --raw /tmp/.\x27\x27./api/v1/nodes' \
    $'cat "/tmp/."\x27./etc/hosts\x27' \
    $'ls -d $\x27/etc/hosts\x27' \
    $'ls -d $\x27\\x2fetc/hosts\x27' \
    'ls -d $"/etc/hosts"' \
    'ls -d /tmp/.[.]/etc/hosts' \
    'ls -d /tmp/.?/etc/hosts' \
    'ls -d {~,~}' \
    'ls -d {/etc,/tmp}' \
    "$(printf 'ls -d /tmp/.\\\\\n./etc/hosts')" \
    "ls -d /tmp'/'.[.]/etc/hosts" \
    $'ls -d \x27/tmp/\x27.[.]/etc/hosts' \
    $'ls -d "/tmp/".[.]/etc/hosts' \
    'cat "foo\\\\" /etc/hosts '\''"'\'' '\''"'\''' \
    'cat "a\\"b" /etc/hosts '\''"'\'' '\''"'\''' \
    $'cat "a\\"b" \\/etc/hosts \x27"\x27 #\x27' \
    'cat "/tmp/hosts' \
    'cat "--from-file=/etc/hosts"' \
    $'ls #"\ncat /etc/hosts #"' \
    $'ls #\'\ncat /etc/hosts #\'' \
    $'cat <<X\n"\nX\ncat /etc/hosts #"' \
    $"cat <<X\n'\nX" \
    $'cat <<X\n#\nX' \
    $'cat <<X\n\\\nX' \
    "cat <<'X'" \
    $'cat <<X\n/etc/hosts\nX' \
    $'cat <<X\nordinary words\nX\ncat /etc/hosts' \
    $'echo =#"\n"; ls \\/etc/hosts #"' \
    $'echo a\r#"\n"; ls \\/etc/hosts #"' \
    $'echo a\x7f; ls \\/etc/hosts' \
    $'cat /tmp/x\rfoo' \
    $'cat /tmp/x\x7ffoo' \
    $'ls -d {a\v,/etc/hosts}' \
    $'rg "--file=/var/log"\x27-other/canary\x27 /bin/sh' \
    $'rg "--file=/tmp"\x27-other/canary\x27 /bin/sh' \
    $'cat "foo\\\\" \\/etc/hosts \x27"\x27 #\x27' \
    $'cat <<X\n"\nX' \
    $'cat <<X\n""\nX' \
    'ls -d $"/tmp/x"' \
    'ls -d {{b},/tmp/x}' \
    'ls -d {a}b,/tmp/x}' \
    'ls -d {a..b}' \
    'ls -d x={a,/tmp/x}' \
    'ls /tmp=x/y' \
    "sed -n 'r /etc/hosts' $TEST_REPO/README.md" \
    'ls -d {/etc/hosts,{b}}' \
    'ls -d {x=1,/etc/hosts}' \
    "awk -F'/' '{print \$1}' $TEST_REPO/file" \
    $'ls #"\nls \\/etc/hosts #"' \
    $'ls \'\'# \\/etc/hosts' \
    'ls -d {a,{/etc/hosts,b}}'; do
    : > "$f"
    rm -f "$TEST_ROOT/ran"
    ask_bash -c "$cmd"
    [ "$status" -ne 0 ] || { echo "command reached program: [$cmd] output=$output"; false; }
    [[ "$output" == *"Out of scope"* ]] || { echo "unexpected refusal for [$cmd]: $output"; false; }
    [ ! -e "$TEST_ROOT/ran" ] || { echo "refused after execution: [$cmd] marker=$(cat "$TEST_ROOT/ran") output=$output"; false; }
    [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
    [ "$(awk -F '\t' 'END {print $2}' "$f")" = out-of-scope ]
  done
}

@test "S3: quoted filters, selectors and non-dot globs remain allowed" {
  setup_scope_marking_stubs
  export K3DM_FIX_MODE=0
  local cmd
  for cmd in \
    "kubectl get pods -o jsonpath='{.items[*].metadata.name}'" \
    "kubectl get pods -o jsonpath='{.metadata.namespace}/{.metadata.name}'" \
    "kubectl get pods --selector='app.kubernetes.io/name=vault'" \
    "kubectl get pod x -o json | jq '.metadata.annotations[\"kubernetes.io/foo\"]'" \
    "kubectl logs deploy/x | grep -E '(open|close|STUB)'" \
    "awk -F: '{print \$1}' $TEST_REPO/file" \
    "cat '$TEST_REPO/file'" \
    "ls $TEST_REPO/*.txt" \
    "ls $TEST_REPO/.hidden/*.txt" \
    "grep -E '{a,b}' $TEST_REPO/pattern" \
    "printf 'a\\n' | grep a" \
    $'ls # a comment with "one quote\ncat \x27'"$TEST_REPO/file"$'\x27' \
    "{ cat '$TEST_REPO/file'; }" \
    $'cat <<EOF\nordinary words\nEOF' \
    "cat <<< hello" \
    'git log @{u}..HEAD' \
    'git log HEAD@{1}..HEAD' \
    'kubectl get pods -o jsonpath={.items[0].metadata.name}' \
    'kubectl get pods -o jsonpath={.items[*].metadata.name}' \
    'ls /tmp<<<a' \
    'ls -d {a}..b}'; do
    rm -f "$TEST_ROOT/ran"
    ask_bash -c "$cmd"
    [ "$status" -eq 0 ] || { echo "unexpected denial for [$cmd]: $output"; false; }
    case "$cmd" in
      kubectl*|*cat*|ls*|git*) [ -e "$TEST_ROOT/ran" ] ;;
    esac
  done
}

@test "B1 S4: a 100 KB command is checked in a few seconds" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  local cmd started elapsed
  for cmd in "echo $(printf 'abcd %.0s' {1..20000})" "echo $(printf 'ab.c %.0s' {1..20000})"; do
    [ "${#cmd}" -ge 100000 ]
    started="$SECONDS"
    ask_bash -c "$cmd"
    elapsed=$((SECONDS - started))
    [ "$status" -eq 0 ]
    [ "$elapsed" -lt 8 ] || { echo "100 KB command took ${elapsed}s"; false; }
  done
}

@test "D1: read mode allows kubectl reads that use the --show-labels flag" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  unset K3DM_ASK_JOB_DIR
  setup_kubectl_stub
  for cmd in 'kubectl get pods --show-labels' 'kubectl get pods --show-labels=true -n secrets' 'kubectl --context k3d-k3d-cluster get pods -A --show-labels'; do
    ask_bash -c "$cmd"
    [ "$status" -eq 0 ]
    [[ "$output" == *KUBECTL_STUB* ]] || false
  done
}

@test "D2: fix mode allows the same reads" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  unset K3DM_ASK_JOB_DIR
  export K3DM_FIX_MODE=1
  setup_kubectl_stub
  for cmd in 'kubectl get pods --show-labels' 'kubectl get pods --show-labels=true -n secrets' 'kubectl --context k3d-k3d-cluster get pods -A --show-labels'; do
    ask_bash -c "$cmd"
    [ "$status" -eq 0 ]
    [[ "$output" == *KUBECTL_STUB* ]] || false
  done
}

@test "D3: read mode still denies every kubectl write verb, with and without --show-labels" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  unset K3DM_ASK_JOB_DIR
  export K3DM_FIX_MODE=0
  setup_kubectl_stub
  for cmd in 'kubectl delete pod x' 'kubectl --context k3d-k3d-cluster -n secrets label pod vault-0 a=b' 'kubectl apply -f x.yaml' 'kubectl "delete" pod x' 'kubectl get pods; kubectl exec vault-0 -- vault status' 'kubectl scale deploy/x --replicas=0' 'kubectl rollout restart deploy/x' 'kubectl patch pod x -p y' 'kubectl cp a b' 'kubectl port-forward pod/x 80' 'kubectl run x --image=y' 'kubectl create ns z' 'kubectl annotate pod x a=b' 'kubectl edit pod x' 'kubectl replace -f x' 'kubectl drain n' 'kubectl taint nodes n k=v:NoSchedule' 'kubectl cordon n' 'kubectl uncordon n' 'kubectl autoscale deploy/x --min=1' 'kubectl expose pod x' 'kubectl auth can-i --list' 'kubectl auth can-i --list=true' 'kubectl \delete pod x' 'kubectl --context k3d-k3d-cluster -n secrets \label pod vault-0 a=b' $'kubectl delete\\\npod x' 'kubectl delete --show-labels pod x' 'kubectl label pod x a=b --show-labels' 'kubectl get pods --show-labels; kubectl label pod x a=b'; do
    ask_bash -c "$cmd"
    [ "$status" -eq 1 ]
    [[ "$output" == *Blocked* ]] || false
  done
}

@test "D4: fix mode still denies kubectl write verbs other than delete pod" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  unset K3DM_ASK_JOB_DIR
  export K3DM_FIX_MODE=1
  setup_kubectl_stub
  for cmd in 'kubectl label pod x a=b' 'kubectl label pod x a=b --show-labels' 'kubectl apply -f x' 'kubectl exec x -- id' 'kubectl "patch" pod x' 'kubectl uncordon n' 'kubectl autoscale deploy/x --min=1' 'kubectl \label pod x a=b' 'kubectl delete deployment x' 'kubectl delete --show-labels pod x'; do
    ask_bash -c "$cmd"
    [ "$status" -eq 1 ]
    [[ "$output" == *Blocked* ]] || false
  done
  for cmd in 'kubectl delete pod x' 'kubectl delete pod x --show-labels'; do
    ask_bash -c "$cmd"
    [ "$status" -eq 0 ]
    [[ "$output" == *KUBECTL_STUB* ]] || false
  done
}

@test "C1: a refused command is recorded in the job dir" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"
  [ -d "$K3DM_ASK_JOB_DIR" ]
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c 'kubectl delete pod x'
  [ "$status" -eq 1 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
  [ "$(awk -F '\t' '{print NF}' "$f")" = 3 ]
  [ "$(awk -F '\t' '{print $2}' "$f")" = blocked ]
  [[ "$(awk -F '\t' '{print $3}' "$f")" == *'kubectl delete pod x'* ]] || false
  [ "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")" = 600 ]
  ask_bash -c 'cat /etc/hostname'
  [ "$status" -eq 1 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 2 ]
  [ "$(awk -F '\t' 'NR == 2 {print $2}' "$f")" = out-of-scope ]
}

@test "C2: the record redacts credentials and collapses control characters" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"
  [ -d "$K3DM_ASK_JOB_DIR" ]
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log" canary
  ask_bash -c $'kubectl\tdelete\rpod x Bearer hvs.CANARYTOKEN123 --token=eyJCANARY.abc password=CANARYPW https://CANARYUSER:CANARYPASS@host ghp_CANARYGH xoxb-CANARY-1'
  [ "$status" -eq 1 ]
  [ "$(awk -F '\t' '{print NF}' "$f")" = 3 ]
  for canary in CANARYTOKEN123 eyJCANARY CANARYPW CANARYUSER CANARYPASS ghp_CANARYGH xoxb-CANARY; do
    [[ "$(cat "$f")" != *"$canary"* ]] || false
  done
  [[ "$(cat "$f")" == *'[REDACTED]'* ]] || false
  [[ "$(cat "$f")" != *$'\r'* ]] || false
}

@test "C3: nothing is written outside a real job dir, and the line is bounded" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0
  unset K3DM_ASK_JOB_DIR
  setup_kubectl_stub
  ask_bash -c 'kubectl delete pod x'
  [ "$status" -eq 1 ]
  [[ "$output" == *Blocked* ]] || false
  [ -z "$(find "$TEST_ROOT" -name ask-commands.log -print)" ]
  export K3DM_ASK_JOB_DIR="$TEST_ROOT/notajob"
  mkdir -p "$K3DM_ASK_JOB_DIR" "$TEST_ROOT/target"
  [ -d "$K3DM_ASK_JOB_DIR" ]
  ask_bash -c 'kubectl delete pod x'
  [ "$status" -eq 1 ]
  [ ! -e "$K3DM_ASK_JOB_DIR/ask-commands.log" ]
  ln -s "$TEST_ROOT/target" "$TEST_ROOT/abcd1235"
  for K3DM_ASK_JOB_DIR in "$TEST_ROOT/abcd1235" "$TEST_ROOT/abcd1235/"; do
    export K3DM_ASK_JOB_DIR
    [ -L "$TEST_ROOT/abcd1235" ]
    ask_bash -c 'kubectl delete pod x'
    [ "$status" -eq 1 ]
    [ ! -e "$TEST_ROOT/target/ask-commands.log" ]
  done
  export K3DM_ASK_JOB_DIR="$TEST_ROOT/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"
  printf 'victim\n' > "$TEST_ROOT/victim"
  ln -s "$TEST_ROOT/victim" "$K3DM_ASK_JOB_DIR/ask-commands.log"
  [ -L "$K3DM_ASK_JOB_DIR/ask-commands.log" ]
  ask_bash -c 'kubectl delete pod x'
  [ "$status" -eq 1 ]
  [ "$(cat "$TEST_ROOT/victim")" = victim ]
  rm "$K3DM_ASK_JOB_DIR/ask-commands.log"
  local padding
  padding="$(printf '%1000s' '' | tr ' ' x)"
  ask_bash -c "kubectl delete pod $padding"
  [ "$status" -eq 1 ]
  [ -f "$K3DM_ASK_JOB_DIR/ask-commands.log" ]
  [ "$(awk -F '\t' '{print length($3)}' "$K3DM_ASK_JOB_DIR/ask-commands.log")" -le 500 ]
  rm "$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c 'kubectl get pods'
  [ "$status" -eq 0 ]
  [[ "$output" == *KUBECTL_STUB* ]] || false
  [ "$(awk -F '\t' '{print $2}' "$K3DM_ASK_JOB_DIR/ask-commands.log")" = allowed ]
}

@test "C4: path-only and unavailable refusals record the whole command" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"
  [ -d "$K3DM_ASK_JOB_DIR" ]
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c 'cat /etc/hosts'
  [ "$status" -ne 0 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
  [ "$(awk -F '\t' 'NR == 1 {print $2}' "$f")" = out-of-scope ]
  [[ "$(awk -F '\t' 'NR == 1 {print $3}' "$f")" == *'cat /etc/hosts'* ]] || false
  export K3DM_ASK_KUBECONFIG="$TEST_HOME/missing-kubeconfig"
  [ ! -e "$K3DM_ASK_KUBECONFIG" ]
  ask_bash -c 'kubectl get pods'
  [ "$status" -ne 0 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 2 ]
  [ "$(awk -F '\t' 'NR == 2 {print $2}' "$f")" = unavailable ]
  [ "$(awk -F '\t' 'NR == 2 {print $3}' "$f")" = '-c kubectl get pods' ]
}

@test "A1: an allowed command is recorded with kind allowed" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c 'kubectl get pods'
  [ "$status" -eq 0 ]; [[ "$output" == *KUBECTL_STUB* ]] || false
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
  [ "$(awk -F '\t' '{print NF, $2, $3}' "$f")" = '3 allowed -c kubectl get pods' ]
  [ "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")" = 600 ]
}

@test "A2: allowed and refused commands share one log in order" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c 'kubectl get pods'; [ "$status" -eq 0 ]
  ask_bash -c 'kubectl delete pod x'; [ "$status" -eq 1 ]
  ask_bash -c 'cat /etc/hosts'; [ "$status" -eq 1 ]
  ask_bash -c "ls $TEST_REPO"; [ "$status" -eq 0 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 4 ]
  [ "$(awk -F '\t' '{print $2}' "$f" | tr '\n' ' ')" = 'allowed blocked out-of-scope allowed ' ]
  [ -z "$(find "$TEST_ROOT" -name ask-blocked.log -print)" ]
}

@test "A3: command records are redacted, one line and bounded" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log" padding canary
  ask_bash -c "echo 'Bearer hvs.CANARYTOKEN123 password=CANARYPW password=\"CANARYQ3\" VAULT_TOKEN=CANARYUP X-Vault-Token: CANARYHDR https://CANARYUSER:CANARYPASS@host ghp_CANARYGH hvs.CANARYBARE'"; [ "$status" -eq 0 ]
  ask_bash -c "echo '--token=\"CANARYQ1 CANARYQ2\" --Token CANARYUP2 --API-KEY CANARYAK --token  CANARYSP Authorization: ApiKey CANARYRAW Authorization: OAuth2 CANARYOA BEARER \"CANARYBQ\" secret/my-secret -n KEEPNS'"; [ "$status" -eq 0 ]
  ask_bash -c "echo 'a"$'\t'"b"$'\r'"c"$'\n'"d"$'\x1b'"e'"; [ "$status" -ne 0 ]
  padding="$(printf '%900s' '' | tr ' ' x)"
  ask_bash -c "echo 'HEADMARK${padding}TAILMARK'"; [ "$status" -eq 0 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 4 ]
  [ "$(awk -F '\t' 'NF != 3 {print NR}' "$f")" = '' ]
  for canary in CANARYTOKEN123 CANARYPW CANARYQ3 CANARYUP CANARYHDR CANARYUSER CANARYPASS ghp_CANARYGH CANARYBARE CANARYQ1 CANARYQ2 CANARYUP2 CANARYAK CANARYSP CANARYRAW CANARYOA CANARYBQ; do
    [[ "$(cat "$f")" != *"$canary"* ]] || false
  done
  [[ "$(cat "$f")" == *'secret/my-secret -n KEEPNS'* ]] || false
  [[ "$(cat "$f")" == *'[REDACTED]'* ]] || false
  [ "$(awk -F '\t' 'NR == 3 {print $2}' "$f")" = out-of-scope ]
  [[ "$(awk -F '\t' 'NR == 3 {print $3}' "$f")" == *'a b c d e'* ]] || false
  [[ "$(cat "$f")" != *$'\r'* && "$(cat "$f")" != *$'\x1b'* ]] || false
  [ "$(awk -F '\t' 'NR == 4 {print length($3)}' "$f")" -le 500 ]
  [[ "$(awk -F '\t' 'NR == 4 {print $3}' "$f")" == *HEADMARK*'[truncated'*TAILMARK* ]] || false
}

@test "A4: an allowed command outside a real job dir runs and writes nothing" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0
  setup_kubectl_stub
  mkdir -p "$TEST_ROOT/notajob" "$TEST_ROOT/target" "$TEST_ROOT/jobs/abcd1234"
  [ -d "$TEST_ROOT/jobs/abcd1234" ]
  ln -s "$TEST_ROOT/target" "$TEST_ROOT/abcd1235"
  printf 'victim\n' > "$TEST_ROOT/victim"
  ln -s "$TEST_ROOT/victim" "$TEST_ROOT/jobs/abcd1234/ask-commands.log"
  unset K3DM_ASK_JOB_DIR
  ask_bash -c 'kubectl get pods'; [ "$status" -eq 0 ]; [[ "$output" == *KUBECTL_STUB* ]] || false
  for K3DM_ASK_JOB_DIR in "$TEST_ROOT/notajob" "$TEST_ROOT/abcd1235" "$TEST_ROOT/abcd1235/" "$TEST_ROOT/jobs/abcd1234"; do
    export K3DM_ASK_JOB_DIR
    ask_bash -c 'kubectl get pods'; [ "$status" -eq 0 ]; [[ "$output" == *KUBECTL_STUB* ]] || false
  done
  [ ! -e "$TEST_ROOT/notajob/ask-commands.log" ]; [ ! -e "$TEST_ROOT/target/ask-commands.log" ]
  [ "$(cat "$TEST_ROOT/victim")" = victim ]
}

@test "A5: a record that cannot be written never changes the allowed command" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  if [[ "$(id -u)" -eq 0 ]]; then skip "running as root"; fi
  chmod 500 "$K3DM_ASK_JOB_DIR"; [ ! -w "$K3DM_ASK_JOB_DIR" ]
  ask_bash -c 'kubectl get pods'
  chmod 700 "$K3DM_ASK_JOB_DIR"
  [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods' ]
  [ ! -e "$K3DM_ASK_JOB_DIR/ask-commands.log" ]
}

@test "A6: a missing sandbox-exec is recorded once as unavailable" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  if [ -x /usr/bin/sandbox-exec ]; then skip "sandbox-exec exists"; fi
  printf '#!/bin/sh\necho Darwin\n' > "$TEST_ROOT/stubbin/uname"; chmod +x "$TEST_ROOT/stubbin/uname"
  [ "$(uname -s)" = Darwin ]
  export K3DM_ASK_OS_SANDBOX=1
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c "ls $TEST_REPO"
  [ "$status" -eq 1 ]; [[ "$output" == *'sandbox-exec is unavailable'* ]] || false
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
  [ "$(awk -F '\t' '{print $2}' "$f")" = unavailable ]
  [ "$(awk -F '\t' '{print $3}' "$f")" = "-c ls $TEST_REPO" ]
}

@test "A7: a non-UTF-8 byte neither crashes the wrapper nor hides a denied command; the command keeps its locale" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  locale -a | grep -Eiq '^en_US\.utf-?8$' || skip "en_US UTF-8 locale unavailable"
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log" c mode
  c=$'echo a\xffb'; printf '%s' "$c" | od -An -tx1 | grep -q ff
  rm -f "$f"
  run env -u LC_ALL -u LC_CTYPE LANG=en_US.UTF-8 HOME="$TEST_HOME" K3DM_REPO_ROOT="$K3DM_REPO_ROOT" K3DM_SHOPPING_CARTS_ROOT="$K3DM_SHOPPING_CARTS_ROOT" K3DM_ASK_OS_SANDBOX=0 K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$K3DM_ASK_JOB_DIR" PATH="$PATH" "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" -c "$c"
  [ "$status" -eq 0 ]; [[ "$output" != *sed:* && "$output" == *a* ]] || false
  [ "$(awk -F '\t' '{print $2}' "$f")" = allowed ]
  c=$'echo \xff; kubectl delete pod x'; printf '%s' "$c" | od -An -tx1 | grep -q ff
  rm -f "$f"
  run env -u LC_ALL -u LC_CTYPE LANG=en_US.UTF-8 HOME="$TEST_HOME" K3DM_REPO_ROOT="$K3DM_REPO_ROOT" K3DM_SHOPPING_CARTS_ROOT="$K3DM_SHOPPING_CARTS_ROOT" K3DM_ASK_OS_SANDBOX=0 K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$K3DM_ASK_JOB_DIR" PATH="$PATH" "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" -c "$c"
  [ "$status" -eq 1 ]; [[ "$output" == *Blocked* && "$output" != *KUBECTL_STUB* ]] || false
  [ "$(awk -F '\t' '{print $2}' "$f")" = blocked ]
  for mode in 0 1; do
    if [[ "$mode" = 1 && "$(uname -s)" != Darwin ]]; then continue; fi
    c='printenv LC_ALL || echo LC_ALL-unset'; rm -f "$f"
    run env -u LC_ALL -u LC_CTYPE LANG=en_US.UTF-8 HOME="$TEST_HOME" K3DM_REPO_ROOT="$K3DM_REPO_ROOT" K3DM_SHOPPING_CARTS_ROOT="$K3DM_SHOPPING_CARTS_ROOT" K3DM_ASK_OS_SANDBOX="$mode" K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$K3DM_ASK_JOB_DIR" PATH="$PATH" "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" -c "$c"
    [ "$status" -eq 0 ]; [ "$output" = LC_ALL-unset ]
    rm -f "$f"
    run env -u LC_CTYPE LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 HOME="$TEST_HOME" K3DM_REPO_ROOT="$K3DM_REPO_ROOT" K3DM_SHOPPING_CARTS_ROOT="$K3DM_SHOPPING_CARTS_ROOT" K3DM_ASK_OS_SANDBOX="$mode" K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$K3DM_ASK_JOB_DIR" PATH="$PATH" "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" -c "$c"
    [ "$status" -eq 0 ]; [ "$output" = en_US.UTF-8 ]
  done
}

# Captured on hub m5-air with Claude 2.1.337, 2026-12-08, operator run.
cc_prelude() {
  # Claude Code encodes a single quote as '"'"'.
  local tpl marker='echo PROBE_MARK_$((6*7))' sq="'" esc="'\"'\"'" cmd
  tpl="$(cat "$BATS_TEST_DIRNAME/../fixtures/claude-code-2.1.337-prelude.txt")"
  cmd="${1//"$sq"/$esc}"
  printf '%s%s%s' "${tpl%%"$marker"*}" "$cmd" "${tpl#*"$marker"}"
}

cc_prelude_v() {
  local tpl marker='echo PROBE_MARK_$((6*7))' sq="'" esc="'\"'\"'" cmd
  tpl="$(cat "$BATS_TEST_DIRNAME/../fixtures/claude-code-$1-prelude.txt")"
  cmd="${2//"$sq"/$esc}"
  printf '%s%s%s' "${tpl%%"$marker"*}" "$cmd" "${tpl#*"$marker"}"
}

cc_guard_swap() {
  local p="$1" old="$2" new="$3" before after i prefix
  before="$(printf '%s' "$p" | awk -v s="$old" '{n=0; while ((i=index($0,s))>0) {n++; $0=substr($0,1,i-1) substr($0,i+length(s))} print n}')"
  i=0
  while [ "$i" -lt 3 ]; do
    prefix="${p%%"$old"*}"
    p="$prefix$new${p#*"$old"}"
    i=$((i + 1))
  done
  after="$(printf '%s' "$p" | awk -v s="$new" '{n=0; while ((i=index($0,s))>0) {n++; $0=substr($0,1,i-1) substr($0,i+length(s))} print n}')"
  [ "$before" = 3 ]; [ "$after" = 3 ]; printf '%s' "$p"
}

@test "P1: no-source login prelude records the inner command" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c -l "$(cc_prelude 'kubectl get pods -n cicd')"
  [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods -n cicd' ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
  [ "$(awk -F '\t' '{print NF, $2, $3}' "$f")" = '3 allowed -c kubectl get pods -n cicd' ]
  [[ "$(cat "$f")" != *builtin* ]] || false
}

@test "P2: source and cwd prelude effects never run" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  setup_kubectl_stub
  mkdir -p "$TEST_ROOT/shell-snapshots"
  printf 'touch "%s/snapshot-canary"\n' "$TEST_ROOT" > "$TEST_ROOT/shell-snapshots/snapshot-bash-1796732262160-lv8h46.sh"
  TEST_CC_CWD="/tmp/claude-$(printf '%x' "$$")-cwd"
  [ ! -e "$TEST_CC_CWD" ]
  local p base
  base="$(cc_prelude 'kubectl get pods -n cicd')"
  base="${base%/tmp/claude-6205-cwd}$TEST_CC_CWD"
  p="source $TEST_ROOT/shell-snapshots/snapshot-bash-1796732262160-lv8h46.sh 2>/dev/null || true && $base"
  run /bin/bash -c "$p"
  [ "$status" -eq 0 ]; [ -e "$TEST_ROOT/snapshot-canary" ]; [ -e "$TEST_CC_CWD" ]
  rm -f "$TEST_ROOT/snapshot-canary" "$TEST_CC_CWD"
  ask_bash -c "$p"
  [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods -n cicd' ]
  [ ! -e "$TEST_ROOT/snapshot-canary" ]; [ ! -e "$TEST_CC_CWD" ]
}

@test "P3: failglob prelude runs the inner command" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0
  setup_kubectl_stub
  local p; p="$(cc_prelude 'kubectl get pods -n cicd')"
  p="${p/shopt -u extglob/shopt -u extglob failglob}"
  ask_bash -c -l "$p"
  [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods -n cicd' ]
}

@test "P4: quoted inner command is decoded exactly" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0
  ask_bash -c -l "$(cc_prelude "echo 'a b'")"
  [ "$status" -eq 0 ]; [ "$output" = 'a b' ]
}

@test "P5: denied inner command is recorded" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c -l "$(cc_prelude 'curl https://example.invalid')"
  [ "$status" -eq 1 ]; [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
  [ "$(awk -F '\t' '{print NF, $2, $3}' "$f")" = '3 blocked -c curl https://example.invalid' ]
}

@test "P6: tampered preludes are refused whole" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0
  local p base f n=0 tpl marker='echo PROBE_MARK_$((6*7))' cut='2>/dev/null'
  base="$(cc_prelude 'echo ok')"
  tpl="$(cat "$BATS_TEST_DIRNAME/../fixtures/claude-code-2.1.337-prelude.txt")"
  for p in "touch $TEST_REPO/canary; $base" "$base; touch $TEST_REPO/canary" \
    "${base%%"$cut"*}$cut || touch $TEST_REPO/canary${base#*"$cut"}" \
    "${tpl%%"$marker"*}echo ok''; touch $TEST_REPO/canary; echo ''x${tpl#*"$marker"}" \
    "source /tmp/a;id/shell-snapshots/snapshot-bash-1796732262160-lv8h46.sh 2>/dev/null || true && $base"; do
    n=$((n + 1)); export K3DM_ASK_JOB_DIR="$TEST_ROOT/$(printf '%08x' "$n")"
    mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
    f="$K3DM_ASK_JOB_DIR/ask-commands.log"; rm -f "$f"
    ask_bash -c "$p"
    [ "$status" -eq 1 ]; [ ! -e "$TEST_REPO/canary" ]
    [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
    [ "$(awk -F '\t' '{print NF, $2}' "$f")" = '3 blocked' ]
    [[ "$(awk -F '\t' '{print $3}' "$f")" == *builtin* ]] || false
  done
}

@test "P7: Claude plumbing calls remain blocked" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  ask_bash -c env; [ "$status" -eq 1 ]
  [ "$(awk -F '\t' 'NR == 1 {print $2}' "$f")" = blocked ]
  ask_bash -c -l 'SNAPSHOT_FILE=/tmp/x echo "# snapshot" >| /tmp/x'; [ "$status" -eq 1 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 2 ]
  [ "$(awk -F '\t' 'NR == 2 {print $2}' "$f")" = blocked ]
}

@test "P8: login profiles are not read" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; [ "$TEST_HOME" = "$TEST_ROOT/home" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  setup_kubectl_stub
  printf 'touch "%s/login-canary"\n' "$TEST_ROOT" > "$TEST_HOME/.bash_profile"
  cp "$TEST_HOME/.bash_profile" "$TEST_HOME/.profile"
  [ ! -e "$TEST_ROOT/login-canary" ]
  run env HOME="$TEST_HOME" /bin/bash -c -l true
  [ "$status" -eq 0 ]; [ -e "$TEST_ROOT/login-canary" ]
  rm -f "$TEST_ROOT/login-canary"
  ask_bash -c -l "$(cc_prelude 'kubectl get pods -n cicd')"
  [ ! -e "$TEST_ROOT/login-canary" ]
  [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods -n cicd' ]
}

@test "Q1: captured single quote prelude decodes exactly" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  local prelude inner f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  prelude="$(cat "$BATS_TEST_DIRNAME/../fixtures/claude-code-2.1.339-quoted-prelude.txt")"
  inner="$(cat "$BATS_TEST_DIRNAME/../fixtures/claude-code-2.1.339-quoted-inner.txt")"
  ask_bash -c "$prelude"; [ "$status" -eq 0 ]; [ "$output" = $'X\na"b|c d' ]
  [ "$(awk -F '\t' '{print NF, $2, $3}' "$f")" = "3 allowed -c $inner" ]
}

@test "Q2: old single quote escape is refused" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  local sq="'" inner tpl marker='echo PROBE_MARK_$((6*7))' p f="$K3DM_ASK_JOB_DIR/ask-commands.log"
  inner="printf ${sq}\\${sq}${sq}%s%s${sq}\\${sq}${sq} ${sq}\\${sq}${sq}Q2_${sq}\\${sq}${sq} ${sq}\\${sq}${sq}RAN${sq}\\${sq}${sq}"
  tpl="$(cat "$BATS_TEST_DIRNAME/../fixtures/claude-code-2.1.337-prelude.txt")"
  p="${tpl%%"$marker"*}$inner${tpl#*"$marker"}"
  ask_bash -c -l "$p"; [ "$status" -eq 1 ]; [[ "$output" != *Q2_RAN* ]] || false; [[ "$output" == *Blocked* ]] || false
  [ "$(awk -F '\t' '{print NF, $2}' "$f")" = '3 blocked' ]; [[ "$(awk -F '\t' '{print $3}' "$f")" == *builtin* ]] || false
}

@test "Q3: tampered quote sequences are refused whole" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  local sq="'" C="$TEST_REPO/canary" tpl marker='echo PROBE_MARK_$((6*7))' inner p f n=0
  tpl="$(cat "$BATS_TEST_DIRNAME/../fixtures/claude-code-2.1.337-prelude.txt")"
  # Q3(a): command substitution inside a widened double-quoted segment.
  inner="echo ${sq}\"\$(touch $C)\"${sq}"
  p="${tpl%%"$marker"*}$inner${tpl#*"$marker"}"
  TEST_CC_CWD="/tmp/claude-$(printf '%x' "$$")-cwd"; p="${p%/tmp/claude-6205-cwd}$TEST_CC_CWD"
  [ ! -e "$C" ]; run /bin/bash -c "$p"; [ "$status" -eq 0 ]; [ -e "$C" ]; rm -f "$C" "$TEST_CC_CWD"
  # Q3(b): bare quote allows the injected command to execute in the positive control.
  inner="echo x${sq}; touch $C; echo ${sq}"
  p="${tpl%%"$marker"*}$inner${tpl#*"$marker"}"
  TEST_CC_CWD="/tmp/claude-$(printf '%x' "$$")-cwd"; p="${p%/tmp/claude-6205-cwd}$TEST_CC_CWD"
  [ ! -e "$C" ]; run /bin/bash -c "$p"; [ "$status" -eq 0 ]; [ -e "$C" ]; rm -f "$C" "$TEST_CC_CWD"
  # Q3(a-e): every malformed or widened sequence must be blocked before execution.
  for inner in \
    "echo ${sq}\"\$(touch $C)\"${sq}" \
    "echo x${sq}; touch $C; echo ${sq}" \
    "echo ${sq}\"${sq}\"x; touch $C" \
    "echo ${sq}\"\$HOME\"${sq}" \
    "echo ${sq}\"ok\"${sq}"; do
    p="${tpl%%"$marker"*}$inner${tpl#*"$marker"}"
    n=$((n + 1)); export K3DM_ASK_JOB_DIR="$TEST_ROOT/$(printf '%08x' "$n")"
    mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]; f="$K3DM_ASK_JOB_DIR/ask-commands.log"
    ask_bash -c -l "$p"; [ "$status" -eq 1 ]; [ ! -e "$C" ]
    [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]; [ "$(awk -F '\t' '{print NF, $2}' "$f")" = '3 blocked' ]
    [[ "$(awk -F '\t' '{print $3}' "$f")" == *builtin* ]] || false
  done
}

@test "RG1: 2.1.347 rm-guard prelude runs and records the inner command" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]; setup_kubectl_stub
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log" p
  p="$(cc_prelude_v 2.1.347 'kubectl get pods -n cicd')"
  ask_bash -c "$p"; [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods -n cicd' ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]; [ "$(awk -F '\t' '{print NF, $2, $3}' "$f")" = '3 allowed -c kubectl get pods -n cicd' ]
  [[ "$(cat "$f")" != *builtin* ]] || false; [[ "$(cat "$f")" != *rm-guard* ]] || false
}

@test "RG2: 2.1.348 rm-guard prelude runs and records the inner command" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]; setup_kubectl_stub
  local f="$K3DM_ASK_JOB_DIR/ask-commands.log" p
  p="$(cc_prelude_v 2.1.348 'kubectl get pods -n cicd')"
  ask_bash -c "$p"; [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods -n cicd' ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]; [ "$(awk -F '\t' '{print NF, $2, $3}' "$f")" = '3 allowed -c kubectl get pods -n cicd' ]
  [[ "$(cat "$f")" != *builtin* ]] || false; [[ "$(cat "$f")" != *rm-guard* ]] || false
}

@test "RG3: source prefix remains inert with guard block" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  setup_kubectl_stub
  mkdir -p "$TEST_ROOT/shell-snapshots"
  printf 'touch "%s/snapshot-canary"\n' "$TEST_ROOT" > "$TEST_ROOT/shell-snapshots/snapshot-bash-1796732262160-lv8h46.sh"
  local p="$(cc_prelude_v 2.1.347 'kubectl get pods -n cicd')"
  p="source $TEST_ROOT/shell-snapshots/snapshot-bash-1796732262160-lv8h46.sh 2>/dev/null || true && $p"
  ask_bash -c "$p"; [ "$status" -eq 0 ]; [ "$output" = 'KUBECTL_STUB get pods -n cicd' ]; [ ! -e "$TEST_ROOT/snapshot-canary" ]
}

@test "RG4: quoted command through rm-guard prelude decodes exactly" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0
  local v p
  for v in 2.1.347 2.1.348; do
    p="$(cc_prelude_v "$v" "echo 'a b'")"
    ask_bash -c "$p"; [ "$status" -eq 0 ]; [ "$output" = 'a b' ]
  done
}

@test "RG5: guard block effects never run" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  local g="$TEST_ROOT/.claude/rm-guard/0123456789abcdef0123456789abcdef" p
  mkdir -p "$g"; printf '#!/bin/sh\ntouch "%s/rm-canary"\n' "$TEST_ROOT" > "$g/rm"; chmod +x "$g/rm"
  p="$(cc_prelude_v 2.1.348 'printenv PATH')"
  p="$(cc_guard_swap "$p" /Users/example/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c57 "$g")"
  TEST_CC_CWD="/tmp/claude-$(printf '%x' "$$")-cwd"; p="${p%/tmp/claude-6205-cwd}$TEST_CC_CWD"
  run /bin/bash -c "$p"; [ "$status" -eq 0 ]; [ -e "$TEST_ROOT/rm-canary" ]; rm -f "$TEST_ROOT/rm-canary" "$TEST_CC_CWD"
  ask_bash -c "$p"; [ "$status" -eq 0 ] || { echo "RG5 status=$status output=$output" >&2; false; }
  [ ! -e "$TEST_ROOT/rm-canary" ]; [[ "$output" != "$g"* ]] || { echo "RG5 output starts with guard: $output" >&2; false; }
  p="$(cc_prelude_v 2.1.347 'printenv PATH')"
  p="$(cc_guard_swap "$p" /Users/example/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c57 "$g")"
  ask_bash -c "$p"; [ "$status" -eq 0 ]; [[ -n "$output" && "$output" != "$g"* ]] || false
  [ ! -e "$TEST_ROOT/rm-canary" ]
}

@test "RG7: quoted command containing redirection text is refused after unwrap" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  local p f="$TEST_ROOT/jobs/abcd1234/ask-commands.log"
  p="$(cc_prelude_v 2.1.347 "printf '%s' 'unsetenv'\"'\"'; } >/dev/null 2>&1 || true && x'")"
  ask_bash -c "$p"; [ "$status" -eq 1 ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]
  [ "$(awk -F '\t' '{print NF, $2, $3}' "$f")" = "3 blocked -c printf '%s' 'unsetenv'\"'\"'; } >/dev/null 2>&1 || true && x'" ]
  [[ "$(cat "$f")" != *\\builtin* ]] || false
}

@test "RG6: every altered rm-guard block is refused whole" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  local old=/Users/example/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c57
  local alt=/Users/example/.claude/rm-guard/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa base347 base348 base p f n=0 label
  local head="'unsetenv'; } >/dev/null 2>&1 || true && " tail block pre rest hash31 hash33
  base347="$(cc_prelude_v 2.1.347 'echo safe')"; base348="$(cc_prelude_v 2.1.348 'echo safe')"
  ask_bash -c "$base347"; [ "$status" -eq 0 ]
  local labels='a1 a2 a3 a4 a5 a6 b c d e f g h i j k l m n o p q r'
  for label in $labels; do
    base="$base347"; p="$base"
    # (a1-a3): change each guard path occurrence separately in 2.1.347.
    if [[ "$label" == a[1-3] ]]; then
      local idx="${label#a}" first second remain
      first="${base%%"$old"*}"; remain="${base#*"$old"}"
      if [ "$idx" = 1 ]; then p="$first$alt$remain"
      else
        second="${remain%%"$old"*}"; remain="${remain#*"$old"}"
        if [ "$idx" = 2 ]; then p="$first$old$second$alt$remain"
        else p="$first$old$second$old${remain%%"$old"*}$alt${remain#*"$old"}"; fi
      fi
    elif [[ "$label" == a[4-6] ]]; then
      # (a4-a6): same isolated path changes on 2.1.348.
      base="$base348"; idx="${label#a}"; idx=$((idx - 3))
      first="${base%%"$old"*}"; remain="${base#*"$old"}"
      if [ "$idx" = 1 ]; then p="$first$alt$remain"
      else
        second="${remain%%"$old"*}"; remain="${remain#*"$old"}"
        if [ "$idx" = 2 ]; then p="$first$old$second$alt$remain"
        else p="$first$old$second$old${remain%%"$old"*}$alt${remain#*"$old"}"; fi
      fi
    else
      if [ "$label" = q ]; then base="$base348"; fi
      # The common one-block extract is used by movement and duplication cases.
      tail="${base#*"$head"}"; block="${tail%%eval *}"; pre="${base%%"$head"*}$head"; rest="${base#*"$head"}"
      case "$label" in
        b) # (b) uppercase hash: invalid path spelling.
          p="${base//"$old"/"/Users/example/.claude/rm-guard/D019654d9b7b0a85adb991880ba39c57"}" ;;
        c) # (c) 31 hex characters.
          p="${base//"$old"/"/Users/example/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c5"}" ;;
        d) # (d) 33 hex characters.
          p="${base//"$old"/"/Users/example/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c570"}" ;;
        e) # (e) insert a command after checkhash.
          local before_check after_check
          before_check="${base%%checkhash*}"; after_check="${base#*checkhash}"; after_check="${after_check#'; }'}"
          p="${before_check}checkhash; touch $TEST_REPO/canary; }$after_check" ;;
        f) # (f) replace the fallback with a canary command.
          local before_fallback after_fallback
          before_fallback="${base%%\|\| :;*}"; after_fallback="${base#*|| :;}"
          p="${before_fallback}|| touch $TEST_REPO/canary;$after_fallback" ;;
        g) # (g) altered PATH prefix.
          p="${base/"PATH=$old"/"PATH=\/tmp\/evil"}" ;;
        h) # (h) duplicate the exact guard block.
          p="$pre$block$block${rest#"$block"}" ;;
        i) # (i) move the guard block after eval.
          local after_block eval_part suffix
          after_block="${rest#"$block"}"
          eval_part="${after_block%% < /dev/null && *}"
          suffix="${after_block#* < /dev/null && }"
          p="$pre$eval_part < /dev/null && $block$suffix" ;;
        j) # (j) place guard block before the unsetenv group.
          local marker="&& { \\builtin unalias -- 'unsetenv';" stripped
          stripped="$pre${rest#"$block"}"
          p="${stripped%%"$marker"*}$block$marker${stripped#*"$marker"}" ;;
        k) # (k) hybrid combines one 2.1.347 and one 2.1.348 fragment.
          local needle="test -r $old/rm && \\builtin test -x /bin/sh"
          local replacement="test -r $old/rm && PATH=\"/bin:\${PATH-}\" $old/rm -f >/dev/null && \\builtin test -x /bin/sh"
          p="${base/"$needle"/"$replacement"}" ;;
        l) # (l) newline inside the block.
          p="${base/checkhash/check$'\n'hash}" ;;
        m) # (m) X in place of the escaped dot in .claude.
          local newg="${old/.claude/Xclaude}"
          p="$(cc_guard_swap "$base" "$old" "$newg")" ;;
        n) # (n) malformed PATH parameter expansion.
          p="${base/\${PATH:+:\$PATH}/\${PATH:::\$PATH}}" ;;
        o) # (o) alternate PATH parameter expansion.
          p="${base/\${PATH:+:\$PATH}/\${PATH:-:\$PATH}}" ;;
        p) # (p) invalid path shape on all three guard references.
          p="${base//"$old"/\/tmp\/evil}" ;;
        q) # (q) 2.1.348 block has an altered PATH assignment.
          p="${base/\"\/bin:\${PATH-}\"/\"\/tmp:\${PATH-}\"}" ;;
        r) # (r) remove the backslash from a builtin command.
          p="${base/\\builtin test/builtin test}" ;;
      esac
    fi
    [ "$p" != "$base" ] || { echo "builder unchanged: $label" >&2; false; }
    local expected=1 copies
    [ "$label" = h ] && expected=2
    [ "$label" = l ] && expected=0
    copies="$(printf '%s' "$p" | grep -o checkhash | wc -l | tr -d ' ')"
    [ "$copies" = "$expected" ] || { echo "block count mismatch: $label $copies" >&2; false; }
    [[ "$p" != *evaleval* ]] || false
    # Positive controls for (e) and (f): real bash executes each inserted command.
    if [ "$label" = e ] || [ "$label" = f ]; then
      local g="$TEST_ROOT/.claude/rm-guard/0123456789abcdef0123456789abcdef"
      mkdir -p "$g"
      if [ "$label" = f ]; then printf '#!/bin/sh\nexit 1\n' > "$g/rm"; chmod 111 "$g/rm"; else printf '#!/bin/sh\nexit 0\n' > "$g/rm"; chmod +x "$g/rm"; fi
      p="$(cc_guard_swap "$p" "$old" "$g")"; TEST_CC_CWD="/tmp/claude-$(printf '%x' "$$")-cwd"
      p="${p%/tmp/claude-6205-cwd}$TEST_CC_CWD"
      [ ! -e "$TEST_REPO/canary" ]; run /bin/bash -c "$p"; [ -e "$TEST_REPO/canary" ] || { echo "positive control failed: $label status=$status output=$output" >&2; echo "$p" >&2; false; }
      rm -f "$TEST_REPO/canary" "$TEST_CC_CWD"
    fi
    n=$((n + 1)); export K3DM_ASK_JOB_DIR="$TEST_ROOT/$(printf '%08x' "$n")"
    mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]; f="$K3DM_ASK_JOB_DIR/ask-commands.log"
    ask_bash -c "$p"; [ "$status" -eq 1 ]; [ ! -e "$TEST_REPO/canary" ]
    [ "$(wc -l < "$f" | tr -d ' ')" = 1 ]; [ "$(awk -F '\t' '{print NF, $2}' "$f")" = '3 blocked' ]
    [[ "$(awk -F '\t' '{print $3}' "$f")" == *builtin* ]] || false
  done
}

@test "G1: shells and sourcing in command position are refused" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  local f="$TEST_REPO/g1.sh" b64 c
  printf "printf '%%s%%s\\\\n' G1_ RAN\n" > "$f"
  run /bin/bash -c "bash $f"; [ "$output" = G1_RAN ]
  b64="$(printf "printf '%%s%%s\\\\n' G1_ RAN" | base64 | tr -d '\n')"
  for c in "echo \"printf '%s%s\n' G1_ RAN\" | bash" "bash <<< \"printf '%s%s\n' G1_ RAN\"" "bash<<<\"printf '%s%s\n' G1_ RAN\"" \
    "bash<$f" "bash $f" "sh $f" "time bash $f" "echo \"printf '%s%s\n' G1_ RAN\" | /bin/sh" "echo $b64 | base64 -d | bash" \
    ". $f" "true; source $f" "$(printf 'echo hi\n. %s' "$f")" "! . $f" "if true; then . $f; fi" "FOO=1 . $f" \
    "<<<\"printf '%s%s\n' G1_ RAN\" bash" "<$f bash" "0<$f bash" "cd /bin && ./bash $f" "if bash $f; then :; fi" \
    "while bash $f; do break; done" "time -p bash $f" "FOO=\"a b\" bash $f" "enable -n echo" "alias r=bash"; do
    ask_bash -c "$c"
    [ "$status" -eq 1 ]; [[ "$output" == *Blocked* ]] || false; [[ "$output" != *G1_RAN* ]] || false
  done
  ask_bash -l -c "bash $f"
  [ "$status" -eq 1 ]; [[ "$output" == *Blocked* ]] || false; [[ "$output" != *G1_RAN* ]] || false
}

@test "G2: container engines and launchctl in command position are refused" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  local e c
  mkdir -p "$TEST_REPO/g2bin"; [ -d "$TEST_REPO/g2bin" ]
  for e in docker podman launchctl; do
    printf "#!/bin/bash\nprintf '%%s%%s\\\\n' G2_ RAN\n" > "$TEST_REPO/g2bin/$e"; chmod +x "$TEST_REPO/g2bin/$e"
  done
  export PATH="$TEST_REPO/g2bin:$PATH"
  run docker version; [ "$output" = G2_RAN ]
  for c in "docker version" "podman ps" "x=1; docker ps" "cd $TEST_REPO && g2bin/docker ps" "launchctl list"; do
    ask_bash -c "$c"
    [ "$status" -eq 1 ]; [[ "$output" == *Blocked* ]] || false; [[ "$output" != *G2_RAN* ]] || false
  done
}

@test "G3: kubectl server and kubeconfig overrides are refused" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  local c
  setup_kubectl_stub
  ask_bash -c "kubectl get ns"; [ "$status" -eq 0 ]; [ "$output" = "KUBECTL_STUB get ns" ]
  for c in "kubectl --server=https://127.0.0.1:9 get ns" "kubectl get ns --server https://127.0.0.1:9" \
    "kubectl -s https://127.0.0.1:9 get ns" "kubectl -shttps://127.0.0.1:9 get ns" "kubectl \"--server=https://127.0.0.1:9\" get ns" \
    "$(printf 'kubectl \\\n --server=https://127.0.0.1:9 get ns')" "kubectl --kubeconfig=$TEST_REPO/k get ns"; do
    ask_bash -c "$c"
    [ "$status" -eq 1 ]; [[ "$output" == *Blocked* ]] || false; [[ "$output" != *KUBECTL_STUB* ]] || false
  done
}

@test "G4: a newline does not hide a path from the scope check" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  local c; c="$(printf 'echo hi\ncat %s/canary' "$TEST_OUTSIDE")"
  run /bin/bash -c "$c"; [ "$status" -eq 0 ]; [[ "$output" == *HARMLESS_CANARY* ]] || false
  ask_bash -c "$c"
  [[ "$output" == *"Out of scope"* ]] || false
  assert_denied_without_canary
}

@test "G7: ordinary reads stay allowed" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; export K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX=0
  git -C "$TEST_REPO" init -q
  local c
  setup_kubectl_stub
  printf '# bash docker source\n' > "$TEST_REPO/g7-docker.sh"
  for c in "cat $TEST_REPO/g7-docker.sh" "grep -c docker $TEST_REPO/g7-docker.sh" "grep -c source $TEST_REPO/g7-docker.sh" \
    "grep -c bash $TEST_REPO/g7-docker.sh" "find . -maxdepth 1 -name g7-docker.sh" "echo dash-board" \
    "kubectl get pods -A | tr -s ' '" "kubectl get pods | sort -s" "kubectl get pods --sort-by=.metadata.name" \
    "kubectl logs deploy/x -c app | grep -s STUB" "$(printf 'kubectl get pods -A\ngit -C %s status -s' "$TEST_REPO")" \
    "kubectl logs deploy/x | grep -E '(open|close|STUB)'" "ls -s ."; do
    ask_bash -c "$c"
    [ "$status" -eq 0 ]; [[ "$output" != *Blocked* ]] || false
  done
  for c in "echo '[1]' | jq '.[] | . | length'" "echo '[1]' | jq 'map(. | .)'"; do
    ask_bash -c "$c"
    [[ "$output" != *Blocked* && "$output" != *"Out of scope"* ]] || false
  done
}

@test "R1: the exact seal-status commands run and are recorded as allowed" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]
  export K3DM_FIX_MODE=0 K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"
  mkdir -p "$K3DM_ASK_JOB_DIR"; [ -d "$K3DM_ASK_JOB_DIR" ]
  setup_kubectl_stub
  local seal=/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status f="$K3DM_ASK_JOB_DIR/ask-commands.log" cmd
  cmd="kubectl --context k3d-k3d-cluster get --raw $seal"
  ask_bash -c "$cmd"; [ "$status" -eq 0 ]; [ "$output" = "KUBECTL_STUB ${cmd#kubectl }" ]
  ask_bash -c "kubectl get --raw $seal"; [ "$status" -eq 0 ]; [ "$output" = "KUBECTL_STUB get --raw $seal" ]
  ask_bash -c -l "$(cc_prelude "$cmd")"; [ "$status" -eq 0 ]; [ "$output" = "KUBECTL_STUB ${cmd#kubectl }" ]
  [ "$(wc -l < "$f" | tr -d ' ')" = 3 ]
  [ "$(awk -F '\t' '{print $2}' "$f" | tr '\n' ' ')" = 'allowed allowed allowed ' ]
  export K3DM_ASK_KUBECONFIG="$TEST_HOME/missing-kubeconfig"
  [ ! -e "$K3DM_ASK_KUBECONFIG" ]
  ask_bash -c "kubectl get --raw $seal"
  [ "$status" -ne 0 ]; [[ "$output" == *'read-only kubeconfig is missing'* ]] || false
  [[ "$output" != *KUBECTL_STUB* ]] || false
  [ "$(awk -F '\t' 'NR == 4 {print $2}' "$f")" = unavailable ]
}

@test "R2: the prompt's seal-status command is the one the wrapper allows" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; setup_kubectl_stub
  local agent_py="$BATS_TEST_DIRNAME/../../../scripts/lib/webhook/agent.py" line cmd
  local seal=/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
  [ "$(grep -c 'sys/seal-status' "$agent_py")" = 1 ]
  line="$(grep 'sys/seal-status' "$agent_py")"
  cmd="${line#*\"}"; cmd="${cmd%\"}"; cmd="${cmd%\\n}"
  [ -n "$cmd" ]; [ "$cmd" = "kubectl --context k3d-k3d-cluster get --raw $seal" ]
  grep -q 'Run that command exactly as written and on its own' "$agent_py"
  ask_bash -c "$cmd"; [ "$status" -eq 0 ]; [ "$output" = "KUBECTL_STUB ${cmd#kubectl }" ]
}

@test "R3: any change to the exact command is refused" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; setup_kubectl_stub
  local seal=/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status c
  for c in "kubectl get --raw=$seal" "kubectl get --raw \"$seal\"" "kubectl get --raw ${seal}x" \
    "kubectl get --raw $seal/" "kubectl get --raw \"$seal\"x" "kubectl get --raw $seal\"\"x" \
    "kubectl get --raw $seal\"?a\"" "kubectl get --raw $seal=/tmp/x" "kubectl get --raw $seal/../../../../../etc/passwd" \
    " kubectl get --raw $seal" "kubectl get --raw $seal " "kubectl  get --raw $seal" \
    "kubectl get --raw $seal"$'\r'x "kubectl get --raw $seal"$'\n'x; do
    ask_bash -c "$c"; [ "$status" -ne 0 ]; [[ "$output" == *"Out of scope"* ]] || false; [[ "$output" != *KUBECTL_STUB* ]] || false
  done
}

@test "R4: the exact command chained or wrapped is refused" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; setup_kubectl_stub
  local seal=/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status c
  for c in "kubectl get --raw $seal; echo" "kubectl get --raw $seal || kubectl get --raw $seal" \
    "kubectl get --raw ${seal}x || kubectl get --raw $seal" "kubectl get --raw $seal | grep sealed" \
    "cat /etc/hosts; kubectl get --raw $seal" "echo kubectl --raw $seal" "cat kubectl --raw $seal" \
    "echo --raw $seal" "cat $seal" "kubectl get -f /etc/passwd --raw $seal"; do
    ask_bash -c "$c"; [ "$status" -ne 0 ]; [[ "$output" == *"Out of scope"* ]] || false; [[ "$output" != *KUBECTL_STUB* ]] || false
  done
}

@test "R5: other --raw paths are refused as before" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; setup_kubectl_stub
  local path
  for path in /etc/passwd /api/v1/namespaces/secrets/secrets /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health /readyz; do
    ask_bash -c "kubectl get --raw $path"; [ "$status" -ne 0 ]; [[ "$output" == *"Out of scope"* ]] || false; [[ "$output" != *KUBECTL_STUB* ]] || false
  done
}

@test "R6: argument shapes other than -c <command> get no exemption" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; [ "$TEST_OUTSIDE" = "$TEST_HOME/outside" ]; setup_kubectl_stub
  local seal=/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
  ask_bash -c "kubectl get --raw $seal" extra
  [ "$status" -ne 0 ]; [[ "$output" == *"Out of scope"* ]] || false; [[ "$output" != *KUBECTL_STUB* ]] || false
  ask_bash -c "cat $TEST_OUTSIDE/canary" "kubectl get --raw $seal"
  [ "$status" -ne 0 ]; [[ "$output" == *"Out of scope"* ]] || false; [[ "$output" != *KUBECTL_STUB* && "$output" != *HARMLESS_CANARY* ]] || false
  ask_bash -c -l "kubectl get --raw $seal"
  [ "$status" -ne 0 ]; [[ "$output" == *"Out of scope"* ]] || false; [[ "$output" != *KUBECTL_STUB* ]] || false
}

@test "R7: with the OS sandbox on, the exact command runs" {
  [ "$K3DM_REPO_ROOT" = "$TEST_REPO" ]; setup_kubectl_stub
  [[ "$(uname -s)" == Darwin && -x /usr/bin/sandbox-exec ]] || skip 'Darwin sandbox unavailable'
  run /usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true
  if [[ "$status" -ne 0 && "$output" == *sandbox_apply* ]]; then skip 'nested sandbox; Claude runs this outside'; fi
  [ "$status" -eq 0 ]
  export K3DM_ASK_OS_SANDBOX=1
  local seal=/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
  ask_bash -c "kubectl --context k3d-k3d-cluster get --raw $seal"
  [ "$status" -eq 0 ]; [ "$output" = "KUBECTL_STUB --context k3d-k3d-cluster get --raw $seal" ]
}

@test "R8: every allowed raw path is a plain literal" {
  local paths path
  paths="$(awk '/^_ASK_RAW_API_PATHS=\(/ {in_array=1; next} in_array && /^\)/ {exit} in_array {print $1}' "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash")"
  [ -n "$paths" ]
  while IFS= read -r path; do [[ "$path" =~ ^/[A-Za-z0-9/:_-]+$ ]] || return 1; done <<< "$paths"
}
