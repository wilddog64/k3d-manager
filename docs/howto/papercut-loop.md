# Paper-cut loop: capture and review

The hook stores only fixed schema fields, a keyed signature and validated Claude Code session and tool-use ids. It does not store command text or output. Its default store is `~/.local/share/k3d-manager/papercuts/`; set `K3DM_PAPERCUT_DIR` to choose another safe path. Set `K3DM_PAPERCUT_ENABLED=0` to disable capture. The store caps the current JSONL file at 2 MiB and retains one older generation. Nothing is deleted by age yet; removing records older than 90 days comes with the weekly grouping (part C).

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
