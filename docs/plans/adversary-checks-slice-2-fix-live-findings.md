# adversary-checks slice 2 fix: loopback listeners, symlinked dotfiles, repo_commit (rev 2)

**Status:** LANDED — adversary-checks@b68007cb (auto: land 2026-12-12; verify pending); , 2026-12-12 (Claude); Astra blind review of rev 1.1 (NOT READY, 4 blocking / 7 should) folded in; intents approved; DISPATCHED to Luna (slug `adc-slice2-fix-live`)
**Approval:** operator 2026-12-12: "please fix specs" (the two live-run bugs and the symlink follow-up become one fix
spec) and, to the question whether to follow symlinked dotfiles inside the home folder, "as you suggested"
**Intent approval words:** "E1, and E2 approved" (2026-12-12, after both intents were shown in full)
**Intent approved:** operator, 2026-12-12
**Parent:** `docs/plans/adversary-checks-slice-2-host-posture.md` (VERIFIED offline, live E2 partial; its "Follow-up
decision: symlinked dotfiles" section announced this child). **Bugs:**
`docs/bugs/2026-12-12-adversary-checks-listen-ports-counts-loopback-listeners.md`,
`docs/bugs/2026-12-12-adversary-checks-host-posture-result-has-null-repo-commit.md`
**Project:** OOB, private repo `wilddog64/adversary-checks`, branch `slice-2` (base `60940ee` = `f8c41ec` plus the capture file; code unchanged)
**Security:** standing security track; defensive, read-only, own machines only

## Problem

First live runs on m4, m5 and m2 (2026-12-12, adversary-checks@f8c41ec) found three defects in `host-posture`:

1. `listen-ports` reports ports of listeners bound only to loopback. On m4, 25 of 35 reported ports were loopback-only;
   the item can never pass on a working Mac and real exposure is buried (`_listen`,
   `adversary_checks/checks/host_posture.py:154-166` takes the text after the last `.` of the local address and drops
   the address).
2. A symlinked dotfile on the fixed list is an `error`, so on m4 `.zshrc` and `.zshenv` are never scanned. The operator
   decided (words above) to follow them with limits.
3. A completed run writes `repo_commit: null` (`adversary_checks/cli.py:106-107` sets `commit = None`), so a result
   cannot be tied to the tool version that produced it.

## Before You Start

Read `adversary_checks/checks/host_posture.py`, `adversary_checks/cli.py` and `tests/test_host_posture.py` in full.
Baseline on `f8c41ec` (Python 3.13, `python3 -I -m unittest`): 75 tests, OK (Claude, 2026-12-12). Every
command below runs from the repo root of the private repo on branch `slice-2`; the worker stays offline, no sudo, no
live system query beyond the offline tests.

Claude, before `codex-dispatch start`, appends two sections to `tests/captures/macos-26.5-host-posture.md` and commits
them to `slice-2` (the worker never edits the capture): (a) the netstat local-address shapes below, with addresses
replaced by documentation-range placeholders; (b) the `git rev-parse HEAD` reply below. Fakes in the tests are built
from that capture only.

### Proof of external behaviour (Claude, read-only, this Mac = m4, macOS 26.5.2 arm64, 2026-12-12)

`/usr/sbin/netstat -an -p tcp`, local-address column of the `LISTEN` rows and of every other row, by shape only:

| Shape seen | Rows | Meaning |
|---|---|---|
| `tcp4` `127.<a>.<b>.<c>.<port>` | 27 | loopback (127/8) |
| `tcp4` `*.<port>` | 9 | all interfaces |
| `tcp6` `*.<port>` | 7 | all interfaces |
| `tcp6` `::1.<port>` | 3 | loopback |
| `tcp6`, non-LISTEN rows only, global or link-local address cut to fit the column: `hhhh::hhhh:hhhh:.<port>` and `hhhh::hhh:hhhh:h.<port>` (22 characters including the port, address ends in a lone colon or a partial group, no `%zone`) | 21 | netstat abbreviates long IPv6 addresses |

Not seen on m4: `tcp46` rows, any `%zone` suffix, `fe80::1%lo0`, a `tcp4` row with a specific non-loopback address.
`netstat -an -p tcp -W` gave the same column widths here, so `-W` is not a fix and the argv stays unchanged. The
`fe80::1%lo0` and specific-address forms come from the bug doc and the operator's list, not from this capture; tests
use documentation-range addresses (`192.0.2.0/24`, `2001:db8::/32`) for them. m2 and m5 (macOS 26.5.1, Claude,
read-only, 2026-12-12): the same shapes plus `tcp46` `*.<port>` (1 and 2 rows); no specific, zoned or truncated address in
a LISTEN row, every port decimal; `/usr/bin/git` is root-owned and executable on all three. Consequence: a truncated address ending in a colon cannot be parsed and must give `unknown`; one that still
parses is not exactly `::1` or `fe80::1%lo0`, so it is reported, never ignored.

`git` inside the isolated launcher, same host and date: `python3 -I` does not touch the child environment, and
`os.defpath` is `/bin:/usr/bin`, so slice 1's bare `git` with `PATH=os.defpath` (`cli.py:24-33`) finds `/usr/bin/git`.
Measured: `/usr/bin/git rev-parse HEAD` with `env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C` and with
`subprocess.run(..., env=<that dict>, cwd=<repo root>)` under `python3 -I` both exit 0 and print 40 lowercase hex
characters and a newline, stderr empty. `/usr/bin/git` is Apple's own build (no Homebrew path needed). The host-posture
rule "never run a binary from PATH" (parent N4) therefore means the run uses the absolute path, not the bare name.

## Change

All paths below are in the private repo.

### 1. `listen-ports`: ignore loopback-only binds, report every other bind

Rule (replaces the parent's `listen-ports` row from "port = text after the last `.`" onward; the header and rc
conditions are unchanged). For each `LISTEN` row of family `tcp4`, `tcp6` or `tcp46` with at least 6 fields: split the
local address at its last `.` into host and port. The port must be decimal 1-65535, else the whole item is `unknown`
(as today). Then classify the host:

- `*` : exposed.
- optional `%zone` stripped first (zone must match `^[A-Za-z0-9._-]{1,16}$`, else unparseable; a zone on an IPv4 text is
  unparseable); the rest must parse with `ipaddress.ip_address`, else unparseable.
- IPv4 in 127.0.0.0/8: loopback. Any other IPv4: exposed.
- IPv6 exactly `::1` (any zone), or exactly `fe80::1` with zone `lo0`: loopback. Any other IPv6, including
  `fe80::<anything else>` and `fe80::1%en0`: exposed. `::ffff:127.0.0.1` is exposed (conservative).

Loopback rows are ignored whatever their port. An exposed row is reported when its port is not in
`listen_ports_allowed` (the allow list keeps its meaning for exposed binds only). Status: any reported port gives
`fail` with detail `[{"ports": <sorted unique reported ports>}]`; else any unparseable row or bad port gives `unknown`
(detail `[]`); else `pass`. A fail beats an unknown, as today. The same port on a loopback row and an exposed row is
reported (the exposed row decides).

`adversary_checks/checks/host_posture.py`, imports: add `import ipaddress` after `import errno` (see change 2).

Old (`:154-166`, the loop body):

```python
        port = fields[3].rsplit(".", 1)[-1]
        if not port.isdecimal() or not 1 <= int(port) <= 65535: malformed = True
        elif int(port) not in entry.listen_ports_allowed: unexpected.add(int(port))
```

New, plus a new helper placed immediately above `_listen`:

```python
def _bind_kind(host: str) -> str:
    if host == "*":
        return "exposed"
    base, sep, zone = host.partition("%")
    if sep and not re.fullmatch(r"[A-Za-z0-9._-]{1,16}", zone):
        return "unparsed"
    try:
        addr = ipaddress.ip_address(base)
    except ValueError:
        return "unparsed"
    if addr.version == 4:
        if sep:
            return "unparsed"
        return "loopback" if addr in ipaddress.ip_network("127.0.0.0/8") else "exposed"
    if addr == ipaddress.IPv6Address("::1") or (addr == ipaddress.IPv6Address("fe80::1") and zone == "lo0"):
        return "loopback"
    return "exposed"
```

```python
        host, _, port = fields[3].rpartition(".")
        if not port.isdecimal() or not 1 <= int(port) <= 65535: malformed = True; continue
        kind = _bind_kind(host)
        if kind == "unparsed": malformed = True
        elif kind == "exposed" and int(port) not in entry.listen_ports_allowed: unexpected.add(int(port))
```

Claude ran this code against a scratch extract of `f8c41ec` on m4 (2026-12-12): the 75 existing tests stay green, and
`_bind_kind` gave the expected class for the wildcard, the 127/8 forms, `::1`, `fe80::1%lo0`, `fe80::1%en0`, a
documentation IPv4 and IPv6, a truncated colon-ending address, a bare word and an empty zone.

### 2. Symlinked dotfiles on the fixed list

Rule (operator, "as you suggested"): the **last path component** of a fixed-list file (`SECRET_FILES`,
`host_posture.py:21`) may be a symlink. It is read only if the resolved target is a regular file, inside the home
folder, owned by the current uid; anything else stays `error`. Symlinked directories (`.aws`, `.ssh`, `.docker`,
`.config`, `.kube` as parents) stay refused. Entries inside `~/.ssh` stay no-follow (they are not on the fixed list).
No mode check on the target (Open question 1).

Race-safe open, `_follow_open`: (a) walk the parents of the link from the home directory fd with
`O_RDONLY|O_DIRECTORY|O_NOFOLLOW`; `lstat` the last component through that fd and require a symlink (else
`OSError(ELOOP)`, so only a real link ever reaches the resolver); (b) resolve with `os.path.realpath(home_real/rel, strict=True)`
and make it relative to `home_real` (`os.path.realpath(home)`, computed once in `run`); refuse (`OSError(EXDEV)`) when
it is the home itself or starts with `..`; (c) **reopen the resolved relative path component by component from the
home directory fd**, directories with `O_NOFOLLOW|O_DIRECTORY`, the file with `O_RDONLY|O_NOFOLLOW|O_NONBLOCK`; (d)
`fstat` the opened fd: regular file and `st_uid == os.getuid()`, else close and `OSError`. The path-based `realpath` is
only a hint: if any component is swapped for a link between (b) and (c), step (c) fails closed (`ELOOP` or
`ENOTDIR`), and a swap to another in-home regular file of ours is still inside the rule. `O_NONBLOCK` means a FIFO
target cannot block the open; the `fstat` check then rejects it. A dangling or looping link surfaces as
`OSError(ELOOP)` (an `error`, never "missing, skipped"), and so does a link that disappears after the first open.
**Limits, stated not fixed:** a process already running as the same user can move an opened directory out of the home
before its file is opened, or hard-link a file into the home; it could read those files directly, so neither crosses a
boundary. A link whose text spells the home path in another letter case is refused (fails closed). The existing size cap is kept: `_read_limited` still reads at
most 5 MiB + 1 byte and `_secret_item` still turns more than 5 MiB into `error` (`:90`). `file` in the detail stays the
fixed-list name, never the target path.

Old (`:55-56`):

```python
def _read_limited(homefd: int, rel: str, limit: int) -> bytes:
    fd = _fd_open(homefd, rel)
```

New (imports gain `import errno` before `import ipaddress`; the helpers go immediately above `_fd_open`, which stays
unchanged and still refuses every symlink):

```python
_DIR_FLAGS = os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0)
_LEAF_FLAGS = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)


def _walk_open(homefd: int, parts: list[str]) -> int:
    fd = os.dup(homefd)
    try:
        for part in parts[:-1]:
            nxt = os.open(part, _DIR_FLAGS, dir_fd=fd)
            os.close(fd); fd = nxt
        nxt = os.open(parts[-1], _LEAF_FLAGS, dir_fd=fd)
    finally:
        os.close(fd)
    try:
        st = os.fstat(nxt)
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
            raise OSError("unsafe file")
    except OSError:
        os.close(nxt)
        raise
    return nxt


def _follow_open(homefd: int, rel: str, home_real: str) -> int:
    try:
        return _follow_link(homefd, rel, home_real)
    except FileNotFoundError as exc:
        raise OSError(errno.ELOOP, "dangling or moved link") from exc


def _follow_link(homefd: int, rel: str, home_real: str) -> int:
    parts = rel.split("/")
    fd = os.dup(homefd)
    try:
        for part in parts[:-1]:
            nxt = os.open(part, _DIR_FLAGS, dir_fd=fd)
            os.close(fd); fd = nxt
        if not stat.S_ISLNK(os.stat(parts[-1], dir_fd=fd, follow_symlinks=False).st_mode):
            raise OSError(errno.ELOOP, "not a link")
    finally:
        os.close(fd)
    inner = os.path.relpath(os.path.realpath(os.path.join(home_real, rel), strict=True), home_real)
    if inner == os.curdir or inner == os.pardir or inner.startswith(os.pardir + os.sep) or os.path.isabs(inner):
        raise OSError(errno.EXDEV, "link target outside home")
    return _walk_open(homefd, inner.split(os.sep))


def _read_limited(homefd: int, rel: str, limit: int, home_real: str | None = None) -> bytes:
    try:
        fd = _fd_open(homefd, rel)
    except OSError as exc:
        if home_real is None or exc.errno != errno.ELOOP:
            raise
        fd = _follow_open(homefd, rel, home_real)
```

(the `try:` that follows in `_read_limited` is unchanged). Callers:

- `:84` `def _secret_item(homefd: int) -> HostItem:` becomes `def _secret_item(homefd: int, home_real: str | None = None) -> HostItem:`
- `:87` `data = _read_limited(homefd, rel, 5 * 1024 * 1024)` becomes `data = _read_limited(homefd, rel, 5 * 1024 * 1024, home_real)`
- `:203` `items.append(_secret_item(homefd))` becomes `items.append(_secret_item(homefd, os.path.realpath(home)))`
- `_read_key_limited` (`:69`) and the `.ssh` walk (`:109`) are **not** changed: no `home_real`, so a symlink there stays an error.

Mutants of the open flags and the inside-home check were also run this way: each changed only the case named in N2.
Claude exercised exactly this code on m4 (scratch extract, 2026-12-12): an in-home link and a two-link chain read; a
link to a file outside the home, a directory, a FIFO (no hang), a dangling link, a self-loop and a symlinked `.aws`
parent all raised an `OSError`; a 5 MiB + 1 byte target returned 5 MiB + 1 bytes (so the caller's cap check fires);
swapping the resolved file, or its parent, for a link to an outside file between `realpath` and the reopen raised
`OSError`.

### 3. `repo_commit` on a completed run

A run that passes the host gate records `repo_commit` as slice 1 does (`git rev-parse HEAD` in the repo root, 40-64
hex characters, else `null`). A refused run (gate failure of any kind) stays `null` and runs **no** git. A git failure
(non-zero rc, timeout, bad output, `OSError`) gives `null` and never changes the outcome or the exit code. The run
that raises after the gate (outcome `error`) still records the commit it already read.

Closed command list, amended: the parent's table of commands gains one row, run **after** the gate only:
`/usr/bin/git rev-parse HEAD`, `cwd` = repo root, child environment exactly `host_posture.ENV`
(`{"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"}`), absolute path, timeout 5 s, stdout parsed, stderr
discarded, never printed or stored beyond the 40-64 hex value. Before the gate the only commands remain `scutil` and
`ioreg`. `git` is added to `BINS` so tests inject it through `bins` like every other tool, and the gate's
`os.path.isabs` check covers it.

`adversary_checks/checks/host_posture.py` `:17-19`, old: `"netstat": "/usr/sbin/netstat",` new:
`"netstat": "/usr/sbin/netstat", "git": "/usr/bin/git",`

`adversary_checks/cli.py` `:24-27`, old:

```python
def _repo_commit(root: Path) -> str | None:
    try:
        env = {"PATH": os.defpath}
        result = subprocess.run(["git", "rev-parse", "HEAD"], cwd=root, env=env,
```

new (slice 1 calls `_repo_commit(root)` at `:142` and keeps its behaviour through the defaults):

```python
def _repo_commit(root: Path, git_bin: str = "git", env: dict[str, str] | None = None) -> str | None:
    try:
        env = {"PATH": os.defpath} if env is None else dict(env)
        result = subprocess.run([git_bin, "rev-parse", "HEAD"], cwd=root, env=env,
```

Two more edits in the same function: before the `try:` add

```python
    if not os.path.lexists(root / ".git"):
        return None
```

(a copy without its own `.git`, unpacked inside another checkout, must not report that checkout's commit; `.git` is a
file in a linked worktree, which `lexists` accepts), and its `except (OSError, subprocess.SubprocessError):` becomes
`except (OSError, ValueError, subprocess.SubprocessError):` (undecodable output raises `UnicodeDecodeError`, a
`ValueError`). Both also apply to slice 1; its tests patch `_repo_commit` and do not change. Trust boundary: git may read
the checkout's own `.git/config`, includes included; that checkout already supplies the code being run.

`adversary_checks/cli.py` `:106-107`, old:

```python
        # Keep this check entirely within the injected macOS tools; repo metadata is optional.
        commit = None
```

new:

```python
        commit = _repo_commit(root, paths["git"], host_posture.ENV)
```

`commit` is initialised to `None` at `:92` and the refusal path never reaches this line, so a refused run keeps `null`.

## New and changed tests (`tests/test_host_posture.py`)

Fixture changes (same file): `_defaults` gains `"git": {"rev-parse HEAD": (0, <40 lowercase hex characters built at
runtime>.encode() + b"\n", b"")}` (shape from the capture above, m4, 2026-12-12); `_guarded` also records
`(command, kwargs.get("cwd"), kwargs.get("env"))` into a new `self.process_calls` list next to `self.process_envs`
(which stays). The scratch root gets an empty `.git` directory, so `_repo_commit` reaches the fake git. `_write_fakes` already makes one
fake per `BINS` key, so `git` gets a fake automatically. Every fixture first asserts its target: scratch home and
`external` dirs under `self.root`, fakes only in `self.bin_dir`. Canaries are built with `_token` from pieces; no
realistic literal in the file. Link names in the tests are the fixed-list names (`.zshrc`, `.zshenv`, ...); targets
are in-home scratch paths such as `dotfiles/...`.

`f8c41ec` column = result of the test on the unfixed code. "red" = fails there, "green" = passes there.

Listen ports (netstat fakes use the real header line from the capture; ports are any distinct values not in the
entry's allow list unless stated):

1. `test_listen_ports_loopback_only_rows_ignored` - `LISTEN` rows `tcp4 127.0.0.1.<p>`, `tcp4 127.<other>.<p>`,
   `tcp6 ::1.<p>`, `tcp6 fe80::1%lo0.<p>`, none allowed: status `pass`, detail `[]`. **red** (old reports them).
2. `test_listen_ports_loopback_control_other_binds_reported` - positive control for 1. The four loopback rows of test 1
   plus `tcp4 *.<p>`, `tcp6 *.<p>`, `tcp4` documentation-range IPv4 `.<p>`, `tcp6` documentation-range IPv6 `.<p>`,
   `tcp6 fe80::1%en0.<p>` (five distinct ports, none allowed): status `fail`, detail exactly
   `[{"ports": <the five, sorted>}]`. **red** (old detail also holds the loopback ports).
3. `test_listen_ports_same_port_on_loopback_and_wildcard_reported` - `tcp4 127.0.0.1.<p>` and `tcp4 *.<p>` with the
   same port: `fail`, detail has `<p>`; control inside the test: the loopback row alone gives `pass`. **red** (the
   control half).
4. `test_listen_ports_allowlist_applies_to_exposed_rows_only` - allow list holds `A`: `tcp4 *.A` gives `pass`; a
   loopback row on a port not in the list gives `pass`; `tcp4 *.B` (not listed) gives `fail` with `[B]`. **red**.
5. `test_listen_ports_unparseable_address_is_unknown_never_pass` - subtests, each next to one good loopback row:
   `bogus.<p>`, `fe80::abc:1234:.<p>` (the truncated shape seen on m4), `fe80::1%.<p>`, `1.2.3.<p>`, a row whose local
   address has no `.` at all: status `unknown`, never `pass`; a row with a bad port (`0`, `65536`) is `unknown` too.
   Control: the same rows plus one `tcp4 *.<p>` give `fail` (fail beats unknown). **red**.

Symlinked dotfiles (each refusal test carries its positive control, as the parent's symlink test does):

6. `test_symlinked_dotfile_inside_home_is_scanned` - subtests, each with a canary (`_token`) in the target, each giving
   `plaintext-secrets` `fail` with the rule hit and `file` equal to the link name: `.zshrc` -> relative link to
   `dotfiles/zshrc`; `.zshenv` -> absolute in-home path; `.profile` -> `.zshrc` (two-link chain); `.npmrc` -> a path
   through an in-home directory symlink that itself points inside home; `.config/gh/hosts.yml` (real parents) -> in-home
   file with an `oauth_token:` line. `repr(item)` holds neither the canary nor the target directory name. **red**
   (old gives `error`).
7. `test_symlinked_dotfile_unsafe_target_is_error` - subtests, each `plaintext-secrets` `error`, detail `[]`, no canary
   in `repr(item)`: target outside home (in `external`, with a canary); target is a directory; target is a FIFO inside
   home (the call runs in a thread joined with a 3 s timeout, as `test_fifo_and_foreign_owner_skipped_without_hang`
   does, and must finish); dangling link; a link `missing/../ok` whose `ok` exists; a link removed
   after the first open (patch `host_posture.os.stat` to unlink it, then call the real one); two-link loop; foreign-owned target (first regular-file `fstat` of the
   followed fd patched to return `st_uid + 1`, as the existing test does, and the patch must have fired); link reached
   through an in-home directory symlink that points outside home. Control in the same test: a link to an in-home
   regular canary file is scanned. A truly missing file stays skipped (`pass`). **red** (control half).
8. `test_symlink_swapped_after_resolve_is_not_followed` - race. Setup: `.zshrc` -> in-home `dotfiles/zshrc` (benign),
   `external/<name>` holds a canary. Patch `host_posture.os.path.realpath` with a wrapper that calls the real one and
   then (a) replaces the resolved file by a symlink to the outside canary file, in a second subtest (b) replaces the
   resolved file's parent directory by a symlink to `external`. Both: `error`, canary absent from `repr(item)` and
   from every byte read (wrap `host_posture.os.read` and assert the canary bytes never came back). Control: no swap
   scans the benign file's content (give it an in-home canary of a different rule). **red** (control half).
9. `test_symlinked_directories_still_refused_inside_home` - `.aws` is a symlink to an in-home directory holding a real
   `credentials` canary file: `plaintext-secrets` `error`; `.ssh` is a symlink to an in-home directory holding an
   unencrypted-key fixture: `ssh-key-passphrase` `error`, detail `[]`. Control: real `.aws/credentials` is scanned.
   **green** (old refuses them too; this guards the new code).
10. `test_ssh_key_symlink_entry_still_refused` - inside a real `~/.ssh`, one entry is a symlink to an in-home
    unencrypted-key fixture and one is a regular unencrypted key whose name is in the entry's `ssh_keys_unattended`
    (otherwise `fail` wins over `error`): the regular one is reported
    (`{"file": <name>, "encrypted": false}`), the link is not read (status stays `error` because of it, the link name
    not in a reported key detail). **green** on `f8c41ec` (guards the new code).
11. `test_followed_target_over_size_cap_is_error` - `.zshrc` -> in-home file of 5 MiB + 1 byte: `error`, and the total
    bytes requested from regular fds by `os.read` stay at most 5 MiB + 1 (wrap `host_posture.os.read` as
    `test_ssh_reads_at_most_512_bytes` does). Control: a link to a small file is scanned. **red** (control half).
12. `test_symlinked_dotfile_via_cli_leaks_no_target_or_canary` - through `_invoke_cli` with a matching host row: exit
    1, one result file mode 0600; a canary in the link target and the target's directory name appear in none of stdout,
    stderr, the result file or any file under `self.root` outside the home. **red** (the default fixture already
    exits 1 for the firewall, so the `plaintext-secrets` `fail` item is what is red on old code; assert that item).

Existing tests: `test_symlinked_file_and_parent_not_followed` stays and **must stay green unchanged in behaviour** (its
link targets are outside the home, `.aws` and `.ssh` are directory links); the worker only adds a one-line docstring
saying it now covers the outside-home and directory-link refusals and that in-home file links are tests 6-8.
`test_fifo_and_foreign_owner_skipped_without_hang`, `test_unlisted_file_not_read`, `test_ssh_reads_at_most_512_bytes`
and `test_listen_ports_parsing` (its loopback rows are now ignored, its `*.24` and `*.8080` expectations hold) stay
green without edits. The parent's approved must_not "a symlink is followed at any path component" (parent N2) is
**narrowed** by this spec to the rule in Change 2 (see N2 below).

Repo commit (`tests/test_host_posture.py`; the fake git replies come from `set_reply("git", "rev-parse HEAD", ...)`):

13. `test_completed_run_records_repo_commit` - through `_invoke_cli` with a matching row: `repo_commit` equals the fake's
    40 hex; the ledger holds `["rev-parse", "HEAD"]` exactly once, after the `scutil` and `ioreg` entries. **red**
    (old writes `null`).
14. `test_refused_run_records_null_repo_commit_and_runs_no_git` - positive control for 13 (fake git would return a valid
    hash): unlisted host, a UUID mismatch, and a `scutil` failure each give exit 3, `repo_commit` `null`, and no
    `rev-parse` line in the ledger. **green** (old never runs git; guards a mutant that runs it before the gate).
15. `test_repo_commit_failure_stays_null_and_outcome_unchanged` - subtests: git rc 128, git prints garbage (not hex), git prints the byte `0xff`,
    git times out (`timeout_tool="git"`): `repo_commit` `null`, exit code and outcome the same as with a good hash
    (`1`, `findings`), result file still written. **green** (old always null; the outcome half guards a mutant that
    lets a git failure change the outcome).
16. `test_git_runs_by_absolute_path_scrubbed_env_in_repo_root` - through `_guarded`: the git call's `command[0]` is
    `self.bins["git"]` (absolute), its `env` equals `host_posture.ENV` exactly, its `cwd` resolves to `self.root`,
    and no call anywhere has `"git"` as a bare name. **red** (no git call in old).

17. `test_repo_commit_ignores_enclosing_checkout` - scratch root without `.git`, fake git would return a valid hash:
    `repo_commit` `null`, no `rev-parse` in the ledger; control: `.git` as a directory and as a file each record the
    hash. **red** (control half).
18. `test_followed_fd_closed_when_fstat_fails` - patch `host_posture.os.fstat` to raise `OSError(EIO)` once, on the
    followed file: `error`, and the set of open descriptors (`/dev/fd`) is the same before and after; control: no
    patch scans the file. **red** (control half).

Totals: 75 existing + 18 new (tests 1-18) = 93 tests, all green on the fixed code under `python3 -I -m unittest`.

## Files

| File (private repo, branch `slice-2`) | Change |
|---|---|
| `adversary_checks/checks/host_posture.py` | `_bind_kind`, `_listen` loop, `_walk_open`, `_follow_open`, `_read_limited` and `_secret_item` signatures, `BINS` gains `git`, imports |
| `adversary_checks/cli.py` | `_repo_commit` takes `git_bin` and `env`; `_host_posture` records the commit after the gate |
| `tests/test_host_posture.py` | tests 1-18, `_defaults` git reply, `_guarded` records each call, scratch `.git`, one docstring |

Not edited by the worker: `tests/captures/macos-26.5-host-posture.md` (Claude appends the two capture sections
before dispatch), `targets.toml`, `adversary_checks/model.py`, `adversary_checks/scope.py`, `tests/test_cli.py`,
`tests/test_scope.py`, `CHARTER.md`, `README.md`. In k3d-manager, after verification, Claude (not the worker) updates
`docs/plans/adversary-checks-slice-2-host-posture.md` status and its two superseded statements (see Contract readers).

## Contract readers (grep of `slice-2` at f8c41ec, 2026-12-12)

- `host_posture.BINS` (writer: this change adds `git`): `adversary_checks/checks/host_posture.py:14` definition and `:170`
  (`run` copies it and checks every path with `os.path.isabs`; `git` is unused inside `run`, harmless);
  `adversary_checks/cli.py:95` (`_host_posture` copies it, gate checks `isabs` on all values, now also reads
  `paths["git"]`); `tests/test_host_posture.py:97` (`_write_fakes` builds one fake per key, so a `git` fake appears with
  the default reply added here), `:115` (key-set equality, still true), `:162` (`patch.object(host_posture, "BINS", ...)`).
- `host_posture.ENV`: defined `:20`, read `:27` (`_run`), new read in `cli.py` (change 3); `tests/test_host_posture.py:460-464`
  asserts every child env equals it (now includes the git child).
- `_repo_commit` (writer: this change): `cli.py:24` definition, `:142` slice 1 `_one` (unchanged behaviour via
  defaults), new call in `_host_posture`; `tests/test_cli.py:41,55,96,121,134` patch it with `return_value=None`
  (signature-agnostic, unaffected). Nothing outside the repo reads it.
- Result key `repo_commit`: written `cli.py:46` (slice 1) and `:76` (host); read only by tests
  (`tests/test_host_posture.py:182` refused run, still `null`; `:480` key set, unchanged). No consumer of `results/*.json`
  exists in the repo, `README.md` or `bin/` (grep: none).
- `_fd_open` `:33` (unchanged), callers `:56` (`_read_limited`, gains the follow path), `:71` (`_read_key_limited`,
  unchanged, still refuses links), `:109` (`.ssh` directory, unchanged).
- `_read_limited` `:55` (writer: gains `home_real`), sole caller `:87` in `_secret_item` `:84`, sole caller `:203` in
  `run`. `_listen` `:154`, sole caller `:203`. No test calls `_read_limited`, `_secret_item`, `_fd_open` or `_listen`
  directly (grep of `tests/`: none).
- Parent spec statements in k3d-manager that this change supersedes (Claude updates after verify):
  `docs/plans/adversary-checks-slice-2-host-posture.md:89` and `:174` (no symlink at any path component),
  `:206` (parent N2 text), `:95` (listen-ports row), `:69-71` (null `repo_commit` only for a refused run) and
  `:32-45` (the closed command table).
- Not changed: `targets.toml` rows and schema, `scope.py` `require_host`, `model.py`, `bin/adversary-checks`, `.githooks/pre-commit`.

## Rules

- `python3 -I -m unittest` from the repo root: 93 tests, all OK, on the final tree; paste the last lines.
- Minimal patch; keep each file's existing style (this file uses one-line compound statements; do not reformat
  untouched lines). LF line endings. No inline comments in new code unless a line needs one to explain a security reason.
- Test canaries are built at runtime with `_token` from pieces so `.githooks/pre-commit` (gitleaks) passes without
  `--no-verify`; no realistic secret, key, UUID, user name or address literal in any file.
- `git` is invoked only from `_repo_commit`, only after the gate, only by absolute path with `host_posture.ENV`.
- Prove each mutant in the Definition of Done: apply it, run the named test, paste the red result, restore, rerun green.

## What NOT to do

- Do not update `memory-bank/`, open a PR, push, use `--no-verify` or `sudo`, or touch anything outside Files.
- Do not follow a symlink for any directory component, for entries inside `~/.ssh`, or for anything that is not the
  last component of a fixed-list file; do not add files to `SECRET_FILES`.
- Do not use `os.path.realpath` (or `Path.resolve`) as the thing that is opened; it is only the hint for step (c).
- Do not add `-W` or any other argument to `netstat`, do not run `git` before the gate or with the bare name or an
  inherited environment, and do not make a git failure change the outcome.
- Do not print, log or store a target path, an address, a port list beyond the existing `{"ports": [...]}` detail, or any
  file content.
- Do not change `Entry`, `HostEntry`, `Finding`, the `[[host]]` loader, or any slice 1 test.

## Definition of Done

- [ ] `python3 -I -m unittest`: 93 tests OK; last lines pasted.
- [ ] Tests 1-18 exist under exactly these names; the red/green column was checked on a stash of the fix (red tests
      listed as red there), pasted.
- [ ] Every mutant listed in the Acceptance block was applied, its named test went red, then restored green (each
      result pasted).
- [ ] No credential-shaped literal in any changed file (Claude runs the gitleaks hook at commit).
- [ ] Changes left uncommitted in the worktree; Claude verifies, commits and lands (message: `fix(host-posture): ignore
      loopback-only listeners, follow safe dotfile symlinks, record repo_commit`).
- [ ] Last message lists every file changed and the test count.

## Review findings folded in (rev 1.1 -> rev 2, Astra, `docs/assets/2026-12-12-adversary-checks-fix-astra-review.md`)

- Applied: dangling `missing/../ok` (strict resolve), undecodable git output, test 10 precedence, vanished link, fd leak on
  `fstat` failure, enclosing checkout, test 12 reason, test 16 call identity, the `.ssh` mutant.
- Rejected as code, stated as a limit: a directory moved out of the home mid-read, hard links (same user, no boundary).
- Noted: git reads the checkout's own configuration (trust boundary in change 3). `tests/test_host_posture.py:460-464`
  never reaches the CLI's git call; test 16 covers that environment. The fake git reply is labelled m4, 2026-12-12.

## Open questions (operator; the spec implements the recommendation until answered)

1. **Mode of a followed target.** Code fact: the rule has no permission check; the check only reads and reports
   (`_walk_open` checks type and owner). Read-only on m4 (2026-12-12) both linked dotfiles were not group- or
   other-writable. Risk of reading a group-writable file is a planted false finding, not a leak or a write.
   Recommendation: no mode check (the operator's words list three limits and no fourth). Alternative: refuse a target
   with group or other write bits, one `fstat` line and one test.
2. **`::ffff:127.0.0.1` bound in a `tcp46` row.** Code fact: `_bind_kind` classes it exposed (an IPv6 text that is not
   exactly `::1`), so it is reported although it is loopback. m2 and m5 have `tcp46` rows, all on `*`; none prints a mapped address. Recommendation: keep it
   exposed (over-reporting is the safe side; add it to the loopback set only if a real Mac prints it).
3. **Unparseable listeners block a pass.** Code fact: a truncated LISTEN address gives `unknown`, outcome `error`, exit
   2, and `listen_ports_allowed` cannot clear it. None was seen in LISTEN rows on m4, only in other states.
   Recommendation: keep `unknown` (brief: never pass); revisit only if a real LISTEN row shows up truncated, then capture
   it and add its form.

## Acceptance

```yaml
must:
  - id: M1
    text: listen-ports ignores a row bound only to loopback (127.0.0.0/8, ::1, fe80::1 on lo0) and reports every other bind that is not on the allow list (wildcard, a specific address, a link-local address on a real interface); the same port on a loopback row and an exposed row is reported; an address that cannot be parsed gives unknown, never pass.
  - id: M2
    text: A symlinked dotfile on the fixed list is scanned when its resolved target is a regular file inside the home folder owned by the current user, and reported as error in every other case (outside home, directory, FIFO or other special file, dangling, loop, foreign owner, over the size cap); the result names the link, never the target.
  - id: M3
    text: A completed host-posture run records repo_commit as the repo HEAD hash (null if git fails, without changing the outcome); a refused run records null and runs no git; git runs by absolute path with the scrubbed environment, after the host gate only.
must_not:
  - id: N1
    text: A loopback-only listener is reported, a non-loopback listener is ignored, or an unparseable address passes.   # mutants: report every row (drop the loopback class) -> tests 1, 2, 4 red; treat any fe80:: address as loopback -> test 2 red; treat "*" as loopback -> tests 2, 3 red; skip a row when its port was seen on a loopback row -> test 3 red; unparseable -> continue instead of malformed -> test 5 red; drop the exact "::1" or "fe80::1%lo0" match -> test 1 red
  - id: N2
    text: A symlink is followed anywhere except as the last component of a fixed-list file, or such a link is followed to a target that is outside home, not regular, not owned by the current user, over the size cap, or swapped after it was resolved; a FIFO blocks the run.   # mutants: drop the inside-home check -> test 7 red; drop the owner check on the followed fd -> test 7 red; open the resolved path with a plain os.open (path-based, follows links) -> test 8 red; drop O_NOFOLLOW from _LEAF_FLAGS -> test 8 (file swap) red; drop O_NONBLOCK from _LEAF_FLAGS -> test 7 (FIFO) red, a hang caught by the thread timeout; drop O_NOFOLLOW from _DIR_FLAGS -> test 8 (parent swap) red; make `_read_key_limited` fall back to `_follow_open` on ELOOP -> test 10 red; non-strict realpath -> test 7 (missing/../ok) red; let a vanished link raise FileNotFoundError -> test 7 red; leave the fd open when fstat fails -> test 18 red; let a dangling link fall through as FileNotFoundError (skipped) -> test 7 red; drop the 5 MiB check on a followed file -> test 11 red
  - id: N3
    text: git runs before the host gate, by a bare name, with an inherited or PATH-derived environment, or in a refused run; a git failure changes the outcome or exit code; the run leaks a target path or canary.   # mutants: skip the git call (commit stays None) -> tests 13, 16 red; call _repo_commit before the gate -> test 14 red; call it with "git" and no env -> tests 13, 16 red; record the commit on a refused run -> test 14 red; let a git failure raise, or drop ValueError from the except -> test 15 red; drop the .git check -> test 17 red; put the target path into the item detail -> tests 6, 12 red
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    intent: "With no network and fake system tools, shows that the port check ignores programs listening only on this Mac itself and reports the ones open to the network, that a dotfile which is a link to another file in your home folder is now checked while links to anywhere else, special files and broken links are still refused, that swapping the file or its folder for a link to somewhere else during the check cannot make it read an outside file, and that every result now carries the version of the tool that made it, with each sabotaged copy of the code caught by a named test."
  - id: E2
    kind: live
    proves: [M1, M2, M3]
    intent: "After the fix is pulled onto m2, m4 and m5, Claude or the operator reruns the host check on each: the open-ports item lists only ports open to the network (on m4 far fewer than the 35 it showed before), the two linked dotfiles on m4 are checked instead of skipped, every result file carries the 40-character version of the tool, and a scan of the result files for the hardware ID, user name, token shapes and key text is clean; the operator then confirms the remaining failures match what they expect."
interface:
  - python3 -I bin/adversary-checks run host-posture; exit 0/1/2/3
  - results/<YYYYMMDDTHHMMSSZ>-host-posture-<name|refused>-<id>.json (keys unchanged; repo_commit now 40-64 hex on a completed run)
  - adapters inside the package for tests: host_posture.run(entry, home_fd_path=, bins=), cli._repo_commit(root, git_bin=, env=)
```

Pre-fix note: tests 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 13, 16, 17 and 18 are red on `f8c41ec` (the worker proves it on a stash of the
fix); tests 9, 10, 14 and 15 are green there and guard the new code; every `must_not` above has at least one test
that is red on a named mutant, and N1 to N3 are red on `f8c41ec` through tests 1-8, 12, 13 and 16-18.
