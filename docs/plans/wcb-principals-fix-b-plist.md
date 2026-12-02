# wcb-capture principals fix — child B: sshd logs to sshd.log (Flash)

**Status:** spec, 2026-11-28 — parent `docs/bugs/2026-11-28-wcb-capture-browser-login-principal-mismatch.md`
**Intent approved:** operator, 2026-11-28
**Review:** Fable (approve B unchanged) + Neon (key-set assert, mutant wording) folded 2026-11-28
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`

Read the parent first: Causes 2, Fix B, What NOT to do, Acceptance (P-M4, P-N3, P-E2). Inlined: macOS sshd under
launchd with `-D` and no `-e` logs to the system log; `man sshd` (OpenSSH_10.2p1, m4-air 2026-11-28): "-e Write
debug logs to standard error instead of the system log." The 2026-11-19 capture used `-D -e -f` and its log has the
auth lines.

## Change

`scripts/lib/wcb_capture/templates/capture-sshd.plist`: ProgramArguments become `/usr/sbin/sshd`, `-D`, `-e`, `-f`,
`{root}/sshd_config` (insert one `<string>-e</string>` after `-D`). Nothing else in the file changes.

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/templates/capture-sshd.plist` | add `-e` |
| `scripts/tests/bin/test_wcb_capture_plist.py` | new: P-E2 |

## Tests (P-E2)

Render `{root}` with a tmp path (as `rootd.py:282-283` does: `str.replace('{root}', root)`), parse with `plistlib.loads`,
assert ProgramArguments == the exact five-item list, StandardErrorPath == `<root>/sshd.log`, Label and RunAtLoad
unchanged, and `set(parsed) == {'Label', 'ProgramArguments', 'RunAtLoad', 'StandardErrorPath'}`. The
ProgramArguments assertion is red on the pre-fix template (P-M4); P-N3 is shown red by mutants (add `-E`, an extra
argument, or a `StandardOutPath` key) which Claude runs at verification. Add a comment naming the real capture the
expected list comes from: `docs/captures/2026-11-19-web-console/c17a-before.txt:11` (m4-air, 2026-11-19). Run `python3 -m pytest scripts/tests/bin/test_wcb_capture_plist.py -q` and
`ruff check` on it.

## What NOT to do

Touch no other file; no `-E`, no extra arguments, no StandardOutPath.
