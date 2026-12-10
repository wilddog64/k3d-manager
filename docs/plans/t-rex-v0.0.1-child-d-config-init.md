# t-rex v0.0.1 child D — `t-rex init`, zero sources valid, works with no agent, 30 s / 60 s defaults

**Status:** LIVE-VERIFIED — t-rex@654e87e2; offline (docs/assets/2026-12-10-trex-d-config-init-verify.txt), CI green, live E2 (docs/assets/2026-12-10-trex-d-live-e2.txt); rev 2, 2026-12-10 (Claude); Fable r1 and Neon r1 folded in; intents approved
**Parent:** `docs/plans/t-rex-v0.0.1-live-agent-view.md` (the worker cannot read it: everything needed is inline)
**Repo / branch:** `t-rex` (private, `wilddog64/t-rex`), branch `v0.0.1` at `b92ed096` (child B landed, CI green)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.1 --network` (cargo needs crates.io)
**Risk:** low (adds one command that creates a folder and a file in the user's own config directory; no new dependency)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "intents approved" (reply to the child D intents sent 2026-12-10, which stated `--once` exits 0 with no sources)

Operator, 2026-12-10: "we should have a sensible configuration with t-rex an handle config directory creation";
answers to Claude's questions: "Explicit `t-rex init` (Recommended)" and "30 s refresh, 60 s timeout (Recommended)";
and "one thing I forget about t-rex is that it should also work if agent is not configured".

## Before You Start

Read `README.md`; `src/main.rs` (`args` :28-40, the `load` result handling :61-80, `once_run` exit :110-112, the TUI
draw call :219); `src/config.rs` (defaults :22-27, `validate` :31-58 with the count check :32-34, `load` :59-118, its
parent-directory rule :89-92 and inode recheck :106-112); `src/source.rs` (`check_perms` :119-125, `current_uid`);
`src/app.rs` (`App` :10-12); `src/ui.rs` (`draw` :7, empty-sources block :19-24, test :163-173); `tests/once.rs`
(`invoke` :15-24 with explicit `set_permissions`, no-config case :140-153, `config_cli_reports_unsafe_and_missing_files`
:180-208); `tests/static_scan.rs` (banned words, and `Command` banned in every `src` file except `source.rs`
:46-50). Run cargo with `CARGO_HOME="$TMPDIR/cargo"` and `PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"`.

## What t-rex does today (read from `b92ed096`)

- Config path: `--config PATH`, else `$XDG_CONFIG_HOME/t-rex/sources.json` (non-empty XDG), else
  `$HOME/.config/t-rex/sources.json` (an empty `HOME` gives a relative path, harmless while t-rex only reads).
  A missing default file is `Ok(None)`; a missing `--config` file is `config: not found` (exit 2); an unsafe file or
  directory is `config: unsafe permissions` (exit 2).
- `validate` rejects 0 sources. Defaults: `interval_secs` 10, `timeout_secs` 30.
- No config: `--once` prints the empty snapshot plus `No sources configured. Add sources in
  $HOME/.config/t-rex/sources.json.` and exits 1; the TUI prints the same line to stderr, then starts and shows it in
  the left **Agents** pane (`ui.rs:19-24`, cleaned to 120 chars). The text says `$HOME/...` even when XDG is used.
- `once_run` exits 1 when there are no sources or all sources failed.

## Change

### 1. Config path (`src/config.rs`)

`pub fn config_path(explicit: Option<&Path>) -> Option<PathBuf>`, used by `load` and `init`: the explicit path as
given; else `XDG_CONFIG_HOME` only if non-empty and absolute, joined with `t-rex/sources.json`; else `HOME` only if
non-empty and absolute, joined with `.config/t-rex/sources.json`; else `None`. (The XDG spec treats a relative value
as invalid.) `load` keeps its behaviour otherwise. Also `pub fn config_dir(path: &Path) -> &Path` with `load`'s
rule: the parent, or `.` when the parent is empty (`--config s.json`).

### 2. `t-rex init [--config PATH]` (`src/main.rs`)

Arguments: `init` only as the first argument, optionally followed by `--config PATH` once. Anything else after `init`
(`--once`, extra words, a second `--config`, `--config` without a value) and `init` anywhere but first are usage errors:
`usage: t-rex [--config PATH] [--once] | t-rex init [--config PATH]`, exit 2. Do not name any type, function or
variable `Command` (or anything containing that word) and avoid the substring `agy` (e.g. "legacy"):
`tests/static_scan.rs` fails on both in `src`.

Steps, in order:
1. Path: `config_path(explicit)`; `None` → stderr `init: cannot find a config directory (set HOME or use --config)`,
   exit 2.
