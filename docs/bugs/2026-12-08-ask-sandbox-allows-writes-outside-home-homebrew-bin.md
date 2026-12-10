# /ask claude sandbox allows writes outside $HOME: `sed -i` can edit binaries in /opt/homebrew/bin

**Status:** LIVE-VERIFIED — targeted probe of the deployed wrapper on the hub 2026-12-09 (operator "yes"). Was: LANDED — 5ba0937b, deny-by-default /ask sandbox (offline_tested 2026-12-08); live check after the next promote. Was: OPEN — captured 2026-12-08 by Claude from Neon's round-2 review of the egress spec (`v149-ask-egress-spec-neon-r2`, finding 2), reproduced on m4-air
**Priority:** P1 (security; persistence: a file planted or edited by /ask later runs unsandboxed as the operator or the webhook)
**Introduced by:** pre-existing (the profile has always been `(allow default)` with writes denied only under `$HOME`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Fix commit:** 5ba0937b
**Live evidence:** 2026-12-09 · run hub-promote/20261209T014750Z · env hub-m5-checkout-aac591fb5 · scenario write-outside-home-denied-by-sandbox · commit 5ba0937b · proves fix
**Live evidence detail:** Claude ran the deployed `bin/k3dm-ask-bash` on m5 with a scratch job dir: `touch /opt/homebrew/bin/k3dm-sandbox-probe` → `touch: … Operation not permitted`, file absent before and after (filter logged `allowed`, so the denial is the sandbox profile); positive control `kubectl --context k3d-k3d-cluster get ns default -o name` printed `namespace/default`.
**Prior art:** `docs/bugs/2026-12-08-ask-sandbox-reaches-docker-daemon-via-unix-socket.md` (manual) — same profile, network side; `make find-similar-docs` not run

## What

`bin/k3dm-ask-bash` builds `(allow default)` + `(deny file-read* file-write* (subpath "$HOME"))` + narrow allows. Nothing
denies writes elsewhere. `/opt/homebrew/bin` is `drwxrwxr-x cliang admin` on Apple Silicon, and `/opt/homebrew` is in
the wrapper's allowed diagnostic paths.

Reproduced on m4-air 2026-12-08 (today's wrapper, `K3DM_ASK_OS_SANDBOX=1`, harmless probe on a nonexistent file):
`sed -i '' s/a/b/ /opt/homebrew/bin/k3dm-nonexistent` passes every text check and reaches `sed` ("No such file").
Run against an existing Homebrew script (several, including `brew`, are shell scripts), the edit would run later,
unsandboxed, in the operator's shell or the webhook's PATH.

## Fix (proven 2026-12-08, m4-air, macOS 26.5.2)

`(deny file-write*)` then allow only the kube and helm caches, `/dev/null`, `/dev/tty`, `/dev/dtracehelper`,
`/dev/fd/*`, `/dev/ttys*`, and for bash 3.2 heredocs `(literal "/private/tmp")` plus `(regex #"^/private/tmp/sh-thd")`.
bash 3.2 ignores `TMPDIR` for heredoc files and needs write access on the `/tmp` entry itself. With that rule, creating,
deleting, renaming or chmod-ing any other `/tmp` entry is refused, as is `touch /opt/homebrew/bin/<x>`. Heredocs,
here-strings, pipes, `sort` and `git log` still work.
