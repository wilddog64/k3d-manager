# Blind review (Fable): M2 test runner spec, parent + children A and B

**Verdict: NOT READY.** The design is sound and needs no redesign, but five spec defects need a rev 2 before dispatch. Two are on the security boundary (B1, B2).

Method: read-only. I read the three specs and the cited code. No Docker, SSH, network or tests were run; the only commands were greps, one `git archive HEAD | wc -c` and keyword counts on `~/.ssh/config` (no values printed). Claims about Docker and OpenSSH behaviour come from my knowledge of those tools and are marked unproven where they need a capture.

## BLOCKING

**B1. The client can end up feeding the job tar to an unrestricted login shell on the M2, and "remove the key line" is not a hard off.**
- Where: parent `:75` (transport ends `-- <host>`, no remote command), child B `:32` (stdin written in a thread from the start), parent `:184`.
- `IdentitiesOnly=yes` still offers every `IdentityFile` from ssh config, not just the `-i` key. The M4 has 2 `IdentityFile` lines in `~/.ssh/config` and 1 in `~/.ssh/config.d/operator`; I did not read which hosts they belong to.
- If the restricted key is refused (not installed yet, or removed as the "hard off") and a config key is accepted, the session is the operator's normal login. With no remote command, the M2 starts a shell that reads the gzip bytes as commands.
- Show it: `ssh -G -i ~/.ssh/k3dm_remote_test -o IdentitiesOnly=yes m2jump | grep -i identityfile` lists more than one file.
- Fix, all four:
  1. Always pass a fixed dummy remote command (for example `k3dm-remote-test-v1`); the forced command ignores it and an unrestricted login gets "command not found".
  2. Write stdin only after `K3DM-REMOTE-TEST accepted` arrives.
  3. Add `-T -o ControlMaster=no -o ControlPath=none -o PreferredAuthentications=publickey`, and either `-F` a minimal config or have the client refuse when `ssh -G` shows any identity other than its own.
  4. Extend test 13 and mutant B-N5 to cover the dummy command and "no stdin bytes before accepted".

**B2. The sweep kills a running job.**
- Where: child A `:30` (step 2 runs `docker rm -f` on every labelled container) comes before the `busy` check at `:32`.
- A second connection while job 1 runs removes job 1's container and is then refused `busy`. Job 1 reports `failed rc=137`, which the client does not rerun (child B `:42`). Several agents calling `make remote-test` at once is the stated use.
- Fix: sweep only after this process holds the lock, or after it removed a stale lock. Add a test "a second serve while one runs does not call docker rm" and a mutant.

**B3. The lock leaks on refusals taken after it is acquired.**
- Where: child A `:32-33` and `:35`. The lock is taken in step 3, but the trap is only set in step 4.
- `no_image`, `image_mismatch` and `docker_down` come after `mkdir lock`, so each leaves the lock for 1020 s and every job is `busy`.
- Fix: set the trap at acquisition, remove only a lock this process owns, and have tests 8 and 3-7 assert no `lock` afterwards.
- Also: `mkdir -p "$REMOTE_TEST_DIR"` first (otherwise `busy` forever); check `docker version` before `image inspect`; a sweep with Docker down must not abort.

**B4. A silently vanished M2 is never detected, so M2 and E3 cannot be met.**
- Where: parent `:75` and child B `:31-33`. There is no `ServerAliveInterval` and no client deadline after `accepted`.
- A closed lid or Wi-Fi off leaves the TCP session hanging; `ssh` does not exit, so the client never reports `lost` (parent `:162`).
- Fix: `-o ServerAliveInterval=5 -o ServerAliveCountMax=3 -o TCPKeepAlive=yes`, plus a client deadline of `REMOTE_TEST_TIMEOUT + 60` s that kills `ssh` and returns `lost`. Add a test where the fake `ssh` hangs after `accepted`.
- C3 only covers a killed client (clean close). Add a capture for sleep and network loss.

