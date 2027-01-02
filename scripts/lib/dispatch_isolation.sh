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
  mkdir "$run/hooks" "$run/hooks-base" || return 1
  if [[ -n "$hooks_path" && -n "$(git -C "$clone" ls-tree HEAD -- "$hooks_path")" ]]; then
    (set -o pipefail; git -C "$clone" archive "HEAD:$hooks_path" | tar -xf - -C "$run/hooks-base") || return 1
  fi
  cp -R "$run/hooks-base/." "$run/hooks/" || return 1
  local slug version dispatch
  slug="${clone##*/}"; version="$(basename "$(dirname "$clone")")"; dispatch="$_dispatch_script_dir/k3dm-codex-dispatch"
  rm -f "$run/hooks/pre-commit" || return 1
  python3 - "$run/hooks/pre-commit" "$dispatch" "$slug" "$version" "$run" <<'PYHOOK'
import sys
p,dispatch,slug,version,run=sys.argv[1:]
def q(s): return "'"+s.replace("'", "'\\''")+"'"
with open(p,'w',encoding='utf-8') as f:
    f.write('#!/usr/bin/env bash\nset -eu\n')
    f.write(q(dispatch)+' clone-tools --slug '+q(slug)+' --version '+q(version)+' || exit $?\n')
    f.write('if [[ -x '+q(run+'/hooks-base/pre-commit')+' ]]; then exec '+q(run+'/hooks-base/pre-commit')+' "$@"; fi\n')
PYHOOK
  chmod 755 "$run/hooks/pre-commit" || return 1
  git -C "$clone" config core.hooksPath "$run/hooks"
}

# check: exit 3 for a symbolic link on the path of a tool, 2 for a wrong list. restore: the tools of the registered checkout.
_dispatch_clone_tools_files() {
  python3 - "$@" <<'PYTOOLS'
import hashlib,os,re,shutil,sys,tempfile
mode,clone,registered,project,list_path,projects_path=sys.argv[1:]
name=re.compile(r'[A-Za-z0-9._-]{1,64}')
def rows(path):
    with open(path,encoding='utf-8') as f:
        for n,line in enumerate(f,1):
            line=line.rstrip('\r\n')
            if line.strip() and not line.lstrip().startswith('#'): yield n,line.split('|')
def linked(root,path):
    here=root
    for part in path.split('/'):
        here=os.path.join(here,part)
        if os.path.islink(here): return True
    return False
try:
    projects=set()
    for n,fields in rows(projects_path):
        if len(fields)!=5 or not name.fullmatch(fields[0]): raise ValueError(f'invalid project registry line {n}')
        projects.add(fields[0])
    seen={}
    for n,fields in rows(list_path):
        if len(fields)!=3 or fields[0] not in projects or not re.fullmatch(r'[0-9a-f]{64}',fields[2]): raise ValueError(f'invalid clone-tools list line {n}')
        if any(part in ('','.','..') for part in fields[1].split('/')): raise ValueError(f'invalid tool path on line {n}')
        if (fields[0],fields[1]) in seen: raise ValueError(f'duplicate tool path on line {n}')
        seen[fields[0],fields[1]]=fields[2]
    tools=[(path,digest) for (owner,path),digest in seen.items() if owner==project]
    for path,_ in tools:
        if linked(clone,path):
            print('clone-tools refused: symbolic link on tool path: '+path,file=sys.stderr); raise SystemExit(3)
    if mode=='check': raise SystemExit(0)
    for path,_ in tools:
        if os.path.lexists(os.path.join(clone,path)): os.unlink(os.path.join(clone,path))
    for path,digest in tools:
        source,target=os.path.join(registered,path),os.path.join(clone,path)
        if linked(registered,path) or not os.path.isfile(source): raise ValueError('registered tool missing or a symbolic link: '+path)
        os.makedirs(os.path.dirname(target),exist_ok=True)
        fd,tmp=tempfile.mkstemp(prefix='.clone-tools-',dir=os.path.dirname(target)); os.close(fd)
        try:
            shutil.copyfile(source,tmp)
            with open(tmp,'rb') as f: actual=hashlib.sha256(f.read()).hexdigest()
            if actual!=digest: raise ValueError('registered tool sha256 mismatch: '+path)
            os.chmod(tmp,0o755); os.replace(tmp,target)
        finally:
            if os.path.exists(tmp): os.unlink(tmp)
    print('restored: '+(', '.join(path for path,_ in tools) or '(none)'))
except (OSError,ValueError) as e:
    print('clone-tools refused: '+str(e),file=sys.stderr); raise SystemExit(2)
PYTOOLS
}

_dispatch_clone_tools() {
  local slug="$1" version="$2"; shift 2
  [[ "$slug" =~ ^[A-Za-z0-9._-]{1,64}$ && "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 2
  # shellcheck disable=SC2154
  local clone="${_dispatch_worktree_root}/${version}/${slug}" run="${_dispatch_worktree_root}/${version}/${slug}.run"
  [[ -f "$run/isolation" && -d "$clone" ]] || { echo 'clone-tools requires an isolated run' >&2; return 2; }
  [[ ! -L "$clone" ]] || { echo 'clone-tools refuses a symbolic link clone path' >&2; return 2; }
  local exited pid project repo list
  exited="$(cat "$run/exit" 2>/dev/null)" || { echo 'clone-tools refuses a worker that may still run' >&2; return 2; }
  pid="$(cat "$run/pid" 2>/dev/null)" || { echo 'clone-tools refuses a worker that may still run' >&2; return 2; }
  [[ "$exited" =~ ^[0-9]+$ && "$pid" =~ ^[0-9]+$ ]] && ! kill -0 "$pid" 2>/dev/null || { echo 'clone-tools refuses a worker that may still run' >&2; return 2; }
  [[ -s "$run/repo" && -s "$run/repo-name" ]] || { echo 'clone-tools run metadata is missing' >&2; return 2; }
  project="$(cat "$run/project" 2>/dev/null || cat "$run/repo-name")"
  repo="$(cat "$run/repo")"
  _dispatch_project_field "$project" name >/dev/null || { echo 'clone-tools project is not registered' >&2; return 2; }
  list="${K3DM_CLONE_TOOLS_LIST:-$_dispatch_script_dir/../scripts/etc/clone-tools.list}"
  local projects="${K3DM_PROJECTS_LIST:-$_dispatch_script_dir/../scripts/etc/projects.list}"
  local rc=0 removed
  _dispatch_clone_tools_files check "$clone" "$repo" "$project" "$list" "$projects" || rc=$?
  ((rc != 3)) || return 2
  removed="$(git -C "$clone" clean -ffdX -n)" && git -C "$clone" clean -ffdX >/dev/null || return 2
  printf '%s\n' "$removed" | awk 'sub(/^Would remove /, "") { if (++n <= 20) names = names (n > 1 ? ", " : "") $0 }
    END { print "removed: " (n ? names : "(none)") (n > 20 ? " and " n - 20 " more" : "") }'
  ((rc == 0)) || return 2
  _dispatch_clone_tools_files restore "$clone" "$repo" "$project" "$list" "$projects" || return 2
  if (($#)); then
    (cd "$clone" && "$@") || return $?
  fi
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
