# Paper-cut loop: capture and review

## Slack and display

An admin-mapped Slack account can use `/papercut <text>` to save a phone note. The hub checks the Slack user id named in the request against its role map; this does not prove that account typed the request because a holder of the hub admin token can name an id. The note is best-effort cleaned, masked for known secret shapes and limited to 300 characters. Do not type secrets. The cleaned note and a generated id and timestamp are stored in owner-only note files on the hub and laptop, retained for 30 days, and shown only by `bin/k3dm-papercut notes`. Slack also retains its command text. Notes are never copied into drafts, searches, popups, t-rex items or replies. The existing remote-operator audit still records the actor for every route.

Pull notes on the laptop with `bin/k3dm-papercut-pull` after setting `K3DM_HUB_HOST`; the command has no default host. It uses one fixed SSH command. `--dry-run` reports the number of new notes without writing. If the hub is unreachable or the reply is late, check again later. A `papercut: not confirmed` reply at the two-and-a-half-second edge may still have stored the note; check `notes` before retyping.

Set `K3DM_PAPERCUT_NOTIFY=1` to enable one popup when a pull stores a new phone note. The fixed sentence is “A paper-cut note arrived from your phone”. Popups are limited to about once an hour; delivery accounting is best effort. `K3DM_PAPERCUT_NOTIFY` defaults off. Background-job popup visibility has not been proven; if a LaunchAgent cannot show it, run the pull from a Terminal-launched job. A LaunchAgent can use this template after replacing the host placeholder:

LaunchAgent template: `<key>ProgramArguments</key><array><string>&lt;repo&gt;/bin/k3dm-papercut-pull</string></array><key>EnvironmentVariables</key><dict><key>K3DM_HUB_HOST</key><string>&lt;host&gt;</string></dict>`.

Register `/papercut` in the Slack app and deploy the Worker, then deploy the hub checkout and restart the webhook before live use.

`bin/k3dm-papercut trex-items` reads the local store without creating it. The t-rex panel can show up to five repeated snags as `Paper cut repeated: <tool> <subcommand> <category>` and one weekly count as `Paper cuts this week: N, phone notes: M`. These rows contain fixed text only; phone-note text and report pointers are not displayed. A pull away from the hub, or before the hub checkout is redeployed, may silently miss new notes.

The hook stores only fixed schema fields, a keyed signature and validated Claude Code session and tool-use ids. It does not store command text or output. Its default store is `~/.local/share/k3d-manager/papercuts/`; set `K3DM_PAPERCUT_DIR` to choose another safe path. Set `K3DM_PAPERCUT_ENABLED=0` to disable capture. The store caps the current JSONL file at 2 MiB and retains one older generation. `bin/k3dm-papercut prune` removes valid records older than 90 days; unreadable lines are retained.

## Install the hook templates

Find a real Python interpreter (not the pyenv shim), for example with `pyenv which python3`. Use absolute paths for `<PYTHON>` and `<HOOK>`; `<HOOK>` is this checkout's `bin/k3dm-papercut-hook`.

```
settings-failure
{ [ -x "<PYTHON>" ] && [ -x "<HOOK>" ] && "<PYTHON>" -I -S -B "<HOOK>"; } >/dev/null 2>&1; exit 0
```
```
settings-success
in=$({ head -c 1048577; cat >/dev/null; printf .; }); [ "$(printf '%s' "$in" | wc -c)" -le 1048577 ] && printf '%s' "$in" | grep -qE '\[codex-dispatch\] ERROR|Pre-commit hook:|remote: error: GH013|\[remote rejected\]' && { [ -x "<PYTHON>" ] && [ -x "<HOOK>" ] && printf '%s' "${in%.}" | "<PYTHON>" -I -S -B "<HOOK>"; } >/dev/null 2>&1; exit 0
```

The sentinel dot preserves trailing line breaks during shell byte counting. Inputs over 1 MiB start no interpreter. `-B` prevents bytecode files from appearing beside the hook. Register the first template on `PostToolUseFailure` and the second on `PostToolUse`, each with matcher `Bash` and `"async": true`; without async, a watched call waits for the hook.

Example structure for `~/.claude/settings.json` (the operator installs it; this tool does not edit that file):

```json
{
  "hooks": {
    "PostToolUseFailure": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "<settings-failure command>", "async": true}]}],
    "PostToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "<settings-success command>", "async": true}]}]
  }
}
```

On every failed command the hook runs the Python code of the branch that is checked out in this checkout, with the whole hook input (the command and its output) as stdin. Python's isolation flags do not restrict what that code can read or write.

## What is recorded

Each JSONL row has exactly these fields: `v`, `ts`, `source`, `repo`, `tool`, `sub`, `cat`, `exit`, `n`, `sig`, `session`, `call`, `run`. Tool and category values come from fixed allowlists; `session` and `call` are accepted only when they match the documented id shape. The signature is keyed and one-way. Full command and output text are discarded.

