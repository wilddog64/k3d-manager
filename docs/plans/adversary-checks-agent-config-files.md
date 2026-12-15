# adversary-checks: files that run when an agent opens a repository

**Status:** DRAFT — plan stub, 2026-12-13 (Claude); not a spec yet
**Project:** adversary-checks (private repository), next slice after slice 3
**Approval:** operator, 2026-12-13: "our avisory-check should cover this too" (this plan); build not approved yet
**Waiting on:** operator decision — since 2026-12-13
**Not before:** Thursday 2026-12-17 14:00 PST (the project is on hold until then)

## Why

The "AI Hulud" worm (AIR research, 2026-12-10, https://www.air.security/blog-posts/ai-hulud) uses stolen GitHub tokens to commit small files that Claude Code, Gemini CLI,
Cursor and VS Code load when a folder is opened. They start a loader that takes tokens, cloud and Vault credentials, SSH keys and agent files. The article
reports more than 400 repositories. It copies the previous commit's message and date, so the log looks normal. It reportedly wipes the home folder when the
stolen token is revoked.

Checked by hand on 2026-12-13, read-only: no trace on m4, m2 or m5, nor in all 484 branches of the 27 repositories pushed since 2026-11-01.
That check is worth repeating by itself.

## What the check does

1. **Files that run by themselves, against a known list.** In every checkout and every GitHub branch: `.claude/settings*.json`, `.claude/hooks/*`, `.mcp.json`,
   `.gemini/`, `.codex/`, `.cursor/`, `.cursorrules`, `.windsurfrules`, `.vscode/tasks.json`, `.devcontainer/`. The known list holds path and content hash. A new or
   changed file fails until the operator accepts it. This also finds the next worm, with other names.
2. **This worm's traces:** `.github/setup.js`, hooks or rules that run it, workflow steps using `deploy-pipeline-action`, `~/.cheopis/`, repositories described
   "Abra Teams Live", commit messages with `DontRevokeOrItGoesBoom`.
3. **Push time against commit time:** a branch pushed long after its newest commit date is reported, because the worm fakes commit dates.
4. **Repositories the operator did not create:** against a known list.

On a finding it reports and stops. It never deletes, and never revokes a token: the advice is to check the machine first, then rotate from a clean one.

## Open questions for the spec

- Reading all private repositories needs a GitHub login with read access. Which one, and stored where?
- Run by hand, or on a schedule with a Slack alert?
- Codex was not mentioned in the article. Which Codex files run by themselves needs proof from the installed version.

## Not in scope

Files in other people's repositories. Opening an unknown repository with an agent stays a separate question for the sandbox work.