**B5. The result line is undefined for `refused` and `error`, so the children cannot interoperate.**
- Where: parent `:91` requires `input_sha256=<64 hex>` and `image=<sha256:…>` on every line; child B `:27-28` parses anything else as `None`.
- A refusal happens before stdin is read, and `no_image` has no image. A strict parser turns every refusal into `lost` or `unreachable`, and the reason is dropped.
- Fix: give the grammar per status (for example `input_sha256=- input_bytes=0 image=-` for refused), the `reason` for passed (`ok`), `rc` for timeout, and the exit code of `remote_test_serve`.
- Missing table row (child B `:38-45`): `ssh` exits non-255 with no status line before `accepted` (plugin missing on the M2 checkout, no bash 4).
- Also say that a final status line arriving before `accepted` ends the 5 s wait.

**B6 (function, unproven). The tmpfs mounts are probably `noexec`.**
- Where: child A `:37`, `--tmpfs /work:rw,size=768m,mode=1777` and the same form for `/tmp`.
- As I recall, Docker adds `noexec,nosuid,nodev` to `--tmpfs` unless `exec` is given. Tests that run `bin/*`, repo scripts or stub executables in `tmp_path` would then fail with "Permission denied". Child B's own tests use a fake `ssh` executable.
- C4 would only find this after child A lands.
- Fix: use `rw,exec,nosuid,nodev,size=…` on both, and add to C2 "a script written to /work and /tmp executes; `mount` options recorded".

## SHOULD

