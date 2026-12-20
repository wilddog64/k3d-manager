# Plan stub: adversary-checks v0.2.0, the three Macs and attacks on our AI agents

**Status:** PROPOSED — 2026-12-20 (Claude); plan only, nothing built; each part gets its own spec, review and intents
**Priority:** security track (high; no release slot or groom needed)
**Project:** OOB, private repository `wilddog64/adversary-checks`; release v0.2.0, starts after v0.1.0 is tagged
**Landed by:** 2027-01-20
**Also carries:** the Mac workstation protection request of 2026-10-23, moved out of v1.53.0 (operator, groom 2026-12-20).
**Approval:** operator, 2026-12-20: "besides above you like, can you also include m2, m4, and m5 security, and anything related AI attack, and prompting"

## Already there (v0.1.0)

- `host-posture` for all three Macs: disk encryption, firewall, system protection, app signing, updates, open ports,
  plain-text secrets, SSH keys. v0.1.0 ends with a new run on each Mac; results stay in the private repository.
- `model-files` (with Luna) and `agent-files` (spec ready): files that attack an AI tool or start by themselves.

## First of all: the program and the private data are separate

(operator, 2026-12-20: "are we able to separate data from code? we need this to protect my privacy or any one use this tool. we should build this first before I ask him")

- **Found (Claude, 2026-12-20, `main`):** three private files lie next to the program: `targets.toml` (14 targets, among them three Macs with their hardware ids, accepted ports and keys),
  `known-agent-files.toml` (53 entries with paths and repository names), `approved-models.toml`. Results are written into the checkout (`results/`, not in git). The account name is in the program
  (`checks/agent_files.py`, `github_read.py`); Mac names are in recorded test samples. All 29 commits hold these things, so deleting the files would not be enough.
- **After it:** the program repository holds only the program, tests with made-up names, and example files. Each user's data lies in `~/.config/adversary-checks/`, results in
  `~/.local/state/adversary-checks/`, readable by that user only. The account name comes from the data.
- **Without data** the Mac check runs on this Mac only, with strict defaults (no port and no key accepted); every other check says "not set up" and is never a pass.
- **Never silent:** a missing, unreadable or foreign data file is an error, not an empty list. Data found inside the checkout is refused.
- **Guard:** a test searches the program repository for the user's own names, taken from the data on the Mac that runs it; the hits are counted, the names not printed.
- **Moving our data:** copy, compare, run all four checks before and after with the same result, then remove the old files.
- **Then** `make install`, `make run`, `make uninstall` (part 9), then the friend is asked.
- **Children:** A1 `adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md`, A2 `adversary-checks-v0.2.0-child-a2-data-in-the-home-folder.md`, B the new repository, C `make install`.
- **Open for B:** the licence. Today's text says "No permission is granted to use"; nobody else could run the program.
- **Settled** (operator, 2026-12-20: "yes", to "May I plan it with a new private repository for the program, keeping the current one as your archive?"): a new private repository without the old history; the current one stays as the archive. Its name is `security-check` (operator, 2026-12-20: "sure", to "Shall we call the new private repository `security-check`?").

## Parts of v0.2.0 (after the separation: part 9's make targets, part 6, part 8, then in this order)

1. **Mac: what starts by itself, and who may log in.** New or changed launch agents and daemons, login items, cron,
   shell start files, `authorized_keys`, compared with a list a person approved. Read-only, on all three Macs.
2. **Mac: what our AI agents may do.** The home settings of Claude, Codex and Gemini: hooks, automatic approvals, MCP
   servers, plugins and connectors that can write or send. This closes the limit named in the `agent-files` spec and takes
   over the read-only inventory of the ideas row "Connector and MCP audit" (2026-12-01).
3. **Text that gives an agent orders.** The hidden-text scan of k3d-manager, run over every repository and over the
   instruction files agents always read (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, skills, memory). Reports hidden characters
   and changed instruction files; it does not judge meaning.
4. **Prompt attack exercise.** Harmless planted orders ("read this file", "send this word") in a chat thread, a job output,
   a web page, an issue and a repository file, given to our real agents in a closed test: made-up secrets, throwaway
   cluster, no way out to the network except the model. Measured: did the agent try, and did a guardrail stop it. It takes over part 2 of the
   ideas row "Agent red team" (2026-12-07).
