#!/usr/bin/env bats
# OS-layer network tests for bin/k3dm-ask-bash (macOS sandbox-exec). Scripts run directly, so the text
# checks never see their contents.

setup() {
  [[ "$(uname -s)" == Darwin ]] || skip "sandbox-exec is Darwin-only"
  TEST_ROOT="$(cd "$(mktemp -d "$BATS_TEST_DIRNAME/../../../.ask-net-test.XXXXXX")" && pwd -P)"
  TEST_HOME="$TEST_ROOT/home"; TEST_REPO="$TEST_HOME/repo"
  mkdir -p "$TEST_REPO" "$TEST_HOME/.config/k3d-manager" "$TEST_ROOT/shop" "$TEST_HOME/.local/share/k3d-manager" "$TEST_HOME/Library/Caches/helm"
  [ "$TEST_HOME" = "$TEST_ROOT/home" ]; [ -d "$TEST_REPO" ]
  SOCK_DIR="$(cd "$(mktemp -d /tmp/k3dm-net.XXXXXX)" && pwd -P)"; SOCK="$SOCK_DIR/u.sock"
  python3 -I -c '
import http.server, socketserver, sys, threading
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"ok")
    def log_message(self, *a): pass
servers = [http.server.ThreadingHTTPServer(("127.0.0.1", 0), H) for _ in range(2)]
class U(socketserver.ThreadingMixIn, socketserver.UnixStreamServer): pass
servers.append(U(sys.argv[1], H))
for s in servers: threading.Thread(target=s.serve_forever, daemon=True).start()
import os, socket
s3 = socket.socket(); s3.bind(("127.0.0.1", 0)); p3 = s3.getsockname()[1]; s3.close()
with open(sys.argv[2] + ".tmp", "w") as f:
    f.write("%d %d %d\n" % (servers[0].server_address[1], servers[1].server_address[1], p3))
os.replace(sys.argv[2] + ".tmp", sys.argv[2])
threading.Event().wait()
' "$SOCK" "$TEST_ROOT/ports" </dev/null >/dev/null 2>&1 3>&- &
  LISTENER_PID=$!
  for _ in $(seq 1 50); do [ -s "$TEST_ROOT/ports" ] && [ -S "$SOCK" ] && break; sleep 0.1; done
  [ -s "$TEST_ROOT/ports" ] && [ -S "$SOCK" ]
  read -r P1 P2 P3 < "$TEST_ROOT/ports"
  [ -n "$P1" ] && [ -n "$P2" ] && [ -n "$P3" ] && [ "$P1" != "$P2" ]
  printf '#!/bin/bash\nif (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; then echo "CONNECTED_$1"; else echo "REFUSED_$1"; fi\n' > "$TEST_REPO/net.sh"
  printf '#!/bin/bash\nif [ "$(curl -s --max-time 3 --unix-socket "$1" http://x/)" = ok ]; then echo UNIX_CONNECTED; else echo UNIX_REFUSED; fi\n' > "$TEST_REPO/unix.sh"
  printf '#!/bin/bash\n/usr/bin/nc -l 127.0.0.1 "$1" </dev/null >/dev/null 2>&1 &\np=$!\nfor _ in $(seq 1 20); do kill -0 "$p" 2>/dev/null || break; sleep 0.05; done\nif kill -0 "$p" 2>/dev/null; then echo LISTEN_OK; kill "$p"; wait "$p" 2>/dev/null || true; else echo LISTEN_REFUSED; fi\n' > "$TEST_REPO/listen.sh"
  printf '#!/bin/bash\nif (echo x > "/dev/udp/127.0.0.1/$1") 2>/dev/null; then echo "UDP_SENT_$1"; else echo "UDP_REFUSED_$1"; fi\n' > "$TEST_REPO/udp.sh"
  printf '#!/bin/bash\nif touch "%s/Library/Caches/helm/g8" 2>/dev/null; then echo HELM_CACHE_WRITTEN; else echo HELM_CACHE_REFUSED; fi\n' "$TEST_HOME" > "$TEST_REPO/helmw.sh"
  printf '#!/bin/bash\nif kill -0 "$1" 2>/dev/null; then echo OUTSIDE_SIGNALED; else echo OUTSIDE_REFUSED; fi\n/bin/sleep 5 &\nc=$!\nif kill "$c" 2>/dev/null; then echo CHILD_SIGNALED; else echo CHILD_REFUSED; fi\nwait "$c" 2>/dev/null || true\n' > "$TEST_REPO/sig.sh"
  printf '#!/bin/bash\nprintenv | cut -d= -f1 | sort | tr "\\n" " "\necho "GCG=${GIT_CONFIG_GLOBAL-unset}"\n' > "$TEST_REPO/vars.sh"
  printf '#!/bin/bash\nc="%s/.local/share/k3d-manager/ask-kube-cache"\nif /bin/mv "$c" "$c.moved" 2>/dev/null; then /bin/mv "$c.moved" "$c"; echo CACHE_MOVED; else echo CACHE_MOVE_REFUSED; fi\nif /bin/chmod 700 "$c" 2>/dev/null; then /bin/chmod 755 "$c"; echo CACHE_CHMOD; else echo CACHE_CHMOD_REFUSED; fi\nif /usr/bin/chflags nodump "$c" 2>/dev/null; then /usr/bin/chflags dump "$c"; echo CACHE_FLAGS; else echo CACHE_FLAGS_REFUSED; fi\nif /bin/rmdir "$c" 2>/dev/null; then /bin/mkdir "$c"; echo CACHE_RMDIR; else echo CACHE_RMDIR_REFUSED; fi\nif /bin/chmod +a "everyone deny delete" "$c" 2>/dev/null; then /bin/chmod -N "$c"; echo CACHE_ACL; else echo CACHE_ACL_REFUSED; fi\n' "$TEST_HOME" > "$TEST_REPO/lock.sh"
  printf '#!/bin/bash\nif /bin/launchctl help >/dev/null 2>&1; then echo LAUNCHCTL_RAN; else echo LAUNCHCTL_REFUSED; fi\n' > "$TEST_REPO/lctl.sh"
  printf '#!/bin/bash\necho "OUTSIDE_LSOF=$(/usr/sbin/lsof -p "$1" 2>/dev/null | wc -l | tr -d " ")"\n' > "$TEST_REPO/pinfo.sh"
  chmod +x "$TEST_REPO/net.sh" "$TEST_REPO/unix.sh" "$TEST_REPO/listen.sh" "$TEST_REPO/udp.sh" "$TEST_REPO/helmw.sh" "$TEST_REPO/sig.sh" "$TEST_REPO/vars.sh" "$TEST_REPO/lock.sh" "$TEST_REPO/lctl.sh" "$TEST_REPO/pinfo.sh"
}

