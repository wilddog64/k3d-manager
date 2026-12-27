# `/clear` is safe at any moment

**Status:** DRAFT, rev 2, 2026-12-26 (Claude, session `k3dm`), after the review of the session `seccheck` (Opus 4.8): all five points taken in; waits for the operator at the groom of 2026-12-27
**Asked by:** operator, 2026-12-26: "I am looking for a better idea how to make this process more smooth", and "yes and also work with 4.8 so he understand the drill"
**Where the code lives:** `~/.claude` (repository claude-settings) and `.claude/hooks/handoff-on-clear.sh` here
**Risk:** low: no cluster, no access, no secret. A wrong "ok" can lose notes of one session.

## Goal

The operator never has to look for the right moment. The state of a session is on disk after each step, and the status line says whether that is true now.

## Facts (read 2026-12-26)

- `.claude/hooks/handoff-on-clear.sh` loads for `k3dm` the first section of `memory-bank/activeContext.md`, and for a named agent the private file `~/.local/share/agent-handoff/<name>/current.md`; both cut at 9000 characters.
- The handoff of `k3dm` is one large text at the end of a session, committed and pushed (a push takes about 5 minutes). Private matters need a second file beside it, because this repository is public.
- `~/.claude/statusline.sh` runs every 5 seconds and already shows the size of the context.
- After `/clear` the operator still types a first message. Claude cannot run `/clear` itself.

## Change

1. **One state file for each session, private, the same for both agents:** `~/.local/share/agent-handoff/<name>/current.md`, for `k3dm` too. Parts, in this order: limits of the operator, now running (with how to check it), next steps in order, open decisions, set aside until a date.
   Aim for 6000 characters; the hard limit is 9000, the same number at which the hook cuts, kept in one place for both. A finished item is removed, because Git and `progress.md` hold the history.
2. **When it is written:** after each landed or finished step, after each decision of the operator, and before a long background step. One or two lines change, not the whole file. The new text goes to a temporary file that is then renamed, so that nobody reads half a file. The file before the change goes to `archive/`; the last 50 stay.
3. **A small tool**, `~/.claude/bin/session-note`: `busy "<step>"` and `free` mark a step that must not be cut (a landing, a promote, a push); `check` prints one word:
   - `wait`: a step is marked busy, or the state file is older than the last message of the operator or than the last work step, it is over the hard limit, or one of these times or files is missing or cannot be read;
   - `now`: nothing of that, and the context is over 200K tokens;
   - `ok`: all else.
   Two hooks store only times, never text: one on each message of the operator, one after each Bash, Edit or Write call (the last work step). So the state file must be the last thing that is written. Work inside one long turn is seen too,
   and Claude does not have to remember a mark. The state file is written only with `session-note save` (text on stdin), and the hook does not count a call that is only this command; else a save would make itself old.
   Decision about reads: each other Bash call counts, because a hook cannot tell reading from writing. So that the word stays useful, `session-note save` is the last call of each turn that used a tool. At rest the light is then `ok`; during a turn it says `wait`, which is true.
4. **Status line:** `clear: ok`, `clear: wait (<reason>)` or `clear: now`.
5. **Restart:** each session loads its own state file and no other, with the live state as today. Both files belong to one macOS user, so this is a rule of the hook, not a lock. The operator types "go". Whether Claude Code can start without a message is read in its documentation first; without proof, "go" stays.
6. **The skill `/handoff` gets short:** check the state file, archive it, say whether it is safe. `memory-bank/activeContext.md` gets the public part once a day and at a release, for the other Macs and cloud sessions.

## What it does not do

It does not read the chat to find out whether something is missing. A decision that Claude did not write down is caught only by its time: the file is older than the message. Claude still has to write the right thing.

## Acceptance (draft)

```yaml
must:
  - after a real /clear in the middle of a work day, the new session names the running steps and the next step without a question to the operator
  - after a turn that ended with a save, the word is ok, also when the turn only read files
  - both sessions show the word in their status line, each for its own file
must_not:
  - the word is ok while a landing runs, after a message of the operator or a work step that is newer than the state file, or when a file or a time is missing or cannot be read
  - the hook or the tool of one session loads or changes the file of the other
  - a reader sees half of a state file
  - the state file or the text of a message reaches a repository
evidence:
  - id: CL-E1
    kind: offline
    proves: every word of the tool, with a scratch HOME, and a positive control for each must_not
    intent: The light never says ok when notes could be lost.
  - id: CL-E2
    kind: live
    proves: one real /clear in each session, with the operator
    intent: You type /clear and then "go", and the work continues.
interface: status line; ~/.claude/bin/session-note
```

## Questions for the operator (groom 2026-12-27)

1. Is 200K tokens the right point for `clear: now`?
2. Is it right that the handoff of `k3dm` becomes a private file, and the public one is written once a day?
