#!/usr/bin/env bats

setup() {
  root=$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)
  export HOME="$BATS_TEST_TMPDIR/home" K3DM_TEST_LOCK_DIR="$BATS_TEST_TMPDIR/test-lock"
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  unset K3DM_TEST_LOCK K3DM_TEST_LOCK_BIN K3DM_TEST_LOCK_WAIT K3DM_TEST_LOCK_HELD K3DM_FAST_GATE_LOCKED
  fixture="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$fixture/scripts/ci" "$fixture/scripts/etc/fast-gate" "$fixture/scripts/tests/lib" "$HOME"
  cp "$root/scripts/ci/fast_gate.sh" "$fixture/scripts/ci/"
  cp "$root/scripts/tests/tripwire.sh" "$fixture/scripts/tests/"
  printf '%s\n' scripts/tests/lib/static.bats > "$fixture/scripts/etc/fast-gate/static.list"
  printf '#!/usr/bin/env bats\n@test "static" { true; }\n' > "$fixture/scripts/tests/lib/static.bats"
  for name in one two; do printf '#!/usr/bin/env bats\n# thing.txt\n@test "%s" { true; }\n' "$name" > "$fixture/scripts/tests/lib/$name.bats"; done
  git -C "$fixture" init -q
  git -C "$fixture" config user.email gate-fixture@localhost
  git -C "$fixture" config user.name Test
  printf 'base\n' > "$fixture/thing.txt"
  git -C "$fixture" add .
  git -C "$fixture" commit -qm base
  base=$(git -C "$fixture" rev-parse HEAD)
  export LOCK_CALLS="$BATS_TEST_TMPDIR/lock-calls" LOCK_ARGS="$BATS_TEST_TMPDIR/lock-args"
  lock_stub="$BATS_TEST_TMPDIR/test-lock-stub"
  cat > "$lock_stub" <<'STUB'
#!/usr/bin/env bash
n=0
[ ! -f "$LOCK_CALLS" ] || n=$(cat "$LOCK_CALLS")
n=$((n + 1))
printf '%s\n' "$n" > "$LOCK_CALLS"
printf '<%s>\n' "$@" >> "$LOCK_ARGS"
[ "$n" -le 5 ] || exit 99
[ "${LOCK_FAIL_AT:-0}" != "$n" ] || exit "${LOCK_FAIL_RC:-75}"
[ "$1" = -- ] || exit 98
shift
exec "$@"
STUB
  chmod +x "$lock_stub"
  export K3DM_TEST_LOCK_BIN="$lock_stub"
}

_gate() { (cd "$fixture" && "$fixture/scripts/ci/fast_gate.sh" "$base"); }
_count() { [ -f "$LOCK_CALLS" ] && cat "$LOCK_CALLS" || printf '0'; }

@test "G1 fast gate uses the lock stub exactly once and runs checks" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" commit -qam change
  run _gate
  [ "$status" -eq 0 ] || return 1
  [ "$(_count)" = 1 ] || return 1
  case "$output" in *'PASS scripts/tests/lib/one.bats'*) ;; *) return 1 ;; esac
  case "$output" in *'PASS scripts/tests/lib/two.bats'*) ;; *) return 1 ;; esac
}

@test "G2 K3DM_TEST_LOCK=0 skips the lock stub and runs checks" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  export K3DM_TEST_LOCK=0
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" commit -qam change
  run _gate
  [ "$status" -eq 0 ] || return 1
  [ "$(_count)" = 0 ] || return 1
  case "$output" in *'PASS scripts/tests/lib/static.bats'*) ;; *) return 1 ;; esac
}

@test "G3 worker mode does not call the lock stub for two suites" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" commit -qam change
  run _gate
  [ "$status" -eq 0 ] || return 1
  [ "$(_count)" = 1 ] || return 1
  [ "$(grep -c '^<-->' "$LOCK_ARGS")" -eq 1 ] || return 1
}

@test "G4 missing lock prints warning and runs checks" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  export K3DM_TEST_LOCK_BIN="$BATS_TEST_TMPDIR/no-such-lock"
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" commit -qam change
  run _gate
  [ "$status" -eq 0 ] || return 1
  case "$output" in *'fast-gate: no test lock in this repository'*'PASS scripts/tests/lib/static.bats'*) ;; *) return 1 ;; esac
}

@test "G5 gate started from a subfolder resolves the repository lock" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  mkdir "$fixture/sub"
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" commit -qam change
  run bash -c 'cd "$1/sub" && ../scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ] || return 1
  [ "$(_count)" = 1 ] || return 1
}

@test "G6 lock stub exit 75 is returned by the gate" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  export LOCK_FAIL_AT=1 LOCK_FAIL_RC=75
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" commit -qam change
  run _gate
  [ "$status" -eq 75 ] || return 1
  [ "$(_count)" = 1 ] || return 1
}