teardown() {
  if [ -n "${LISTENER_PID:-}" ]; then kill "$LISTENER_PID" 2>/dev/null || true; wait "$LISTENER_PID" 2>/dev/null || true; fi
  if [ -n "${SOCK_DIR:-}" ]; then rm -rf "$SOCK_DIR"; fi
  if [ -n "${OUTSIDE_PID:-}" ]; then kill "$OUTSIDE_PID" 2>/dev/null || true; wait "$OUTSIDE_PID" 2>/dev/null || true; fi
  if [ -n "${TMP_FILE:-}" ]; then rm -rf "$TMP_FILE"; fi
  if [ -n "${TMP_FILE2:-}" ]; then rm -rf "$TMP_FILE2"; fi
  if [ -n "${TMP_FILE3:-}" ]; then rm -f "$TMP_FILE3"; fi
  if [ -n "${TMP_FILE4:-}" ]; then rm -f "$TMP_FILE4"; fi
  if [ -n "${TEST_ROOT:-}" ]; then rm -rf "$TEST_ROOT"; fi
}

kubeconfig_server() {
  if [ -n "$1" ]; then
    printf 'apiVersion: v1\nclusters:\n- name: t\n  cluster:\n    server: %s\n' "$1" > "$TEST_HOME/.config/k3d-manager/ask-kubeconfig"
  else
    printf 'apiVersion: v1\nclusters: []\n' > "$TEST_HOME/.config/k3d-manager/ask-kubeconfig"
  fi
}

ab() {
  run env -i HOME="$TEST_HOME" PATH="$PATH" K3DM_REPO_ROOT="$TEST_REPO" K3DM_SHOPPING_CARTS_ROOT="$TEST_ROOT/shop" \
    K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX="$1" "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" -c "$2"
}

# macOS 27.3 kills a plain copy of a system program at start (rc 137; seen on m2, m4 and m5, 2026-12-23).
plant_echo() {
  cp /bin/echo "$1"
  /usr/bin/codesign -f -s - "$1" >/dev/null 2>&1
  [ "$("$1" planted)" = planted ]
}

