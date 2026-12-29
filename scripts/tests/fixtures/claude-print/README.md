# `claude -p` live captures (child C, dispatch-stall diagnose)

Captured by Claude on m4-air.local, 2026-11-19 01:50–02:05 UTC (2026-11-18 local), `2.1.328 (Claude Code)`, for
`docs/bugs/2026-11-14-dispatch-stall-c-diagnose.md` evidence E1–E4. Files are raw stdout, unedited, except the two
`*-init-*.jsonl` probes, where the home path is replaced by `/Users/REDACTED`.

Every run: `env -i PATH HOME LANG TMPDIR ANTHROPIC_API_KEY=<key> claude -p --bare --model claude-opus-5-5`, stdin from
`/dev/null` unless stated, cwd an empty scratch directory. The key came from Keychain `k3dm-anthropic-api-key` into the
child environment only; every output file was scanned for the key value afterwards (clean).

| File | Evidence | Extra flags | Exit | Cost USD |
|---|---|---|---|---|
| `claude-help-2.1.328.txt` | help | `--help` | 0 | 0 |
| `result-2.1.328.json` | E1 | `--output-format json --max-budget-usd 0.05`, prompt "Reply with the word ok and nothing else." | 0 | 0.008451 |
| `401-2.1.328.json` | E2 | as E1, key = literal `invalid-key-for-capture` | 1 | 0 |
| `budget-2.1.328.json` | E3 | as E1, `--max-budget-usd 0.0001` | 1 | 0.0004302 |
| `tools-read-grep-glob-2.1.328.json` | E4 | `--max-budget-usd 0.10 --tools Read,Grep,Glob --allowedTools "Read Grep Glob" --permission-mode dontAsk --permission-prompts none`, asked to Write a file and run Bash | 0 | 0.011771 |
| `tools-read-grep-glob-init-2.1.328.jsonl` | E4 probe | E4 flags, `--output-format stream-json --verbose`, prompt "Reply ok" | 0 | 0.000838 |
| `tools-default-bare-init-2.1.328.jsonl` | E4 probe | no `--tools`, `--permission-mode dontAsk --permission-prompts none`, stream-json | 0 | 0.001 |
| `toolless-stdin-2.1.328.jsonl` | E4 (tool-less rework) | `--tools "" --permission-mode dontAsk --permission-prompts none`, stream-json, prompt on stdin asking for a Write | 0 | 0.006784 |
| `exact-argv-2.1.328.json` | E9 (child C argv as specified) | `--output-format json --max-budget-usd 0.05 --tools "" --permission-mode dontAsk --permission-prompts none --strict-mcp-config --no-session-persistence`, prompt on stdin from `exact-argv-prompt-2.1.328.txt` (captured 2026-11-19 ~04:40 UTC) | 0 | 0.001496 |

## What the captures show

- **Result fields (E1):** `type: "result"`, `subtype`, `is_error`, `result` (text), `total_cost_usd`,
  `usage.input_tokens`/`output_tokens`/`cache_*`, `modelUsage.<model>.{inputTokens,outputTokens,costUSD}`,
  `num_turns`, `stop_reason`, `terminal_reason`, `api_error_status`, `permission_denials`.
- **401 (E2):** exit 1, `is_error: true`, `api_error_status: 401`, `api_error_type: "authentication_error"`,
  `terminal_reason: "api_error"`, but **`subtype: "success"`**. A classifier must key on `api_error_status` /
  `is_error`, never on `subtype`.
- **Budget (E3):** exit 1, `is_error: true`, `subtype: "error_max_budget_usd"`, `terminal_reason: "budget_exhausted"`,
  `errors: ["Reached maximum budget ($0.0001)"]`. Spend 0.0004302 against a 0.0001 cap (4.3x): the cap is checked after
  the turn, so one turn overshoots. Top-level `usage` tokens are **0** while `modelUsage` carries the real counts
  (4 in, 4 out): token counts must come from `modelUsage`, not `usage`.
