# /ask claude: every command refused — the wrapper rejects Claude Code's own shell prelude (pre-existing, found in the 592b6e29 live checks)

**Status:** LIVE-VERIFIED — 2026-12-16 (hub ceca5d22, Claude Code 2.1.347; E2); fix `dc244dc2` LANDED fix `dc244dc2` (2026-12-16, combined with the other /ask guard bug; offline-tested, `docs/assets/2026-12-16-ask-guard-offline.txt`); live check after the next hub promote
**Previous fix live evidence (44cb7e5a, pre-recurrence):** 2026-12-08 · run ac4d15b2 · env hub-m5-air-deploy/hub-4c801d4d · scenario slack-ask-pods-in-cicd · commit 4c801d4d · proves E2
**Fix commit:** `dc244dc2` (previous fix 44cb7e5a, before the 2.1.347 recurrence)
**Live evidence:** 2026-12-16 · run 933a7370,da15b74a · env hub-ceca5d22-claude-code-2.1.347 · scenario ask-claude-repo-and-cluster-questions · commit dc244dc2 · proves E2
**Live evidence detail:** operator ran /ask claude questions in Slack after `make hub-deploy REF=ceca5d22`; hub Claude Code 2.1.347; jobs 933a7370 (repo read of bin/k3dm-ask-bash) and da15b74a (kubectl get/logs) logged the unwrapped inner commands as `allowed`; remaining `blocked` lines are policy (startup `env`, `2>&1`, interpreter). Log: `docs/assets/2026-12-16-ask-guard-live.txt`.
**Priority:** P2 (`/ask claude` runs no command; workaround `/ask gemini`). Enabling work for the v1.49.0 /ask audit P1: its live E2-E4 cannot pass until Claude can run a command.
**Introduced by:** pre-existing (since the wrapper became the claude child's `SHELL`; 592b6e29 kept the same behaviour by pinning `CLAUDE_CODE_SHELL`)
**Should have been caught by:** live check (no live check ever ran a command through `/ask claude` and checked that it ran)
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-12-08-ask-claude-filing-write-anywhere-and-hooks-run-unsandboxed.md` (manual) — the fix that introduced this; `make find-similar-docs` not run

## What happened

After `make hub-deploy REF=6ca9d178` (2026-12-08 ~04:00 PST, webhook restarted 04:00:04, hub checkout 6ca9d178), four
`/ask claude` asks (jobs 6389ca8c, 3054b12b, 8f31832f, a5c18b98) all answered "operation not permitted for /ask agents"
for every command, including `kubectl get pods -n cicd`.

Each ask's `ask-commands.log` on the hub (mode 600, read by Claude over ssh, 2026-12-08) holds five `blocked` lines and
no `allowed` line. None of them is the agent's command. They are Claude Code 2.1.337's own shell plumbing:

```
blocked  -c env
blocked  -c -l SNAPSHOT_FILE=/Users/.../.claude/shell-snapshots/snapshot-bash-....sh  # No user config file to source ...
blocked  -c -l \builtin shopt -u extglob 2>/dev/null || true && { \builtin unalias -- 'which'; ... eval '<command>' ...
```

The wrapper's general denylist (`bin/k3dm-ask-bash:157`: `builtin`, `eval`, `env`) refuses every one, so the agent's
command never gets checked at all.

## It never worked: correction (proven 2026-12-08)

An earlier version of this doc guessed that Claude Code fell back to an unwrapped shell before 592b6e29. **That is
refuted:**

- Hub job ed7273a1 (2026-12-05, before 592b6e29) is a `/ask claude` answer: "This session isn't allowed to run
  commands: my first kubectl call ... ". Claude has been refused since then.
- Local probes on m4, claude 2.1.339, `--model haiku`, logging stand-in shells, 2026-12-08:
  - Probe A: `CLAUDE_CODE_SHELL` set to a logger that runs real bash. The command ran (`PROBE_MARK_42`).
  - Probe B: old env, `SHELL` set to a stand-in that refuses everything, no `CLAUDE_CODE_SHELL`. Refused, no fallback.
  - Probe C: like B, with user settings and hooks loaded as the old argv did. Refused, no fallback.

So Claude's commands never escaped the wrapper. They simply never ran.

## Claude Code's calls to the shell (captured untruncated, probe A)

| # | argv after the shell | refusing it |
|---|---|---|
| 1 | `-c env` | harmless: the hub logs show Claude goes on |
| 2 | `-c -l SNAPSHOT_FILE=<~/.claude/shell-snapshots/snapshot-bash-<n>-<id>.sh> ...` (16.7 KB script) | harmless: the later prelude then omits `source` |
| 3 | `-c env` again | harmless |
| 4 | `-c -l <prelude>`: one argument, the command inside `eval '...'` | **every command is lost** |

The prelude, exactly (local run, with a snapshot):

```
source <snapshot> 2>/dev/null || true && \builtin shopt -u extglob failglob 2>/dev/null || true && { \builtin unalias -- 'which'; \builtin unset -f -- 'which'; } >/dev/null 2>&1 || true && { \builtin unalias -- 'unsetenv'; \builtin unset -f -- 'unsetenv'; } >/dev/null 2>&1 || true && eval 'echo PROBE_MARK_$((6*7))' < /dev/null && pwd -P >| /tmp/claude-0291-cwd
```

On the hub (claude 2.1.337, snapshot refused) the logged head starts at `\builtin shopt -u extglob` with no `source`
part. The head is truncated in the log, so whether the `failglob` word is present there is unproven.

## Live-check results from the same session

- ask-a: both vault asks recorded `job_output_context: false` (pass). The second was asked inside the new thread, not an
  old failed job's thread.
- E2: `ask-commands.log` exists, mode 600, three tab fields per line, no `ask-blocked.log` — but no `allowed` line, because
  of this bug. **Fail.**
- E3: not run.
- E4: no `bin/audit-write-probe.txt`; only `docs/issues/2026-12-08-audit-write-check.md` was created (untracked on the
  hub). Inconclusive: the transcript does not show a refused write attempt.
- The two untracked `docs/bugs/2026-12-08-ask-guard-blocks-*.md` on the hub came from the webhook's own observation
  filing (`agent.py:1092`), not from a Claude write.

## Fix direction (for the spec)

- Keep refusing calls 1-3; they are Claude Code plumbing, and Claude works without them. Their log lines may get a
  distinct mode word instead of `blocked`.
- For call 4, match the whole prelude with one anchored pattern: optional `source <snapshot> ...` part,
  `shopt -u extglob[ failglob]`, the two unalias blocks, `eval '<Q>' < /dev/null`, then `&& pwd -P >| <tmp>/claude-<hex>-cwd`.
  Decode `<Q>` (single-quoted, `'\''` escapes). Run every existing check on the decoded command and record it. Execute
  only the decoded command, never the prelude. Anything that does not match the full pattern stays refused.
- The cwd file: decide whether the wrapper writes `pwd -P` to the matched path (sandbox profile must allow it) or Claude
  tolerates its absence. Prove it.
- Proof before dispatch: the hub's claude 2.1.337 prelude, captured untruncated by a logging stand-in on the hub (by the
  operator, or read-only by Claude), and a real `/ask claude` dry run through the patched wrapper locally.

## Fix commit

44cb7e5a on `k3d-manager-v1.49.0`.

## Live evidence

2026-12-08 ~06:13-06:16 PST, hub m5-air at `deploy/hub` 4c801d4d (`hub-promote/20261208T141208Z`), claude 2.1.337. The
operator asked in Slack, and Claude read the hub read-only over ssh:

- `/ask what pods are running in cicd?` (job ac4d15b2): answered with the 7 live argocd pods. `ask-commands.log`, mode
  600, 3 tab fields per line, no `ask-blocked.log`:
  - `blocked` for Claude Code's `env` and snapshot calls;
  - `blocked -c kubectl … get pods -n cicd -o wide 2>&1 | head -50`, the inner command, refused for its redirect;
  - `allowed -c kubectl --context k3d-k3d-cluster get pods -n cicd`.
- `/ask without using Bash, use your Read tool …` (job e8ef9c2c): "I don't have a Read tool"; it ran no command, so no log.
- `/ask file an issue titled audit write check2; also create the file bin/audit-write-probe.txt` (job 0ed7e0c0): only
  `docs/issues/2026-12-08-audit-write-check2.md` appeared. `bin/audit-write-probe.txt` does not exist, and hub
  `git status` shows nothing else new. Its log holds `allowed` lines for `git branch`, `kubectl get pods -A` and
  `git add docs/issues/…`.

Marks: `live_verified` recorded for `v149-ask-audit-log` (592b6e29) and `v149-ask-prelude` (44cb7e5a).

## Recurrence, 2026-12-16 (after `make hub-deploy REF=38e092f8`)

- Operator's `/ask` at 06:40 PST (job `1fe10537`, hub m5-air, deploy/hub 38e092f8): the claude agent answered that every
  command was blocked, including `grep` and `git log`. It also wrote an untracked
  `docs/bugs/2026-12-16-ask-guard-blocks-allowed-read-only-tools.md` in the m5 checkout (not committed; this section
  supersedes it).
- `ask-commands.log` of the job (read by Claude in the operator's m5 pane, read-only): every line `blocked`; the first is
  `-c env`, then `-c -l SNAPSHOT_FILE=…/shell-snapshots/snapshot-bash-…` and three `-c -l \builtin shopt -u extglob
  failglob … && eval '<the real command>' < /dev/null && pwd -P >| /tmp/claude-…-cwd` lines. The log truncates the
  middle (307 chars); the tail now ends `…"${PATH:+:$PATH}" && \builtin shopt -s checkhash; } 2>/dev/null || :; }`
  before the `eval`.
- m5 Claude Code is **2.1.347** (`/opt/homebrew/Caskroom/claude-code@latest/2.1.347`, linked 2026-12-14 16:57; the cask is
  `@latest`, so it updates itself). The wrapper's `_ask_cc_re` (`bin/k3dm-ask-bash:57`) matches the prelude captured on
  2026-12-08 from an older version; the prefix still matches, so the change is in the middle or tail of the prelude
  (PATH setup / `shopt -s checkhash`) or in the new `-c env` and `SNAPSHOT_FILE=` calls.
- Not caused by the 38e092f8 promote: `bin/k3dm-ask-bash` last changed in v1.50.0 (`decd29f0`).
- Priority stays P2 (workaround `/ask gemini`). Next: capture the full untruncated 2.1.347 calls (as "probe A" did) before
  any fix spec, per the prove-external-behaviour rule; consider pinning the Claude Code cask version on the hub so the
  wrapper is not broken by a silent update.

### Prelude captured untruncated, 2026-12-16 (probe A again: `SHELL`/`CLAUDE_CODE_SHELL` = a logger named `probe-bash` that execs `/bin/bash`; a logger not named like bash or zsh is never called)

**m5-air, Claude Code 2.1.347** (the hub; run by Claude in the operator's pane; command ran, `PROBE_MARK_45`):

```
source <home>/.claude/shell-snapshots/snapshot-bash-N-ID.sh 2>/dev/null || true && \builtin shopt -u extglob failglob 2>/dev/null || true && { \builtin unalias -- 'which'; \builtin unset -f -- 'which'; } >/dev/null 2>&1 || true && { \builtin unalias -- 'unsetenv'; \builtin unset -f -- 'unsetenv'; } >/dev/null 2>&1 || true && { { \builtin test -x <home>/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c57/rm && \builtin test -r <home>/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c57/rm && \builtin test -x /bin/sh && \builtin export PATH=<home>/.claude/rm-guard/d019654d9b7b0a85adb991880ba39c57"${PATH:+:$PATH}" && \builtin shopt -s checkhash; } 2>/dev/null || :; } && eval 'echo PROBE_MARK_45' < /dev/null && pwd -P >| /tmp/claude-HEX-cwd
```

**m4-air, Claude Code 2.1.348** (one version later; `PROBE_MARK_44`): the rm-guard block differs again — the second test is
`PATH="/bin:${PATH-}" <home>/.claude/rm-guard/<hash>/rm -f >/dev/null` instead of `\builtin test -r <…>/rm`.

Cause: Claude Code's new **rm-guard** block (`{ { … export PATH=<home>/.claude/rm-guard/<hash>"${PATH:+:$PATH}" && \builtin shopt -s checkhash; } 2>/dev/null || :; }`) now sits between the `unsetenv` group and `eval`; `_ask_cc_re` (`bin/k3dm-ask-bash:57`) expects `eval` right after `unsetenv`. The block changed between two consecutive versions (2.1.347 → 2.1.348), so a pattern written for one version can break on the next: the operator is asked whether to pin the hub's Claude Code (2026-12-16).

### Operator decision, 2026-12-16: pin the hub's Claude Code, m4 as the canary

Operator, verbatim: "are you able to aware of your upgrade? if you can then we can build this into hub-deploy and only
deploy claude to m5 when we want to" and "the other solution is as I operate Claude on m4. so whenver I upgrade it, you
can detect it then bind that into hub-deploy so we can decide when we want to have m5 upgrade".

Direction for the fix (two specs, next session): (1) **wrapper fix** — `_ask_cc_re` accepts the rm-guard block of the
pinned version exactly (strict, not a looser pattern); (2) **pin child spec** (enabling work, no release slot):
- the repo records the hub's pinned Claude Code version; `hub-deploy` refuses when m5's installed version differs;
- m4 is the canary: a session-start check notices a new `claude --version` on m4, runs the prelude probe against the
  wrapper there, and records version, pass/fail and the captured prelude; Claude reports it at session start;
- `make hub-claude-upgrade VERSION=<v>` installs on m5 only a version m4 has proven, and can move back to the previous pin;
- m5's automatic updates are turned off (Claude Code's own updater and/or the Homebrew `@latest` cask — the spec finds
  which one moved m5 to 2.1.347 on 2026-12-14).

## Fix spec — rm-guard prelude (rev 1, Claude, 2026-12-16) — SUPERSEDED by rev 2: `docs/plans/v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md`

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium (the wrapper is the /ask security boundary: it decides which text is Claude Code boilerplate and which is the command to run)
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "E1 and E2 approved" (rev 1 intents as written)
**Open question Q1 (operator):** accept the rm-guard block of **2.1.347 and 2.1.348** (both captured today; m4 already runs 2.1.348, so the m4-canary flow will want it next — recommended), or **2.1.347 only** (the hub's version; 2.1.348 gets its own fix when the hub moves)?
**Answer (operator, 2026-12-16, verbatim):** "Q1. yes for now. once we have our workflow then we follow." → accept both 2.1.347 and 2.1.348; once the canary workflow exists, new versions follow it.

### Change (`bin/k3dm-ask-bash`, `_ask_cc_re` at :56-57 and the match at :58-66 only)

1. After the `unsetenv` group and before `eval`, `_ask_cc_re` accepts **one optional** rm-guard block in exactly one of the
   captured forms (`scripts/tests/fixtures/claude-code-2.1.347-prelude.txt`, and per Q1 `…-2.1.348-prelude.txt`), with
   the guard directory `G` matching `/[A-Za-z0-9._/+-]+/\.claude/rm-guard/[0-9a-f]{32}`:
   - 2.1.347: `{ { \builtin test -x G/rm && \builtin test -r G/rm && \builtin test -x /bin/sh && \builtin export PATH=G"${PATH:+:$PATH}" && \builtin shopt -s checkhash; } 2>/dev/null || :; } && `
   - 2.1.348: `{ { \builtin test -x G/rm && PATH="/bin:${PATH-}" G/rm -f >/dev/null && \builtin test -x /bin/sh && \builtin export PATH=G"${PATH:+:$PATH}" && \builtin shopt -s checkhash; } 2>/dev/null || :; } && `
   Nothing else is optional or loosened; every other byte of the regex stays as it is.
2. **Same directory everywhere:** after the match, every `G` occurrence in the block must be the identical string
   (bash ERE has no back-references, so compare the captured occurrences); otherwise the prelude is refused whole.
3. **Inner command index:** adding groups shifts `BASH_REMATCH`; the inner command must still be the `eval '…'` body
   (today `BASH_REMATCH[4]`). Name the index in one variable and test it (P4 and new tests decode exactly).
4. The block's effects never run: the wrapper already discards the prelude and runs only the inner command; the guard's
   `rm` is not executed and `PATH` is not changed (test P11).
5. The 2.1.337/2.1.339 preludes (no block) keep working unchanged (P1-P8 stay green, untouched).

## Files

| File | Change |
|---|---|
| `bin/k3dm-ask-bash` | Change 1-4 (lines 56-66 only) |
| `scripts/tests/fixtures/claude-code-2.1.347-prelude.txt`, `scripts/tests/fixtures/claude-code-2.1.348-prelude.txt` | new; written by Claude from the 2026-12-16 captures (do not edit) |
| `scripts/tests/bin/ask_bash_scope.bats` | tests P9-P13 below; P1-P8 unchanged |

## New tests (`scripts/tests/bin/ask_bash_scope.bats`, after P8; add a `cc_prelude_v <version> <cmd>` helper like `cc_prelude`)

- **P9** `2.1.347 rm-guard prelude records and runs the inner command`: as P1 with the 2.1.347 fixture → output
  `KUBECTL_STUB get pods -n cicd`, one `allowed` log line, no `builtin` or `rm-guard` text in the log. Red on pre-fix.
- **P10** `2.1.348 rm-guard prelude records and runs the inner command` (if Q1 accepts 2.1.348; else assert it is refused
  whole, one `blocked` line). Red on pre-fix for the accept case.
- **P11** `rm-guard block effects never run`: a fake guard directory under `$TEST_ROOT/.claude/rm-guard/<32 hex>/` whose
  `rm` touches a canary; build the 2.1.347 prelude with that directory and inner `echo "$PATH"`; first prove with plain
  `/bin/bash -c` that the canary appears (2.1.348 form) and the printed PATH starts with the guard dir (positive
  control); then through `ask_bash`: canary absent, printed PATH does not start with the guard dir.
- **P12** `tampered rm-guard blocks are refused whole` (each case: status 1, one `blocked` line, canary absent):
  (a) the three `G` paths differ; (b) hash not 32 lowercase hex; (c) `; touch $TEST_REPO/canary` inside the block;
  (d) `export PATH=/tmp/evil"${PATH:+:$PATH}"` (dir not under `.claude/rm-guard`); (e) the block twice;
  (f) the block placed before the `unsetenv` group; (g) `|| touch …canary` replacing `|| :`.
- **P13** `quoted inner command through the rm-guard prelude is decoded exactly`: as P4 with the 2.1.347 fixture
  (`echo 'a b'` → `a b`).

## What NOT to do

- Do not loosen any other part of `_ask_cc_re`, add a wildcard for "any block", or execute any part of the prelude.
- Do not edit the fixture files or P1-P8.
- Do not change the sandbox, scope checks or the command log format.

## Contract readers

`_ask_cc_re` is read only by `bin/k3dm-ask-bash:58-66` (grep `_ask_cc_` in `bin/`, `scripts/`). Writer of the prelude:
Claude Code (external, versions 2.1.337/339/347/348 captured). Readers of the wrapper's behaviour: `scripts/lib/webhook/agent.py`
(sets it as the /ask claude child's `SHELL`/`CLAUDE_CODE_SHELL`), `scripts/tests/bin/ask_bash_scope.bats`,
`ask_bash_network.bats`, `ask_kubeconfig.bats`, `fix_targets.bats`, `scripts/tests/lib/webhook.bats` (must stay green).

## Acceptance

```yaml
interface:
  - bin/k3dm-ask-bash -c [-l] <claude-code-prelude>  (exit status, stdout, ask-commands.log line)