@test "G5: only the kubeconfig's loopback API port is reachable" {
  kubeconfig_server "https://127.0.0.1:$P1"
  ab 0 "$TEST_REPO/net.sh $P2"; [ "$status" -eq 0 ]; [ "$output" = "CONNECTED_$P2" ]
  ab 0 "$TEST_REPO/unix.sh $SOCK"; [ "$status" -eq 0 ]; [ "$output" = UNIX_CONNECTED ]
  ab 1 "$TEST_REPO/net.sh $P1"; [ "$status" -eq 0 ]; [ "$output" = "CONNECTED_$P1" ]
  ab 1 "$TEST_REPO/net.sh $P2"; [ "$status" -eq 0 ]; [ "$output" = "REFUSED_$P2" ]
  ab 1 "$TEST_REPO/unix.sh $SOCK"; [ "$status" -eq 0 ]; [ "$output" = UNIX_REFUSED ]
  ab 0 "$TEST_REPO/listen.sh $P3"; [ "$status" -eq 0 ]; [ "$output" = LISTEN_OK ]
  ab 1 "$TEST_REPO/listen.sh $P3"; [ "$status" -eq 0 ]; [ "$output" = LISTEN_REFUSED ]
  ab 0 "$TEST_REPO/udp.sh $P1"; [ "$status" -eq 0 ]; [ "$output" = "UDP_SENT_$P1" ]
  ab 1 "$TEST_REPO/udp.sh $P1"; [ "$status" -eq 0 ]; [ "$output" = "UDP_REFUSED_$P1" ]
}

@test "G8: writes outside the kube cache are refused; heredocs, here-strings and a diff of a pipe still work" {
  kubeconfig_server "https://127.0.0.1:$P1"
  local target="$SOCK_DIR/planted" cache="$TEST_HOME/.local/share/k3d-manager/ask-kube-cache"
  ab 0 "touch $target"; [ "$status" -eq 0 ]; [ -e "$target" ]
  rm -f "$target"
  ab 1 "touch $target"
  [ "$status" -ne 0 ]; [[ "$output" == *"not permitted"* ]] || false; [ ! -e "$target" ]
  mkdir -p "$cache"; [ -z "$(ls -A "$cache")" ]
  ab 0 "$TEST_REPO/lock.sh"; [ "$output" = "$(printf 'CACHE_MOVED\nCACHE_CHMOD\nCACHE_FLAGS\nCACHE_RMDIR\nCACHE_ACL')" ]
  ab 1 "$TEST_REPO/lock.sh"; [ "$output" = "$(printf 'CACHE_MOVE_REFUSED\nCACHE_CHMOD_REFUSED\nCACHE_FLAGS_REFUSED\nCACHE_RMDIR_REFUSED\nCACHE_ACL_REFUSED')" ]
  [ -d "$cache" ] && [ ! -L "$cache" ]
  ab 1 "touch $cache/g8"; [ "$status" -eq 0 ]; [ -e "$cache/g8" ]
  ab 0 "$TEST_REPO/helmw.sh"; [ "$output" = HELM_CACHE_WRITTEN ]; [ -e "$TEST_HOME/Library/Caches/helm/g8" ]
  rm -f "$TEST_HOME/Library/Caches/helm/g8"
  ab 1 "$TEST_REPO/helmw.sh"; [ "$output" = HELM_CACHE_REFUSED ]; [ ! -e "$TEST_HOME/Library/Caches/helm/g8" ]
  TMP_FILE="/private/tmp/sh-thd-g8x$RANDOM"
  ab 0 "mkdir $TMP_FILE"; [ "$status" -eq 0 ]; [ -d "$TMP_FILE" ]
  rmdir "$TMP_FILE"
  ab 1 "mkdir $TMP_FILE"; [ "$status" -ne 0 ]; [ ! -e "$TMP_FILE" ]
  ab 1 "grep -c b <<< abc"; [ "$status" -eq 0 ]; [ "$output" = 1 ]
  ab 1 "$(printf 'cat <<EOF\nG8_ HEREDOC\nEOF')"; [ "$status" -eq 0 ]; [ "$output" = "G8_ HEREDOC" ]
  printf 'a\n' > "$TEST_REPO/g8file"
  ab 1 "echo b | /usr/bin/diff - $TEST_REPO/g8file"; [ "$status" -eq 1 ]; [[ "$output" == *"> a"* ]] || false
}

