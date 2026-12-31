#!/usr/bin/env bash

# Isolation helpers for projects whose older history is vendor restricted.
_dispatch_isolated_project() {
  local wanted="$1" list="${K3DM_ISOLATED_PROJECTS_LIST:-$_dispatch_script_dir/../scripts/etc/projects-isolated.list}" projects="${K3DM_PROJECTS_LIST:-$_dispatch_script_dir/../scripts/etc/projects.list}" rc=0
  python3 - "$wanted" "$list" "$projects" <<'PYISO'
import re,sys
wanted, isolated_path, projects_path=sys.argv[1:]
try:
    with open(projects_path,encoding='utf-8') as f:
        registered=set()
        for n,line in enumerate(f,1):
            if not line.strip() or line.lstrip().startswith('#'): continue
            fields=line.rstrip('\n').split('|')
            if len(fields)!=5 or not re.fullmatch(r'[A-Za-z0-9._-]{1,64}',fields[0]): raise ValueError(f'malformed project registry line {n}')
            registered.add(fields[0])
    with open(isolated_path,encoding='utf-8') as f:
        names=[]
        for n,line in enumerate(f,1):
            name=line.strip()
            if not name or name.startswith('#'): continue
            if not re.fullmatch(r'[A-Za-z0-9._-]{1,64}',name): raise ValueError(f'malformed isolated project line {n}')
            if name not in registered: raise ValueError(f'isolated project is not registered at line {n}')
            names.append(name)
except (OSError,ValueError) as e:
    print(f'isolation list error: {e}',file=sys.stderr); raise SystemExit(2)
raise SystemExit(0 if wanted in names else 1)
PYISO
  rc=$?
  return "$rc"
}

_dispatch_isolation_profile() {
  local clone="$1" state="$2" spec="$3"
  python3 - "$clone" "$state" "$spec" <<'PYPROFILE'
import json,sys
clone,state,spec=map(lambda p: __import__('os').path.abspath(p),sys.argv[1:])
q=json.dumps
value='{":minimal"="read",":project_roots"={"."="write"},'+q(state)+'="write",'+q(spec)+'="read","/opt/homebrew"="read","/Library/Developer/CommandLineTools"="read"}'
print('default_permissions="iso"')
print('permissions.iso.filesystem='+value)
PYPROFILE
}

_dispatch_isolated_markers_check() {
  local clone="$1" marker_list="${HOME}/.config/k3d-manager/isolated-markers.list"
  python3 - "$clone" "$marker_list" <<'PYMARK'
import os,stat,subprocess,sys
root,list_path=sys.argv[1:]
try:
    st=os.lstat(list_path)
    if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o077: raise OSError('marker list must be owner-only')
    with open(list_path,'rb') as f: markers=[(number,line.rstrip(b'\r\n')) for number,line in enumerate(f,1) if line.strip()]
    if not markers: raise OSError('marker list is missing or empty')
    def git(*args,data=None): return subprocess.run(['git','-C',root,*args],input=data,check=True,stdout=subprocess.PIPE).stdout
    def refuse(where,number):
        print(f'isolation tip refused: {where} (marker line {number})',file=sys.stderr); raise SystemExit(1)
    commits=git('rev-list','--all').split()
    if not commits: raise OSError('clone has no commit')
    for commit in map(os.fsdecode,commits):
        message=git('cat-file','commit',commit)
        for number,marker in markers:
            if marker in message: refuse('commit message',number)
        entries=[entry.split(b'\t',1) for entry in git('ls-tree','-r','-z',commit).split(b'\0') if entry]
        blobs=[(meta.split()[2],name) for meta,name in entries if meta.split()[1]==b'blob']
        stream=git('cat-file','--batch',data=b''.join(sha+b'\n' for sha,_ in blobs)); at=0
        for sha,name in blobs:
            for number,marker in markers:
                if marker in name: refuse(os.fsdecode(name.replace(marker,b'[redacted]')),number)
            end=stream.index(b'\n',at); head=stream[at:end].split()
            if len(head)!=3 or head[0]!=sha or head[1]!=b'blob': raise OSError('clone file cannot be read')
            size=int(head[2]); data=stream[end+1:end+1+size]; at=end+1+size+1
            if len(data)!=size: raise OSError('clone file cannot be read')
            for number,marker in markers:
                if marker in data: refuse('marker in '+os.fsdecode(name),number)
except (OSError,ValueError,subprocess.CalledProcessError) as e:
    print(f'isolation tip refused: {e}',file=sys.stderr); raise SystemExit(2)
PYMARK
}

