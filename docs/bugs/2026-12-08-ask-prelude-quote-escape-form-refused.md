# /ask claude: a command containing `'` is refused, because Claude Code escapes it as `'"'"'`, not `'\''`

**Status:** LIVE-VERIFIED — 2026-12-16 (hub ceca5d22, Claude Code 2.1.347; E4); fix `dc244dc2` LANDED fix `dc244dc2` (2026-12-16, combined with the other /ask guard bug; offline-tested, `docs/assets/2026-12-16-ask-guard-offline.txt`); live check after the next hub promote
**Priority:** P2 (fails closed: commands with a single quote — awk programs, jsonpath — are refused; Claude retries simpler commands)
**Introduced by:** 44cb7e5a (spec `docs/plans/v1.49.0-fix-ask-claude-shell-prelude.md` assumed the `'\''` escape)
**Should have been caught by:** spec (the escape form was assumed from bash convention; the captured fixture's command had no quote, so it was never proven from the deployed version)
**Introducing change reviewed:** yes (Neon, 2 rounds)
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Fix commit:** `dc244dc2`
**Live evidence:** 2026-12-16 · run d679aab3 · env hub-ceca5d22-claude-code-2.1.347 · scenario ask-claude-kubectl-jsonpath-cicd-images · commit dc244dc2 · proves E4
**Live evidence detail:** operator asked `/ask claude list the container images in cicd using kubectl jsonpath`; job d679aab3 logged the quoted `kubectl … -o jsonpath='{range …}'` command `allowed` and Slack showed the 7 cicd pods with their images. Log: `docs/assets/2026-12-16-ask-guard-live.txt`.
**Prior art:** `docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md` (manual) — the fix this follows; `make find-similar-docs` not run

## Evidence (hub, claude 2.1.337, 2026-12-08)

Job 0ed7e0c0, line 3 of `ask-commands.log`, mode `blocked`. The tail of the prelude, kept by the log's head/tail
truncation:

```
… && eval 'git branch --show-current && git status --short | head; kubectl --context k3d-k3d-cluster get pods -A --no-headers 2>&1 | awk '"'"'$4!="Running" && $4!="Completed"'"'"' | head -20' < /dev/null && pwd -P >| /tmp/claude-b552-cwd
```

Inside `eval '…'`, Claude Code writes each `'` as `'"'"'`. The wrapper's pattern accepts only `'\''`, so the whole
prelude is refused. This fails closed, as designed for anything unrecognised.

## Fix direction

- Accept `'"'"'` as the escape in `_ask_cc_q` and decode it to `'`.
- Keep `'\''` only if a capture shows Claude Code emitting it; otherwise drop it, so the pattern stays exactly what is
  observed.
- Proof before dispatch: capture a quoted command on the hub (2.1.337) and locally (2.1.339) with the logging stand-in
  shell.
- Tests: an inner command containing quotes, decoded exactly in both bash 3.2 and 5 (inputs built in Python or by
  prefix/suffix split); a mutant that drops the new alternative must fail.