2. Directory `d = config_dir(path)`. `symlink_metadata(d)`:
   - `Ok` and a symlink (dangling or not) → `init: unsafe permissions: <d>`, exit 2.
   - `Ok` and not a directory → `init: cannot create <path>`, exit 2.
   - `Ok` directory → `check_perms(meta, uid)`; failure → `init: unsafe permissions: <d>`, exit 2. Never chmod it.
   - `Err(NotFound)` → `DirBuilder::new().recursive(true).mode(0o700).create(d)` (creates every missing ancestor with
     0700 masked by umask); error → `init: cannot create <path>`, exit 2; then repeat the `Ok` checks above on `d`.
   - Other `Err` → `init: cannot create <path>`, exit 2.
3. File: `OpenOptions::new().write(true).create_new(true).mode(0o600).open(path)`. `AlreadyExists` (also any symlink
   at the path, dangling or not) → stderr `init: <path> already exists; not changed`, exit 1. Other error → `init:
   cannot create <path>`, exit 2.
4. Recheck after open (same pattern as `config.rs:106-112`): the handle's inode equals `symlink_metadata(path)`'s, the
   handle is owned by the current user with `mode & 0o077 == 0`, and `d` passes the step 2 checks again. Any mismatch:
   drop the handle, remove the file, `init: unsafe permissions: <d>`, exit 2.
5. Write exactly `{"sources":[]}` plus a newline. On a write error: drop the handle, remove the file, `init: cannot
   create <path>`, exit 2 (this path is checked by review, not by a test).
6. Stdout, exit 0:
   `Created <path>`
   `Next: add a source (see README "Write a source"), e.g. {"name":"example","argv":["/absolute/path/to/source"]}`

All paths printed through `t_rex::clean(…, 200)`. No `unsafe`, no new crate.

**Safety boundary (accepted):** without `openat` (needs `unsafe` or a crate) a small window remains between the
directory check and the file creation; step 4 catches a swapped file or directory after the fact. Ancestors above `d`
are not checked and must not be: on macOS `/tmp` and `/var` are symlinks and test temp dirs live under them. The
starter file holds no secret.

### 3. Zero sources is valid; no source means success (`src/config.rs`, `src/main.rs`, `src/app.rs`, `src/ui.rs`)

- `validate` accepts `0..=16` sources (write the check as `c.sources.len() > 16`).
- `App` gains `pub hint: Option<String>`. `main.rs` builds the hint once and uses it for both `--once` and the TUI:
  - no config file at the resolved path: `No sources configured. Run 't-rex init' to create <path>, then add a source.`
  - a config with zero sources: `No sources configured. Add a source to <path>.`
  - no path resolves: `No sources configured. Set HOME or use --config.`
  where `<path>` is `config_path(explicit)` (so `--config X` names `X`), cleaned to 200.
- `--once` with no config or zero sources prints the empty snapshot and the hint as its last line, and exits 0.
  `once_run` exits 1 only when `!app.sources.is_empty()` and every source failed (`all` is true on an empty list).
- TUI: `ui::draw` shows `app.hint` in the Agents pane when `app.sources` is empty, through `clean(hint, 300)` (the pane
  wraps), never re-truncated to 120. The stderr `eprintln!` of the old hint in `main.rs` is removed.
- Plain `t-rex` and `t-rex --once` never create, modify or chmod anything.
- Behaviour note for the README: a script can no longer tell "no sources" from "sources fine, nothing running" by the
  exit code of `--once`; it reads the hint line instead.

### 4. Defaults

`interval_secs` default 30 (was 10), `timeout_secs` default 60 (was 30); validation ranges unchanged (2-600, 1-120).

### 5. Docs

`README.md`: a `## Set up` section before `## Run` (`t-rex init`, what it creates and its modes, that it never
overwrites or follows links, then add a source); the example line uses `"interval_secs":30,"timeout_secs":60`; t-rex
runs with zero sources (empty view, hint, `--once` exit 0) and the behaviour note above; usage line updated.

## Tests (names exact)

Test hygiene for every test below: each test uses its own temp `HOME` and sets or removes `XDG_CONFIG_HOME` explicitly
on **every** binary call; asserts first that the target path is inside its temp dir; gives every fixture directory and
file an explicit `set_permissions` and asserts it (umask-independent, as `tests/once.rs:18-19` does); checks modes as
`metadata.permissions().mode() & 0o777`; runs the binary with `current_dir` set to a temp dir.

In new `tests/init.rs`:
1. `init_creates_private_folder_and_starter_file` — fresh temp HOME, XDG removed: exit 0; `.config` and
   `.config/t-rex` are 0700; `sources.json` is 0600 with exactly `{"sources":[]}\n`; stdout is the `Created <path>`
   and `Next:` lines; then `t-rex --once` (XDG removed, same HOME) exits 0 and its output contains
   `No sources configured. Add a source to <path>.` and not `Run 't-rex init'`.