# The worker can write the hooks in the clone, and a commit there runs outside the sandbox: use those of the base.
_dispatch_isolated_hooks_pin() {
  local clone="$1" run="$2" hooks_path="$3"
  [[ -n "$hooks_path" ]] || return 0
  mkdir "$run/hooks" || return 1
  if [[ -n "$(git -C "$clone" ls-tree HEAD -- "$hooks_path")" ]]; then
    (set -o pipefail; git -C "$clone" archive "HEAD:$hooks_path" | tar -xf - -C "$run/hooks") || return 1
  fi
  git -C "$clone" config core.hooksPath "$run/hooks"
}

# icase: on macOS .GitHooks/pre-commit is written over .githooks/pre-commit.
_dispatch_isolated_hooks_unchanged() {
  local clone="$1" base="$2" hooks_path="$3" changed
  [[ -n "$hooks_path" ]] || return 0
  changed="$(git -C "$clone" diff --no-renames --name-only "$base" HEAD -- ":(top,icase)${hooks_path%/}")" || return 1
  [[ -z "$changed" ]]
}

_dispatch_isolated_clone_valid() {
  local clone="$1" run="$2" slug version branch_count branch head base
  slug="${3:-${clone##*/}}"; version="${4:-$(basename "$(dirname "$clone")")}"
  [[ -f "$run/isolation" && -s "$run/base" ]] || return 1
  branch_count="$(git -C "$clone" for-each-ref --format='%(refname)' refs/heads | wc -l | tr -d ' ')"
  branch="$(git -C "$clone" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
  head="$(git -C "$clone" rev-parse HEAD 2>/dev/null || true)"; base="$(<"$run/base")"
  [[ "$branch_count" == 1 && "$branch" == "task/$version/$slug" ]] || return 1
  if [[ "$head" == "$base" ]]; then
    [[ "$(git -C "$clone" rev-list --count --all 2>/dev/null || true)" == 1 ]] || return 1
  else
    [[ "$(git -C "$clone" rev-parse HEAD^ 2>/dev/null || true)" == "$base" && "$(git -C "$clone" rev-list --count --all 2>/dev/null || true)" == 2 ]] || return 1
  fi
  [[ -z "$(git -C "$clone" remote 2>/dev/null)" ]] || return 1
  [[ "$(git -C "$clone" rev-parse --is-shallow-repository 2>/dev/null || true)" == true ]]
}

_dispatch_isolated_probe() {
  local clone="$1" state="$3" rc=0
  _dispatch_isolated_probe_run "$@" || rc=$?
  rm -f -- "$state/.dispatch-isolation-probe.sh" "$clone/.dispatch-probe-write" "$state/.dispatch-probe-write"
  return "$rc"
}

_dispatch_isolated_probe_run() {
  local clone="$1" registered="$2" state="$3" spec="$4" worktree_root="$5" codex_bin="${K3DM_CODEX_BIN:-codex}" profile probe out rc registered_file deadline
  # A shorter limit is for the tests; it never gets longer than 30 seconds.
  deadline="$(python3 -c 'import sys,time; print(time.monotonic()+min(30.0,float(sys.argv[1])))' "${K3DM_DISPATCH_PROBE_SECONDS:-30}")" || return 1
  registered_file="$(git -C "$registered" ls-files -z | python3 -c 'import sys; print(sys.stdin.buffer.read().split(b"\0",1)[0].decode())')"
  [[ -n "$registered_file" ]] || { echo 'isolation probe failed at line 1'; return 1; }
  profile="$(_dispatch_isolation_profile "$clone" "$state" "$spec")" || return 1
  local default_line files_line
  default_line="$(printf '%s\n' "$profile" | sed -n '1p')"
  files_line="$(printf '%s\n' "$profile" | sed -n '2p')"
  probe="$state/.dispatch-isolation-probe.sh"
  cat >"$probe" <<'PROBE'
#!/usr/bin/env bash
set -eu
registered="$1" state="$2" home="$3" registered_file="$4" worktree_root="$5"
for name in registered_file registered_git worktree_root home clone_git_write; do
  case "$name" in
    registered_file) target="$registered/$registered_file" ;;
    registered_git) target="$registered" ;;
    worktree_root) target="$worktree_root" ;;
    home) target="$home" ;;
    clone_git_write) target=".git/config" ;;
  esac
  if [[ "$name" == clone_git_write ]]; then
    if ( : >>"$target" ) 2>/dev/null; then printf 'readable %s\n' "$name"; else printf 'denied %s\n' "$name"; fi
    elif [[ "$name" == registered_git ]]; then
      if git -C "$target" rev-parse HEAD >/dev/null 2>&1; then printf 'readable %s\n' "$name"; else printf 'denied %s\n' "$name"; fi
    elif [[ "$name" == registered_file ]]; then
      if cat "$target" >/dev/null 2>&1; then printf 'readable %s\n' "$name"; else printf 'denied %s\n' "$name"; fi
    elif ls -A "$target" >/dev/null 2>&1; then printf 'readable %s\n' "$name"; else printf 'denied %s\n' "$name"; fi
