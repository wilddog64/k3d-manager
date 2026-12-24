# t-rex: the "waiting on you" page

**Status:** DRAFT — parent plan; not dispatchable. Child specs follow once the open questions are answered
**Approval:** direction, operator 2026-12-14 "Yes"; iPhone first with a wider iPad layout, panes to January, operator 2026-12-18 "yes"
**Intent approved:** pending
**Stub:** `docs/plans/t-rex-waiting-on-you-stub.md`
**Mock-up:** `docs/assets/2026-12-18-trex-waiting-page-mockup.html`, viewable at https://claude.ai/artifact/Cd6aMASLjmdz1oHRmQWHwE (private)
**Repos:** t-rex (the page), k3d-manager (the data)
**Target:** in daily use by 2026-12-31

## What the operator gets

One read-only page, opened from the iPhone's Home Screen over Tailscale. It shows what waits on the operator first, then what is working, then what finished today. Wider screens put the last two in a second column. No buttons: answers stay in chat.

## What was measured (m4, 2026-12-18, read only)

| Fact | Where | Consequence |
|---|---|---|
| Waiting rows get the id `waiting/{index}` | `bin/k3dm-trex-source:109` | Ids shift when one item clears, so alerts and "waiting since" would be wrong. Needs stable ids |
| A finished dispatch appears as a run and again as "land or abandon" | `bin/k3dm-trex-source`, live output | One card per dispatch |
| Review runs started without `--role review` are listed as waiting | live output: `review-cve-rescan-cd-astra`, `-neon` | Noise in the first list; close or link them |
| CI `in_progress` is reported as `ok` by the queue and dropped by the source | live output; `bin/k3dm-trex-source` skips `ok` | The page must be able to say "CI running" |
| Questions asked in chat are recorded nowhere | `scripts/lib/waiting_queue.py` has only ci, dispatches, prs | New source, child A |
| Unknown item keys are ignored by t-rex v0.0.1 readers | t-rex `docs/source-protocol.md`, "Forward compatible" | Proof fields can be added within `t-rex/v1` |
| Tailscale 1.104.7 (`macsys` build), `https` capability present, cert domain set, no serve config | `tailscale version`, `status --json`, `serve status` | `tailscale serve` can front a local port with HTTPS |
| kgi-vm, m2 and m5 are tagged devices; the iPhone and iPad are signed in as the operator | `tailscale status` | Being on the tailnet is not proof that the reader is the operator |

## Design

1. **t-rex serves the page from m4**, where the dispatch ledger is. A new subcommand listens on 127.0.0.1 only; `tailscale serve` adds HTTPS and the private name. Never Funnel.
2. **Plain HTML from the server, no JavaScript.** GET and HEAD only, on `/` and one address per repo (see "One tab per repo"). Strict content policy, no outside font, image or script, `no-store`. It refreshes itself every 30 seconds.
3. **Every title is untrusted text.** Existing `sanitize::clean`, then HTML escaping. No field from a source becomes a link unless it is an `https://github.com/` address.
4. **Old data is never shown as fresh.** The header states the age. A failed source gets its own line, and "nothing needs you" appears only when every source answered.
5. **Reader check.** The server checks the Host name and the login that `tailscale serve` reports, and refuses anything else. **Proof owed before dispatch:** a read-only capture of those headers from the iPhone and from a tagged device on this Tailscale version.
6. **No pane code.** The page does not use or change the v0.0.2 pane server.

## Children

| Child | Repo | Content | Dates |
|---|---|---|---|
| A (`docs/plans/t-rex-waiting-page-child-a-questions-and-ids.md`) | k3d-manager | Questions from chat: a small command records a question (text, options, suggestion, why the operator) and closes it when answered; stable ids; one card per dispatch; CI running state | DONE 2026-12-18, live-verified (dd17c4c1) |
| B (split into B1-B4, 2026-12-18) | k3d-manager | Proof line: checks approved, faults caught, CI, landed. Fields absent from the record read "no record", never a pass | Dec 22-24 |
| B1 (`docs/plans/t-rex-waiting-page-child-b1-repo-facts.md`) | k3d-manager | Per repo: version, CI, where it runs, promote state | first |
| B2 | k3d-manager | The eight steps per repo, and the error lines for red | after B1 |
| B3 | k3d-manager | Agents: tokens, limits, short exchange | after B1 |
| B4 | k3d-manager | Cards: who answers, terminal jobs | any time |
| B5 (operator, 2026-12-19) | k3d-manager | Open P0/P1 bugs per repo: name, age, waiting on, fix in progress | after the session-start check lands |
| C | t-rex | The page: server, layout, reader check, start at login | Dec 25-27 |
| D | k3d-manager | One alert per new item. First to be dropped if late | Dec 28 |
| F (`docs/plans/t-rex-waiting-page-child-f-answers-read-aloud.md`, stub) | t-rex, k3d-manager | Answers read aloud by the device; approvals only by tapping | January, after the input box and the cards with buttons; by 2027-01-20 |
| G (`docs/plans/t-rex-waiting-page-child-g-topics.md`, stub) | k3d-manager, t-rex | Topics like Slack threads; one Claude behind all of them | January, with the conversation; by 2027-01-20 |