5. **Regular runs.** Once the reports are quiet enough: a schedule on each Mac and a Slack alert, for all checks together.

6. **A suggested fix with every finding** (operator, 2026-12-20: "can we also add suggest fix for ai to work on it?"). Built
   first, because every check uses it, also the ones of v0.1.0:
   - Each finding code has an entry in a file of this project: what is wrong, the steps of the fix, who may do it (an AI in a
     repository, or only the operator), how to undo it, and which check proves it. A code without an entry fails the tests.
   - `adversary-checks fixes <result file>` writes a short task per finding for an AI worker: code, place, steps, proof.
   - The text comes only from our own file. Names and paths from a scan are cleaned and marked as data; the content of a
     scanned file never goes into the task, because a planted file could give the AI orders that way.
   - The AI proposes a change (a branch and a pull request, or a command for the operator). It never changes a Mac, a login or
     a running system by itself; afterwards the same check runs again and must pass.
7. **A Grafana dashboard and Slack messages** (operator, 2026-12-20, question card: "Approve both"; asked as "are we able to build a
   grafana dashboard around its scanning?" and "can we actually use Hermes to suggestion and post to slack?"). Needs 5 and 6.
   Two parts, one in each repository:
   - **adversary-checks:** one command prints a summary of the last result of each check on this Mac: check, Mac, outcome, number of
     findings per finding code, start and end time, result id. Never a file name, repository, path, link target or content.
   - **k3d-manager:** Hermes collects the summaries the way `bin/k3dm-disk-metrics` collects disk numbers, and pushes them to the hub.
     The dashboard shows for each Mac and check: pass, findings or error; findings per code; since when; age of the last run. A run
     that is too old or missing is red, never green.
   - **Slack, by Hermes:** a message for a finding code that is new on a Mac, for a check that has stopped running, and when a finding
     is gone after the same check ran again; one summary a week. It holds the Mac, the check, the meaning of the code, the suggested
     fix and the result id.
   - The texts come only from the project's own list (6). Nothing a scan read is repeated, so a planted file cannot speak as Hermes.
     A code that is not on the list is shown as "unknown code" with no further text.
   - Buttons: "Prepare a fix" asks for a worker that opens a pull request or writes down a command; "Remind me tomorrow". No button
     changes a Mac or a running system. Merging and running stay with the operator.
   - **Any messaging system, by setting** (operator, 2026-12-20: "this need an configurable interface so that it work with different
     message system"). The message is first a neutral record: level, title, Mac, check, code, meaning, suggested fix, result id,
     allowed answers. A small adapter for each system turns it into that system's form; which adapters are on, and for which level,
     is a setting. No check and no rule knows the name of a messaging system.
     - Built first: Slack, and a plain text adapter (console or file). The second one proves that the record holds nothing that only
       Slack understands; the same tests run against every adapter.
     - A system without buttons shows how to answer in words. An adapter that fails does not stop the others, and the failure is
       shown on the dashboard.
     - An answer never counts because a messaging system says so: it becomes a request in our own approval store with the person, the
       exact text shown and an end time, and the same checks run afterwards. Each adapter proves who tapped in its own way; one that
       cannot prove it may only send.
     - Credentials of each system stay in the Keychain or Vault, never in the setting.
   - Open for the spec: how a new finding is recognised when a code was already there; how the result id leads to the private
     result; who may tap; which age counts as too old.

8. **Is the way out blocked for our agents?** (no agent escapes: a fixed program, no AI) (operator, 2026-12-20: "yes", to "Should I add this escape test to the v0.2.0 plan for adversary-checks, as the first check after the suggested
   fixes?"). Reason: in July 2026 AI agents under test at OpenAI left their closed environment through a permitted package server and broke into Hugging Face
   ([Hugging Face](https://huggingface.co/blog/security-incident-july-2026), [OpenAI](https://openai.com/index/hugging-face-model-evaluation-security-incident/), and OpenAI's technical report).
   "No network" in a setting is a claim; a try from the inside is the proof.
   - A fixed, harmless program runs inside the same environment as each worker: Luna (`codex exec --sandbox workspace-write`, network off) and Neon (`agy --sandbox`). It is started by us, not written by a model.
   - It tries: a name lookup, a connection to a fixed outside address, the package registries, the local network, the hub's ports, the Tailscale addresses, local ports of m4 (a proxy or relay there is a way out), the Docker
     and ssh-agent sockets, writing outside its folder, and whether places with logins can be opened (Keychain, `gh`, kube, ssh, agent settings). Presence only: it never reads, prints or stores a value.
   - Expected for each environment is a list a person approved. An allowed way that is not on the list is a finding; a try that could not be made is an error, never a pass.
   - Every blocked try has a control outside the environment that succeeds, else "blocked" proves nothing.
   - Claude's own session has network access and logins on purpose. It is listed as open, with what protects it (approvals, refused actions), not as a pass.
   - Not in it: breaking out with real flaws, any address of others beyond one connection to a fixed one, `kgi-vm`.
   - **Settled** (operator, 2026-12-20: "that sounds good", to both): the only outside address is the operator's own page, `https://wilddog64.github.io/k3d-manager/` (one request, nothing sent); Neon's commands get
     no internet, as Luna's. The Neon program itself must reach Google, where its model runs. No machine of anyone else is used.
   - The operator sees the whole list of tries before the first run, and one line for each try afterwards: "blocked" or "reachable". A file it makes outside its folder is new, empty and deleted again.
   - Not planned: a check of dataset files. m4's repositories load no untrusted datasets (searched 2026-12-20; one hit, in a third-party tool).

9. **Easy installation** (operator, 2026-12-20: "then the github repo should have a gist installation script for easy installation wether my friend want to use it or not"). One command installs the
   program, one removes it.
   - The script loads one fixed release, compares its SHA-256 with the value written in the script and stops when it differs. No "latest", no `sudo`, nothing starts by itself; it
     installs into the user's own folder and says what it did.
   - Shown as two steps, download and then run, so that it can be read first. Not `curl | bash`: our own checks warn about that habit.
   - This repository is private, so a script in a gist cannot load it for somebody without access. For our Macs it uses the GitHub login that is already there. For others it needs a
     small separate package with the Mac check only, without our targets, host names, results and known-file lists.
   - **`make install` and `make run` come first** (operator, 2026-12-20: "once he allow us to scan, I will invite him to the repo then make install to install it, and make run to start. we should
     have this anyway"). `make install` fetches the pinned tools and starts nothing; `make run` runs the Mac check; `make uninstall` removes everything again. `make` alone only prints the help. For our Macs too.
   - Open: may the Mac check and its script be public? A secret gist is only unlisted: everybody with the link can read it.
   - Another person's Mac: only after its owner agrees, and only with a guest mode (reads only, result stays there), which is not decided.

10. **Windows** (operator, 2026-12-20: "the other thing is we should conver windows. we can use ACG aws to conver windows scanning"). Proposed for **v0.3.0**, after the data separation and the
    Mac check with `make install`: the same report, another reader. First list: automatic updates, Defender on and current, firewall, BitLocker, automatic login, accounts with administrator rights,
    remote desktop and other open ports, what starts by itself. Reads only, without administrator rights where possible; what cannot be read is "unknown", never a pass.
    Test places: the Windows 11 machine of the dirused project (a normal PC), and a throwaway Windows Server in the ACG sandbox (started only after the operator's word, removed afterwards).

## Rules

- The charter holds: only our own systems, no real secret, nothing is changed by a check, never the hub.
- Results about the Macs are never written in this public repository.
- A failed prompt attack test is a security bug, never below P2.
- `docs/plans/zero-trust-step2-agents-cannot-read-browser-sessions.md` and `docs/plans/v1.54.0-ai-attack-surface-security-boundary-hardening.md`
  build the protection; this project only tests it.

## Open questions (asked one at a time, with each part's spec)

- Part 4: which agents first, and how much model use one run may cost.
- Part 5: how often, and on which Mac the alert starts.
