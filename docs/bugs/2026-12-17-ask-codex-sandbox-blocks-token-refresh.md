# `/ask codex` fails with 401 token_expired whenever the copied Codex login expires: the sandbox blocks the token refresh

**Status:** LANDED `ccc3863d`, 2026-12-19; verified offline by Claude (CR-E1); live check CR-E2 owed after the next hub update.
**Priority:** P2 (proposed; Neon classifies at triage) — `/ask codex` is fully broken each time the access token expires; workaround: start Codex interactively on m5 (it refreshes `~/.codex/auth.json`), after which `/ask codex` works until the next expiry
**Introduced by:** `9ed8ced0` (v1.49.0, `/ask` hardening: Codex runs in a sandbox with egress limited to `chatgpt.com`)
**Should have been caught by:** live check (no probe covers an expired Codex token on the hub)
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-19
**Prior art:** docs/bugs/2026-12-05-ask-claude-not-logged-in-on-hub.md (0.733) — read, different root cause (Claude CLI login lapsed; fixed by re-login); hub job 975281de, next hits 0.70 unrelated

## What happened

2026-12-16 ~18:35 PST, operator `/ask codex` in Slack during the ZT-E2 live check (hub m5-air, deploy/hub `ccf913ee`,
codex-cli 0.166.0) returned a wall of `codex_login::auth::manager: Failed to refresh token: … sending request for url
(https://auth.openai.com/oauth/token)` and `401 … token_expired` lines. The webhook log on m5
(`~/Library/Logs/k3dm-webhook.log`, read by Claude, read-only) has, at the same moment:

```
2026-12-17T02:35:17Z WARNING webhook.codex_egress DENY auth.openai.com:443
2026-12-17T02:35:17Z WARNING webhook.codex_egress DENY auth.openai.com:443
2026-12-17T02:35:18Z WARNING webhook.codex_egress DENY auth.openai.com:443
```

For each job, `_prepare_codex_home` copies `~/.codex/auth.json` into a throwaway sandbox home
(`scripts/lib/webhook/agent.py:255-285`), and the sandbox's proxy allows only `chatgpt.com`
(`scripts/lib/webhook/codex_egress.py:261`). Once the copied access token expires, Codex must refresh it at
`auth.openai.com`, the proxy denies that, and the job fails. `~/.codex/auth.json` on m5 was last written 2026-12-01
before the check; the operator then opened interactive Codex on m5 (no login prompt, unsandboxed), which refreshed the
file (mtime 2026-12-16 18:37). Presence and mtime checks only; no credential read.

## Fix options (for triage)

1. Allow `auth.openai.com:443` in the Codex egress proxy (security track: a wider egress allow-list; needs spec and
   review). Note: if OpenAI rotates refresh tokens, a refresh inside the throwaway copy would invalidate the token in
   `~/.codex/auth.json`, so the refreshed file would also need writing back safely.
2. Refresh on the host before the job (outside the sandbox), so the copy always holds a fresh access token.
3. Detect `token_expired` and reply with one clear line ("Codex login on the hub needs a refresh: start codex on m5"),
   plus a health probe/alert on the token's expiry.

## Decision

- **Operator 2026-12-16: "go for (a)"** — allow `auth.openai.com:443` in the `/ask codex` egress proxy as well as
  `chatgpt.com`, and copy a refreshed login back to `~/.codex/auth.json` (never over a newer file). Security track:
  spec, Acceptance, intents and review as usual. Before dispatch: proof from the Codex source at the deployed tag
  (0.166.0) of how the refresh is written and whether the refresh token rotates.

## Proof of external behaviour (Codex CLI)

Source: `openai/codex` tag `rust-v0.166.0` (`59338938`; the hub runs codex-cli 0.166.0), fetched read-only with
`gh api` by Claude on m4, 2026-12-16 ~19:00 PST.

