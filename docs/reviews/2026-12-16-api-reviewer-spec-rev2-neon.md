# Neon blind review — Claude API reviewer spec rev 2 (2026-12-16)

Dispatch `review-api-reviewer-neon`, `gemini-4-neon-medium`. Links stripped. Verdict: not ready (11 blockers).

### Blind spec review — `docs/plans/v1.48.0-claude-api-reviewer.md` (rev 2)

Reviewed [v1.48.0-claude-api-blind-reviewer.md] against [k3dm-dispatch-stall-diagnose], [k3dm-dispatch-metrics], [codex-model-prices.json], [grafana-dashboard-agent-cost.yaml], [rules.md], [CLAUDE.md], [k3dm-check-agent-docs], [verification-and-review.md], [Makefile], and [.github/workflows/ci.yml].

---

#### 1. Key safety

1. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] — **No output/error/ledger redaction and no child-env sanitization specified.**
   - Unlike [k3dm-dispatch-stall-diagnose], which applies `redact(text, api_key)` (exact key + `sk-ant-[A-Za-z0-9_-]{8,}` + secret patterns) before writing stderr, files, or the ledger, the spec does not require redacting SDK exception text (`AuthenticationError`, `APIStatusError`, `APIConnectionError`), `--out`, or ledger rows.
   - The tool also spawns child processes (`security` and `git diff` for `--diff BASE..HEAD`). The spec must require: (a) never putting the key into `os.environ`, (b) stripping `ANTHROPIC_API_KEY` from child environments (`git`, `security`) and ignoring ambient `ANTHROPIC_API_KEY`, and (c) capturing `security ... -w` with `stdout=PIPE, stderr=PIPE, timeout=10` (matching [k3dm-dispatch-stall-diagnose]).
2. **[should-fix]** [v1.48.0-claude-api-blind-reviewer.md] — **Argument and output-path hardening.**
   - `--diff BASE..HEAD` must validate that the revision range does not start with `-` and pass `--` before paths (`git diff --no-ext-diff <range> --`) per [rules.md].
   - `--out PATH` should write atomically via temp file + `os.replace` with `O_NOFOLLOW` (like [k3dm-dispatch-stall-diagnose]) and never create or overwrite `--out` on pre-send or API errors.

---

#### 2. Request correctness, `stop_reason` / error paths, exit codes, cost guard maths, truncation

3. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] vs [#L99-L101] — **`client.beta.messages` vs `client.messages` mismatch.**
   - Line 99 states `betas=["server-side-fallback-2026-07-01"]` and `fallbacks="default"` go via `client.beta.messages`, but Change 1 (lines 36-42) never specifies `client.beta.messages.stream(...)` vs `client.messages.count_tokens(...)`, nor which fields are passed to `count_tokens` (`model`, `system`, `messages` only — no `max_tokens`, `fallbacks`, or `stream`).
4. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] — **Unhandled `stop_reason` values and empty-text `end_turn`.**
   - Only `refusal` (exit 5), `max_tokens` (exit 6), and `end_turn` (exit 0) are specified. Any other `stop_reason` (`pause_turn`, `stop_sequence`, `tool_use`, `model_context_window_exceeded`, `None`/unknown) has no defined behaviour or exit code — must fail closed (non-zero, no `--out` write).
   - If `stop_reason == "end_turn"` returns only thinking blocks and empty/whitespace-only text blocks, exiting 0 would violate `N2` ("writes an empty review as if it succeeded"). Require non-empty text blocks.
   - For `refusal`, handle `stop_details` being `None` or lacking `.category` safely (`"unknown"`).
5. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] — **Cost guard ignores output+thinking tokens, hardcodes `$8/M`, and has no exit code.**
   - With `max_tokens=32000` at `$40/M`, output + adaptive thinking can cost up to `$1.28` per call. Estimating `count_tokens × $8/M` alone lets a 350K-token input (`$2.80`) pass `--max-usd 3.00` and bill `$4.08` (contrast [k3dm-dispatch-stall-diagnose], which includes an output token budget in the pre-send bound).
   - Line 48 hardcodes `$8/M` instead of reading rates from `codex-model-prices.json`.
   - Missing exit codes: `--max-usd` refusal has no exit code assigned; CLI/input errors (missing `--brief`, unreadable `--file`, bad `--diff`) also have no exit code (convention: exit 2).
   - Line 46-47 groups `RateLimitError` (429) and overloaded (529) under exit 8: in the `anthropic` SDK, HTTP 529 is `APIStatusError` (status 529), not `RateLimitError`. The spec must explicitly match `RateLimitError` or `APIStatusError` with `status_code == 529` for exit 8 so 529 does not fall into exit 9.
6. **[should-fix]** [v1.48.0-claude-api-blind-reviewer.md] — **Fallback model pricing and ledger-on-error semantics.**
   - If `server-side-fallback-2026-07-01` switches models, price and log `message.model` (not blindly the requested model).
   - Explicitly state which exits append to the ledger: exits 5 (`refusal`) and 6 (`max_tokens`) incur real API charges and must write `usage` + `cost_usd`; clarify whether pre-send exits (3, 4, over-budget) skip the ledger or write `cost_usd: 0`.

