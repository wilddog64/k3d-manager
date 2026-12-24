# /ask filing: `git add` fails in the OS sandbox — `~/.gitconfig` is a symlink the profile does not cover

**Status:** OPEN — captured 2026-12-08 by Claude from the audit fix's live E4
**Priority:** P2 (filing asks write `docs/issues/*.md` but cannot commit; workaround: the operator commits the file by hand)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Filing asks cannot commit written issue files in sandbox; workaround is manual operator commits."
**Introduced by:** pre-existing (first visible now: before 44cb7e5a no `/ask claude` command ran at all)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** operator decision — since 2026-12-08 (should the agent commit and push at all? see below)
**Note (2026-12-08):** git reads with a symlinked `~/.gitconfig` fixed by 5ba0937b (`GIT_CONFIG_GLOBAL=/dev/null`, G13); the commit/push question stays open.
**Prior art:** not run; exact-slug pass: none

## What happened

Job 0ed7e0c0 (hub, 2026-12-08): the wrapper allowed `git add docs/issues/2026-12-08-audit-write-check2.md`. Inside
`sandbox-exec`, git failed with `fatal: unable to access '/Users/cliang/.gitconfig': Operation not permitted`.

On the hub, `~/.gitconfig` is a symlink to `~/.zsh/gitconfig`. The profile allows `(literal "$_GITCONFIG")`, from
`bin/k3dm-ask-bash:297` (`_profile_path "$HOME/.gitconfig"`, which most likely resolves to the target). The link path
itself sits under the `(deny file-read* … (subpath "$HOME"))` rule, so git cannot open it.

Untracked issue files are piling up on the hub (`docs/issues/2026-12-08-audit-write-check*.md`).

## Decision needed first

Should the filing agent commit and push at all?

- **Pushing from inside the agent** needs network egress and GitHub credentials in the sandbox. That cuts against the
  confinement work and the open egress P1
  (`docs/bugs/2026-12-08-ask-bash-denylist-bypassed-by-shell-reading-code-network-egress-open.md`).
- **Safer alternative:** the agent only writes `docs/issues/<file>.md`. The webhook then commits that one path, with a
  fixed message, using its own credentials outside the agent. It checks first that the only change is a new file under
  `docs/issues/`.

If git inside the sandbox is still wanted for local reads such as `git status`, allow the symlink path and its target as
two single `literal` entries. Never allow the `~/.zsh` subpath: `~/.zsh/` also holds `zshenv`, which carries a GitHub
token.
