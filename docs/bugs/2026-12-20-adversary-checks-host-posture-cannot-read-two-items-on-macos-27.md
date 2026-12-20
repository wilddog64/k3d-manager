# adversary-checks: `host-posture` cannot read two items on macOS 27

**Status:** OPEN
**Priority:** P2 (degraded: two of eleven items say `unknown`; nothing is wrongly reported as fine)
**Severity:** Medium
**Introduced by:** macOS 27 (the check was built against captures from macOS 26.5)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (both)
**Waiting on:** investigation
**Repo:** `wilddog64/adversary-checks` (private), branch `v0.1.0`
**Prior art:** `docs/bugs/2026-12-12-adversary-checks-listen-ports-counts-loopback-listeners.md` (list of slugs read; find-similar-docs has no credential on m4) — same item, other cause: there the rows were judged wrongly, here there are no rows

## Facts

Read-only, macOS 27.3 (26C62), arm64, 2026-12-20, by Claude, started from a Claude session:

| Item | macOS 26.5.2 | macOS 27.3 |
|---|---|---|
| `listen-ports` | `netstat -an -p tcp` lists the connections | rc 0, no output and no error, also with an empty environment; `-f inet` and `-anv` show no TCP rows either; `netstat -an` and `-i` still show other parts |
| `auto-login` | `defaults read ... autoLoginUser` without the key: time stamp, then "The domain/default pair of (...) does not exist" | one line: `Error: Could not find key 'autoLoginUser' in domain 'com.apple.loginwindow'.`, rc 1 |

The strict reply rules worked: an answer nobody has captured is `unknown`, never `pass`.

## To find out before the fix

1. Does `netstat` behave the same in an ordinary Terminal window, so it is macOS 27 and not the place the check is started from?
2. What replaces it without sudo? `lsof -nP -iTCP -sTCP:LISTEN` shows only the user's own programs; listeners of the system and of other users would be missing, so it must not say `pass` by itself. If nothing complete exists without sudo, the item becomes "own programs only" and says so.
3. Do the other nine replies have the same bytes on macOS 27? On 27.3 they were recognised.