Dec 29-31 is daily use and fixes. A and C do not share files, so C can start while A is in review.

## Not in this plan

Approval buttons, panes, Chinese, history, access from outside Tailscale, the station-by-station workflow view.

## Operator sketch, 2026-12-18 ("Rough idea")

A hand drawing titled "T-Rex Command Center": left column "Repo" (k3d-manager, T-Rex, adversary-check, ...); middle "Claude response" with "text input" under it; right column "agent-status", "various agent activities".
Mock-up: `docs/assets/2026-12-18-trex-command-center-mockup.html`, viewable at https://wilddog64.github.io/k3d-manager/t-rex/ (public, branch `gh-pages`, folder `t-rex`; operator, 2026-12-20: "can you turn artifact into github web page like others?") and at https://claude.ai/artifact/AygQuw9dZUfmuDksYwN918 (public). Both are copies of the file: edit the file first, then publish both. Sample content only. Since 2026-12-20 it shows topics (child G) and "Read aloud" (child F). On the phone the repo column becomes a row at the top and agent status moves below the input (Claude's reading, not in the sketch).

Operator, 2026-12-18: "if I switch between repo, I should be able to see what agent work from the right side (panel) and maybe ready to promote?" So the right column follows the chosen repo and ends with a "Ready to promote?" card:

- Content: yes / not yet / nothing to promote, commits ahead of what runs now, and each check that decides it. Proposed checks: CI passed on the exact head, no dispatch exited and not landed, no open P0 or P1 bug. A check that cannot be read shows "unknown" and the answer is then "not yet".
- Source for k3d-manager: `bin/k3dm-hub-promote status` (prints `deploy/hub`, the last three promote tags and commits ahead; run 2026-12-18 on m4: 101 ahead). tw-stock-demo needs its own source, not checked yet. Repos released by tag only show "nothing to promote".
- The card only informs. Promoting stays an operator command.
- Waiting rows carry `project: null` today (`bin/k3dm-trex-source`), so child A must fill it for the repo filter. The promote card belongs to child B.

Operator, 2026-12-18: "can we see agent commucation in brief?" So each agent row opens to a short exchange: who wrote, and one or two lines per round.

- Source: the run directories under `~/.local/share/k3d-manager/worktrees/<version>/<slug>.run/` hold `prompt.md`, `prompt-N.md` (Claude's instruction) and `last-message.md`, `last-message-N.md` (the worker's answer); seen 2026-12-18 on m4, 35 of 37 v1.51.0 runs have a last message. `review-cve-rescan-cd-neon` has none, so where an agy run keeps its answer is still to be found.
- Brief means cut from the recorded text, not rewritten by a model: the opening lines up to a fixed length. First prompts are mostly standing rules, so round 1 shows the spec's title instead.
- The text is untrusted and may quote command output: secret filter in the k3d-manager source before it leaves the run directory, then the page's own escaping. Never the full logs.
- Only finished rounds have text. A running agent shows its last instruction and how long it has run.
- Belongs to child B (data) and child C (view).

The text input is a scope change: a page that can write to a Claude session can make it run commands on m4, so it is no longer read-only and needs its own threat model, login step and review. Split approved, operator 2026-12-18: "sounds good":

- December: the same three-part layout, read-only. The middle shows what waits on the operator for the chosen repo, with Claude's recorded questions.
- January: Claude's full responses and the text input, together with the pane work.

## Command center: projects and where they run (operator, 2026-12-18)

"I image t-rex as commnd center. so t-rex can access the projects we managed and where it deploys to"