| # | Behaviour | Where |
|---|---|---|
| X1 | The refresh endpoint is `https://auth.openai.com/oauth/token` (override env var `CODEX_REFRESH_TOKEN_URL_OVERRIDE`). | `codex-rs/login/src/auth/manager.rs:230-232` |
| X2 | A successful refresh is saved into `$CODEX_HOME`'s storage by `persist_tokens`: new access token, a new refresh token **if the server returns one**, and `last_refresh`; only when the stored login is still the same account. | `manager.rs:1657-1700` |
| X3 | The server rotates refresh tokens and detects reuse: a refresh with an already-used token fails with `refresh_token_reused` (reason `Exhausted`, permanent). | `manager.rs` `classify_refresh_token_failure` |
| X4 | Every write takes an exclusive lock on `$CODEX_HOME/auth.lock` (`File::lock`) plus an in-process guard; the file backend writes `auth.json` in place with mode 0600. | `codex-rs/login/src/auth/storage.rs:189-208, 256-275` |

Consequence: if the sandbox may refresh but its copy is thrown away, `~/.codex/auth.json` keeps a refresh token the
server has already rotated, and the next refresh (the next job or the operator's terminal) fails as
`refresh_token_reused`, forcing a full re-login. So the refreshed copy **must** be written back, under the same
`auth.lock`, and two Codex jobs must not refresh at the same time.

## Fix spec (rev 2, 2026-12-16, Claude; rev 1 review: `docs/reviews/2026-12-16-codex-token-refresh-spec-rev1-neon.md`, 3 blockers + 5 minor, all folded in)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix, security track; no plan slot)
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (CR-E1 and CR-E2 as written below, sent in chat verbatim)

## Facts

| # | Fact |
|---|---|
| F1 | `_prepare_codex_home` copies `~/.codex/auth.json` and `config.toml` (regular files only, no symlinks) into `<runs>/<job>/home`, mode 0600 (`scripts/lib/webhook/agent.py:255-285`). |
| F2 | The job's `finally` stops the proxy and removes the job root (`agent.py:1197-1206`); nothing is copied back. |
| F3 | `codex_egress.start(allow_hosts=("chatgpt.com",), …)` (`scripts/lib/webhook/codex_egress.py:261`) is called with no hosts at `agent.py:1145`; host match is exact, port must be 443 (`:25, :215`). |
| F4 | Up to two `/ask` jobs run at once (`_ask_semaphore = threading.Semaphore(2)`, `agent.py:49`), so two Codex jobs can overlap. |
| F6 | `_prepare_codex_home` reads the source dir as `CODEX_HOME` or `~/.codex` and checks it with `_ask_safe_grant` (`agent.py:259-260`); tests set `CODEX_HOME`. Below, **`<src>`** means that validated directory, never a hard-coded `~/.codex`. |
| F7 | `_posix_spawn_capture` discards the exit code (`agent.py:403-406`); the real failure paths are `timed_out=True` (`:1173-1175`) and an exception (`:1195-1196`). |
| F8 | Existing proxy fakes take no arguments (`test_webhook_ask_codex_egress.py:648`, `:672`, and others); passing hosts breaks them. |
| F5 | The hub's Codex uses the file store: `cli_auth_credentials_store` is not set in `~/.codex/config.toml` and there is no `Codex Auth` Keychain item (m5, 2026-12-16, presence checks only). |

## Change

1. **Egress:** the Codex job's proxy allows exactly `chatgpt.com:443` and `auth.openai.com:443` (module constant
   `_CODEX_EGRESS_HOSTS` in `agent.py`, passed as `allow_hosts=` to `codex_egress.start`); the default in
   `codex_egress.start` and its exact-match rule stay.
2. **One Codex job at a time:** a module-level `threading.Lock` for Codex jobs only, taken before `_prepare_codex_home`,
   tracked with a held flag so no early-return path releases a lock it never took, and released **after**
   `_remove_codex_root` and before `_ask_semaphore.release()`. Other agents keep the semaphore of two.