---

#### 3. Ledger, metrics, and dashboard

7. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] & [#L155] — **Change 4 (`agent="claude-api"` / "Outside ledger") contradicts the actual metrics and Change 7.**
   - Neither `k3dm_dispatch_api_cost_usd{window}` ([k3dm-dispatch-metrics]) nor `k3dm_dispatch_claude_api_cost_usd{window}` ([k3dm-dispatch-metrics]) has an `agent` label; `agent=` only exists on per-landed-task metrics ([k3dm-dispatch-metrics]), quota source ([k3dm-dispatch-metrics]), and Claude context turns ([k3dm-dispatch-metrics]).
   - There is no "Outside ledger" panel on [grafana-dashboard-agent-cost.yaml] (Codex unledgered tracking only scans `~/.codex/sessions`), and mixing real API spend into `k3dm_dispatch_api_cost_usd` would corrupt Codex's `Codex at API prices`, `Per landed spec`, and `Projected / month` panels — contradicting Change 7's requirement to keep real credit spend distinct. Reconcile Change 4 and Change 7 into one `k3dm_anthropic_credit_*` contract and update `M2`.
8. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] & [#L137-L138] — **`api_review` must be added to `NEW_S1_EVENTS`; `codex-dispatch status` `last_event` interaction.**
   - [k3dm-dispatch-metrics] & [#L945-L952]: `_task_states()` ingests every event with a `slug` unless listed in `NEW_S1_EVENTS`. `api_review` must be added to `NEW_S1_EVENTS` (as `stall_diagnosis` is).
   - [k3dm-codex-dispatch]: `status` prints `events[-1].get('event')` as `last_event` for `(version, slug)`. Attaching `api_review` via `--slug S --version V` to an open dispatch will overwrite `last_event` in `codex-dispatch status` (while leaving lifecycle/exit checks intact). Document or filter `api_review` there.
   - Complete grep of dispatch-ledger `"event"` consumers in `bin/`: [k3dm-dispatch-metrics], [k3dm-codex-dispatch], [k3dm-dispatch-logs] (unaffected), [k3dm-vectordb-metrics] (unaffected).
9. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] & [#L89-L90] — **Dashboard "cost per call" table and two-metric orange expiry threshold have no backing series.**
   - Change 7 defines 4 series (`k3dm_anthropic_credit_spend_usd{window,model,tool}`, `k3dm_anthropic_credit_tokens{window,model,tool,kind}`, `k3dm_anthropic_credit_remaining_usd`, `k3dm_anthropic_credit_expires_at_seconds`), none of which carry `slug`, `effort`, or per-call granularity needed by the `cost per call (table: tool, slug, model, effort, tokens, $)` panel. Define a capped per-call metric (with a cardinality cap like `RUN_CAP`/`TASK_CAP` at [k3dm-dispatch-metrics]) or drop the table.
   - Change 9's "turns orange 7 days before `expires_at` while more than $25 is left" is a compound two-metric condition that Grafana static `thresholds` cannot express without a dedicated state metric or compound PromQL expression.
   - No metric name collisions: `k3dm_anthropic_*` does not exist anywhere in the repo.
10. **[should-fix]** [v1.48.0-claude-api-blind-reviewer.md] — **Schema drift and stale price-file description.**
    - Change 2's ledger schema omits `tool` (`review` | `prior_art`), which Change 6 introduces. Merge into one schema; specify `ts` format (Unix epoch int), `version` default when `--version` is omitted, ledger path (`$K3DM_WORKTREE_ROOT/ledger.jsonl` with `O_NOFOLLOW` + `fcntl.flock` as in [k3dm-dispatch-stall-diagnose]), and a `--credit-config` flag on `bin/k3dm-dispatch-metrics` for isolated testing.
    - Change 3 says `codex-model-prices.json` "gains `claude-fable-5-2`", but [codex-model-prices.json] already has `claude-fable-5-2` with identical standard rates; only `batch_input`, `batch_output`, `claude_checked`, and `claude_source` are new/updated.

---

#### 4. Process integration (Change 9)

11. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] & [#L131] — **No shared review block exists in `CLAUDE.md`/`AGENTS.md`/`GEMINI.md`, and `k3dm-check-agent-docs` hardcodes `NAMES`.**
    - [k3dm-check-agent-docs] checks only `NAMES = ('plan-cap', 'bug-priority', 'security', 'intent-approval')`. None of those four blocks is review routing. Adding a new `shared:` block requires updating `bin/k3dm-check-agent-docs` (missing from `## Files`), and review routing is a coordinator rule (`CLAUDE.md` + `docs/process/rules.md` + `docs/process/verification-and-review.md`), not a dispatched-worker rule for `AGENTS.md`/`GEMINI.md`.
    - Also note that landing edits to `CLAUDE.md`/`AGENTS.md`/`GEMINI.md` is blocked by [k3dm-codex-dispatch] & [#L1586] unless `--allow-instruction-files` is passed with operator approval.
12. **[should-fix]** [v1.48.0-claude-api-blind-reviewer.md] — **Contradiction between Change 8 and Change 9, and underspecified fallback trigger.**
    - Change 8 says row 2 "may be `bin/k3dm-claude-review`" (optional), contradicting Change 9 ("default second blind reviewer").
    - [rules.md] still says medium/high-risk goes to Fable + Astra, and [verification-and-review.md] suppresses Fable reviews when Claude Code's weekly quota >= 70%. Change 9 should explicitly state that API-credit reviews do NOT pause at the 70% Claude Code quota threshold, define how the coordinator checks "credit under $10" (e.g., a CLI flag or helper reading `anthropic-credit.json` + ledger), and clarify fallback on exits 8/10 (outage/rate-limit).

---

#### 5. Dependency packaging and tests

13. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] & [#L127] — **`scripts/etc/requirements-pytest.txt` does not exist; `install-pytest-venv`, `machine-setup`, and CI pin packages inline.**
    - [Makefile] installs `pytest==9.1.1 PyYAML==6.0.3` inline (asserted verbatim by [makefile_install_pytest_venv.bats]); [k3dm-machine-setup] & [#L292] also install into `pytest-venv` (asserted by [machine_setup.bats]); and [.github/workflows/ci.yml] installs only `pytest==9.1.1 ruff==0.15.8` (no `anthropic`).
    - Specify the exact requirements file or inline pin updates across all three + their tests, how `bin/k3dm-claude-review` locates `$HOME/.local/share/k3d-manager/pytest-venv/bin/python` without hardcoding a user path, and whether CI installs `anthropic` or tests stub it without importing the real package.
14. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md], [#L145] & [#L160-L174] — **No captured SDK response shape, no named test list / positive controls / mutants.**
    - Per [rules.md], external-tool stubs (`security` and `anthropic` `Message`/`Usage`/`stop_details`/error shapes) must be captured from real read-only output with host and date beside them, and negative tests (`N1`, `M3` no-API-call refusal) need paired positive controls.
    - Missing named tests for: every exit code (2, 3, 4, over-budget, 5, 6, 7, 8 on both 429 and 529, 9, 10, unknown `stop_reason`, empty text), `--diff` option injection, symlink `--out` refusal, `api_review` excluded from `_task_states`, credit remaining/expiry math, and [agent_dispatch_dashboard.bats] coverage for the new Grafana row.

---

#### 6. Files, Contract readers, What NOT to do, Acceptance, and Q1

15. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] — **`## Acceptance` is missing `interface:` and `proves:`.**
    - [rules.md] & [CLAUDE.md] require `interface:` (entry points for the black-box verifier) and `proves:` on each evidence item. Both are absent.
16. **[blocker]** [v1.48.0-claude-api-blind-reviewer.md] vs [#L46] & [#L135] — **`E2` live evidence says "on m5", whose key is expired.**
    - Line 46 states m4 holds the valid key (`expires 2027-11-19`) and "the m5 copy is the old, expired key until the operator re-stores it" (deferred to the Hermes follow-up at line 115), yet `E2` runs on **m5**. `E2` should run on **m4**.
17. **[should-fix]** [v1.48.0-claude-api-blind-reviewer.md] — **`## Files` and `## Contract readers` incomplete / contain review-time placeholders.**
    - `## Files` is missing `Makefile`, `scripts/tests/bin/makefile_install_pytest_venv.bats`, `bin/k3dm-machine-setup`, `scripts/tests/bin/machine_setup.bats`, `.github/workflows/ci.yml` (if needed), `bin/k3dm-check-agent-docs` (if adding a shared block), and `scripts/tests/plugins/agent_dispatch_dashboard.bats`.
    - `## Contract readers` misses [k3dm-dispatch-stall-diagnose] under `claude_models`, misses [secrets.worker.list] under `k3dm-anthropic-api-key`, leaves unresolved "(to list/confirm at review)" TODOs, and omits `scripts/etc/agent/anthropic-credit.json`.
18. **[should-fix]** [v1.48.0-claude-api-blind-reviewer.md] — **Q1 recommends `--batch` without designing it.**
    - If the operator accepts Q1's recommendation ("at once by default, `--batch` for non-urgent reviews"), `--batch` (submit/poll/fetch/timeout/cost) is absent from Changes, Files, and Acceptance. Either defer `--batch` explicitly to a follow-up plan or specify it before dispatch.
19. **[nit]** [v1.48.0-claude-api-blind-reviewer.md] — `must:` IDs are out of order (`M1, M2, M4, M3`).

---

**Files changed:** none (read-only blind review; `git status --short` clean).

**Verdict:** not ready
