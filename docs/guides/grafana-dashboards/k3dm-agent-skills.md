# k3dm Agent Skills

The **k3dm Agent Skills** dashboard reports installed skills, invocation counts, last use, and missed-skill opportunities from Claude Code transcripts. The scanner stores only validated skill names, timestamps, and integer counts; transcript content stays on m4.

`skill_tool` counts a model Skill tool call. `slash_command` counts a typed user command. `window` selects 7 days, 30 days, or all retained history. Every installed skill appears, including skills with zero invocations. Last use is the timestamp of its most recent call or typed command.

The opportunity rules are:

- **bugfix:** writing a Markdown file under `docs/bugs/` (excluding `README.md`) through Write, shell redirection, or `tee`.
- **verify-dispatch:** running `codex-dispatch land` or `make codex-land`, excluding help.
- **spec-review:** starting a non-review plan or bug spec with `codex-dispatch start --spec`, or `make codex-dispatch SPEC=…`, excluding review role/specs.

A session counts as missed when it has a rule trigger but no call or typed command for that skill anywhere in the parent session or its subagents. One skill call anywhere clears all triggers in that session, so misses are undercounted and never overcounted. False positives remain possible when a shell command genuinely performs a trigger action for an unrelated reason. Resumed sessions that copy history can be counted twice. Malformed transcript lines are skipped.

No transcript content leaves m4. The dashboard reports aggregate counts and allowlisted skill names only.