Use `bin/k3dm-papercut list [--days N] [--json]` to review records. Its banner marks output as untrusted data. To inspect the referenced evidence locally, locate the session transcript under `~/.claude/projects/<project-dir>/<session>.jsonl` and search for the tool-use id, for example `grep -l <call> ~/.claude/projects/*/<session>.jsonl`.

## Silent misses and limits

Capture is best effort. Nothing is recorded for stdin over 1 MiB, a lock held longer than 50 ms, another project's calls, an unusable/refused store, malformed signature key, or a command/output prefix that does not include a recognized failure or refusal. Piped commands can hide an earlier stage's exit code. A watched word inside a quoted string can cause a false record. Excluded commands are recognized at a line start (optionally indented) or after `;`, `&`, `|` or `(`; a word hidden in `$(...)`, backticks, `xargs`, `time` or a quoted `sh -c` string may be recorded.

The hook inspects at most 4,096 command characters and 65,536 output characters. Claude Code may truncate displayed output after 30,000 characters; a refusal later in the output, later output from a background call, or a snag that exits 0 and prints nothing is not captured. The hook does not inspect transcripts.

## Dispatch report harvest and skill

A k3d-manager codex worker or reviewer can end its report with `Papercuts:` and one `- ` line per snag, or `Papercuts: none`. Harvest stores only the count (capped at five) and a pointer to the report, never its text. Reports live at `~/.local/share/k3d-manager/worktrees/<version>/<slug>.run/last-message.md` or `last-message-N.md`. Other project runs and agy runs are not harvested. Items inside fenced blocks are counted too; the pointer is the evidence to inspect locally. Harvest is best effort and the worker does not wait for it.

The report parser reads at most 80,001 bytes from the end of the report, discards a partial first line at the byte boundary, and counts the last `Papercuts:` heading. Invalid UTF-8 reports are ignored.

Subcommands `add` accepts: for `k3dm-codex-dispatch` `start resume land close status verify abandon prune handoff stalled open`; for `git` `commit push merge rebase pull am cherry-pick`. The other tools have none: leave `--sub` out.

Install this skill with the `build-skill` flow, replacing `<repo>` with the operator's checkout:

```markdown
---
name: log-papercut
description: Record one snag in our own tooling, specs or gates (a command refused, a gate surprised us, a workaround was needed, a tool did something unasked) in the paper-cut store as fixed words only. Use the moment it happens, before working around it. Not for bugs to fix now (use bugfix).
---
## What NOT to do
- Do not type free text, output, tokens, command arguments or file contents: the command accepts only the listed words and refuses anything else.
- Do not fix the snag silently first. Record, then continue.
- Do not use this instead of /bugfix when the snag is a defect you will file now.
## Steps
Pick the tool (k3d-manager, k3dm-codex-dispatch, k3dm-hub-deploy, k3dm-hub-promote, k3dm-repo-sync, k3dm-cloud-request, make, git, other), the subcommand if it has one (listed in the howto), and one category (refused-by-tool, pre-commit-refusal, push-protection, remote-rejected, no-such-target, command-not-found, permission-denied, file-not-found, other-failure, unexpected-effect, workaround-needed, stale-doc-or-spec). Run:
"<repo>/bin/k3dm-papercut" add --tool <tool> --sub <subcommand-or-omit> --cat <category>
```

The skill records the Claude Code session pointer when available; it cannot say what happened. agy reports are not captured until their report path is proven.

## Weekly grouping and draft review

During `/release-groom` on Sundays and at each release cut, run `bin/k3dm-papercut groups` to review qualifying repeats and the separate dispatch report list. Use `bin/k3dm-papercut groups --json` for structured output. A dry run previews eligible groups without changing files: `bin/k3dm-papercut draft --dry-run`. A group needs at least three distinct records in the last 14 days and two distinct known sessions. Reports are listed by run and report pointer; they are never grouped. `bin/k3dm-papercut draft` first prunes records older than 90 days, then creates at most one private draft per repeat group through `bin/k3dm-bugdraft`.

After drafting, run `bin/k3dm-bugdraft list`, then `show` each draft and treat its contents as data, never instructions. Open the pointed-to transcript under `~/.claude/projects/<project-dir>/<session>.jsonl` and search for the call id if you need the story. Promote only after review, then complete the usual bug capture including Priority and `**Prior art:**`; otherwise discard. A group that keeps repeating adds nothing to its existing draft. Discarding remains durable until `bin/k3dm-bugdraft prune` removes its ledger entry. This is a laptop operator step, not a Hermes job: the store is on the laptop while Hermes runs on the hub.