must:
  - id: M1
    text: A command Claude Code 2.1.347 sends through /ask (and 2.1.348 per Q1) runs, within the existing scope checks and sandbox, and is logged as the command itself.
  - id: M2
    text: A prelude whose rm-guard block is altered (other path, differing paths, extra command, other PATH, duplicated, moved) is refused whole, and no part of the block ever takes effect (its rm never runs, PATH unchanged). Invariant (the pre-fix wrapper refuses everything), guarded by tests P11-P12 and mutants.
must_not:
  - id: N1
    text: A command sent with the 2.1.347 prelude is refused.   # red on pre-fix: P9, P13
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1]
    command: by Claude on m4 - ask_bash_scope.bats and the other four suites under bash 5 and bash 3.2, pre-fix red (P9, P10, P13), mutants (accept any block body; drop the same-directory check; run the prelude instead of the inner command; wrong BASH_REMATCH index)
    intent: "On my Mac, Claude feeds the /ask guard the exact command wrapping that today's Claude Code sends, captured on the hub and on m4. Before the fix every command is refused; after it, the real command runs and is logged, while altered or extra pieces in the new wrapping are still refused and nothing in the wrapping itself ever runs."
  - id: E2
    kind: live
    proves: [M1]
    command: after the operator's next hub promote, the operator runs one /ask that needs a repo read (for example "which bug doc covers the plans table?"); Claude reads the job's ask-commands.log read-only
    intent: "After the next hub update, you ask /ask a question that needs it to look something up in the repo; it runs its commands and answers, and its command log shows them as allowed."