2. `init_honours_xdg_and_config_flag` — XDG set to a temp dir: file at `$XDG/t-rex/sources.json` 0600, `$XDG/t-rex`
   0700; `--config <tmp>/a/b/s.json`: file 0600, `a` and `b` 0700; in both cases nothing created under HOME, and for
   `--config` nothing under XDG either. An existing 0755 parent (set explicitly) with `--config <tmp>/p/s.json`: exit
   0 and `p` is still 0755.
3. `init_never_overwrites_or_follows_links` — existing file with `{"keep":1}` and mode 0640: exit 1, the `already
   exists` line, content and mode 0640 unchanged; a symlink at the path to a file elsewhere (0640): exit 1, the target
   unchanged; a dangling symlink at the path: exit 1, the link's target still absent.
4. `init_refuses_unsafe_or_wrong_parent` — parent 0770, and parent 0757: exit 2, `init: unsafe permissions`, no file,
   mode unchanged; parent is a symlink to a 0700 directory: exit 2, no file in the target; parent is a dangling
   symlink: exit 2, `unsafe permissions`, nothing created at the link's target; parent path is a regular file: exit 2,
   `init: cannot create`.
5. `init_usage_errors` — `init --once`, `init extra`, `init --config` (no value), `init --config <tmp>/a --config
   <tmp>/b`, `--once init`, `--config <tmp>/a init`: exit 2 with the usage line, nothing created in the temp dirs or
   the current dir.
6. `init_without_a_usable_home_fails_cleanly` — HOME and XDG removed; `HOME=""` with XDG removed; `HOME=relative`
   with XDG removed; `XDG_CONFIG_HOME=relative` with HOME removed: each exit 2 with the `cannot find a config
   directory` line, and the current (temp) dir stays empty.

In `tests/once.rs`:
7. `no_agent_configured_is_a_working_state` — `--once` in each case: (a) no config file (XDG set): exit 0, `Agents`,
   `nothing running`, `Needs you`, `nothing waiting`, last line the `Run 't-rex init' to create <XDG path>` hint;
   (b) `{"sources":[]}` at the default path: exit 0, the `Add a source to <path>` hint; (c) `--config X` with
   `{"sources":[]}`: the hint names `X`; (d) HOME and XDG removed: exit 0, the `Set HOME or use --config` hint;
   (e) for (a)-(c) the temp trees compare equal before and after as a list of (relative path, file type,
   `mode & 0o7777`, bytes). Positive control in the same test: a config with one source whose program fails exits 1.

In `src/config.rs` (unit):
8. `defaults_are_thirty_and_sixty` — a source without `interval_secs`/`timeout_secs` deserialises to 30 and 60;
   explicit values are kept.
9. `config_path_ignores_empty_and_relative_env` — with the env cleared and set per case: empty or relative XDG falls
   back to HOME; empty or relative HOME gives `None`; an explicit path is returned unchanged.

In `src/ui.rs` (unit):
10. `ui_shows_the_setup_hint` — `App` with no sources and `hint` set to each of the three hint texts with a short path
    (`/h/t-rex/sources.json`): the rendered buffer (100x30 `TestBackend`) contains the hint; with one source and a hint
    set, the hint is not shown.

Changed existing tests:
- `config.rs` `config_validates_and_checks_permissions`: `Config { sources: vec![] }` moves from the invalid list to a
  valid assertion; the 17-source case stays invalid.
- `tests/once.rs` no-config case (:140-153): now exit 0 and the new hint text.

## Files

| File | Change |
|---|---|
| `src/main.rs` | `init` argument handling and command, hint building, exit codes, stderr line removed |
| `src/config.rs` | `config_path`, `config_dir`, `> 16`, defaults 30/60, tests 8 and 9 |
| `src/app.rs` | `hint: Option<String>` |
| `src/ui.rs` | show `app.hint`, test 10 |
| `tests/init.rs` | new, tests 1-6 |
| `tests/once.rs` | test 7; no-config case updated |
| `README.md` | `## Set up`, example, usage, zero sources, behaviour note |

## Proof owed before dispatch

- Done (Claude, 2026-12-10, read from `t-rex@b92ed096`; both reviewers checked the line numbers): current behaviour
  above.
- Claims proven by the tests on macOS (m4) and Linux CI rather than here: `create_new` (`O_CREAT|O_EXCL`) refuses any
  symlink at the path (test 3); `DirBuilder` `recursive(true)` with `mode(0o700)` applies the mode to every created
  ancestor (tests 1, 2). If either fails on a platform, stop and report; do not add workarounds.

