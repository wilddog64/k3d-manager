## Verdict — DO NOT LAND

The loopback defaults and validation work. The running-tunnel check breaks idempotence, and a required mutant survives.

### Defects

1. **`scripts/plugins/tunnel.sh:70` — Correctly bound tunnels are restarted.** macOS `pgrep -f` matches arguments but prints PIDs. The subsequent `grep` cannot find `-L`. A scratch test with PID-only output reproduced this.

   ```text
   not ok 1 matching loopback with PID-only output
   # [tunnel] stopped
   # [tunnel] started — 127.0.0.1:6443 -> ubuntu:6443
   # pkill -f autossh .* -N ubuntu$
   ```

   Include the escaped bind and port in the `pgrep` matching expression.

2. **`scripts/tests/plugins/tunnel.bats:111–124` — Test 5 bypasses the defect.** It retains `0.0.0.0` and stubs `_tunnel_bind_differs` directly. Exercise the real helper with loopback and PID-only output.

3. **`scripts/tests/plugins/tunnel.bats:76–109` — Tests 4 and 4b both lack wrappers.** A fail-closed wrapper-only mutant survives. Seed test 4 with a stale loopback wrapper and an all-interface process.

4. **`scripts/etc/tunnel/vars.sh:1` — ShellCheck gate fails.** The missing shell declaration predates this patch.

### Mutants — Bash 5

All six named pre-fix tests went red. Individual mutant output follows.

```text
N1 revert vars default
not ok 1 default bind is loopback via vars.sh
N1 revert fallback
not ok 1 default bind is loopback without vars.sh
N2 drop early-return bind check
not ok 1 tunnel_start moves a running tunnel bound to 0.0.0.0
not ok 2 tunnel_start moves a running tunnel whose wrapper is missing
not ok 3 sandbox tunnel_start moves a running all-interface tunnel
N2 wrapper-only, fail closed
ok 1 tunnel_start moves a running tunnel bound to 0.0.0.0
ok 2 tunnel_start moves a running tunnel whose wrapper is missing
ok 3 sandbox tunnel_start moves a running all-interface tunnel
N2 wrapper-only, missing means match
not ok 2 tunnel_start moves a running tunnel whose wrapper is missing
N2 skip tunnel_stop
not ok 1 tunnel_start moves a running tunnel bound to 0.0.0.0
N3 drop validation
not ok 1 invalid TUNNEL_BIND_ADDR is refused
```

### Rules gates — restored scratch copy

```text
In scripts/etc/tunnel/vars.sh line 1:
# SSH tunnel configuration — override via env or this file
^-- SC2148 (error): Tips depend on target shell and yours is unknown. Add a shebang or a 'shell' directive.

shellcheck=1

GNU bash, version 5.3.20(1)-release (aarch64-apple-darwin25.6.0)
bats=0
GNU bash, version 3.2.57(1)-release (arm64-apple-darwin25)
bats=0
```

Both restored runs produced identical TAP output, **32 passed, 0 failed, 0 skipped**.

The read-only brief limited execution to scratch review gates. No live checks or broader repository suites ran.

**Implementation files reviewed**

- `scripts/plugins/tunnel.sh`
- `scripts/etc/tunnel/vars.sh`
- `scripts/tests/plugins/tunnel.bats`
- `docs/howto/launchd-daemons.md`

Files outside the specified scope — none.

**Files changed by this review — none.**