3. **Copy under Codex's lock, remember what was copied:** `_prepare_codex_home` takes `fcntl.flock(LOCK_EX)` on
   `<src>/auth.lock` with a bounded wait (`LOCK_EX|LOCK_NB` poll, module constant `_CODEX_AUTH_LOCK_TIMEOUT = 10` s;
   lock file opened `O_RDWR|O_CREAT|O_NOFOLLOW`, mode 0600, `fstat` regular file). On timeout it logs and the job fails
   cleanly (both locks released). Under the lock it reads `<src>/auth.json` **once** (`O_RDONLY|O_NOFOLLOW|O_NONBLOCK`,
   `fstat` `S_ISREG`, at most 64 KiB), keeps SHA-256 of exactly those bytes in memory, and writes those bytes to
   `home/auth.json` with `O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW`, mode 0600 (no `copyfile` then `chmod`).
4. **Write back:** in the job's `finally`, in its own `try/except`, before `_remove_codex_root`, on success, timeout or
   exception: read `home/auth.json` with the same safe open (regular file, no symlink, no FIFO, ≤64 KiB). Skip unless
   it parses as a **non-empty JSON object** and its bytes differ from the copied ones. Then take the bounded flock on
   `<src>/auth.lock`; re-read `<src>/auth.json` with the safe open; if it is missing, skip (never recreate a logged-out
   file); if its SHA-256 differs from the copied one, keep it (it is newer); else write a temp file in `<src>`
   (`O_CREAT|O_EXCL|O_NOFOLLOW`, 0600), fsync, `os.replace` onto `auth.json`, and unlink the temp file on any error.
   Log exactly one of: `codex login written back`, `codex login unchanged`, `host codex login newer, kept`,
   `codex login write-back skipped: <reason>` with `<reason>` from the fixed list `symlink`, `not-regular`,
   `too-large`, `invalid-json`, `lock-timeout`, `host-missing`, `io-error`. Never file content, a hash, or `str(exc)`.

## What NOT to do

- Do not allow any other host, wildcard or suffix match, or a port other than 443.
- Do not read, print, log or post token values; do not put the login in an env var or argument.
- Do not write the host file when it changed since the copy, when the job copy is invalid, or without the flock.
- Do not change how other agents run, the sandbox profile, or the `/ask` reply text (the raw-log P3 is separate).

## Files

| File | Change |
|---|---|
| `scripts/lib/webhook/agent.py` | Change 1-4 |
| `scripts/tests/bin/test_webhook_ask_codex_egress.py` | tests 1-9; `test_proxy_allows_only_chatgpt_443` (`:165`) keeps the default-only case; the zero-argument proxy fakes (F8: `:648`, `:672` and any other) accept `*args, **kwargs`, no other change to existing tests |
| `docs/architecture/webhook-server.md` | generated module table (line count of `agent.py`), via `scripts/docs-regen.py` |
| `CHANGELOG.md` | one line |

## Contract readers

