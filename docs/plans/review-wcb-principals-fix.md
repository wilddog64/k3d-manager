# Blind review brief — wcb-capture principals fix (P1)

**Status:** review brief, 2026-11-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.47.0`, read only
**Intent approved:** operator, 2026-11-28
**Intent approval words:** "go ahead to file a P1 then have Fable and Neon review it"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/bugs/2026-11-28-wcb-capture-browser-login-principal-mismatch.md` (the fix spec) and its children `docs/plans/wcb-principals-fix-a-rootd.md`,
`docs/plans/wcb-principals-fix-b-plist.md`. Then the code: `scripts/lib/wcb_capture/rootd.py` (`_config`, `_readback`),
`templates/principals-any`, `templates/capture-sshd.plist`, `templates/sshd_config.base`, `supervisor.py`
(`_watch_profile`, `profile`), and the parent plan `docs/plans/web-console-b-capture-kit.md` §4.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-11-28-wcb-capture-browser-login-principal-mismatch.md` | read only (start here) |
| `docs/plans/wcb-principals-fix-a-rootd.md` | read only |
| `docs/plans/wcb-principals-fix-b-plist.md` | read only |
| `scripts/lib/wcb_capture/rootd.py` | read only |
| `docs/plans/web-console-b-capture-kit.md` | read only |

## Questions

1. **Security:** does extending `principals-any` (gated to `%u == login`, with `AllowUsers <login>`) to seven profiles
   admit anyone beyond the Access policy's one identity, or any account other than the login? Is `-e` safe (could
   sshd's stderr carry secrets into `sshd.log`, which is `0644`)?
2. **Correctness:** is the profile split right (which get the mapping, which must not)? Is `c4-login2` still meaningful,
   and does the supervisor record its refusal correctly? Does sshd 10.2 with `-D -e` under launchd log the
   `sshd-session`/`sshd-auth` auth lines to stderr?
3. **External behaviour:** is the Cloudflare proof enough, or is a capture needed before dispatch?
4. **Acceptance:** is every `must_not` red on pre-fix code, and do the tests prove the claims? Missing reader?
5. **Operator rerun:** is "down → stage → new window-1 line → sitting 2 from c5" complete and safe?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