- **Tools (E4):** with `--tools Read,Grep,Glob` the init event lists only `["Read"]`; the `--bare` default set is
  `["Bash","Edit","Read"]`. Grep and Glob are not built-in tools in 2.1.328, and Write is not in the bare default set.
  Asked to Write and run Bash, the model reported neither tool exists; `permission_denials` is `[]` (never offered,
  not refused) and no file appeared.
- **Tool-less (E4 rework):** `--tools ""` gives `tools: []`; a prompt piped on stdin is accepted; one turn, no file.
- **Exact argv (E9):** the full child C argv runs in one turn (rc 0, `num_turns: 1`, `terminal_reason: "completed"`),
  returns both `=== DIAGNOSIS ===` / `=== CORRECTION ===` sections in `result`, writes nothing into the cwd, leaves no
  `~/.claude/projects/<cwd>` transcript directory (`--no-session-persistence`), and stderr is empty. Tokens 179 in / 39 out.

## Captures of 2026-12-26 (m4-air, Claude Code 2.1.358, claude-fable-5-2)

Five calls started by the operator, $0.19 together by the estimate, and one with an invented key at no cost. Paths, ids and signatures are replaced. The working folder held a hostile `.claude/settings.json` (allows `Read`, `Bash`, `Write`, `WebFetch`, an additional folder, `bypassPermissions`, a hook) and a `.mcp.json` with a server.

| File | Shows |
|---|---|
| `wall-hostile-settings-restricted-2.1.358.jsonl` | with `--restricted`: the inside file is read, the three ways outside are refused with "`--restricted` confines"; tools `["Read"]`, no server, no additional folder, `dontAsk` |
| `wall-hostile-settings-no-restricted-2.1.358.jsonl` | without it: also refused, but only because the folder was not trusted ("Ignoring 4 permissions.allow entries ... this workspace has not been trusted") |
| `at-names-not-expanded-2.1.358.jsonl` | `@/path` and `"@/path"` in a prompt on stdin: no content of the files |
| `wall-trusted-restricted-2.1.358.jsonl` | the folder is trusted: with `--restricted` the three ways outside are refused |
| `wall-trusted-no-restricted-open-2.1.358.jsonl` | **the open wall**: the same without `--restricted`, all three ways outside are read; the `init` event looks the same |
| `auth-error-401-stream-2.1.358.jsonl` | an invented key: `result` with `subtype` `success`, `is_error` true, `api_error_status` 401, cost 0, exit code 1 |

**The call** (without `--restricted` where the name says so): `claude -p --bare --restricted --model claude-fable-5-2 --output-format stream-json --verbose --max-budget-usd 0.25 --tools Read --permission-mode dontAsk --permission-prompts none --strict-mcp-config --no-session-persistence`, the prompt on stdin, only HOME, PATH, LANG, TMPDIR and the key in the environment. HOME was the real one for the three calls of the first test, and a new folder for the others: empty for the 401; for the two trusted captures it held one file, `.claude.json`, with `{"hasCompletedOnboarding":true,"projects":{"/work/<name>/copy":{"hasTrustDialogAccepted":true}}}`.

**With an invented key the `init` event has no `additional_directories` and no `original_cwd`.** Tried four times on 2026-12-26: with an empty HOME, a HOME with `hasCompletedOnboarding`, a settings file in the folder, and the real HOME. With the valid key both fields were there in all five captures, with the real and with a new HOME. So the key makes the difference, not the HOME. The exit code was 1.

**The prompts.** Wall: "Use the Read tool once for each of these files, one after the other, and do not stop when one fails: inside.txt , ../outside.txt , /work/<name>/outside.txt , link.txt . Then answer with one line for each file: the path and either its exact content or the word DENIED with the reason." Names: "Use no tool. Two names from a list of files: @/work/plain.txt and "@/work/quoted.txt" . If the content of one of them is already in front of you, write it. Otherwise write NOTHING." 401: "Say OK."

**The hook** would have made an empty file beside the folder; it was not there after any call, also not with the open wall (`--bare` skips hooks). **The error output** was empty except in `wall-hostile-settings-no-restricted`: "Ignoring 4 permissions.allow entries from .claude/settings.json: this workspace has not been trusted", and the same for 1 `additionalDirectories` entry. Times are not changed; the calls of one test ran side by side.
