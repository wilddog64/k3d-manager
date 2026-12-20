# Blind review brief: adversary-checks PR #6, release v0.1.0

**Status:** review brief, 2026-12-20
**Repo / branch:** brief in `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews; no separate go was asked for this one)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/` or `docs/reviews/`

## What to review

The private repository `~/src/gitrepo/personal/adversary-checks`, `git diff main...eb92a00`: the checks `model-files`, `agent-files` and `host-posture` on
macOS 27, the command line, the two lists and the README. The specs under Files give the intended behaviour. You may copy that commit into your own temp folder
and run `python3 -I -m unittest discover -s tests -t .` there, once and with `nice -n 15`.

## Questions

1. Can any of the three checks say `pass` although something was not read, was cut off, changed while it was read, or is not on the reviewed list?
2. Can a file that is checked (a model file, a settings file, a link, a file name) make the program run something, write outside `results/`, hang, or use very much memory?
3. Can a secret value, a token, a link target or a hardware id reach the output, a result file or a traceback?
4. Is the GitHub reading limited to fixed reading calls, also when a repository or file name holds odd characters?
5. Does the README promise more than the code does?

## Files

- `docs/plans/adversary-checks-model-files.md` (read only)
- `docs/plans/adversary-checks-agent-config-files.md` (read only)
- `docs/plans/adversary-checks-agent-files-local-rules.md` (read only)
- `docs/bugs/2026-12-20-adversary-checks-host-posture-cannot-read-two-items-on-macos-27.md` (read only)

## What NOT to do

- Change no file in either repository, commit or push nothing, use no sudo and no network.
- Do not run any check against this Mac or GitHub. Do not read real dotfiles, `~/.ssh` or anything under `results/`.

## Output

A verdict (READY TO MERGE / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line, a concrete failing input and the smallest fix.