| Contract | Readers and writers | What changes |
|---|---|---|
| m5 `~/.codex/auth.json` | writers: Codex CLI (operator's terminal), **the webhook write-back (new)**; readers: Codex CLI, `_prepare_codex_home` (`agent.py:255-285`) | the webhook may now write a refreshed login back, under `auth.lock` |
| m5 `~/.codex/auth.lock` | writers/lockers: Codex CLI (`storage.rs:189-208`), the webhook (new) | the webhook takes the same exclusive lock |
| Codex egress allow-list | `agent.py:1145` call; `codex_egress.py:261` default; `test_webhook_ask_codex_egress.py:165-200`; history in `docs/bugs/2026-12-08-ask-codex-sandbox-profile-allows-unix-sockets-and-egress.md`, `docs/plans/review-v1.49.0-codex-sandbox-egress-spec.md`, `docs/assets/2026-12-10-v149-codex-egress-live-e2-e3.txt` (unchanged, history) | `/ask codex` jobs also reach `auth.openai.com:443` |

## Tests (each by this name, `scripts/tests/bin/test_webhook_ask_codex_egress.py`)

1. `test_codex_job_proxy_allows_chatgpt_and_auth_only` — the job's proxy allows `chatgpt.com:443` and `auth.openai.com:443`; refuses `openai.com`, `api.openai.com`, `xauth.openai.com`, `sub.auth.openai.com`, `auth.openai.com.evil.test`, `auth.openai.com:80`; asserts the hosts `agent._run_cluster_ask` actually passes to `codex_egress.start`. Red on pre-fix (auth refused).
2. `test_refreshed_login_is_written_back` — fake codex rewrites `home/auth.json`; host file replaced with those bytes, mode 0600, regular file. Red on pre-fix.
3. `test_written_back_on_failure_too` — fake spawn rewrites the login then (a) returns `timed_out=True`, (b) raises; host updated in both (F7: exit code is not a failure path). Red on pre-fix.
4. `test_newer_host_login_is_kept` — host file changed during the job; host keeps its bytes. Red on a mutant without the hash check.
5. `test_unchanged_login_is_not_rewritten` — fake codex leaves the copy alone; host bytes and mtime unchanged (control).
6. `test_write_back_refuses_unsafe_or_empty_copies` — job copy a symlink, a FIFO, over 64 KiB, not JSON, or `null`/`[]`/`{}`; and host `auth.json` deleted during the job: host unchanged (not recreated), the matching fixed skip reason logged, no temp file left in `<src>`.
7. `test_write_back_waits_for_auth_lock` — `_CODEX_AUTH_LOCK_TIMEOUT` monkeypatched to 0.3 s; the test takes `flock` on `auth.lock` from inside the fake spawn (after the copy released it): a release within the wait → written back; held past it → `lock-timeout` logged, host unchanged. Also: lock held before the job → copy times out, job fails cleanly, both locks free.
8. `test_codex_jobs_run_one_at_a_time` — one shared `HOME`/`CODEX_HOME`/`JOB_DIR`, `agent._run_cluster_ask` called from two threads (as `:675-698`): the second copies only after the first wrote back and removed its root. Red on a mutant without the lock.
9. `test_write_back_logs_no_login_content` — handler attached to `agent._LOG` (as `:346-348`); asserts `codex login written back` was logged (not vacuous), and that logs, the Slack reply, the spawn `cmd` and `env` contain none of the file's bytes, its token values or its hash.

## Acceptance

```yaml
must:
  - id: CR-1
    text: /ask codex keeps working after the Codex login's access token expires, without anyone opening Codex on the hub.
must_not:
  - id: CR-N6
    text: A bad job copy (symlink, FIFO, oversized, empty or non-object JSON) or a deleted host login overwrites or recreates the hub's login.   # test 6; mutant: drop the non-empty-object check
  - id: CR-N1
    text: A login refreshed inside a job is lost, leaving the hub with a used refresh token.   # tests 2, 3; mutant: no write-back
  - id: CR-N2
    text: The webhook overwrites a newer login written by the operator's Codex, or writes without Codex's lock.   # tests 4, 7; mutants: no hash check; no flock
  - id: CR-N3
    text: The Codex sandbox can reach any host other than chatgpt.com and auth.openai.com on 443.   # test 1; mutant: suffix match
  - id: CR-N4
    text: Two Codex jobs refresh the same login at the same time.   # test 8; mutant: no Codex lock
  - id: CR-N5
    text: Login content appears in a log, a Slack reply or an argument.   # test 9
evidence:
  - id: CR-E1
    proves: [CR-1, CR-N1, CR-N2, CR-N3, CR-N4, CR-N5, CR-N6]
    kind: offline
    intent: "On my Mac, Claude shows that a Codex job may now renew its login and saves the renewed login back safely, never over a newer one, one job at a time, and that the sandbox can reach only the two OpenAI hosts."
    command: by Claude on m4 - pytest scripts/tests/bin/test_webhook_ask_codex_egress.py and the webhook suites, pre-fix red, the named mutants
  - id: CR-E2
    proves: [CR-1]
    kind: live
    intent: "After the hub update, the next time the Codex login needs renewing, /ask codex still answers, the hub log shows the renewal allowed and 'codex login written back', and you never had to open Codex on m5."
    command: after make hub-deploy; Claude reads ~/Library/Logs/k3dm-webhook.log on m5 read-only (ALLOW auth.openai.com:443 + 'codex login written back') and the auth.json mtime; operator's /ask codex screenshot
interface:
  - scripts/lib/webhook/agent.py Codex job egress hosts, Codex job lock, auth.json write-back
  - m5 ~/.codex/auth.json and ~/.codex/auth.lock (new webhook writer)
```