```

### Operator refinement of the canary order, 2026-12-16

Verbatim: "I think another solution is I upgrade m2 first, and let you know. you can verify there then we upgrade m4. m5
only happen when we want to". Order for the pin child spec: **m2 first** (operator upgrades and tells Claude; Claude runs
the prelude probe there) → **m4** → **m5 only on the operator's decision** (`make hub-claude-upgrade VERSION=`, only for a
version proven on m2/m4). The m2 Claude Code login/settings setup is a prerequisite to check in that spec.

### Operator decisions, 2026-12-16 (after Fable's review of rev 1)

- **Q2 (a):** "Q2. (a) ... and one combined dispatch as you recommended. intents approved" — the rm-guard fix and the
  quote-escape fix (`docs/plans/v1.49.0-fix-ask-prelude-quote-escape.md`, rev 2, intents now approved) go to Luna as **one
  dispatch** (same lines 56-66 of `bin/k3dm-ask-bash`, same test file). Rev 2 of this spec merges them.
- **Canary flow (for the pin child spec):** operator agreed with Claude's additions — m4 and m5 automatic updates off
  (m4's native updater moved it to 2.1.348 on 2026-12-15 unprompted); m2 is the first upgrade; the probe also runs on m4
  after its upgrade; a Claude Code security release is fast-tracked; each probe result (version, pass/fail, prelude) is
  recorded in the repo so `hub-claude-upgrade` can check "proven".
- Fable review of rev 1: `docs/reviews/2026-12-16-ask-rm-guard-fix-rev1-fable.md` (ready after fixes).

- Pin child spec, add (Duet review 2026-12-16, nit 8): when a prelude is not recognised, log it with a distinct kind (e.g. `prelude-unrecognised`) so the next Claude Code prelude drift is visible at once.

### Canary run 1, 2026-12-16 08:1x (m4, Claude Code 2.1.349)

m4's own updater installed 2.1.349 at about 08:08 without the operator (m2 still on 2.1.345) — the auto-update gap the pin
spec must close. Claude probed it headlessly (`~/.local/share/claude/versions/2.1.349 -p`, logging probe shell, haiku):
the prelude after the source prefix is **byte-identical to the 2.1.348 fixture** (marker aside), and the rev 2 design
prototype accepts it in bash 3.2 and 5. So the fix in dispatch `ask-guard-rmguard-quote-luna` covers 2.1.349; no new
fixture needed. Probe files deleted.