- **S1. N3 has a hole through land's `--test`.** `bin/k3dm-codex-dispatch:1694` runs `bash -c "$test_cmd"`, so `--test 'make remote-test …'` makes a remote result land's gate. Test 15 is a static grep and cannot see it. Fix: the client forces local, or exits 2, under a land marker (one line in `land_env` at `:1671-1675`, added to child B's Files), or the operator accepts this in writing.
- **S2. Add a host nonce to the result line.** The container keeps the input in `/work/in` and can compute `input_sha256`. Only the `2>&1` on `docker run` stops a forged stderr line (test 13). Have `accepted` carry a random nonce and require it in the final line. Also require `ssh` exit 0 and `input_bytes` equal to bytes sent for `passed`.
- **S3. The step 4 pipeline leaves too much to guess** (child A `:36-38`).
  - How the exit code is taken from mid-pipeline.
  - What happens when the output `head` closes: the docker CLI gets SIGPIPE while the container keeps running. Say "kill the container at once on truncation".
  - How hash and byte count are collected when the container stops reading early: `tee` gets SIGPIPE, the hash is partial, and a real `failed rc=64` shows as `input_mismatch`. Say `entry.py` drains stdin to EOF.
  - The watchdog must close its fds and be killed in the trap, or the SSH channel stays open up to 900 s after the final line.
  - Stale-lock `stat` must work on BSD and GNU (pattern at `e2e_remote.sh:1058`); bats also runs on Linux CI.
- **S4. bash version conflict.** Child A `:21` says the plugin may use bash 4; A-E1 `:129` requires bats under `/bin/bash 3.2`. Pick one.
- **S5. The 5 s `accepted` window is unproven and inconsistent.** Child B `:33` counts from starting `ssh`; parent `:98` says from connecting. It must cover mDNS, auth, zsh start-up, dispatcher re-exec, `docker ps`, `pmset`, `memory_pressure`, `image inspect` and `docker version`. Measure it on the M2 in C5 and set it (about 15 s); `ConnectTimeout=5` already covers a dead host.
- **S6. Key install** (child A `:42-44`).
  - The marker-only check "does nothing" if a line with the marker exists but is unrestricted or holds another key.
  - An existing unrestricted line with the same key blob wins in sshd.
  - `printf >>` onto a file with no trailing newline glues the entry to the previous key.
  - Fix: accept only `ssh-ed25519 <blob> [comment]`, refuse if the blob is already present on any other line, verify the full option string, handle the newline. Offer `FROM=` as at `e2e_remote.sh:822-824`.
- **S7. Local fallback differs from the remote run and from the repo standard.**
  - `run_local` (child B `:34`) uses a worktree (has `.git`), while remote uses `git archive` (none). Unpack the same `src.tar` locally instead; this also avoids a registered worktree left by a killed client.
  - `make test-pytest` runs under `scripts/tests/tripwire.sh` (`Makefile:1813`); neither `run_local` nor `entry.py` does. Model-written tests on the M4 would reach the real `ssh`, `docker` and `security`. Run both through tripwire.
- **S8. Mixed and ineligible FILES are undefined** (child B `:22-23`, `:45`). Are non-matching paths (bats, `../`) run locally with pytest or rejected? What is `where=` when part ran remote and part local (clashes with `m2,m4` for a lost job)? Recommend rejecting non-matching paths with exit 2.
- **S9. Contract readers table is incomplete** (parent `:127-128`).
  - E2E lock reader `bin/dr-drill:194` is missing; a DR drill and a test job can overlap, which the operator should know for open question 1.
  - `authorized_keys` writers `bin/k3dm-machine-setup:556`, `:641-658` and `bin/hub-cutover:431-480` are missing. Both keep other lines.
- **S10. The forced command points at a mutable working checkout** (`<repo>` on the M2). The E2E runner uses a dedicated one (`e2e_remote.sh:44`). Say which checkout and who updates it.
- **S11. Env file format.** Child A sources `remote-test.env` as shell; child B's Python reads the same name. State "KEY=value lines, parsed, never evaluated" for the client.

## NIT

- Add `--pull=never` to the `docker run` flags.
- `/tmp/home` does not exist at start because `/tmp` is a tmpfs; `entry.py` must create it.
- pip on Ubuntu 24.04 needs `--break-system-packages` or a venv.
- `git archive HEAD` is now 64,849,920 bytes (spec says 64,747,520).
- The `Host m2-air …` block does not match the alias `m2jump`, so the four `RemoteForward` lines likely never applied; `ClearAllForwardings` is still right.
- `error docker_failed` could fall back to the M4.
- Intent honesty: E2/N1 show that attempts fail, not that escape is impossible; the container shares the OrbStack VM kernel. E3's "nothing left running" holds only after the job's own end or time limit, because with Wi-Fi off the M2 finishes the job while the M4 reruns it.

## Open questions for the operator

1. **Should a test job block an E2E run?** Agree with read-only. The E2E probe's 35% idle-CPU floor limits the overlap. Add the DR-drill overlap to the question.
2. **Off switch form.** The file is fine. "Remove the key line as the hard off" is only true after B1. Recommend an optional `STOP=1` on `remote-test-off` that also removes the running container.

## Checked and found fine

- **Line citations that match:**
  - `scripts/k3d-manager:16-35`, `:37-38`
  - `e2e_remote.sh:18`, `:27-31`, `:38`, `:88-90`, `:180`, `:223-225`, `:400-403`, `:408`, `:476-480`, `:801-830`, `:956`, `:1058`, `:1072`
  - `system.sh:874-885`, `:1476`
  - `Makefile:208`, `:620`, `:1779`, `:2457-2458`
  - `ci.yml:197-238`
- **Other facts that hold:**
  - `.githooks/pre-push` and `scripts/ci/fast_gate.sh` exist.
  - No `remote_test` name collisions.
  - All 183 `scripts/tests/**/*.py` paths fit the regex charset.
  - There is no `.gitattributes`, so no export-ignore drift.
  - The setup action's apt list matches the spec.
- **Forced command:** the dispatcher start-up reads no stdin and no `SSH_ORIGINAL_COMMAND`; the client can set only `LANG`/`LC_*` under default sshd; `restrict` plus `command=` also covers subsystems and forwarding.
- **Isolation flags:** `--network none`, no mounts, non-root, `--cap-drop ALL`, `no-new-privileges`, read-only root, and memory, pids and CPU limits are right. tmpfs is charged to the 2 GiB cgroup. `--log-driver none` plus the 8 MiB cap bounds disk.
- **Result channel:** stdout forgery is ignored, and "last status line on stderr" with the host writing after container exit is sound once S2 and B5 are fixed.
- **Lost job:** "rerun on the M4 once" is sound for jobs that are a pure function of commit and patch.
- **Not verifiable read-only:** OrbStack honouring the flags (C2), the image digest (C1), M2 sshd behaviour (C5).
- **Files:** `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/v1.51.0-console-mac-test-runner.md`, `…-child-a-m2-job-server.md`, `…-child-b-m4-client.md`.