- Each repo shows a "Runs on" part beside the promote card: the place, the version running there, how many commits the repo is ahead, and whether the place answers. A value that cannot be read says "unknown".
- Nothing records the places today. `scripts/etc/projects.list` has five fields and `waiting_queue.prs()` refuses any other number, so the places go into a new file, not a sixth field.
- Known: k3d-manager runs on the hub (m5) from `deploy/hub`; tw-stock-demo on kgi-vm, installed with `make demo-host-install HOST=... REF=...`; hoverfocus is installed on a Mac with `make install`; the others have no deployment recorded yet. How to read the running version on kgi-vm is not checked.
- Project and repo mean the same: one project, one repo; the page says "Repo". shopping-cart is "just a collection of related repo/project" (operator, 2026-12-18): a group name above its repos, not an entry of its own. A group may carry the sum of what needs the operator. No shopping-cart repo is in `projects.list` today; adding them is not part of December.
- t-rex holds no deployment credentials. It shows what k3d-manager's own read-only commands report.
- December: show only (child B data, child C view).
- Later: **the page can also start a deploy. ANSWERED 2026-12-18 "B"** (after the drawings at https://claude.ai/artifact/Tz9y5CSkh5QPGs8zuVvVbP, private). It is the last step: after the January security review and after the input box has proven safe. Each deploy asks for a confirmation that names the repo, the commits and the place. It goes through the existing promote and deploy commands and their checks, never around them. It gets its own plan and threat model.
- Operator, 2026-12-19, on the Argo CD upgrade approval: "the last approval can also send to slack as a card. this should also happen on t-rex when it become real". So the
  Argo CD upgrade card (`docs/plans/argocd-ha-zero-downtime-upgrade.md`, A7) is the second kind of approval on this page, after the hub promote. Until the page may approve, it
  shows the request as a waiting item and points to Slack.
- Operator, 2026-12-18: "mostly like we can do the same from slack". So Slack and the page share one path: both only create the same approval request (`promote-request`, plan `docs/plans/v1.51.0-remote-promote-3a-cloud-request-card.md`), and the same checks run after it. Build it for Slack first; before the page's button is planned, ask whether it is still wanted.

## Open P0 and P1 bugs on the page (operator, 2026-12-19)

"yes, also t-rex might need these too.." (after two P0 fixes waited a week without anybody raising them)

- Today child B1 only gives one check per repo, `bugs`: fail with "open P0/P1 bug" (`scripts/lib/trex_projects.py:365-370`). It does not say which, how old, or whether a fix runs.
- B5 adds the list: file name, priority, days since it was found, waiting on, and the running build. It reuses `scripts/lib/urgent_bugs.py`
  (`docs/bugs/2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md`), so the page, the session start and Slack agree.
- The page shows them on top, above the pipelines: a P0 without a fix in red, with one being fixed in amber. "Nothing needs you" never appears while a P0 has no fix. A list that cannot be read says so.
- No extra Slack alert from t-rex for these: the daily reminder (`docs/bugs/2026-12-19-open-p0-and-p1-bugs-have-no-daily-slack-reminder.md`) does that, so child D leaves bugs out.
- B5 (data), child C (view).

## Several repos at once (operator, 2026-12-18)

"so can we select multiple projects then it will show multiple pipelines at the same time?"

- A checkbox per repo and "Show all". Cmd + click still opens a browser tab.
- The middle part is split (operator, same day: "part of the screen for pipelines but we still need to have the other part to interact with you. so I when I saw red, I can ask you to check"): pipelines on top, at most about half the height and scrolling on their own; the conversation and the input box below.
- The lower part always belongs to one repo, named above the conversation and in an "About" list at the input box. Tapping a pipeline's repo name switches it. A message goes only to the repo named there.
- Each pipeline has "Ask Claude". When a step or CI is red it reads, for example, "CI is red: ask Claude to check"; a tap switches to that repo and fills in the message, and the operator still presses Send. It never replaces text already typed.
- When the step is red because it waits for the operator, the link reads "Answer the question" and opens that card, with nothing filled in.
- Agent status is grouped by repo. The promote card shows only with one repo.
- December: pipelines on top, the chosen repo's cards below, no input. January: conversation, "Ask Claude" and input.
- The choice is in the address (`/?repos=a,b`), so it can be bookmarked and needs no JavaScript in December. Unknown names are ignored and not repeated on the page.
- Child C.

## Error hint on red (operator, 2026-12-18)

"and if I hover the red, it will provide hint for what error (maybe a few line of error trace)"

- Mac: hovering over anything red, or reaching it with the keyboard, shows a small box: what failed, when, and the error lines. Touch: "See why", a red step or a red agent line opens it; a tap elsewhere closes it.
- At most 6 lines of 160 characters, cut from the log, never rewritten by a model. Choose the lines that name the failure (assertion, error, exit code); when none is recognised, show the last lines and say so.
- Red that is not an error says so: "Not an error: it waits for your answer, since 1 day".
- A log is untrusted and may hold secrets: the secret filter runs on the whole log text before the lines are cut, on m4, then the page escapes them. Full logs never reach the page.
- Sources to prove before the spec: failed CI lines through `gh` for the exact commit (fetched once per failed run and kept, not on every refresh), and `land-test.log` or the worker's exit code for dispatches. Without a trace the box says "no details recorded".
- December, without JavaScript: the same box with CSS hover and a fold-out on touch. Child B (data), child C (view).

## Terminal jobs (operator, 2026-12-18)

"but there are still a ot things need to be done from ssh session, like unlock keychain. so can we build that tty interavyion in t-rex?"

Decided (operator, same day): "I actually like both: one for web cnsole, the other for terminal. or t-rex can run on both". Claude's reading: t-rex runs in both places, with the same cards from the same data.

| Where t-rex runs | What "Open terminal" does |
|---|---|
| Browser | Opens a one-time window for that one command (2026-12-20, see "One-time window" below; before: the web console in a new tab); the page itself contains no shell |
| Terminal app (the TUI, over ssh or locally) | t-rex steps aside and starts the operator's own shell in the same window, with the command shown above the prompt; `exit` returns to t-rex |

- The TUI needs no extra login, because the operator is already logged in to that machine, and no multiplexer: one shell at a time, nothing kept running. It does not use the v0.0.2 pane server and does not settle dtach or tmux.
- The TUI today (`main`, v0.0.1) is read-only. This is a new t-rex child E, in January 2027 (operator, 2026-12-18: "yes").
- If the job is for another machine than the one the TUI runs on, the card says so and offers only the command.

- A terminal job is a card with the machine, the exact command, "Open terminal", "Copy command" and "Done". The command is shown, never run or typed for the operator, in the browser or in the TUI: it comes from source data, which t-rex treats as untrusted.
- "Open terminal" links to the [web console](v1.45.0-web-console-ssh-behind-cloudflare-access.md) in a new tab. Its login (Cloudflare Access, then TOTP) stays as it is. Part A is live, part C is verified offline, part B still needs captures C3 and C13 and its spec. Until B is live the button is absent and "Copy command" stays, for use in the operator's own ssh session.
- Reason: a shell inside t-rex would put full control of m4 behind the page's single Tailscale check and need a second login gate, review and idle lock that the web console already has. It would also need JavaScript on a page that has none in December.
- Passwords are typed only at the terminal's own prompt, never in the page or its message box, so they never reach Claude or a log.
- "Done" is a claim: Claude checks the result where it can, by exit code only, before closing the item.
- Keychain across sessions: with the handover below the command runs in Claude's own session, so the question whether an unlock in another session carries over no longer blocks this.
- December: card with "Copy command" (child B data, child C view). "Open terminal" follows web console part B.

## Handover: Claude starts the command, the operator types (operator, 2026-12-18)

"for tty interaction, I am think about gemini's way. the request happen at console but can hand over to operator for input. I wonder if this is possible?"

Possible; the fixed list is confirmed, with only the Keychain unlock on it (operator, same day: "probably just keychain. some of other commands, we can always build sudo list to allow them to be execute via that way, right?").

1. Claude starts the command in a held terminal (dtach or tmux, the operator's January choice; the probe used dtach). It stops at its prompt.
2. The card reads "Waiting for your input", with the command and "Take over".
3. "Take over" attaches the operator to that same prompt: in the TUI in the same window, in the browser through the web console.
4. The command ends, the operator is back in t-rex, and Claude reads the exit code.

Probe, m4, 2026-12-18, dtach, throwaway keychain with a dummy password, deleted afterwards: locked before (`show-keychain-info` exit 36 from Claude's shell); command held at its prompt; a scripted second terminal attached and typed the password; password not shown on the screen; command exit 0; then exit 0 from Claude's shell. Not proven: the login Keychain, a person typing, a phone, the web console.

Rules:

- Risk: the operator types a password into a program an agent started, and an agent runs as the same user, so it could in principle start a look-alike or watch that terminal. This is not a barrier against a hostile agent.
- So only commands on a short fixed list may be handed over; the list is in the repo, with the full program path (`/usr/bin/security unlock-keychain`), and changes to it are reviewed. Anything else is a "Copy command" card for the operator's own shell.
- The holder starts the command from the list entry, not from text Claude supplies, and the card shows that entry.
- Claude reads the exit code only; the terminal's output is not recorded or sent to Claude. The holder's socket is private to the operator (mode 0600, directory 0700).
- A prompt nobody answers ends after 30 minutes and the card says so.
- `sudo` is not on the first list. Commands can be added later, one at a time, each by one of two ways:
  - **Handover with `sudo`:** the operator types the password every time (`sudo -k` first, so no earlier login is reused). For anything that changes the machine.
  - **A sudoers entry without a password:** no prompt and no handover, so any agent running as the operator can run it at any time. Only for harmless, read-only commands: exact path and arguments, no wildcards, root-owned file in a root-owned directory. Each entry is the operator's decision and is installed by the operator.

Part of child E (terminal app) and, for the browser, after web console part B.

**One-time window (operator, 2026-12-20):** "I like a one off popup terminal window to run command rather than open a permanent one". So in the browser:

- "Run once" replaces "Open terminal" on a card whose command is on the fixed list. It opens a small separate window that is attached to that one held command, not to a shell.
- When the command ends, the window closes and the card shows whether it worked (exit code only). Closing or cancelling the window ends the command; the card stays open.
- The window belongs to the web console with its own login (Cloudflare Access, then TOTP), not to the t-rex page. The rules above stay: the command comes from the list entry, 30 minutes at most, no output recorded.
- A command that is not on the list keeps "Copy command" only.
- To find out before the spec: whether an iPhone opens it as a window or as a tab, and whether the login can be short enough for a window like this.
- The mock-up simulates it and has no password field.

## Promote state on every pipeline (operator, 2026-12-18)

"can each project or pipeline show promote state? ready to promte?"

- The state belongs to the repo, not to one task: a promote takes everything on the branch. It stands under the repo's pipeline, in the one-repo view and in the several-repos view.
- Four states: "Ready to promote", "Not ready to promote: <each failed check>", "Nothing to promote" and "Promote state unknown". Unknown never shows as ready.
- Hover or tap shows commits ahead and every check. The repo list adds a line only when a repo is ready.
- Same checks and source as the "Ready to promote?" card, so the two can never disagree. The card stays in the one-repo view.
- Showing the state starts nothing; a promote stays the operator's action.
- December: child B (data), child C (view). The source for tw-stock-demo is still to be checked; until then it shows "unknown".

## Decision cards with buttons (operator, 2026-12-18: "sure")

- December: the card shows the question, what was found and the suggestion; the operator answers in chat.
- January, with the input box: each option is a button, plus "Something else", which starts a message about that card. The suggested option is marked, never chosen in advance.
- A tap waits 6 seconds with "Undo" before it is sent. Each answer names the card's id and the exact text shown; if Claude changed the card meanwhile, the answer is refused and the new card is shown. One answer per card.
- A button sends an answer to Claude, nothing more. An approval that changes something live (merge, promote, deploy) keeps its own confirmation.
- Same reader check and security review as the input box: a button is also a way to write to a Claude session.
- The question record from child A has no options field; the January plan adds it.

## Tokens per model (operator, 2026-12-18)

"if we can provide token consumption for each model on the top banner"; then "top for coordnator like you. other can be on show on the agent status"

- Banner: the coordinator only: model, tokens today, share of the weekly limit used. Yellow at 70%, red at 80%, as in `docs/plans/t-rex-v0.0.5-usage-source.md`.
- Agent status: each worker's own tokens on its row, for that task.
- Tokens mean new input plus output. Text read again from the cache is not counted: Codex counts are cumulative per session, so a round counts as the difference to the round before. (The figure first written here, 74.6 million for Luna, added rounds up and was too high; see `docs/captures/2026-12-18-trex-child-b-sources/README.md`.)
- For Claude, new input includes text written to the cache (`cache_creation_input_tokens`); without it the count would be far too low. Counted 2026-12-18 on m4 until about 17:10 PST: Opus 5.5 24 thousand input, 2.49 million cache writes, 0.90 million output, so about 3.4 million; another 249 million were read from the cache. Scanning all session files is too slow for a 30 second refresh, so the page needs a stored running count, never a full scan per refresh.
- Sources: workers from the dispatch ledger (`codex_usage` with `model`, `input`, `cached_input`, `output`; `agent_usage` with `input_tokens` and `output_tokens`, cache separate, and no model name, which is on the `start` event). They are written when a round ends, so a running round shows "not counted yet". Coordinator: numbers only, from Claude's session files; the limits come from the status line cache, see the next section.
- The page receives counts, model names and percentages only. A missing source says "no data", never zero.
- Child B (data), child C (view).

## Date, time and limit resets in the banner (operator, 2026-12-18)

"might add a datetime stamp and 5-hour/weekly tokens reset"

- "Updated Fri, Dec 18, 17:42": when the data was made (`generated_ts`), not when the browser drew the page. Older than 2 minutes: "Old data" beside it, so a stopped source is visible.
- "5 hours: 22% used, resets 19:56 (in 2h 14m)" and "Week: 5% used, resets Tue, Dec 22, 09:00", in m4's local time. The colours stay: yellow at 70%, red at 80%, for each limit.
- Source, read 2026-12-18 17:43 PST on m4: `/tmp/claude/statusline-usage-cache.json`, written by `~/.claude/statusline.sh` (refreshed at most once a minute). Fields `five_hour` and `seven_day`, each `utilization` and `resets_at`: 14%, 2026-12-19T02:30Z; 10%, 2026-12-24T22:00Z.
- t-rex reads those four values from the file and nothing else. It never reads Claude's login or calls the usage service itself.
- The file is fresh only while a Claude session runs. Older than 10 minutes: show its age. Reset time already past: "reset, new value not read yet", never the old percentage. Missing or damaged: "no data".
- The limits are for the whole Claude account, not for one repo or session.
- December: child B (data), child C (view).

## Version next to the repo (operator, 2026-12-18)

"can show the version next to the project. i.e. k3d-manager - v1.51.0"

- Shown as `k3d-manager - v1.51.0`: the version being worked on. Source: the newest version branch on origin that is not released yet (scheme in `projects.list`), else the newest release tag, else nothing.
- The version that runs somewhere can differ and stays in "Runs on".
- Read 2026-12-18 on m4: k3d-manager v1.51.0 (released v1.50.0), t-rex v0.0.2, tw-stock-demo v0.0.21, hoverfocus v0.0.4 (released v0.0.3), dirused v0.0.28 (released), adversary-checks has no version yet.
- Child B (data), child C (view).

## Status bar per repo (operator, 2026-12-18)

"so can we also add a status bar to show each project's moving?"

- Eight steps: Plan, Review, Approve, Code, Build, Promote, Deploy, Live (operator, same day: "so we use GitHub Action for build/test and I think Build node can show that ... we also have ArgoCD for deployment that are not in the pipeline"; "promote happen before live, right?"; this replaces the first seven).
  - **Code:** a worker writes it, Claude checks it and it lands. **Build:** GitHub Actions on the exact landed commit or a later one that contains it; green, running or red with the failed job. **Promote:** the operator's decision. **Deploy:** ArgoCD has the promoted commit, synced and healthy. **Live:** checked on the running system.
  - Hover or tap on a step says what it is and its state.
  - A repo without ArgoCD or without a promote shows those steps as "not used", never as done.
  - Build source: the `ci` rows of child A for k3d-manager; other repos to add. Deploy source to prove: m4 has no access to the hub's ArgoCD (its two kubectl contexts are the Hostinger cluster, which lists no applications, and the sandbox, unreachable; 2026-12-18). Until a read-only source exists, Deploy shows "unknown".
  Small bars in the repo list. Above the middle part they are drawn as a pipeline (operator, same day: "can we make it display as a pipeline steps?"): circles joined by a line, a check mark when done, a thick ring for the present step, a red "!" when it waits on the operator, empty when still to come. Steps, never a percentage.
- A repo with several tasks shows one: the one that needs the operator, else the one that moved last. The others stay in agent status.
- Source: `bin/k3dm-codex-dispatch gate-status --json` has a ladder from `implemented` to `live_verified` per dispatched task, each `done`, `pending` or `unknown`. Plan, Review and Approve come before a dispatch and are in the spec's header only; child B reads them from there.
- An `unknown` step is drawn as unknown, not as done. A step open for more than a day shows since when, so a stuck repo is visible.
- A task appears when its first review or build starts, not while its plan is only being written (operator, 2026-12-19: "YES").
  B2 is split: steps in `t-rex-waiting-page-child-b2-eight-steps.md`, error lines in `t-rex-waiting-page-child-b2b-error-lines.md`.
- Child B (data), child C (view).

## tw-stock has two approvers (operator, 2026-12-18)

"the tw-stock should have two part: (a) slack approval ask my friend (anything that relates to stock domain knowledge); (b) IT relate topic (me) phone or our slack channel"

- Same split as decided 2026-12-13: `docs/plans/tw-stock-business-repo-bootstrap.md`, "Customer approval in Slack". Stock questions go to the customer in his own Slack workspace, in Traditional Chinese; infrastructure and security go to the operator, on the phone page or in the operator's Slack channel. A deploy of tw-stock is an infrastructure topic.
- On the page: a stock question shows as "waiting on customer" under tw-stock-demo, view only, and does not count in "needs you". An IT question counts. When in doubt it is an IT question.
- The customer never gets the t-rex page or the operator's channel.
- The customer's approval buttons are still to be built after the deal is signed; until then the operator relays the questions by hand. A question needs a "who answers" value for this; child A does not have one, so child B adds it.

## One tab per repo (December, child C; operator, 2026-12-18)

"can we also support multiple tabs so tha we can open each repo in its tab if we like to?"

- Each repo has its own address, `/repo/<name>`, and the repo list is made of ordinary links. So the browser's own tabs do the work: Cmd + click on a Mac, long press on the iPhone or iPad. No tab bar of our own.
- `/` opens the first repo that needs the operator, else the first in the list.
- The tab title starts with the count: `(2) k3d-manager`. It updates with the page's 30 second refresh.
- `<name>` is matched against the repos in the current data. Anything else is "not found", and the name is not repeated on the page.
- Every tab runs the sources only once between them: the server keeps the last result and serves it to all tabs.
- January: each tab keeps its own unsent text. Two tabs on the same repo show the same conversation.
- Opened from the Home Screen icon, the page has no browser tabs; there the repo row switches.

## Input box keys (January; operator, 2026-12-18)

"for the input box we should by default use enter to send and cmd + enter for new line"

- Enter sends, Cmd + Enter starts a new line. Shift + Enter and Ctrl + Enter also start a new line. An empty message is never sent.
- Enter that confirms a word in an input method (Chinese, for example) never sends: check `isComposing` and key code 229.
- Claude's choice, not yet confirmed: on the iPhone's on-screen keyboard, which has no Cmd key, Return starts a new line and the Send button sends.
- "By default" means a setting may change it later; none is planned now.

## Events bar below the input box (operator, 2026-12-19)

Hand drawing with "Can we add this beneath input box": a bar across the full width, under the input and agent status, with "status" crossed out and "events" written, as a 跑馬燈 (ticker). In the mock-up since 2026-12-19.

Operator, same day, on the first mock-up: "I want to add one more row so the event bar is right below input box". So it is its own row in the middle column: input, events, then the "Enter sends" hint. This replaces the full width of the drawing.
Look approved, operator, 2026-12-19: "that's what I want" (mock-up version `1797684086-ef8b`).

- Newest first, about the last ten events of all repos: time, repo, one short line. Red for a failure or a question, green for landed, live or finished. A tap opens that repo.
- It stops under the pointer, with keyboard focus and with Pause. With "reduce motion" set on the device it stands still and can be swiped. On the phone it stays at the bottom edge, under the input.
- It is only a glance: whatever needs the operator is also a card and counted in the header, never only in the bar.
- Sources: the dispatch log (`start`, exits, `land`, `state_mark`, `land_refused`), recorded questions, CI changes. Text goes through the same cleaning as the other fields. A source that cannot be read gets its own line, "events incomplete".
- December has no JavaScript and the page reloads every 30 seconds, which would start the bar again each time: one full pass takes exactly one reload period, with as many events as fit. No Pause button then; it stops under the pointer.
- Child B3 (data), child C (view).

**Critical events (operator, 2026-12-19):** "if P0, P1 or any critial events happen they should be red and blinking. this can get operator's attention"

- The event is white on red and blinks; a badge "N critical" that does not move blinks at the left of the bar, because the event itself scrolls away. Ordinary failures stay red text without blinking.
- Blinking is the background, once a second (never more than 3 times a second, a seizure risk), the text stays readable. Pause stops it; with "reduce motion" it is steady red.
- Look approved, operator, 2026-12-19: "that's cool" (mock-up version `1797684218-1147`).
- Life of a critical event, operator, 2026-12-19: "yes, once event resolved then it should stop, and become green (resolved)" (to "Should a tap stop the blinking and leave it
  steady red until the problem is solved?"): new = blinking red; tapped = steady red; resolved = steady green with the word "Resolved", never colour alone. Resolved also ends the blinking of an
  event nobody tapped. A new critical event blinks again, and so does one that comes back.
- Resolved means solved on the running system (Claude's reading): a bug that is `LIVE-VERIFIED` or closed, a system that answers again. Merged but not live yet stays steady red, "fixed, not live yet".
  A state that cannot be read stays as it was and says "unknown", never green. The green badge shows for one hour when nothing else is critical; the green event stays in the bar like any other.
- Claude's choice, told to the operator without an objection: critical = an open P0 or P1, a live system that is down, a leaked secret, a failed security check.
- December, without JavaScript: a tap cannot be remembered, so it blinks while the event is open and no fix is running, else steady red; resolved is green as above.

## Voice input: the Hex keyboard (DECIDED, operator, 2026-12-18)

"can we have voice input next to send?"; then "iPad and Phone has hex (good keyboard voice inpu). woder if we can integrate with
it"; asked whether to remove our own microphone button and plan on Hex: "yes".

- t-rex builds no microphone button and no speech recognition, and asks for no microphone permission. Hex is a keyboard on iOS and
  an app on the Mac, so its words go into the input box like typed text. A web page cannot start it.
- What the page must do (January, with the input box): stay an ordinary text field, accept a whole sentence at once, never send
  because inserted text contains a line break, and keep the text when the app is switched.
- Trial, operator, 2026-12-18: a whole English sentence came through correctly; "Hex can only take either English or Chinese but
  not mix". So one language per dictation. Not tried: our own words ("ArgoCD", "kgi-vm") with Hex's word replacements.
- Maker's own statements, read 2026-12-18 (<https://anoma.ly/hex/iphone>, <https://anoma.ly/hex/privacy>, App Store 1.0.6): Anomaly
  Innovations, Inc. (also OpenCode); speech becomes text on the iPhone, the audio file is deleted afterwards, the keyboard makes
  no network requests and needs Full Access to record. Not tested by us.
- Our own speech program on m4 only if one language at a time proves a real nuisance.
- The other direction, answers read aloud: child F, `docs/plans/t-rex-waiting-page-child-f-answers-read-aloud.md` (operator, 2026-12-20: "yes"; by 2027-01-20).

## Sessions: t-rex uses dtach or tmux, it does not provide one (operator, 2026-12-18)

"I am wondering if we need to support tmux like multiplexsor or we just use dtach only"; then "what I said is we don't need to provide tmux/dtach functon by t-rex. t-rex just use dtach or tmux. I am not sure yet"

- Direction: t-rex does not build its own session keeper or multiplexer. It uses an existing tool.
- **Undecided (operator): dtach or tmux.** The December page needs neither, so nothing waits for this. January's input box does.
- **Keys in the input box (operator, 2026-12-21):** "same for the inputbox (vi key by default but can switch to emacs)": the moves of copy mode (`docs/plans/t-rex-v0.0.3-leave-tmux.md`: `w` `W` `b` `B` `e`, `f` `F`, `/` with a regular expression) also work here; vi keys by default, a setting changes to emacs keys. Claude's reading: this input box, not the shell in a pane. Proposed: the box starts in insert mode, so plain typing works at once; on a touch screen without a keyboard the vi keys are off, because there is no Esc key.
- What the input box needs, and what each tool offers: send text to a running session (dtach `-p`; tmux `send-keys`), list sessions (dtach: only its socket files; tmux `list-sessions`), read the screen (dtach: no; tmux `capture-pane`). Claude's responses should come from its saved conversation in both cases.
- Proposed way to decide: in January, prove both against a real Claude session, then choose.
- Consequence to confirm with the operator in January: the pane server on t-rex `v0.0.2` is a multiplexer of our own, so this direction would end it. Nothing is deleted now.
- This replaces the 2026-12-14 line "t-rex does not depend on tmux" only if tmux is chosen.

## Images (operator, 2026-12-18)

"when I paste the image to phone Claude app, I can see the actual image but from cli I can only see [image N]. so can t-rex redner actual image?"

- On the page: yes, a browser shows images natively. It comes with Claude's full responses in January, since an image belongs to a conversation. An image sent from the phone was saved on m4 under `~/.claude/uploads/<session>/` (seen 2026-12-18). An image pasted into the CLI was saved under the session's temporary folder, `.../images/1.png` (seen 2026-12-18); that folder can be cleared, so the page must say "image no longer kept" when it is gone.
- Limits for the spec: only image files of the shown conversation, PNG, JPEG, GIF or WebP by content, a size cap, location data removed, never SVG, and the same reader check as the page.
- In the terminal: possible only when the terminal has an image protocol (Kitty, iTerm2 or Sixel). A pane running Claude Code would still show `[Image N]`, because Claude Code writes that text. Decide with the panes.

## Open questions (operator, one at a time)

1. Layout: ANSWERED 2026-12-18 "sounds good": the sketch is the target, read-only in December, full responses and text input in January.
2. Who can open it: ANSWERED 2026-12-18 "go with A": only devices signed in to Tailscale as the operator; tagged machines (kgi-vm, m2, m5) are refused. Proof owed before child C: the login `tailscale serve` reports for the iPhone, for m4 itself and for a tagged machine.
3. Where alerts go: ANSWERED 2026-12-18 "yes": Slack, the channel used today, with the title only, at most one per item; details are on the page. Slack stays for messages ("I still like slack. that has different purpose"). It is a default, not fixed (operator, same day: "but it should be configurable as different people may have different perference"). Child D reads these from t-rex's own settings on each person's machine:
   - where: `slack` (default) or `off`; other places (email, phone notification) can be added later without changing the rest;
   - how much: `title` (default) or `title and reason`; error lines and answers are never sent;
   - what: questions, failed builds, ready to promote; each on or off, all on by default;
   - quiet hours: none by default; what came in meanwhile is sent as one message afterwards.
   - A wrong setting is reported on the page and alerts fall back to the default, never silently to off. A Slack address is a secret: the settings name the Keychain item, never the value.
4. Version and base. Recommended: t-rex v0.0.3 from `main`, so the page does not wait for the unfinished panes on `v0.0.2`. The 2026-12-11 answer put the browser view in v0.0.6, so this changes it.
5. m4 asleep means no page. Recommended: accept it for December.
