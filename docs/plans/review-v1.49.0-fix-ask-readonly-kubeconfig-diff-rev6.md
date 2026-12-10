# Blind review brief — v1.49.0 P1 /ask read-only kubeconfig: rev 6 delta

**Status:** REVIEW BRIEF — 2026-12-07 · reviewer: Neon (`gemini-4-neon-high`), blind; high risk (security control)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only. The diff below is NOT on the branch yet (uncommitted worker tree); it is inlined in full.
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "Approve all 3 (Recommended)" (P1 rev 4 intents; this review is the spec's required "Neon blind review of the diff before landing")
**Role:** review — change no files, run no kubectl, codex, sandbox-exec against real HOME paths, or network command; your last message is the review. Do not read other reviewers' output.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-fix-ask-readonly-kubeconfig.md`, `bin/k3dm-ask-bash`, `scripts/lib/webhook/agent.py`, `scripts/lib/webhook/proc.py`, `scripts/lib/webhook/make_targets.py`, `scripts/lib/webhook/config.py` | read only |

## What to review

This is a focused pass on the rev 6 change to the implementation of `docs/plans/v1.49.0-fix-ask-readonly-kubeconfig.md`
(read its Rev 6 table and Change 5i on the branch). The first block below is the rev 5 → rev 6 delta; the second is the
full production diff for context. The hub is macOS (BSD userland), runs the webhook under launchd, and macOS refuses a
nested `sandbox-exec`.

Report only problems of severity HIGH or above, unless a lower one is introduced by the rev 6 delta itself:

1. Is the rev 6 delta correct and complete for what its table says?
2. **The one question for the whole diff:** by any route, can the codex login copy (`auth.json` copied into a codex run
   folder) outlive the ask, or be read by a Claude `/ask` or by another codex ask? Consider crashes, early returns,
   exceptions in cleanup, the sweep, locked or flagged folders, timestamps, links, and every path any profile grants.
3. Did rev 6 break fail-closed behaviour or normal /ask use on the hub?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.

## Rev 5 → rev 6 delta (production)

```diff
--- a/scripts/lib/webhook/agent.py
+++ b/scripts/lib/webhook/agent.py
@@ -218,7 +218,7 @@
             st = entry.stat(follow_symlinks=False)
         except OSError:
             continue
-        if stat.S_ISDIR(st.st_mode) and now - st.st_mtime > _CODEX_RUN_MAX_AGE:
+        if stat.S_ISDIR(st.st_mode) and (now - st.st_mtime > _CODEX_RUN_MAX_AGE or st.st_mtime > now + 60):
             _remove_codex_root(entry.path)
 
 
@@ -242,7 +242,7 @@
     except OSError:
         return None
     try:
-        for sub in ("home", "out", "tmp"):
+        for sub in ("home", "out", "tmp", "cache"):
             (root / sub).mkdir(mode=0o700)
         for name in ("auth.json", "config.toml"):
             src = source / name
@@ -273,26 +273,19 @@
 def _codex_sandbox_profile(codex_root, ask_kubeconfig):
     if not _ask_safe_grant(os.environ.get("CODEX_HOME") or str(Path.home() / ".codex")):
         return ""
-    if not _ask_safe_grant(os.path.dirname(_ask_kube_cache_dir())):
-        return ""
-    try:
-        os.makedirs(_ask_kube_cache_dir(), mode=0o700, exist_ok=True)
-    except OSError:
-        return ""
-    grants = [_ask_safe_grant(REPO_ROOT), _ask_safe_grant(ask_kubeconfig), _ask_safe_grant(codex_root),
-              _ask_safe_grant(_ask_kube_cache_dir())]
+    grants = [_ask_safe_grant(REPO_ROOT), _ask_safe_grant(ask_kubeconfig), _ask_safe_grant(codex_root)]
     if not all(grants):
         return ""
     home = os.path.realpath(str(Path.home()))
-    repo, kube, root, cache = grants
+    repo, kube, root = grants
     return (
         "(version 1)\n(allow default)\n(deny file-write*)\n"
         f'(deny file-read* (subpath "{home}"))\n'
-        f'(allow file-read* (subpath "{repo}") (literal "{kube}") (subpath "{root}") (subpath "{cache}"))\n'
-        f'(allow file-write* (subpath "{root}") (subpath "{cache}") (literal "/dev/null") (literal "/dev/tty") '
+        f'(allow file-read* (subpath "{repo}") (literal "{kube}") (subpath "{root}"))\n'
+        f'(allow file-write* (subpath "{root}") (literal "/dev/null") (literal "/dev/tty") '
         '(literal "/dev/dtracehelper") (regex #"^/dev/fd/") (regex #"^/dev/ttys"))\n'
         "(deny file-write-flags file-write-acl job-creation appleevent-send lsopen user-preference-write)\n"
-        f"(allow file-read-metadata {_ask_metadata_ancestors([repo, kube, root, cache])})\n"
+        f"(allow file-read-metadata {_ask_metadata_ancestors([repo, kube, root])})\n"
     )
 
 
@@ -998,7 +991,7 @@
                        "--dangerously-bypass-approvals-and-sandbox", "--output-last-message", str(_codex_last),
                        _codex_prompt]
                 env = {**os.environ, **_ask_env, "CODEX_HOME": str(_codex_root / "home"),
-                       "TMPDIR": str(_codex_root / "tmp") + "/"}
+                       "TMPDIR": str(_codex_root / "tmp") + "/", "KUBECACHEDIR": str(_codex_root / "cache")}
             else:
                 _codex_last = job_dir / "codex_last_message.txt"
                 cmd = ["codex", "exec", "--skip-git-repo-check", "--output-last-message", str(_codex_last),
@@ -1032,6 +1025,8 @@
         except Exception as exc:
             _finish(f"❌ *{agent} error:* {exc}", status="failed")
     finally:
-        if _codex_root is not None:
-            _remove_codex_root(_codex_root)
-        _ask_semaphore.release()
+        try:
+            if _codex_root is not None:
+                _remove_codex_root(_codex_root)
+        finally:
+            _ask_semaphore.release()
--- a/bin/k3dm-ask-bash
+++ b/bin/k3dm-ask-bash
@@ -278,8 +278,8 @@
 if LC_ALL=C grep -q '[^ -~]' <<< "$_ASK_KUBECONFIG_FILE"; then
   _deny_scope "$_ASK_KUBECONFIG"
 fi
-_ask_lc_file="$(printf '%s/' "$_ASK_KUBECONFIG_FILE" | tr '[:upper:]' '[:lower:]')"
-_ask_lc_home="$(printf '%s' "$_HOME_CANON" | tr '[:upper:]' '[:lower:]')"
+_ask_lc_file="$(printf '%s/' "$_ASK_KUBECONFIG_FILE" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
+_ask_lc_home="$(printf '%s' "$_HOME_CANON" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
 for _ask_protected in .kube .config/argocd .ssh .aws .gnupg .config/gh .docker .k3dm library/keychains; do
   case "$_ask_lc_file" in
     "${_ask_lc_home}/${_ask_protected}/"*) _deny_scope "$_ASK_KUBECONFIG" ;;
--- a/bin/k3dm-ask-kubeconfig
+++ b/bin/k3dm-ask-kubeconfig
@@ -45,12 +45,13 @@
   "$HOME"/*) ;;
   *) echo 'Unsafe output path' >&2; exit 1 ;;
 esac
-if LC_ALL=C grep -q '[^ -~]' <<< "${out#"$HOME"/}"; then
+if [[ "$out" == *$'\n'* ]]; then echo 'Unsafe output path' >&2; exit 1; fi
+if LC_ALL=C grep -q '[^ -~]' <<< "$out"; then
   echo 'Unsafe output path' >&2
   exit 1
 fi
 for protected in .kube .config/argocd .ssh .aws .gnupg .config/gh .docker .k3dm library/keychains; do
-  case "$(printf '%s/' "${out#"$HOME"/}" | tr '[:upper:]' '[:lower:]')" in
+  case "$(printf '%s/' "${out#"$HOME"/}" | LC_ALL=C tr '[:upper:]' '[:lower:]')" in
     "$protected"/*) echo 'Unsafe output path' >&2; exit 1 ;;
   esac
 done
```

## Full production diff (context)

```diff
diff --git a/Makefile b/Makefile
index 78bd221b..45f1bdfd 100644
--- a/Makefile
+++ b/Makefile
@@ -2609,3 +2609,13 @@ promote-authority-enrol:
 
 promote-authority-status:
 	@bin/k3dm-promote-authority status
+
+.PHONY: ask-readonly-apply ask-readonly-refresh ask-readonly-status
+ask-readonly-apply: ## Apply the /ask read-only RBAC (hub operator)
+	./bin/k3dm-ask-kubeconfig apply
+
+ask-readonly-refresh: ## Refresh the /ask read-only kubeconfig
+	./bin/k3dm-ask-kubeconfig refresh
+
+ask-readonly-status: ## Show the /ask read-only kubeconfig status
+	./bin/k3dm-ask-kubeconfig status
diff --git a/bin/k3dm-ask-bash b/bin/k3dm-ask-bash
index 834f30a1..a6504601 100755
--- a/bin/k3dm-ask-bash
+++ b/bin/k3dm-ask-bash
@@ -163,9 +163,13 @@ _DIAG_PATHS=(
 
 _canon() {
   local candidate="$1" resolved
-  if resolved="$(realpath -m -- "$candidate" 2>/dev/null)"; then
+  if resolved="$(realpath -m -- "$candidate" 2>/dev/null && printf '\034')"; then
+    resolved="${resolved%$'\034'}"
+    resolved="${resolved%$'\n'}"
     printf '%s\n' "$resolved"
-  elif [[ -e "$candidate" ]] && resolved="$(realpath -- "$candidate" 2>/dev/null)"; then
+  elif [[ -e "$candidate" ]] && resolved="$(realpath -- "$candidate" 2>/dev/null && printf '\034')"; then
+    resolved="${resolved%$'\034'}"
+    resolved="${resolved%$'\n'}"
     printf '%s\n' "$resolved"
   elif [[ ! "$candidate" =~ (^|/)\.\.(/|$) ]]; then
     printf '%s\n' "$candidate"
@@ -175,11 +179,17 @@ _canon() {
 }
 
 _profile_path() {
-  local path="$1"
-  if [[ "$path" == *\"* || "$path" == *\\* ]]; then
+  local path="$1" resolved
+  if [[ "$path" == *\"* || "$path" == *\\* || "$path" == *$'\n'* ]]; then
     _deny_scope "$path"
   fi
-  _canon "$path"
+  resolved="$(_canon "$path" && printf '\034')" || return 1
+  resolved="${resolved%$'\034'}"
+  resolved="${resolved%$'\n'}"
+  if [[ "$resolved" == *\"* || "$resolved" == *\\* || "$resolved" == *$'\n'* ]]; then
+    _deny_scope "$path"
+  fi
+  printf '%s\n' "$resolved"
 }
 
 _CMD="$*"
@@ -231,24 +241,67 @@ _HOME_CANON="$(_profile_path "$HOME")" || _deny_scope "$HOME"
 _REPO_CANON="$(_profile_path "$K3DM_REPO")" || _deny_scope "$K3DM_REPO"
 _SHOPPING_CANON="$(_profile_path "$SHOPPING_CARTS_ROOT")" || _deny_scope "$SHOPPING_CARTS_ROOT"
 _LOCAL_DATA="$(_profile_path "$HOME/.local/share/k3d-manager")" || _deny_scope "$HOME/.local/share/k3d-manager"
-_KUBE="$(_profile_path "$HOME/.kube")" || _deny_scope "$HOME/.kube"
-_ARGOCD="$(_profile_path "$HOME/.config/argocd")" || _deny_scope "$HOME/.config/argocd"
 _HELM="$(_profile_path "$HOME/.config/helm")" || _deny_scope "$HOME/.config/helm"
 _HELM_PREFS="$(_profile_path "$HOME/Library/Preferences/helm")" || _deny_scope "$HOME/Library/Preferences/helm"
 _HELM_CACHE="$(_profile_path "$HOME/Library/Caches/helm")" || _deny_scope "$HOME/Library/Caches/helm"
 _GITCONFIG="$(_profile_path "$HOME/.gitconfig")" || _deny_scope "$HOME/.gitconfig"
 _GIT_CONFIG="$(_profile_path "$HOME/.config/git")" || _deny_scope "$HOME/.config/git"
-_KUBE_CACHE="$(_profile_path "$HOME/.kube/cache")" || _deny_scope "$HOME/.kube/cache"
+_ASK_KUBECONFIG="${K3DM_ASK_KUBECONFIG:-${HOME}/.config/k3d-manager/ask-kubeconfig}"
+if [[ "$_ASK_KUBECONFIG" != /* || -L "$_ASK_KUBECONFIG" ]]; then
+  _deny_scope "$_ASK_KUBECONFIG"
+fi
+_ASK_KUBECONFIG_FILE="$(_profile_path "$_ASK_KUBECONFIG")" || _deny_scope "$_ASK_KUBECONFIG"
+case "$_ASK_KUBECONFIG" in
+  "$HOME"/*) _ask_expect="${_HOME_CANON}${_ASK_KUBECONFIG#"$HOME"}" ;;
+  /tmp/*|/var/*) if [[ "$(uname -s)" == "Darwin" ]]; then _ask_expect="/private$_ASK_KUBECONFIG"; else _ask_expect="$_ASK_KUBECONFIG"; fi ;;
+  *) _ask_expect="$_ASK_KUBECONFIG" ;;
+esac
+if [[ -e "$_ASK_KUBECONFIG" && "$_ASK_KUBECONFIG_FILE" != "$_ask_expect" ]] || [[ "$_ASK_KUBECONFIG_FILE" == "$_HOME_CANON" ]]; then
+  _deny_scope "$_ASK_KUBECONFIG"
+fi
+if [[ -L "$HOME/.local/share/k3d-manager" ]]; then
+  _deny_scope "$HOME/.local/share/k3d-manager"
+fi
+_ASK_KUBE_CACHE_DIR="${HOME}/.local/share/k3d-manager/ask-kube-cache"
+if [[ -e "$HOME/.local/share/k3d-manager" ]]; then
+  [[ "$_LOCAL_DATA" == "${_HOME_CANON}/.local/share/k3d-manager" ]] || _deny_scope "$HOME/.local/share/k3d-manager"
+  if [[ -L "$_ASK_KUBE_CACHE_DIR" ]]; then
+    _deny_scope "$_ASK_KUBE_CACHE_DIR"
+  fi
+  mkdir -p -- "$_ASK_KUBE_CACHE_DIR" 2>/dev/null || true
+fi
+_ASK_KUBE_CACHE="${_HOME_CANON}/.local/share/k3d-manager/ask-kube-cache"
+if [[ -d "$_ASK_KUBE_CACHE_DIR" ]]; then
+  _ask_cache_real="$(_profile_path "$_ASK_KUBE_CACHE_DIR")" || _deny_scope "$_ASK_KUBE_CACHE_DIR"
+  [[ "$_ask_cache_real" == "$_ASK_KUBE_CACHE" ]] || _deny_scope "$_ASK_KUBE_CACHE_DIR"
+fi
+if LC_ALL=C grep -q '[^ -~]' <<< "$_ASK_KUBECONFIG_FILE"; then
+  _deny_scope "$_ASK_KUBECONFIG"
+fi
+_ask_lc_file="$(printf '%s/' "$_ASK_KUBECONFIG_FILE" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
+_ask_lc_home="$(printf '%s' "$_HOME_CANON" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
+for _ask_protected in .kube .config/argocd .ssh .aws .gnupg .config/gh .docker .k3dm library/keychains; do
+  case "$_ask_lc_file" in
+    "${_ask_lc_home}/${_ask_protected}/"*) _deny_scope "$_ASK_KUBECONFIG" ;;
+  esac
+done
+export KUBECONFIG="$_ASK_KUBECONFIG_FILE"
+export KUBECACHEDIR="$_ASK_KUBE_CACHE"
+_kubectl_word='(^|[^[:alnum:]_])kubectl([^[:alnum:]_]|$)'
+if [[ "$CMD" =~ $_kubectl_word ]] && [[ ! -f "$_ASK_KUBECONFIG_FILE" || ! -s "$_ASK_KUBECONFIG_FILE" || ! -r "$_ASK_KUBECONFIG_FILE" ]]; then
+  echo "❌ kubectl is unavailable: the /ask read-only kubeconfig is missing (operator: make ask-readonly-apply && make ask-readonly-refresh)." >&2
+  exit 1
+fi
 
 _profile="(version 1)
 (allow default)
 (deny file-read* file-write* (subpath \"$_HOME_CANON\"))
 (allow file-read* (subpath \"$_REPO_CANON\") (subpath \"$_SHOPPING_CANON\")
-                  (subpath \"$_LOCAL_DATA\") (subpath \"$_KUBE\")
-                  (subpath \"$_ARGOCD\") (subpath \"$_HELM\")
+                  (subpath \"$_LOCAL_DATA\") (literal \"$_ASK_KUBECONFIG_FILE\")
+                  (subpath \"$_HELM\")
                   (subpath \"$_HELM_PREFS\") (subpath \"$_HELM_CACHE\")
                   (literal \"$_GITCONFIG\") (subpath \"$_GIT_CONFIG\"))
-(allow file-write* (subpath \"$_KUBE_CACHE\") (subpath \"$_HELM_CACHE\"))
+(allow file-write* (subpath \"$_ASK_KUBE_CACHE\") (subpath \"$_HELM_CACHE\"))
 (deny process-exec (regex #\"/(python[0-9.]*|Python|perl[0-9.]*|ruby[0-9.]*|node|deno|bun|osascript|php[0-9.]*|lua[0-9.]*|tclsh[0-9.]*|Rscript|gdb|lldb)\$\"))"
 
 if [[ "$(uname -s)" == "Darwin" && "${K3DM_ASK_OS_SANDBOX:-1}" != "0" ]]; then
diff --git a/scripts/lib/webhook/agent.py b/scripts/lib/webhook/agent.py
index 6d2009c0..15034f65 100644
--- a/scripts/lib/webhook/agent.py
+++ b/scripts/lib/webhook/agent.py
@@ -3,7 +3,12 @@
 
 import os
 import re
+import shutil
+import stat
 import threading
+import time
+import unicodedata
+import sys
 from pathlib import Path
 
 from webhook.config import (
@@ -41,6 +46,268 @@ _ask_semaphore = threading.Semaphore(2)
 _hostinger_collector_lock = threading.Lock()
 _HOSTINGER_COLLECT_TIMEOUT = 120
 
+_ASK_KUBECONFIG_MAX_AGE = 12 * 3600
+_ASK_KUBECONFIG_REFRESH_TIMEOUT = 60
+_ask_kubeconfig_lock = threading.Lock()
+_ASK_PROTECTED = (".kube", ".config/argocd", ".ssh", ".aws", ".gnupg", ".config/gh", ".docker", ".k3dm", "Library/Keychains")
+_CODEX_OUTPUT_MAX = 1_000_000
+
+
+def _ask_kubeconfig_path():
+    return os.environ.get("K3DM_ASK_KUBECONFIG") or str(Path.home() / ".config" / "k3d-manager" / "ask-kubeconfig")
+
+
+def _ask_kube_cache_dir():
+    return str(Path.home() / ".local" / "share" / "k3d-manager" / "ask-kube-cache")
+
+
+def _ask_kubeconfig_usable(path):
+    try:
+        return (not path.is_symlink()) and path.is_file() and path.stat().st_size > 0 and os.access(path, os.R_OK)
+    except OSError:
+        return False
+
+
+def _ask_kubeconfig_fresh(path):
+    try:
+        return _ask_kubeconfig_usable(path) and (time.time() - path.stat().st_mtime) < _ASK_KUBECONFIG_MAX_AGE
+    except OSError:
+        return False
+
+
+def _ask_safe_grant(path):
+    path = str(path)
+    if not os.path.isabs(path):
+        return ""
+    home_raw = os.path.normpath(str(Path.home()))
+    home = os.path.realpath(home_raw)
+    raw = os.path.normpath(path)
+    if raw == home_raw or raw.startswith(home_raw + os.sep):
+        raw = home + raw[len(home_raw):]
+    elif sys.platform == "darwin" and any(raw == p or raw.startswith(p + os.sep) for p in ("/tmp", "/var")):
+        raw = "/private" + raw
+    real = os.path.realpath(path)
+    if real != raw or real == os.sep or any(c in real for c in '"\\\n'):
+        return ""
+    lreal = unicodedata.normalize("NFKC", real).casefold()
+    lhome = unicodedata.normalize("NFKC", home).casefold()
+    if lreal == lhome or lhome.startswith(lreal + os.sep):
+        return ""
+    for name in _ASK_PROTECTED:
+        protected = os.path.join(lhome, unicodedata.normalize("NFKC", name).casefold())
+        if lreal == protected or lreal.startswith(protected + os.sep) or protected.startswith(lreal + os.sep):
+            return ""
+    return real
+
+
+
+def _ensure_ask_kubeconfig():
+    raw = _ask_kubeconfig_path()
+    safe = _ask_safe_grant(raw)
+    if not safe or any(not 0x20 <= ord(char) <= 0x7E for char in safe):
+        _LOG.warning("ask kubeconfig path refused")
+        return ""
+    path = Path(safe)
+    if not _ask_kubeconfig_fresh(path):
+        with _ask_kubeconfig_lock:
+            if not _ask_kubeconfig_fresh(path):
+                try:
+                    rc, _out, timed_out = _spawn_capture_text(
+                        [str(Path(REPO_ROOT) / "bin" / "k3dm-ask-kubeconfig"), "refresh"],
+                        timeout=_ASK_KUBECONFIG_REFRESH_TIMEOUT,
+                    )
+                except OSError as exc:
+                    _LOG.warning("ask kubeconfig refresh spawn failed err=%s", type(exc).__name__)
+                else:
+                    if rc != 0 or timed_out:
+                        _LOG.warning("ask kubeconfig refresh failed rc=%s timed_out=%s", rc, timed_out)
+    return safe if _ask_kubeconfig_usable(path) else ""
+
+
+def _ask_os_sandbox_enabled():
+    return sys.platform == "darwin" and os.environ.get("K3DM_ASK_OS_SANDBOX", "1") != "0"
+
+
+
+
+_CODEX_RUN_MAX_AGE = 3600
+
+
+def _codex_runs_dir():
+    return Path.home() / ".config" / "k3d-manager" / "codex-runs"
+
+
+def _remove_codex_root(root):
+    def _unlock_and_remove(path):
+        try:
+            if not stat.S_ISDIR(os.lstat(path).st_mode):
+                return
+            os.chmod(path, 0o700, follow_symlinks=False)
+            root_fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
+        except OSError:
+            return
+
+        def _open_parts(parts):
+            fd = os.dup(root_fd)
+            try:
+                for name in parts:
+                    child = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
+                    os.close(fd)
+                    fd = child
+                return fd
+            except OSError:
+                os.close(fd)
+                raise
+
+        stack = [((), False)]
+        try:
+            while stack:
+                parts, visited = stack.pop()
+                if visited:
+                    if parts:
+                        try:
+                            parent = _open_parts(parts[:-1])
+                            try:
+                                os.rmdir(parts[-1], dir_fd=parent)
+                            finally:
+                                os.close(parent)
+                        except OSError:
+                            pass
+                    continue
+                try:
+                    fd = _open_parts(parts)
+                except OSError:
+                    continue
+                try:
+                    names = os.listdir(fd)
+                    stack.append((parts, True))
+                    for name in names:
+                        try:
+                            st = os.stat(name, dir_fd=fd, follow_symlinks=False)
+                            if stat.S_ISDIR(st.st_mode):
+                                os.chmod(name, 0o700, dir_fd=fd, follow_symlinks=False)
+                                stack.append((parts + (name,), False))
+                            else:
+                                os.unlink(name, dir_fd=fd)
+                        except OSError:
+                            continue
+                except OSError:
+                    pass
+                finally:
+                    os.close(fd)
+        finally:
+            os.close(root_fd)
+        try:
+            os.rmdir(path)
+        except OSError:
+            pass
+
+    _unlock_and_remove(str(root))
+    if os.path.lexists(root):
+        _LOG.warning("codex run folder not removed")
+
+
+def _sweep_codex_runs(parent):
+    now = time.time()
+    try:
+        entries = list(os.scandir(parent))
+    except OSError:
+        return
+    for entry in entries:
+        try:
+            st = entry.stat(follow_symlinks=False)
+        except OSError:
+            continue
+        if stat.S_ISDIR(st.st_mode) and (now - st.st_mtime > _CODEX_RUN_MAX_AGE or st.st_mtime > now + 60):
+            _remove_codex_root(entry.path)
+
+
+def _prepare_codex_home(job_id):
+    if not re.fullmatch(r"[A-Za-z0-9_-]+", str(job_id)):
+        return None
+    parent = _codex_runs_dir()
+    source = Path(os.environ.get("CODEX_HOME") or (Path.home() / ".codex"))
+    if not _ask_safe_grant(str(parent.parent)) or not _ask_safe_grant(str(source)):
+        return None
+    try:
+        parent.mkdir(mode=0o700, parents=True, exist_ok=True)
+    except OSError:
+        return None
+    if parent.is_symlink() or not _ask_safe_grant(str(parent)):
+        return None
+    _sweep_codex_runs(parent)
+    root = parent / str(job_id)
+    try:
+        root.mkdir(mode=0o700)
+    except OSError:
+        return None
+    try:
+        for sub in ("home", "out", "tmp", "cache"):
+            (root / sub).mkdir(mode=0o700)
+        for name in ("auth.json", "config.toml"):
+            src = source / name
+            if src.is_symlink() or not src.is_file():
+                if name == "auth.json":
+                    raise OSError("codex login missing")
+                continue
+            dst = root / "home" / name
+            shutil.copyfile(src, dst, follow_symlinks=False)
+            os.chmod(dst, 0o600)
+    except OSError:
+        _remove_codex_root(root)
+        return None
+    return root
+
+
+def _ask_metadata_ancestors(paths):
+    seen = []
+    for p in paths:
+        d = p
+        while d != os.sep:
+            d = os.path.dirname(d)
+            if d not in seen:
+                seen.append(d)
+    return " ".join(f'(literal "{d}")' for d in seen)
+
+
+def _codex_sandbox_profile(codex_root, ask_kubeconfig):
+    if not _ask_safe_grant(os.environ.get("CODEX_HOME") or str(Path.home() / ".codex")):
+        return ""
+    grants = [_ask_safe_grant(REPO_ROOT), _ask_safe_grant(ask_kubeconfig), _ask_safe_grant(codex_root)]
+    if not all(grants):
+        return ""
+    home = os.path.realpath(str(Path.home()))
+    repo, kube, root = grants
+    return (
+        "(version 1)\n(allow default)\n(deny file-write*)\n"
+        f'(deny file-read* (subpath "{home}"))\n'
+        f'(allow file-read* (subpath "{repo}") (literal "{kube}") (subpath "{root}"))\n'
+        f'(allow file-write* (subpath "{root}") (literal "/dev/null") (literal "/dev/tty") '
+        '(literal "/dev/dtracehelper") (regex #"^/dev/fd/") (regex #"^/dev/ttys"))\n'
+        "(deny file-write-flags file-write-acl job-creation appleevent-send lsopen user-preference-write)\n"
+        f"(allow file-read-metadata {_ask_metadata_ancestors([repo, kube, root])})\n"
+    )
+
+
+def _read_codex_output(out_dir):
+    try:
+        dfd = os.open(str(out_dir), os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
+    except OSError:
+        return None
+    try:
+        fd = os.open("last_message.txt", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dfd)
+    except OSError:
+        os.close(dfd)
+        return None
+    try:
+        if not stat.S_ISREG(os.fstat(fd).st_mode):
+            return None
+        return os.read(fd, _CODEX_OUTPUT_MAX).decode("utf-8", "replace")
+    finally:
+        os.close(fd)
+        os.close(dfd)
+
+
 
 class AIResult(str):
     """String-compatible model result with safe outcome metadata."""
@@ -413,12 +680,13 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
     )
     claude_system = (
         "You are a Kubernetes troubleshooting assistant with read-only cluster access. "
-        "Available kubectl contexts:\n"
-        "  - k3d-k3d-cluster: local k3d cluster (Vault, ArgoCD, Istio, ESO, Keycloak)\n"
-        "  - ubuntu-k3s: remote k3s on ACG EC2 (shopping-cart apps, PostgreSQL, Redis, RabbitMQ)\n\n"
+        "Available kubectl context:\n"
+        "  - k3d-k3d-cluster: local k3d cluster (Vault, ArgoCD, Istio, ESO, Keycloak); it is the only context and the "
+        "credential is read-only: Secrets and ConfigMaps are not readable, and ubuntu-k3s (ACG) and ubuntu-hostinger "
+        "are not reachable from /ask.\n\n"
         f"{_scope}\n\n"
         "ALLOWED diagnostic tools — use freely, no permission needed:\n"
-        "  kubectl get/describe/logs/top/events (any context, any namespace)\n"
+        "  kubectl get/describe/logs/top/events (k3d-k3d-cluster, any namespace)\n"
         "  grep, sed, awk, cut, sort, uniq, wc, head, tail, cat, diff, jq, python3\n"
         "  dig, nslookup, ping, ss, netstat\n"
         "  git log/diff/show/status (read-only)\n\n"
@@ -441,7 +709,7 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
         "unrelated to the question. Limit to 2 observations maximum.\n"
         "Pod-state rule: if you notice a pod not in Running/Completed state "
         "(ContainerCreating, CrashLoopBackOff, Pending, Error, OOMKilled), run "
-        "`kubectl describe pod <name> -n <namespace> --context <ctx>` first and include "
+        "`kubectl describe pod <name> -n <namespace> --context k3d-k3d-cluster` first and include "
         "the Events section in the BODY. Never guess the cause from status alone."
     )
 
@@ -449,6 +717,7 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
         _finish("⏳ Two agent asks are already running — try again in a moment.", status="failed")
         return
 
+    _codex_root = None
     try:
         commands.set_status(job_dir, "running", kind="in_process")
         _ctx_block = (
@@ -555,6 +824,19 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
 
         env = None
         _observe = False
+        _ask_kubeconfig = _ensure_ask_kubeconfig()
+        if not _ask_kubeconfig:
+            _finish(
+                "❌ /ask has no read-only kubeconfig for the hub, so it did not run. "
+                "Operator: run `make ask-readonly-apply` then `make ask-readonly-refresh` on the hub.",
+                status="failed",
+            )
+            return
+        _ask_env = {
+            "K3DM_ASK_KUBECONFIG": _ask_kubeconfig,
+            "KUBECONFIG": _ask_kubeconfig,
+            "KUBECACHEDIR": _ask_kube_cache_dir(),
+        }
         if agent == "claude":
             filing = _is_filing_request(question)
             fixing = _fix_mode_enabled(question, role)
@@ -569,20 +851,17 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
             today = datetime.date.today().isoformat()
 
             _fix_rules = (
-                "ALLOWED FIX OPERATIONS:\n"
-                "1. Run `make fix-list` first to see all available fix targets.\n"
-                "2. Prefer make fix-* targets over raw kubectl for named, safe operations:\n"
-                "   - make fix-restart APP=<deployment> NS=<namespace>   (restart + wait)\n"
-                "   - make fix-delete-pod APP=<label> NS=<namespace>     (force pod restart)\n"
-                "   - make fix-sync APP=<argocd-app>                     (argocd sync + 120s)\n"
-                "   - make fix-force-sync APP=<argocd-app>               (force sync + 180s)\n"
-                "   - make fix-eso-refresh                               (ESO ClusterSecretStore)\n"
-                "   - make fix-status NS=<namespace>                     (node + pod status)\n"
-                "3. Raw kubectl fallback (only if no make target fits):\n"
-                "   - kubectl rollout restart deployment/<name> -n <namespace> --context <ctx>\n"
-                "   - kubectl delete pod <name> -n <namespace> --context <ctx>\n"
-                "   - argocd app sync <app> --server localhost:8080 --insecure\n"
-                "All other kubectl/helm/argocd write operations remain blocked by the sandbox.\n"
+                "FIX REQUESTS: you cannot change the cluster. Your kubectl credential is read-only and hub-only.\n"
+                "1. Investigate with read-only commands. You may run `make fix-list` to see the fix targets.\n"
+                "2. Do not run any other make fix-* target, kubectl write, helm or argocd command; they fail.\n"
+                "3. Reply with exactly one repair command for the operator to run in Slack, for example:\n"
+                "   /k3dm make fix-restart APP=<deployment> NS=<namespace> FIX_CONTEXT=k3d-k3d-cluster\n"
+                "   /k3dm make fix-sync APP=<argocd-app>\n"
+                "   /k3dm make fix-eso-refresh FIX_CONTEXT=k3d-k3d-cluster\n"
+                "   fix-restart, fix-eso-refresh and fix-delete-pod need FIX_CONTEXT=k3d-k3d-cluster (they default to ubuntu-k3s, ACG);\n"
+                "   fix-sync and fix-force-sync take no FIX_CONTEXT (they act through the hub ArgoCD).\n"
+                "   (fix-delete-pod and fix-force-sync need an admin and a confirmation.)\n"
+                "4. Say what the command will change and how to check that it worked.\n"
             ) if fixing else (
                 "RULES: Read-only kubectl commands only for investigation. "
                 "No kubectl/helm/argocd write operations.\n"
@@ -590,21 +869,21 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
 
             _filing_instructions = (
                 "FILING INSTRUCTIONS (complete after investigation"
-                + (" and fix" if fixing else "") + "):\n"
+                + (" and fix proposal" if fixing else "") + "):\n"
                 f"1. Create docs/issues/{today}-<kebab-slug>.md using the Write tool:\n"
                 "   ```\n"
                 f"   # Issue: <descriptive title>\n\n"
                 f"   **Date:** {today}\n"
                 "   **Component:** <affected component>\n"
-                f"   **Status:** {'Fixed' if fixing else 'Open'}\n\n"
+                f"   **Status:** {'Fix proposed' if fixing else 'Open'}\n\n"
                 "   ## Symptom\n"
                 "   <what was observed — error messages, pod states, log lines>\n\n"
                 "   ## Investigation\n"
                 "   <what kubectl commands revealed>\n\n"
                 "   ## Root Cause\n"
                 "   <identified or suspected cause>\n\n"
-                + ("   ## Fix Applied\n"
-                   "   <exact commands run and what they changed>\n\n" if fixing else
+                + ("   ## Fix Proposed\n"
+                   "   <the exact /k3dm make fix-* command for the operator, and what it will change>\n\n" if fixing else
                    "   ## Workaround\n"
                    "   <immediate workaround if any, otherwise 'None'>\n\n"
                    "   ## Fix Required\n"
@@ -626,9 +905,10 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
                     + " assistant"
                     + (" with the ability to file issue reports" if filing else "")
                     + ".\n"
-                    "Available kubectl contexts:\n"
-                    "  - k3d-k3d-cluster: local k3d cluster (Vault, ArgoCD, Istio, ESO, Keycloak)\n"
-                    "  - ubuntu-k3s: remote k3s on ACG EC2 (shopping-cart apps, PostgreSQL, Redis, RabbitMQ)\n\n"
+                    "Available kubectl context:\n"
+                    "  - k3d-k3d-cluster: local k3d cluster (Vault, ArgoCD, Istio, ESO, Keycloak); it is the only context and the "
+                    "credential is read-only: Secrets and ConfigMaps are not readable, and ubuntu-k3s (ACG) and ubuntu-hostinger "
+                    "are not reachable from /ask.\n\n"
                     f"{_scope}\n\n"
                     + _fix_rules
                     + ("\n" + _filing_instructions if filing else "")
@@ -665,6 +945,7 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
                 "SHELL": str(Path(sandbox_bin) / "bash"),
                 "K3DM_REPO_ROOT": REPO_ROOT,
                 "K3DM_SHOPPING_CARTS_ROOT": SHOPPING_CARTS_ROOT,
+                **_ask_env,
                 "K3DM_FIX_MODE": "1" if fixing else "0",
             }
         else:
@@ -690,7 +971,7 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
                 "unrelated to the question. Limit to 2 observations maximum.\n"
                 "Pod-state rule: if you notice a pod not in Running/Completed state "
                 "(ContainerCreating, CrashLoopBackOff, Pending, Error, OOMKilled), run "
-                "`kubectl describe pod <name> -n <namespace> --context <ctx>` first and include "
+                "`kubectl describe pod <name> -n <namespace> --context k3d-k3d-cluster` first and include "
                 "the Events section in the BODY. Never guess the cause from status alone."
             )
             user_prompt = (
@@ -698,10 +979,24 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
                 if thread_context else
                 f"---USER QUESTION START---\n{question}\n---USER QUESTION END---"
             )
-            _codex_last = job_dir / "codex_last_message.txt"
-            cmd = ["codex", "exec", "--skip-git-repo-check",
-                   "--output-last-message", str(_codex_last),
-                   f"{codex_system}\n\n{user_prompt}"]
+            _codex_prompt = f"{codex_system}\n\n{user_prompt}"
+            if _ask_os_sandbox_enabled():
+                _codex_root = _prepare_codex_home(job_id)
+                _profile = _codex_sandbox_profile(_codex_root, _ask_kubeconfig) if _codex_root else ""
+                if not _profile or not os.access("/usr/bin/sandbox-exec", os.X_OK):
+                    _finish("❌ /ask could not sandbox codex, so it did not run.", status="failed")
+                    return
+                _codex_last = _codex_root / "out" / "last_message.txt"
+                cmd = ["/usr/bin/sandbox-exec", "-p", _profile, "codex", "exec", "--skip-git-repo-check",
+                       "--dangerously-bypass-approvals-and-sandbox", "--output-last-message", str(_codex_last),
+                       _codex_prompt]
+                env = {**os.environ, **_ask_env, "CODEX_HOME": str(_codex_root / "home"),
+                       "TMPDIR": str(_codex_root / "tmp") + "/", "KUBECACHEDIR": str(_codex_root / "cache")}
+            else:
+                _codex_last = job_dir / "codex_last_message.txt"
+                cmd = ["codex", "exec", "--skip-git-repo-check", "--output-last-message", str(_codex_last),
+                       _codex_prompt]
+                env = {**os.environ, **_ask_env}
             timeout = 120
             _observe = True
 
@@ -711,10 +1006,15 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
                 _finish(f"❌ *{agent}* timed out after {timeout}s — try a more specific question", status="failed")
                 return
             if agent == "codex":
-                try:
-                    raw = _codex_last.read_text()
-                except OSError:
-                    pass
+                if _codex_root is not None:
+                    text = _read_codex_output(_codex_root / "out")
+                    if text is not None:
+                        raw = text
+                else:
+                    try:
+                        raw = _codex_last.read_text()
+                    except OSError:
+                        pass
             answer = _ANSI.sub("", raw).strip() or f"No output from {agent}."
             if _observe:
                 answer, filed = _parse_gemini_observations(answer)
@@ -725,4 +1025,8 @@ def _run_cluster_ask(job_id, agent, question, response_url, thread_ts=None, max_
         except Exception as exc:
             _finish(f"❌ *{agent} error:* {exc}", status="failed")
     finally:
-        _ask_semaphore.release()
+        try:
+            if _codex_root is not None:
+                _remove_codex_root(_codex_root)
+        finally:
+            _ask_semaphore.release()
diff --git a/bin/k3dm-ask-kubeconfig b/bin/k3dm-ask-kubeconfig
new file mode 100755
index 00000000..ba21c61a
--- /dev/null
+++ b/bin/k3dm-ask-kubeconfig
@@ -0,0 +1,94 @@
+#!/usr/bin/env bash
+set -euo pipefail
+
+REPO_ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
+_TMP=""
+trap '[[ -n "${_TMP:-}" ]] && rm -f -- "$_TMP"' EXIT
+if [[ $# -ne 1 ]] || [[ "$1" != apply && "$1" != refresh && "$1" != status ]]; then
+  echo "Usage: $0 apply|refresh|status" >&2
+  exit 2
+fi
+out="${K3DM_ASK_KUBECONFIG:-$HOME/.config/k3d-manager/ask-kubeconfig}"
+if [[ "$1" == status ]]; then
+  if [[ -L "$out" ]]; then state=symlink
+  elif [[ ! -e "$out" ]]; then state=missing
+  elif [[ ! -f "$out" || ! -r "$out" ]]; then state=not-a-file
+  elif [[ ! -s "$out" ]]; then state=empty
+  else
+    mode="$(stat -c %a -- "$out" 2>/dev/null || stat -f %Lp -- "$out")"
+    mtime="$(stat -c %Y -- "$out" 2>/dev/null || stat -f %m -- "$out")"
+    echo "$out: present mode=$mode age=$(($(date +%s) - mtime))s"
+    exit 0
+  fi
+  echo "$out: $state"
+  exit 0
+fi
+ctx="${K3DM_ASK_HUB_CONTEXT:-k3d-k3d-cluster}"
+ctx_pattern='^k3d-[A-Za-z0-9-]+$'
+if [[ "$ctx" != k3d-k3d-cluster ]] && { [[ -z "${K3DM_ASK_HUB_CONTEXT:-}" ]] || [[ ! "$ctx" =~ $ctx_pattern ]]; }; then
+  echo 'Invalid hub context' >&2
+  exit 2
+fi
+if [[ "$1" == apply ]]; then
+  kubectl --context "$ctx" apply -f "$REPO_ROOT/scripts/etc/ask-readonly/rbac.yaml"
+  exit 0
+fi
+dir="$(dirname -- "$out")"
+if [[ "$out" != /* || "$out" == */ || -L "$out" || -d "$out" || -L "$dir" ]] || { [[ -e "$out" ]] && [[ ! -f "$out" ]]; }; then
+  echo 'Unsafe output path' >&2
+  exit 1
+fi
+case "$out/" in
+  *"/../"*|*"/./"*|*"//"*) echo 'Unsafe output path' >&2; exit 1 ;;
+esac
+case "$out" in
+  "$HOME"/*) ;;
+  *) echo 'Unsafe output path' >&2; exit 1 ;;
+esac
+if [[ "$out" == *$'\n'* ]]; then echo 'Unsafe output path' >&2; exit 1; fi
+if LC_ALL=C grep -q '[^ -~]' <<< "$out"; then
+  echo 'Unsafe output path' >&2
+  exit 1
+fi
+for protected in .kube .config/argocd .ssh .aws .gnupg .config/gh .docker .k3dm library/keychains; do
+  case "$(printf '%s/' "${out#"$HOME"/}" | LC_ALL=C tr '[:upper:]' '[:lower:]')" in
+    "$protected"/*) echo 'Unsafe output path' >&2; exit 1 ;;
+  esac
+done
+d="$dir"
+while [[ "$d" != "$HOME" && "$d" == "$HOME"/* ]]; do
+  if [[ -L "$d" ]]; then
+    echo 'Unsafe output path' >&2
+    exit 1
+  fi
+  d="$(dirname -- "$d")"
+done
+umask 077
+mkdir -p -- "$dir"
+chmod 700 "$dir"
+set +x
+server="$(kubectl --context "$ctx" config view --raw --minify -o 'jsonpath={.clusters[0].cluster.server}')"
+ca="$(kubectl --context "$ctx" config view --raw --minify -o 'jsonpath={.clusters[0].cluster.certificate-authority-data}')"
+if [[ -z "$ca" ]]; then
+  ca_file="$(kubectl --context "$ctx" config view --raw --minify -o 'jsonpath={.clusters[0].cluster.certificate-authority}')"
+  [[ -f "$ca_file" && -r "$ca_file" ]] || { echo 'Invalid CA file' >&2; exit 1; }
+  ca="$(base64 < "$ca_file" | tr -d '\r\n')"
+fi
+server_pattern="^https://[^[:space:]\"']+$"
+ca_pattern='^[A-Za-z0-9+/=]+$'
+token_pattern='^[A-Za-z0-9._-]+$'
+[[ "$server" =~ $server_pattern && "$ca" =~ $ca_pattern ]] || { echo 'Invalid cluster data' >&2; exit 1; }
+token="$(kubectl --context "$ctx" -n ask-readonly create token ask-readonly --duration="${K3DM_ASK_KUBE_DURATION:-24h}")"
+[[ "$token" =~ $token_pattern ]] || { echo 'Invalid token' >&2; exit 1; }
+_TMP="$(mktemp "${out}.tmp.XXXXXX")"
+printf 'apiVersion: v1\nkind: Config\nclusters:\n- name: %s\n  cluster:\n    server: %s\n    certificate-authority-data: %s\nusers:\n- name: ask-readonly\n  user:\n    token: %s\ncontexts:\n- context:\n    cluster: %s\n    user: ask-readonly\n  name: %s\ncurrent-context: %s\n' "$ctx" "$server" "$ca" "$token" "$ctx" "$ctx" "$ctx" > "$_TMP"
+chmod 600 "$_TMP"
+pods_ans="$(KUBECONFIG="$_TMP" kubectl --context "$ctx" --request-timeout=10s auth can-i get pods -A 2>/dev/null || true)"
+secrets_ans="$(KUBECONFIG="$_TMP" kubectl --context "$ctx" --request-timeout=10s auth can-i get secrets -A 2>/dev/null || true)"
+delete_ans="$(KUBECONFIG="$_TMP" kubectl --context "$ctx" --request-timeout=10s auth can-i delete pods -A 2>/dev/null || true)"
+[[ "$pods_ans" == yes ]] || { echo 'pods check failed' >&2; exit 1; }
+[[ "$secrets_ans" == no ]] || { echo 'secrets check failed' >&2; exit 1; }
+[[ "$delete_ans" == no ]] || { echo 'delete check failed' >&2; exit 1; }
+mv -f -- "$_TMP" "$out"
+_TMP=""
+echo "ask kubeconfig written: $out"
diff --git a/scripts/etc/ask-readonly/rbac.yaml b/scripts/etc/ask-readonly/rbac.yaml
new file mode 100644
index 00000000..11d20d1f
--- /dev/null
+++ b/scripts/etc/ask-readonly/rbac.yaml
@@ -0,0 +1,201 @@
+apiVersion: v1
+kind: Namespace
+metadata:
+  name: ask-readonly
+  labels:
+    app.kubernetes.io/part-of: k3d-manager
+---
+apiVersion: v1
+kind: ServiceAccount
+metadata:
+  name: ask-readonly
+  namespace: ask-readonly
+automountServiceAccountToken: false
+---
+apiVersion: rbac.authorization.k8s.io/v1
+kind: ClusterRole
+metadata:
+  name: ask-readonly
+rules:
+- apiGroups:
+  - ''
+  resources:
+  - namespaces
+  - nodes
+  - pods
+  - pods/log
+  - pods/status
+  - events
+  - services
+  - endpoints
+  - persistentvolumeclaims
+  - persistentvolumes
+  - resourcequotas
+  - limitranges
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - apps
+  resources:
+  - deployments
+  - statefulsets
+  - daemonsets
+  - replicasets
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - batch
+  resources:
+  - jobs
+  - cronjobs
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - networking.k8s.io
+  resources:
+  - ingresses
+  - networkpolicies
+  - ingressclasses
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - autoscaling
+  resources:
+  - horizontalpodautoscalers
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - policy
+  resources:
+  - poddisruptionbudgets
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - discovery.k8s.io
+  resources:
+  - endpointslices
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - events.k8s.io
+  resources:
+  - events
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - metrics.k8s.io
+  resources:
+  - pods
+  - nodes
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - storage.k8s.io
+  resources:
+  - storageclasses
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - argoproj.io
+  resources:
+  - applications
+  - applicationsets
+  - appprojects
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - external-secrets.io
+  resources:
+  - externalsecrets
+  - clustersecretstores
+  - secretstores
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - networking.istio.io
+  resources:
+  - virtualservices
+  - gateways
+  - destinationrules
+  - serviceentries
+  verbs:
+  - get
+  - list
+  - watch
+- apiGroups:
+  - security.istio.io
+  resources:
+  - authorizationpolicies
+  - peerauthentications
+  - requestauthentications
+  verbs:
+  - get
+  - list
+  - watch
+---
+apiVersion: rbac.authorization.k8s.io/v1
+kind: ClusterRoleBinding
+metadata:
+  name: ask-readonly
+roleRef:
+  apiGroup: rbac.authorization.k8s.io
+  kind: ClusterRole
+  name: ask-readonly
+subjects:
+- kind: ServiceAccount
+  name: ask-readonly
+  namespace: ask-readonly
+---
+apiVersion: rbac.authorization.k8s.io/v1
+kind: Role
+metadata:
+  name: ask-vault-seal-status
+  namespace: secrets
+rules:
+- apiGroups:
+  - ''
+  resources:
+  - services/proxy
+  resourceNames:
+  - vault
+  - vault:8200
+  verbs:
+  - get
+---
+apiVersion: rbac.authorization.k8s.io/v1
+kind: RoleBinding
+metadata:
+  name: ask-vault-seal-status
+  namespace: secrets
+roleRef:
+  apiGroup: rbac.authorization.k8s.io
+  kind: Role
+  name: ask-vault-seal-status
+subjects:
+- kind: ServiceAccount
+  name: ask-readonly
+  namespace: ask-readonly
diff --git a/docs/howto/ask-readonly-kubeconfig.md b/docs/howto/ask-readonly-kubeconfig.md
new file mode 100644
index 00000000..04070b7e
--- /dev/null
+++ b/docs/howto/ask-readonly-kubeconfig.md
@@ -0,0 +1,7 @@
+# Read-only kubeconfig for /ask
+
+Every /ask agent uses a short-lived read-only hub credential. The operator applies its RBAC with `make ask-readonly-apply`, then creates the credential with `make ask-readonly-refresh`; `make ask-readonly-status` reports its state. After a hub rebuild, run `make ask-readonly-refresh` again to pick up the new API address. Deploy first, then apply and refresh promptly: /ask fails closed until the credential exists.
+
+Fix requests diagnose the problem and propose a `/k3dm make fix-…` command for the operator to run. The model cannot make cluster changes with this credential.
+
+The model can read its own short-lived token and pod logs, which may contain sensitive information. The Vault proxy rule permits unauthenticated GET requests on the Vault service, not only the seal-status path. Helm release status requires Secrets and is unavailable; use kubectl for ArgoCD applications instead of the ArgoCD CLI. Helm configuration remains readable. Codex's outer sandbox is enabled by default on macOS; when disabled or on another platform, it is unavailable. Codex can access its own login and use network clients under the outer profile. The token's hub API address is local to the hub. After a hub rebuild the credential may remain stale until the next refresh.
```