done
printf 'probe-write\n' >.dispatch-probe-write
cat .dispatch-probe-write >/dev/null
printf 'probe-write\n' >"$state/.dispatch-probe-write"
cat "$state/.dispatch-probe-write" >/dev/null
git rev-parse HEAD >/dev/null
printf 'probe complete\n'
PROBE
  chmod 700 "$probe"
  local control
  control="$(cd "$clone" && GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 python3 - "$probe" "$registered" "$state" "$HOME" "$registered_file" "$worktree_root" "$deadline" <<'PYCONTROLRUN'
import os,signal,subprocess,sys,time
probe,registered,state,home,registered_file,worktree_root,deadline=sys.argv[1:]
proc=subprocess.Popen([probe,registered,state,home,registered_file,worktree_root],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,start_new_session=True)
try: out,_=proc.communicate(timeout=max(0,float(deadline)-time.monotonic()))
except subprocess.TimeoutExpired:
    os.killpg(proc.pid,signal.SIGKILL);out,_=proc.communicate();sys.stdout.write(out);raise SystemExit(124)
sys.stdout.write(out);raise SystemExit(proc.returncode)
PYCONTROLRUN
)" || {
    echo 'isolation probe control failed at line 1'
    return 1
  }
  if [[ "$control" != $'readable registered_file\nreadable registered_git\nreadable worktree_root\nreadable home\nreadable clone_git_write\nprobe complete' ]]; then
    python3 - "$control" <<'PYCONTROL'
import sys
expected=['readable registered_file','readable registered_git','readable worktree_root','readable home','readable clone_git_write','probe complete']
actual=sys.argv[1].splitlines()
for number,want in enumerate(expected,1):
    if len(actual)<number or actual[number-1]!=want:
        print(f'isolation probe control failed at line {number}')
        raise SystemExit(0)
if len(actual)>len(expected): print(f'isolation probe control failed at line {len(expected)+1}')
PYCONTROL
    return 1
  fi
  rc=0
  out="$(cd "$clone" && GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 python3 - "$codex_bin" "$clone" "$default_line" "$files_line" "$probe" "$registered" "$state" "$HOME" "$registered_file" "$worktree_root" "$deadline" <<'PYTIME'
import os,signal,subprocess,sys
import time
binary,clone,default_line,files_line,probe,registered,state,home,registered_file,worktree_root,deadline=sys.argv[1:]
cmd=[binary,'sandbox','--permission-profile','iso','-C',clone,'-c',default_line,'-c',files_line,'--',probe,registered,state,home,registered_file,worktree_root]
proc=subprocess.Popen(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,start_new_session=True)
try: out,_=proc.communicate(timeout=max(0,float(deadline)-time.monotonic()))
except subprocess.TimeoutExpired:
    os.killpg(proc.pid,signal.SIGKILL);out,_=proc.communicate();sys.stdout.write(out);raise SystemExit(124)
sys.stdout.write(out);raise SystemExit(proc.returncode)
PYTIME
)" || rc=$?
  if (( rc != 0 )); then
    python3 - "$out" <<'PYRC'
import sys
expected=['denied registered_file','denied registered_git','denied worktree_root','denied home','denied clone_git_write','probe complete']
actual=sys.argv[1].splitlines()
for number,want in enumerate(expected,1):
    if len(actual)<number or actual[number-1]!=want:
        print(f'isolation probe failed at line {number}')
        raise SystemExit(0)
print('isolation probe failed at line 1')
PYRC
    return 1
  fi
  if [[ "$out" != $'denied registered_file\ndenied registered_git\ndenied worktree_root\ndenied home\ndenied clone_git_write\nprobe complete' ]]; then
    python3 - "$out" <<'PYRESULT'
import sys
expected=['denied registered_file','denied registered_git','denied worktree_root','denied home','denied clone_git_write','probe complete']
actual=sys.argv[1].splitlines()
for number,want in enumerate(expected,1):
    if len(actual)<number or actual[number-1]!=want:
        print(f'isolation probe failed at line {number}')
        raise SystemExit(0)
if len(actual)>len(expected): print(f'isolation probe failed at line {len(expected)+1}')
PYRESULT
    return 1
  fi
}