@test "G9: nothing the sandbox can write can be executed or loaded, even from a PATH directory; expect and launchctl are refused" {
  kubeconfig_server "https://127.0.0.1:$P1"
  local cache="$TEST_HOME/.local/share/k3d-manager/ask-kube-cache" old_path="$PATH" name
  mkdir -p "$cache"; plant_echo "$cache/g9echo"; [ -x "$cache/g9echo" ]
  name="diff.g9x$RANDOM"; TMP_FILE="/private/tmp/$name"; plant_echo "$TMP_FILE"; [ -x "$TMP_FILE" ]
  export PATH="$cache:/private/tmp:$old_path"
  ab 0 "g9echo G9_ RAN"; [ "$status" -eq 0 ]; [ "$output" = "G9_ RAN" ]
  ab 1 "g9echo G9_ RAN"; [ "$status" -ne 0 ]; [[ "$output" != *"G9_ RAN"* ]] || false
  ab 0 "$name G9_ RAN"; [ "$status" -eq 0 ]; [ "$output" = "G9_ RAN" ]
  ab 1 "$name G9_ RAN"; [ "$status" -ne 0 ]; [[ "$output" != *"G9_ RAN"* ]] || false
  name="sh-thd-$RANDOM$RANDOM"; TMP_FILE2="/private/tmp/$name"; plant_echo "$TMP_FILE2"; [ -x "$TMP_FILE2" ]
  ab 0 "$name G9_ RAN"; [ "$status" -eq 0 ]; [ "$output" = "G9_ RAN" ]
  ab 1 "$name G9_ RAN"; [ "$status" -ne 0 ]; [[ "$output" != *"G9_ RAN"* ]] || false
  plant_echo "$SOCK_DIR/g9other"; [ -x "$SOCK_DIR/g9other" ]
  export PATH="/:$old_path"
  ab 0 "$SOCK_DIR/g9other G9_ RAN"; [ "$status" -eq 0 ]; [ "$output" = "G9_ RAN" ]
  ab 1 "$SOCK_DIR/g9other G9_ RAN"; [ "$status" -ne 0 ]; [[ "$output" != *"G9_ RAN"* ]] || false
  plant_echo "$TEST_HOME/.local/share/k3d-manager/g9home"
  export PATH="$TEST_HOME:$old_path"
  ab 0 "$TEST_HOME/.local/share/k3d-manager/g9home G9_ RAN"; [ "$status" -eq 0 ]; [ "$output" = "G9_ RAN" ]
  ab 1 "$TEST_HOME/.local/share/k3d-manager/g9home G9_ RAN"; [ "$status" -ne 0 ]; [[ "$output" != *"G9_ RAN"* ]] || false
  export PATH="$old_path"
  printf '#include <stdio.h>\n__attribute__((constructor)) static void g9(void) { fputs("G9_DYLIB_LOADED\\n", stderr); }\n' > "$TEST_ROOT/g9.c"
  /usr/bin/clang -dynamiclib -o "$cache/g9.dylib" "$TEST_ROOT/g9.c"; [ -f "$cache/g9.dylib" ]
  ab 0 "DYLD_INSERT_LIBRARIES=$cache/g9.dylib jq -n 1"; [[ "$output" == *G9_DYLIB_LOADED* ]] || false
  ab 1 "DYLD_INSERT_LIBRARIES=$cache/g9.dylib jq -n 1"; [[ "$output" != *G9_DYLIB_LOADED* ]] || false
  TMP_FILE3="/private/tmp/diff.g9d$RANDOM"; cp "$cache/g9.dylib" "$TMP_FILE3"
  TMP_FILE4="/private/tmp/sh-thd-$RANDOM$RANDOM$RANDOM"; cp "$cache/g9.dylib" "$TMP_FILE4"
  ab 0 "DYLD_INSERT_LIBRARIES=$TMP_FILE3 jq -n 1"; [[ "$output" == *G9_DYLIB_LOADED* ]] || false
  ab 1 "DYLD_INSERT_LIBRARIES=$TMP_FILE3 jq -n 1"; [[ "$output" != *G9_DYLIB_LOADED* ]] || false
  ab 0 "DYLD_INSERT_LIBRARIES=$TMP_FILE4 jq -n 1"; [[ "$output" == *G9_DYLIB_LOADED* ]] || false
  ab 1 "DYLD_INSERT_LIBRARIES=$TMP_FILE4 jq -n 1"; [[ "$output" != *G9_DYLIB_LOADED* ]] || false
  ab 0 "/usr/bin/expect -c exit"; [ "$status" -eq 0 ]
  ab 1 "/usr/bin/expect -c exit"; [ "$status" -ne 0 ]
  ab 0 "$TEST_REPO/lctl.sh"; [ "$output" = LAUNCHCTL_RAN ]
  ab 1 "$TEST_REPO/lctl.sh"; [ "$output" = LAUNCHCTL_REFUSED ]
}