## Rules

`cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test --locked`, `cargo deny check`; no
`unsafe`; no new dependency; `tests/static_scan.rs` stays green; LF.

## What NOT to Do

- Do NOT write, create or chmod anything outside `t-rex init`; plain `t-rex` stays read-only.
- Do NOT chmod an existing directory or file; refuse instead. Do NOT check or refuse ancestor symlinks above the
  config directory.
- Do NOT add a crate, `unsafe`, a shell call, any agent or product name, the word `Command`, or the substring `agy`.
- Do NOT change the source protocol, the TUI layout, or the validation ranges.
- Do NOT git add, commit or push; do NOT create a PR; do NOT skip hooks.
- Do NOT modify files outside the Files table.

## Definition of Done

- [ ] Changes 1-5; tests 1-10 and the changed tests pass; the four gates pass.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `feat: t-rex init, zero sources valid, 30 s/60 s defaults`.)

## Acceptance

```yaml
must:
  - id: M1
    text: t-rex init creates the config folder (0700) and a starter sources.json (0600) with no sources, prints the path and the next step, and honours XDG_CONFIG_HOME and --config
  - id: M2
    text: t-rex with no config, or with zero sources, runs and shows an empty view with a hint naming the real path (in --once and in the TUI); --once exits 0 in that case
  - id: M3
    text: sources without explicit timings refresh every 30 s with a 60 s timeout
must_not:
  - id: N1
    text: init overwrites or follows anything at the config path, writes into the current directory from an empty or relative HOME/XDG, or accepts a parent directory others can write or that is a symlink
    red_on_prefix: no init before this change (tests 1-6 fail); mutants M-a (create instead of create_new) red on 3, M-b (skip the directory check) red on 4, M-c (metadata instead of symlink_metadata for the directory) red on 4 (symlink cases), M-k (config_path accepts an empty HOME) red on 6 and 9
  - id: N2
    text: init creates a group- or world-readable file or folder, or chmods an existing directory
    red_on_prefix: mutants M-d (no mode on the file) red on 1, M-e (no mode on DirBuilder) red on 1, M-f (set_permissions 0700 on the existing parent) red on 2 (0755 case); M-d and M-e are run with umask 022
  - id: N3
    text: plain t-rex writes anything, or treats "no agent configured" as a failure
    red_on_prefix: pre-fix code exits 1 on no config (test 7 red); mutants M-g (run init when no config) red on 7(e), M-h (exit 1 when sources are empty) red on 7, M-i (validate keeps 1..=16) red on 7(b), M-l (drop the hint in the TUI) red on 10
  - id: N4
    text: the old 10 s / 30 s defaults remain
    red_on_prefix: test 8 red on pre-fix; mutant M-j (defaults back to 10/30) red on 8
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4]
    command: by Claude - on m4 outside the worker sandbox, with umask 022 recorded, cargo fmt --check, clippy -D warnings, cargo test --locked, cargo deny check; pre-fix red (tests 1-10); mutants M-a..M-l applied (count==1) and each red on its named test; CI green on the pushed branch (Linux)
    intent: "Tests show that 't-rex init' sets up a private settings folder and an empty settings file without ever overwriting or following anything already there, that t-rex runs and shows an empty screen with a clear hint when no agent is set up, and that plain t-rex never writes anything."
  - id: E2
    kind: live
    proves: [M1, M2]
    command: by the operator on m4 - mv ~/.config/t-rex/sources.json ~/.config/t-rex/sources.json.bak; t-rex --once (empty view, init hint, echo $? shows 0); t-rex init (Created line); stat -f '%Lp' ~/.config/t-rex/sources.json (600); t-rex init again (already exists, exit 1); mv ~/.config/t-rex/sources.json.bak ~/.config/t-rex/sources.json
    intent: "You run t-rex with no settings and see an empty screen with a hint instead of an error, run 't-rex init' once to create the settings file, and a second run tells you it already exists and leaves it alone."
interface:
  - t-rex init [--config PATH]
  - t-rex [--config PATH] [--once] (zero sources valid; --once exit 0 with no sources)
```

## Review history

- r1 Fable (READY WITH FIXES: 1 blocking — TUI hint has no path to `ui::draw`; 8 should) and Neon (READY WITH FIXES:
  5 blocking — same TUI hint, directory-check order, empty HOME, M-f survivable / umask, test 1 false pass). All
  folded into rev 2: `App.hint`, symlink_metadata-first directory flow with post-open recheck, `config_path` rejects
  empty/relative env, explicit fixture modes and umask 022, tests 9 and 10, mutants M-j..M-l, accepted safety
  boundary stated, `Command`/`agy` static-scan traps named, parent plan line updated.