@test "G7 TERM stops the suite before its end file; control completes" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  export K3DM_TEST_LOCK=0
  printf '#!/usr/bin/env bats\n@test "slow marker" { echo $$ > suite-pid; sleep 3; touch suite-ended; }\n' > "$fixture/scripts/tests/lib/slow.bats"
  printf '%s\n' scripts/tests/lib/slow.bats > "$fixture/scripts/etc/fast-gate/static.list"
  printf '#!/usr/bin/env bats\n# thing.txt\n@test "slow selected" { echo $$ > suite-pid; sleep 3; touch suite-ended; }\n' > "$fixture/scripts/tests/lib/slow.bats"
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" add .; git -C "$fixture" commit -qm slow
  run _gate
  [ "$status" -eq 0 ] || return 1
  [ -f "$fixture/suite-ended" ] || return 1
  rm -f "$fixture/suite-ended" "$fixture/suite-pid"
  cat > "$BATS_TEST_TMPDIR/interrupt.py" <<'PY'
import os, signal, subprocess, sys, time
repo, base, outfile, pidfile = sys.argv[1:]
proc = subprocess.Popen(["/bin/bash", "scripts/ci/fast_gate.sh", base], cwd=repo,
                        stdout=open(outfile, "w"), stderr=subprocess.STDOUT,
                        start_new_session=True)
deadline = time.monotonic() + 10
while time.monotonic() < deadline:
    try:
        text = open(pidfile).read().strip()
        if text:
            suite_pid = int(text)
            break
    except (OSError, ValueError):
        pass
    time.sleep(.02)
else:
    proc.terminate()
    proc.wait(timeout=5)
    raise AssertionError("suite-pid did not appear")
os.killpg(proc.pid, signal.SIGTERM)
proc.wait(timeout=5)
deadline = time.monotonic() + 5
while time.monotonic() < deadline:
    try:
        os.kill(suite_pid, 0)
    except ProcessLookupError:
        break
    time.sleep(.05)
else:
    raise AssertionError("suite process remained after TERM")
PY
  python3 "$BATS_TEST_TMPDIR/interrupt.py" "$fixture" "$base" "$BATS_TEST_TMPDIR/gate.out" "$fixture/suite-pid"
  sleep 3.2
  [ ! -e "$fixture/suite-ended" ] || return 1
}

@test "G8 broken ps still kills the suite process; control completes" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  export K3DM_TEST_LOCK=0
  printf '#!/usr/bin/env bats\n# thing.txt\n@test "slow ps" { echo $$ > suite-pid; sleep 3; touch suite-ended; }\n' > "$fixture/scripts/tests/lib/slow.bats"
  printf '%s\n' scripts/tests/lib/slow.bats > "$fixture/scripts/etc/fast-gate/static.list"
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" add .; git -C "$fixture" commit -qm slow
  run _gate
  [ "$status" -eq 0 ] || return 1
  [ -f "$fixture/suite-ended" ] || return 1
  rm -f "$fixture/suite-ended" "$fixture/suite-pid"
  fake="$BATS_TEST_TMPDIR/fake-bin"; mkdir "$fake"
  python3 - "$fake" "$PATH" <<'PY'
import os, sys
target, path = sys.argv[1:]
for directory in path.split(os.pathsep):
    if not directory or not os.path.isdir(directory):
        continue
    for name in os.listdir(directory):
        source = os.path.join(directory, name)
        dest = os.path.join(target, name)
        if name == "ps" or os.path.lexists(dest) or not os.path.isfile(source) or not os.access(source, os.X_OK):
            continue
        try:
            os.symlink(source, dest)
        except OSError:
            pass
PY
  if PATH="$fake" command -v ps >/dev/null 2>&1; then return 1; fi
  printf '#!/nonexistent/interpreter\n' > "$fake/ps"; chmod +x "$fake/ps"
  cat > "$BATS_TEST_TMPDIR/interrupt.py" <<'PY'
import os, signal, subprocess, sys, time
repo, base, outfile, pidfile = sys.argv[1:]
proc = subprocess.Popen(["/bin/bash", "scripts/ci/fast_gate.sh", base], cwd=repo,
                        stdout=open(outfile, "w"), stderr=subprocess.STDOUT,
                        start_new_session=True)
deadline = time.monotonic() + 10
while time.monotonic() < deadline:
    try:
        text = open(pidfile).read().strip()
        if text:
            suite_pid = int(text)
            break
    except (OSError, ValueError):
        pass
    time.sleep(.02)
else:
    proc.terminate()
    proc.wait(timeout=5)
    raise AssertionError("suite-pid did not appear")
os.killpg(proc.pid, signal.SIGTERM)
proc.wait(timeout=5)
deadline = time.monotonic() + 5
while time.monotonic() < deadline:
    try:
        os.kill(suite_pid, 0)
    except ProcessLookupError:
        break
    time.sleep(.05)
else:
    raise AssertionError("suite process remained after TERM")
PY
  PATH="$fake" python3 "$BATS_TEST_TMPDIR/interrupt.py" "$fixture" "$base" "$BATS_TEST_TMPDIR/gate.out" "$fixture/suite-pid"
  sleep 3.2
  [ ! -e "$fixture/suite-ended" ] || return 1
}

@test "G9 suites do not inherit K3DM_TEST_LOCK_BIN" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || return 1
  printf '#!/usr/bin/env bats\n@test "lock bin hidden" { [ -z "${K3DM_TEST_LOCK_BIN:-}" ]; }\n' > "$fixture/scripts/tests/lib/static.bats"
  printf 'change\n' >> "$fixture/thing.txt"; git -C "$fixture" add .; git -C "$fixture" commit -qm change
  run _gate
  [ "$status" -eq 0 ] || return 1
  [ "$(_count)" = 1 ] || return 1
}