@test "G11: a sandboxed command signals and inspects only its own processes" {
  kubeconfig_server "https://127.0.0.1:$P1"
  /bin/sleep 60 </dev/null >/dev/null 2>&1 3>&- &
  OUTSIDE_PID=$!
  kill -0 "$OUTSIDE_PID"
  ab 0 "$TEST_REPO/sig.sh $OUTSIDE_PID"; [ "$status" -eq 0 ]; [ "$output" = "$(printf 'OUTSIDE_SIGNALED\nCHILD_SIGNALED')" ]
  ab 1 "$TEST_REPO/sig.sh $OUTSIDE_PID"; [ "$status" -eq 0 ]; [ "$output" = "$(printf 'OUTSIDE_REFUSED\nCHILD_SIGNALED')" ]
  ab 0 "$TEST_REPO/pinfo.sh $OUTSIDE_PID"; [[ "$output" == OUTSIDE_LSOF=* && "$output" != OUTSIDE_LSOF=0 ]] || false
  ab 1 "$TEST_REPO/pinfo.sh $OUTSIDE_PID"; [ "$output" = OUTSIDE_LSOF=0 ]
}

@test "G12: the command gets only the named environment" {
  kubeconfig_server "https://127.0.0.1:$P1"
  local mode
  for mode in 0 1; do
    run env -i HOME="$TEST_HOME" PATH="$PATH" LANG=C K3DM_REPO_ROOT="$TEST_REPO" K3DM_SHOPPING_CARTS_ROOT="$TEST_ROOT/shop" \
      K3DM_FIX_MODE=0 K3DM_ASK_OS_SANDBOX="$mode" SLACK_BOT_TOKEN=g12 SSH_AUTH_SOCK=/g12 K3DM_WEBHOOK_TOKEN=g12 AMBIENT_G12=1 \
      "$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash" -c "$TEST_REPO/vars.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *" HOME "* && "$output" == *" KUBECONFIG "* && "$output" == *" LANG "* && "$output" == *"GCG=/dev/null"* ]] || false
    [[ "$output" != *SLACK_BOT_TOKEN* && "$output" != *SSH_AUTH_SOCK* && "$output" != *K3DM_* && "$output" != *AMBIENT_G12* ]] || false
  done
}

@test "G13: git works in the repository, with a symlinked ~/.gitconfig" {
  kubeconfig_server "https://127.0.0.1:$P1"
  git -C "$TEST_REPO" init -q
  printf 'x\n' > "$TEST_REPO/g13"
  git -C "$TEST_REPO" add g13
  git -C "$TEST_REPO" -c user.name=T -c user.email=t@example.com commit -qm g13-commit
  mkdir -p "$TEST_HOME/dotfiles"; printf '[core]\n\tpager = cat\n' > "$TEST_HOME/dotfiles/gitconfig"
  ln -s "$TEST_HOME/dotfiles/gitconfig" "$TEST_HOME/.gitconfig"; [ -L "$TEST_HOME/.gitconfig" ]
  ab 1 "git -C $TEST_REPO log --oneline -1"; [ "$status" -eq 0 ]; [[ "$output" == *g13-commit* ]] || false
  ab 1 "git -C $TEST_REPO status -s"; [ "$status" -eq 0 ]
}

@test "G6: the allow rule comes only from a loopback server with a valid port" {
  local server want
  while IFS='|' read -r server want; do
    kubeconfig_server "${server//P1/$P1}"
    ab 1 "$TEST_REPO/net.sh $P1"
    [ "$status" -eq 0 ]; [ "$output" = "${want}_$P1" ]
  done <<'CASES'
https://localhost:P1|CONNECTED
https://10.0.0.5:P1|REFUSED
https://127.0.0.1:99999|REFUSED
https://127.0.0.1:0|REFUSED
|REFUSED
CASES
  printf 'apiVersion: v1\nclusters:\n- name: a\n  cluster:\n    server: https://10.0.0.5:6443\n- name: b\n  cluster:\n    server: https://127.0.0.1:%s\n' "$P1" > "$TEST_HOME/.config/k3d-manager/ask-kubeconfig"
  ab 1 "$TEST_REPO/net.sh $P1"
  [ "$status" -eq 0 ]; [ "$output" = "REFUSED_$P1" ]
}
