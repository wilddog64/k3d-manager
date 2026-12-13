# Child 1 (rev 3): Slack teardown of Hostinger and the hub is console-only, Hostinger bring-up is console-only, every Slack lifecycle attempt is audited

**Status:** OPEN — spec drafted, not dispatched (security track)
**Priority:** P1 (child 1 of the bug `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`; blocks the v1.50.0 release)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-12 (intent approval and one test-removal approval, see "Needs operator approval")
**Prior art:** `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md` (parent; rev 2 of this child was inside it) — read, same root cause

**Status of this spec:** draft rev 3, not dispatched; lands alone, before child 2
**Intent approval words:** pending
**Intent approved:** pending
**Approval:** operator, 2026-12-12, verbatim, in the parent doc:
1. "cluster_down hostiger or hub should be execute from console (my labtop) never from slack". Hard rule (layer 2): tearing down Hostinger or the hub is refused on every Slack path, with or without an Approve click.
2. "if someone or agent execute /cluster down from slack then we should record down and identify who issues command for security audit". Every Slack-originated lifecycle attempt, allowed or refused, writes one audit line naming who sent it.
3. "AWS, Azure, and GCP are on ACG, which is our throwaway plaform. it should be fine to bring them down but audit trail is still needed". `cluster-down aws|gcp|az` stays allowed from Slack.
4. "of cause this will change if we have real Cloud from those provider but for now it is like this". The allowed set is one named constant.
5. Child-2 answers (2026-12-12), items that belong to this child: "4. if we only allow cluster-down hostiger from laptop console tthen is there a chance we need to run cluster-up from slack? does cluster-fresh can damnage hostiger?" and "those three go with your recommendation". Resolved as: `cluster-up hostinger` is refused from Slack with the console command in the text; `cluster-refresh hostinger` and the aws, gcp, az forms stay on Slack. Decision 6 ("ACG cluster-up/down/resume and kill run without a card, each with one audit line") puts an allowed audit line on `cluster-up`, `cluster-resume` and `kill`.
**Branch:** `k3d-manager-v1.50.0`
**Risk:** high (this spec's subject can uninstall k3s on a public host and delete the hub)
**Implementer:** Luna; child 2 depends on this child
**Verifier:** Claude offline; live evidence by the operator after a promote, and for the Worker after the merge to `main`

## What this child does, in plain words

- A Slack message can no longer tear down Hostinger or the hub, by any route. It can no longer bring Hostinger up either. The reply tells the sender the command to type at the laptop console.
- `cluster-down aws`, `gcp` and `az` still work from Slack, and now each one tears down the provider it names (before, `gcp` and `az` tore down whatever the webhook's default provider was).
- A teardown started from Slack cannot be changed by variables the webhook happens to carry.
- Every Slack lifecycle attempt (`cluster-down`, `cluster-up`, `cluster-resume`, `kill`), allowed or refused, and every command from a sender who is not allowlisted, writes one line to the audit file naming the sender, the channel, the path and the decision.
- `cluster-refresh hostinger` and the ACG commands stay on Slack. Nothing here depends on message fields such as `bot_id`.

## Needs operator approval (removes an assertion from an existing test)

`scripts/tests/plugins/slack_slash_commands.bats`, test 7 (the "no cluster-code change" guard) runs `git diff --name-only` over `bin/k3dm-webhook`, `scripts/lib/webhook/policy.py`, `scripts/lib/webhook/cloud_actions.py` and `scripts/lib/webhook/status.py` and requires the output to be empty. It was written for an earlier docs-only change; on any branch that edits the webhook it can only fail. Proof: with every edit of this spec applied except S2, the test is `not ok 7` at `[ -z "${output}" ]` (log section "Proof run").

Narrowest change that keeps what the test is for (it still guards the two files that must not change with a docs edit): drop `bin/k3dm-webhook` and `scripts/lib/webhook/policy.py` from the pathspec. This removes an assertion about those two files, so it is listed here as **NEEDS OPERATOR APPROVAL**. Edit S2 below is that change. If the operator declines, child 1 cannot land with a green bats suite and the guard must be deleted or rewritten by a spec of its own.

## Facts the spec rests on (read-only, repo at `4660b965`)

- Events path: `_slack_message_is_command_candidate` `bin/k3dm-webhook:116`; the allowlist check `:2758` returns before any audit; role comes from the user id `:2773`; three call sites of `_run_thread_command_guarded` (`:2787`, `:2804`, `:2822`) each end in `_handle_thread_command` (`:909`).
- `_parse_cluster_args` (`:630`) takes the FIRST token in `_PROVIDER_TOKENS` (`:627`), so `cluster-down aws hostinger` runs aws and `cluster-down hostinger aws` runs Hostinger today.
- Bare `down` and `up` are not in `_THREAD_COMMANDS` (`:807`) or `_STANDALONE_CMDS` (`:814`), so they are ignored; the aliases that run are slash-prefixed (`/down ...` as a thread reply, `/cluster-down ...` at top level).
- `_run_cluster` (`lifecycle.py:295`) maps unknown providers to `k3s-aws`, treats every non-`up` action as down, runs `["make","down","CLUSTER_PROVIDER=k3s-hostinger"]` for Hostinger (`:380-381`) and `["make","down","KEEP_LOCAL=1"]` otherwise, with `dict(os.environ)` (`:385`). `Makefile:31` defaults `CLUSTER_PROVIDER ?= k3s-aws`, so `cluster-down gcp` tears down the default provider today.
- API: the policy check runs first (403 for a `cloud-runner` outside `cluster-down@aws`); the allow-audit is written at `:2879` before the route handler; the provider check at `:2999` is skipped when `trust_vault_ca` is true. With `trust_vault_ca: true` the policy name is `cluster-trust-vault-ca` (admin) and `action=trust-vault-ca` maps to `up`; trust-only runs `./bin/cluster-up --trust-vault-ca`, which does not touch Hostinger.
- Existing broadcast tests pin `_handle_thread_command`'s call shape (`test_webhook_thread_broadcast.py:81` expects kwargs `{"user_id": "U1"}`), so the audit context travels in a thread-local, not an argument.
- The Worker passes the Slack user id to the webhook as `slack_user_id` in the body (`index.js:324`) and `channel_id` in the payload (`:438`, `:454`). The audit function reads both from the body when the caller gives none (Neon B3).
- DRY_RUN is proven safe on the gcp and az teardown branches by the section "Proof: DRY_RUN is safe on the gcp and az teardown branches" in the parent doc (read-only code at `46988177`); the environment scrub keeps `DRY_RUN`, and a test pairs that with a control.
- Do not run `make down` or `make -n down` anywhere (`-n` still runs the teardown recipe).

## Behaviour, by path

| Path | Old | New |
|------|-----|-----|
| Events `cluster-down ...` (top-level, thread reply, orphan reply, slash-prefixed `/down ...`) | queues for `hostinger`; first provider token wins; hub or unknown gets "Name the cluster" | first statement of the branch: `classify_down` over the tokens after the command word. `console` (any token is `hostinger`, `k3s-hostinger`, `hub`, `k3d`; the first wins): post the console text, audit `denied` reason `console-only`. `unavailable` (anything not exactly one of aws, gcp, az): post the unavailable text, audit `denied` reason `not-from-slack`. `usage` (no token left after dry-run words): usage text, audit `denied` reason `usage`. `ok`: running-job check (audit `denied` reason `job-running`), queue, audit `allowed`. No job directory or thread on any refusal |
| Events bare `down ...` | ignored | unchanged and pinned; no audit line (it is not a command) |
| Events `cluster-up ...` | queues any provider; default Hostinger label under the trust flag | `classify_up`: any Hostinger word anywhere refuses with the up console text (`make up CLUSTER_PROVIDER=k3s-hostinger`), audit `denied` reason `console-only`. Usage text has the new wording. Trust-only (`cluster-up --trust-vault-ca`) still runs and its notice says "Vault CA trust on the hub Mac only (no cluster is brought up)". Allowed queue writes an `allowed` line (provider empty for trust-only) |
| Events queued notices | "lab sandbox only" for any provider | `... (<provider>){dry tag} — ACG lab sandbox (Hostinger and the hub are not affected) — queued — job <id>`; `cluster-up` says `ACG lab sandbox (<provider>)` |
| Events `cluster-resume`, `kill` | no audit line | one `allowed` line each (operator decision 6); behaviour unchanged |
| Events, sender not allowlisted, text is a known command or a slash-prefixed `down`/`up` | feedback post only | feedback post unchanged, plus one `denied` line reason `unallowlisted`; no line for other text |
| Role refusal (`bin/k3dm-webhook:919`) | line without the sender | same line now carries sender and channel |
| `_run_cluster` | see Facts | FIRST statement: `cluster_refusal(action, provider, trust_vault_ca)`; non-None sets status `refused`, posts the text once and returns, before the running-job check and the `try`; no analysis, no metrics, nothing spawned. For `down`: `trust_vault_ca` ignored; argv `down_argv(provider)`; environment `scrub_env(dict(os.environ))` (DRY_RUN kept, GUI variable never set). The Hostinger branch is deleted. `up` unchanged (trust-only with the default Hostinger label still runs) |
| API `POST /api/v1/cluster` | accepts `hostinger`; check skipped under `trust_vault_ca` | after the policy check (403 stays first) and before the allow-audit: `api_cluster_refusal(action, provider)` for `down`, and for `up` or `trust-vault-ca` with a Hostinger word; non-None writes ONE `denied` line, returns HTTP 400 `{"error": <text>}`, creates no job. Allowed requests write the existing allow line (now with sender and channel from the body). Provider text becomes `provider is required: one of aws, gcp, az`; `trust_vault_ca` is passed to `_run_cluster` only for `up` |
| Worker `/cluster-down` and `/cluster-up` | `ALL_PROVIDERS`, relays Hostinger | JS port: `/cluster-down` refuses console words and anything but one of aws, gcp, az (alias `azure` kept) with an ephemeral reply, relays nothing; `/cluster-up` refuses Hostinger the same way; one `console.log` line per refusal `{"event":"slash-refused","command","user_id","decision":"denied","reason"}`, never the text; a set mismatch with Python fails test `T13` (Neon S2) |
| `cluster-refresh hostinger`, `cluster-resume`, `cluster-status`, `/k3dm`, `cleanup-stale-sandbox`, cloud requests | see rev 2 | no behaviour change; pinned by tests |

Exact texts (also in the module below; a test pins each):

- down usage: ``Name the cluster: `cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.``
- down Hostinger: ``` `cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`. ```
- down hub: ``` `cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub). ```
- down unavailable: ``` `cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack. ```
- up Hostinger: ``` `cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`. ```

## Audit (child 1)

One `_audit_remote_action` call per attempt through the existing writer. New keyword-only parameters `slack_user_id`, `channel_id`, `source_id`, `decision`, `provider`, `provenance`. When the caller gives no sender or channel (the API route), the validated values from the relayed body are used. Existing keys stay. `provider`, `request_action` and `source_command` always pass through `audit_vocab` (fixed vocabularies; `source_command` keeps `direct-api` and `unknown`, Neon S1). Slack ids pass a regex and become `other` when invalid. No message text, no raw values; `bot_id`, `app_id`, `client_msg_id` and `bot_profile` appear only as presence booleans. Directory mode `0700`, file `0600` through `os.open` plus `fchmod`; a failure to narrow is logged once with the path only and the line is still written; `except OSError: pass` on the write stays.

| Attempt | Line | Written at |
|---------|------|------------|
| Events: sender not allowlisted, command text or slash-prefixed down/up | `denied` reason `unallowlisted` | the unallowlisted branch |
| Events: role refusal | `denied` reason `requires <role>` | the existing site, now with sender |
| Events `cluster-down`: usage, console, unavailable, job running | `denied` reasons `usage`, `console-only`, `not-from-slack`, `job-running` | the branch |
| Events `cluster-down` queued; `cluster-up` queued; `cluster-resume`; `kill` | `allowed` | the branch, after the job is created or the signal sent |
| Events `cluster-up` Hostinger, job running | `denied` | the branch |
| API `cluster` refusal | one `denied` line | before the allow-audit |
| API allowed | the existing generic line with sender and channel | existing |
| Worker refusal | one Worker log line | Worker |

Retention: the audit file is local to the hub host and has no reader in the repo (grep under Contract readers); the Worker log lines live in Cloudflare's Worker logs under the plan's retention, outside the repo. The relevant limit of the operator's Cloudflare account (Free) is recorded in `docs/architecture/cloudflare-slack-relay.md`.

## How the blocks below were produced

Every block was applied to a scratch copy of the repo at `4660b965` and the suites below were run on it. The edit ids (P1, L2, B4, W1, X4, ...) are the order they were applied in. Apply them in that order; each Old block must match exactly once. Run `python3 scripts/docs-regen.py` last (it rewrites the generated blocks of `docs/architecture/webhook-server.md`).

### New files (copy exactly)

#### New file `scripts/lib/webhook/console_only.py`

````python
"""Slack lifecycle policy: which clusters Slack may bring up or tear down, and what it says otherwise."""

SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az"})
"""Only throwaway ACG sandbox providers (operator decision 2026-12-12). If a real, non-sandbox cloud account is ever attached to one of these providers, remove it from this set in the same change so its teardown becomes console-only."""

DRY_RUN_TOKENS = frozenset({"dry", "dry-run", "--dry-run", "dryrun"})
K3S_NAMES = {"aws": "k3s-aws", "gcp": "k3s-gcp", "az": "k3s-az"}
CONSOLE_WORDS = {"hostinger": "hostinger", "k3s-hostinger": "hostinger", "hub": "hub", "k3d": "hub"}
UP_CONSOLE_WORDS = {"hostinger": "hostinger", "k3s-hostinger": "hostinger"}
CONSOLE_COMMANDS = {
    ("down", "hostinger"): "make down CLUSTER_PROVIDER=k3s-hostinger",
    ("down", "hub"): "make down CLUSTER_PROVIDER=k3d",
    ("up", "hostinger"): "make up CLUSTER_PROVIDER=k3s-hostinger",
}
DOWN_ENV_SCRUB = (
    "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
    "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT",
)
REASONS = {"console": "console-only", "unavailable": "not-from-slack", "usage": "usage"}


def _tokens(tokens):
    return [str(t).lower() for t in (tokens or [])]


def classify_down(tokens):
    left = [t for t in _tokens(tokens) if t not in DRY_RUN_TOKENS]
    if not left:
        return ("usage", None)
    for token in left:
        if token in CONSOLE_WORDS:
            return ("console", CONSOLE_WORDS[token])
    if len(left) == 1 and left[0] in SLACK_TEARDOWN_PROVIDERS:
        return ("ok", left[0])
    return ("unavailable", None)


def classify_up(tokens):
    for token in _tokens(tokens):
        if token in UP_CONSOLE_WORDS:
            return ("console", UP_CONSOLE_WORDS[token])
    return ("ok", None)


def _verb(command_name):
    verb = str(command_name).lstrip("/")
    if verb == "cluster-down":
        return "down"
    if verb == "cluster-up":
        return "up"
    raise ValueError("unsupported command name")


def refusal_text(kind, value, command_name):
    verb = _verb(command_name)
    if kind == "usage":
        if verb == "down":
            return (
                f"Name the cluster: `{command_name} <aws|gcp|az>`. "
                "Hostinger and the hub are torn down from the operator's laptop console only, never from Slack."
            )
        return (
            f"Name the cluster: `{command_name} <aws|gcp|az>`. "
            "Hostinger is brought up from the operator's laptop console only, never from Slack."
        )
    if kind == "console":
        console = CONSOLE_COMMANDS[(verb, value)]
        if verb == "down" and value == "hub":
            return (
                f"`{command_name} hub` is not available from Slack. "
                f"Tear down the hub from the operator's laptop console: `{console}` (this deletes only the hub)."
            )
        action = "Tear down" if verb == "down" else "Bring up"
        return (
            f"`{command_name} hostinger` is not available from Slack. "
            f"{action} Hostinger from the operator's laptop console: `{console}`."
        )
    if kind == "unavailable" and verb == "down":
        return (
            f"`{command_name}` from Slack accepts exactly one of `aws`, `gcp`, `az`. "
            "Any other cluster is torn down from the operator's laptop console, not from Slack."
        )
    raise ValueError("unsupported refusal kind")


def down_provider_refusal(provider, command_name="cluster-down"):
    kind, value = classify_down([provider] if provider else [])
    if kind == "ok":
        return None
    return refusal_text(kind, value, command_name)


def up_provider_refusal(provider, command_name="cluster-up"):
    kind, value = classify_up([provider] if provider else [])
    if kind == "console":
        return refusal_text(kind, value, command_name)
    return None


def down_argv(provider):
    if provider not in SLACK_TEARDOWN_PROVIDERS:
        raise ValueError("provider is not allowed for a Slack teardown")
    return ["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER={K3S_NAMES[provider]}"]


def scrub_env(env):
    return {key: value for key, value in env.items() if key not in DOWN_ENV_SCRUB}


def cluster_refusal(action, provider, trust_vault_ca=False):
    if action == "down":
        return down_provider_refusal(provider)
    if action == "up":
        if trust_vault_ca:
            return None
        return up_provider_refusal(provider)
    return "Unsupported cluster action; nothing ran."


def api_cluster_refusal(action, provider):
    """Return (reason, text) for a refused POST /api/v1/cluster body, else None."""
    if action == "trust-vault-ca":
        action = "up"
    tokens = provider.lower().split() if isinstance(provider, str) else []
    if action == "down":
        kind, value = classify_down(tokens)
        if kind == "ok":
            return None
        return (REASONS[kind], refusal_text(kind, value, "cluster-down"))
    if action == "up":
        kind, value = classify_up(tokens)
        if kind == "console":
            return (REASONS[kind], refusal_text(kind, value, "cluster-up"))
    return None
````

#### New file `scripts/lib/webhook/audit_vocab.py`

````python
"""Fixed vocabularies for audit lines: raw request values never reach the audit file."""

import re

PROVIDERS = {
    "aws": "aws", "k3s-aws": "aws", "gcp": "gcp", "k3s-gcp": "gcp", "az": "az", "k3s-az": "az",
    "hostinger": "hostinger", "k3s-hostinger": "hostinger", "hub": "hub", "k3d": "hub",
}
REQUEST_ACTIONS = frozenset({"up", "down", "kill", "trust-vault-ca"})
SOURCE_COMMANDS = frozenset({
    "/cluster-up", "/cluster-down", "/cluster-status", "/cluster-diagnose", "/cluster-refresh",
    "/cluster-resume", "/cleanup-stale-sandbox", "/ask", "/ask-docs", "/claude", "/gemini",
    "/codex", "/argocd-upgrade", "/hermes-auth", "/k3dm", "direct-api", "unknown",
})
PROVENANCE_FIELDS = ("bot_id", "app_id", "client_msg_id", "bot_profile")
_SLACK_ID_RE = re.compile(r"[A-Z0-9_-]{1,32}")
_SOURCE_ID_RE = re.compile(r"[A-Za-z0-9._-]{1,64}")


def provider_label(value):
    if not value:
        return ""
    if isinstance(value, str):
        return PROVIDERS.get(value, "other")
    return "other"


def request_action_label(value):
    if not value:
        return ""
    return value if isinstance(value, str) and value in REQUEST_ACTIONS else "other"


def source_command_label(value):
    if not value:
        return ""
    return value if isinstance(value, str) and value in SOURCE_COMMANDS else "other"


def slack_id_label(value):
    if not value:
        return ""
    if isinstance(value, str) and _SLACK_ID_RE.fullmatch(value):
        return value
    return "other"


def source_id_label(value):
    if not value:
        return ""
    if isinstance(value, str) and _SOURCE_ID_RE.fullmatch(value):
        return value
    return "other"


def provenance_from_event(ev):
    ev = ev if isinstance(ev, dict) else {}
    result = {f"has_{name}": bool(ev.get(name)) for name in PROVENANCE_FIELDS}
    subtype = ev.get("subtype", "")
    result["subtype"] = subtype if subtype in ("", "thread_broadcast") else "other"
    return result
````

#### New file `scripts/tests/bin/test_webhook_console_only.py`

````python
"""Offline tests: the pure Slack lifecycle policy and audit vocabulary modules."""

import ast
import importlib.util
import os
import re
import subprocess
import sys
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import audit_vocab, console_only  # noqa: E402

_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_console_only", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_console_only", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)

CANARY = "CANARY-lemon-42"
SPAWNERS = (
    (wh, "_run_cluster"), (wh, "_posix_spawn_job"), (wh, "_spawn_capture_text"),
    (subprocess, "Popen"), (subprocess, "run"), (os, "posix_spawn"),
)


@pytest.fixture(autouse=True)
def spawner_guard(monkeypatch, tmp_path):
    hits = []

    def make(label):
        def recorder(*args, **kwargs):
            hits.append(label)
            raise AssertionError("unstubbed spawner reached")
        recorder.guard_name = label
        return recorder

    for obj, name in SPAWNERS:
        monkeypatch.setattr(obj, name, make(f"{obj.__name__}.{name}"))
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.delenv("SSH_AUTH_SOCK", raising=False)
    for obj, name in SPAWNERS:
        assert getattr(getattr(obj, name), "guard_name") == f"{obj.__name__}.{name}"
    return hits


def test_spawner_guard_is_installed(spawner_guard):
    for obj, name in SPAWNERS:
        with pytest.raises(AssertionError, match="unstubbed spawner reached"):
            getattr(obj, name)()
    assert len(spawner_guard) == len(SPAWNERS)


@pytest.mark.parametrize(("tokens", "expected"), [
    ([], ("usage", None)), (None, ("usage", None)), (["dry"], ("usage", None)),
    (["hostinger"], ("console", "hostinger")), (["k3s-hostinger"], ("console", "hostinger")),
    (["HOSTINGER"], ("console", "hostinger")), (["hub"], ("console", "hub")), (["k3d"], ("console", "hub")),
    (["aws"], ("ok", "aws")), (["AWS"], ("ok", "aws")), (["aws", "dry"], ("ok", "aws")),
    (["gcp"], ("ok", "gcp")), (["az"], ("ok", "az")),
    (["aws", "hostinger"], ("console", "hostinger")),
    (["hostinger", "aws", "dry-run"], ("console", "hostinger")),
    (["hub", "gcp"], ("console", "hub")),
    (["aws", "gcp"], ("unavailable", None)), (["aws", "aws"], ("unavailable", None)),
    (["aws", CANARY], ("unavailable", None)), (["trust-vault-ca", "aws"], ("unavailable", None)),
    (["k3s-oci"], ("unavailable", None)), (["k3s-aws"], ("unavailable", None)), ([CANARY], ("unavailable", None)),
])
def test_classify_down_table(tokens, expected):
    assert console_only.classify_down(tokens) == expected


@pytest.mark.parametrize(("tokens", "expected"), [
    ([], ("ok", None)), (["aws"], ("ok", None)), (["--trust-vault-ca"], ("ok", None)),
    (["hostinger"], ("console", "hostinger")), (["K3S-HOSTINGER"], ("console", "hostinger")),
    (["aws", "hostinger"], ("console", "hostinger")), (["hostinger", "--trust-vault-ca"], ("console", "hostinger")),
])
def test_classify_up_table(tokens, expected):
    assert console_only.classify_up(tokens) == expected


def test_refusal_texts_are_exact_and_never_echo_input():
    down = {
        ("usage", None): "Name the cluster: `{c} <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.",
        ("console", "hostinger"): "`{c} hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`.",
        ("console", "hub"): "`{c} hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub).",
        ("unavailable", None): "`{c}` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack.",
    }
    for command in ("cluster-down", "/cluster-down"):
        for (kind, value), template in down.items():
            assert console_only.refusal_text(kind, value, command) == template.format(c=command)
    up = {
        ("usage", None): "Name the cluster: `{c} <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack.",
        ("console", "hostinger"): "`{c} hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`.",
    }
    for command in ("cluster-up", "/cluster-up"):
        for (kind, value), template in up.items():
            assert console_only.refusal_text(kind, value, command) == template.format(c=command)
        with pytest.raises(ValueError):
            console_only.refusal_text("unavailable", None, command)
    kind, value = console_only.classify_down([CANARY])
    assert CANARY not in console_only.refusal_text(kind, value, "cluster-down")
    with pytest.raises(ValueError):
        console_only.refusal_text("usage", None, CANARY)


def test_dry_run_tokens_match_the_webhook():
    assert console_only.DRY_RUN_TOKENS == frozenset(wh._DRY_RUN_TOKENS)


def test_teardown_provider_set_is_pinned_and_everything_else_is_refused(monkeypatch):
    assert console_only.SLACK_TEARDOWN_PROVIDERS == frozenset({"aws", "gcp", "az"})
    outside = list(console_only.K3S_NAMES.values()) + list(console_only.CONSOLE_WORDS) + ["k3s-oci", CANARY]
    for name in outside:
        text = console_only.down_provider_refusal(name)
        assert text is not None and "operator's laptop console" in text, name
    for name in console_only.SLACK_TEARDOWN_PROVIDERS:
        assert console_only.down_provider_refusal(name) is None
    monkeypatch.setattr(console_only, "SLACK_TEARDOWN_PROVIDERS", frozenset({"aws"}))
    assert console_only.classify_down(["gcp"]) == ("unavailable", None)
    assert console_only.down_provider_refusal("gcp") is not None
    with pytest.raises(ValueError):
        console_only.down_argv("gcp")
    assert console_only.down_argv("aws")[-1] == "CLUSTER_PROVIDER=k3s-aws"


def test_up_provider_refusal_and_cluster_refusal():
    assert console_only.up_provider_refusal("aws") is None
    assert "make up CLUSTER_PROVIDER=k3s-hostinger" in console_only.up_provider_refusal("hostinger")
    for name in ("", None, "k3s-aws", "gcp", CANARY):
        assert console_only.up_provider_refusal(name) is None
    assert console_only.cluster_refusal("up", "hostinger", True) is None
    assert console_only.cluster_refusal("up", "hostinger", False) is not None
    assert console_only.cluster_refusal("down", "hostinger", True) is not None
    assert console_only.cluster_refusal("down", "aws", True) is None
    assert console_only.cluster_refusal(CANARY, "aws") == "Unsupported cluster action; nothing ran."
    assert console_only.api_cluster_refusal("up", None) is None
    assert console_only.api_cluster_refusal("up", "hostinger")[0] == "console-only"
    assert console_only.api_cluster_refusal("trust-vault-ca", "hostinger")[0] == "console-only"
    assert console_only.api_cluster_refusal("down", 5)[0] == "usage"
    assert console_only.api_cluster_refusal("kill", "hostinger") is None


def test_down_argv_is_pinned_per_provider():
    assert console_only.down_argv("aws") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"]
    assert console_only.down_argv("gcp") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-gcp"]
    assert console_only.down_argv("az") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-az"]
    for bad in ("hostinger", "hub", "", None):
        with pytest.raises(ValueError):
            console_only.down_argv(bad)


def test_scrub_env_removes_every_listed_key_and_keeps_others():
    env = {key: CANARY for key in console_only.DOWN_ENV_SCRUB}
    env.update({"DRY_RUN": "1", "PATH": "/usr/bin", "HOME": "/home/test"})
    before = dict(env)
    scrubbed = console_only.scrub_env(env)
    assert env == before
    assert set(scrubbed) == {"DRY_RUN", "PATH", "HOME"}
    assert set(console_only.DOWN_ENV_SCRUB) == {
        "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
        "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
        "K3DM_ALLOW_GUI_SECURITY_AGENT"}


def test_console_only_and_audit_vocab_modules_are_pure():
    for module in (console_only, audit_vocab):
        tree = ast.parse(Path(module.__file__).read_text(encoding="utf-8"))
        imported = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                imported |= {alias.name.split(".")[0] for alias in node.names}
            elif isinstance(node, ast.ImportFrom):
                imported.add((node.module or "").split(".")[0])
        assert imported <= {"re", "__future__", "typing"}, (module.__name__, imported)


def test_audit_vocab_maps_provider_action_and_source_command():
    for raw, label in [("aws", "aws"), ("k3s-aws", "aws"), ("gcp", "gcp"), ("k3s-gcp", "gcp"), ("az", "az"),
                       ("k3s-az", "az"), ("hostinger", "hostinger"), ("k3s-hostinger", "hostinger"),
                       ("hub", "hub"), ("k3d", "hub"), ("", ""), (None, ""), (CANARY, "other"), (5, "other")]:
        assert audit_vocab.provider_label(raw) == label
    for raw, label in [("up", "up"), ("down", "down"), ("kill", "kill"), ("trust-vault-ca", "trust-vault-ca"),
                       ("", ""), (CANARY, "other")]:
        assert audit_vocab.request_action_label(raw) == label
    for raw, label in [("/cluster-down", "/cluster-down"), ("direct-api", "direct-api"), ("unknown", "unknown"),
                       ("", ""), (CANARY, "other")]:
        assert audit_vocab.source_command_label(raw) == label
    for raw, label in [("U-TEST-ADMIN", "U-TEST-ADMIN"), ("", ""), (CANARY, "other"), ("U" * 40, "other")]:
        assert audit_vocab.slack_id_label(raw) == label
    assert audit_vocab.source_id_label("Ev-test-1") == "Ev-test-1"
    assert audit_vocab.source_id_label("a b") == "other" and audit_vocab.source_id_label("") == ""


def test_provenance_is_presence_booleans():
    event = {"bot_id": "B-TESTBOT1", "app_id": "A-TESTAPP1", "client_msg_id": "M-TESTMSG1",
             "bot_profile": {"name": "B-TESTBOT1"}, "subtype": "thread_broadcast", "text": CANARY}
    result = audit_vocab.provenance_from_event(event)
    assert result == {"has_bot_id": True, "has_app_id": True, "has_client_msg_id": True,
                      "has_bot_profile": True, "subtype": "thread_broadcast"}
    assert audit_vocab.provenance_from_event({}) == {
        "has_bot_id": False, "has_app_id": False, "has_client_msg_id": False, "has_bot_profile": False,
        "subtype": ""}
    assert audit_vocab.provenance_from_event({"subtype": CANARY})["subtype"] == "other"
    flat = repr(result)
    for value in ("B-TESTBOT1", "A-TESTAPP1", "M-TESTMSG1", CANARY):
        assert value not in flat


def _js_set(source, name):
    match = re.search(rf"const {name}\s*=\s*new Set\(\[([^\]]*)\]\)", source)
    assert match, name
    return frozenset(re.findall(r"'([^']+)'", match.group(1)))


def test_worker_refusal_table_matches_the_python_module():
    source = (ROOT / "workers" / "slack-relay" / "index.js").read_text(encoding="utf-8")
    assert _js_set(source, "SLACK_TEARDOWN_PROVIDERS") == console_only.SLACK_TEARDOWN_PROVIDERS
    for kind, value in (("usage", None), ("console", "hostinger"), ("console", "hub"), ("unavailable", None)):
        assert console_only.refusal_text(kind, value, "/cluster-down") in source
    for kind, value in (("usage", None), ("console", "hostinger")):
        assert console_only.refusal_text(kind, value, "/cluster-up") in source
    for word, target in console_only.CONSOLE_WORDS.items():
        assert f"'{word}': '{target}'" in source
    for word, target in console_only.UP_CONSOLE_WORDS.items():
        assert f"'{word}': '{target}'" in source
````

#### New file `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py`

````python
"""Offline tests: Slack may not tear down or bring up Hostinger or the hub, and every attempt is audited."""

import collections
import importlib.util
import io
import json
import os
import stat
import subprocess
import sys
import types
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import commands, config, lifecycle, policy  # noqa: E402

_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_slack_lifecycle_policy", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_slack_lifecycle_policy", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)
_REAL_STALE_CLEANUP = wh._run_stale_sandbox_cleanup

ADMIN = "U-TEST-ADMIN"
READER = "U-TEST-READER"
CHAN = "C-TEST"
CANARY = "CANARY-lemon-42"
PROV_A = "A-TESTAPP1"
PROV_B = "B-TESTBOT1"
PROV_M = "M-TESTMSG1"

DOWN_USAGE = "Name the cluster: `cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack."
DOWN_HOSTINGER = "`cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`."
DOWN_HUB = "`cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub)."
DOWN_UNAVAILABLE = "`cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack."
UP_USAGE = "Name the cluster: `cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack."
UP_HOSTINGER = "`cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."

_WH_GUARDED = (
    "_run_cluster", "_posix_spawn_job", "_spawn_capture_text", "_run_stale_sandbox_cleanup",
    "_run_cluster_resume", "_run_cluster_refresh", "_run_make_target", "_run_upgrade_thread_job",
    "_run_cluster_diagnostics",
)
_LC_GUARDED = ("_posix_spawn_job", "_spawn_job", "_analyze_failure", "_push_metrics")


def _guard_targets():
    targets = [(wh, name) for name in _WH_GUARDED]
    targets += [(lifecycle, name) for name in _LC_GUARDED]
    targets += [(subprocess, "Popen"), (subprocess, "run"), (os, "posix_spawn")]
    return targets


@pytest.fixture(autouse=True)
def spawner_guard(monkeypatch, tmp_path):
    hits = []

    def make(label):
        def recorder(*args, **kwargs):
            hits.append(label)
            raise AssertionError("unstubbed spawner reached")
        recorder.guard_name = label
        return recorder

    for obj, name in _guard_targets():
        monkeypatch.setattr(obj, name, make(f"{obj.__name__}.{name}"))
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.delenv("SSH_AUTH_SOCK", raising=False)
    for obj, name in _guard_targets():
        assert getattr(getattr(obj, name), "guard_name") == f"{obj.__name__}.{name}"
    monkeypatch.setattr(policy, "AUDIT_DIR", tmp_path / "audit")
    assert str(policy.AUDIT_DIR).startswith(str(tmp_path))
    return hits


@pytest.fixture
def rig(spawner_guard, monkeypatch, tmp_path):
    jobs = tmp_path / "jobs"
    jobs.mkdir(mode=0o700)
    monkeypatch.setattr(wh, "JOB_DIR", jobs)
    monkeypatch.setattr(config, "JOB_DIR", jobs)
    monkeypatch.setattr(lifecycle, "JOB_DIR", jobs)
    monkeypatch.setattr(commands, "COMMAND_LEDGER", tmp_path / "commands.jsonl")
    assert wh.JOB_DIR == jobs and lifecycle.JOB_DIR == jobs
    assert str(commands.COMMAND_LEDGER).startswith(str(tmp_path))
    (jobs / "job").mkdir()
    started = []
    notices = []

    class Thread:
        def __init__(self, *, target, args=(), kwargs=None, daemon=None):
            started.append((target, args, kwargs or {}))

        def start(self):
            return None

    monkeypatch.setattr(wh.threading, "Thread", Thread)
    monkeypatch.setattr(wh, "_notify_job", lambda _job, text: notices.append(text))
    monkeypatch.setattr(wh, "_running_cluster_job", lambda: None)
    monkeypatch.setattr(wh, "_rate_limited", lambda _bucket: False)
    monkeypatch.setattr(wh, "_post_slack_bot", lambda *a, **k: None)
    monkeypatch.setattr(wh, "_active_tier2_job", lambda: None)
    monkeypatch.setattr(wh, "_sandbox_lock_dir", lambda: tmp_path / "no-sandbox-lock")
    return types.SimpleNamespace(started=started, notices=notices, jobs=jobs, tmp=tmp_path, mp=monkeypatch)


def _audit_lines():
    path = policy.AUDIT_DIR / "remote-operator.jsonl"
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def _handle(rig, text, role="admin", user=ADMIN):
    wh._handle_thread_command("job", text, role, CHAN, user_id=user)
    return list(rig.notices)


def _cluster_targets(rig):
    return [item for item in rig.started if item[0] is wh._run_cluster]


def _slack_request(event, event_id):
    body = json.dumps({"type": "event_callback", "event_id": event_id, "event": event}).encode()
    result = {}
    handler = type("FakeHandler", (), {
        "path": "/slack/events",
        "headers": {"Content-Length": str(len(body)), "X-Slack-Request-Timestamp": "1700000000",
                    "X-Slack-Signature": "v0=test"},
        "rfile": io.BytesIO(body),
        "wfile": io.BytesIO(),
        "send_response": lambda self, code: result.update(code=code),
        "send_header": lambda self, key, value: None,
        "end_headers": lambda self: None,
        "_json": lambda self, code, response: result.update(code=code, response=response),
    })()
    handler.result = result
    return handler


def _events(rig, text, *, mode="top", user=ADMIN, role="admin", allowlisted=True, event_id="Ev-test-1",
            extra=None):
    mp = rig.mp
    mp.setattr(wh, "_seen_event_ids", collections.OrderedDict())
    mp.setattr(wh, "_verify_slack_signature", lambda *args: True)
    mp.setattr(wh, "_slack_user_is_allowlisted", lambda _user: allowlisted)
    mp.setattr(wh, "_slack_user_role", lambda _user: role)
    mp.setattr(wh, "_find_job_by_thread_ts", lambda _ts, channel_id="": "job" if mode == "thread" else None)
    event = {"type": "message", "subtype": "", "user": user, "channel": CHAN,
             "ts": "1700000000.000002", "text": text}
    if mode in ("thread", "orphan"):
        event["thread_ts"] = "1700000000.000001"
    event.update(extra or {})
    request = _slack_request(event, event_id)
    wh._Handler.do_POST(request)
    assert request.result["code"] == 200
    guarded = [item for item in rig.started if item[0] is wh._run_thread_command_guarded]
    for target, args, kwargs in guarded:
        target(*args, **kwargs)
    return list(rig.notices)


def _api(rig, body, role="admin", path="/api/v1/cluster", headers=None):
    encoded = json.dumps(body).encode("utf-8")
    handler = object.__new__(wh._Handler)
    handler.path = path
    handler.headers = {"Content-Length": str(len(encoded)), **(headers or {})}
    handler.rfile = io.BytesIO(encoded)
    responses = []
    handler._auth = lambda: True
    handler._token_role = role
    handler._json = lambda status, payload: responses.append((status, payload))
    handler.do_POST()
    assert len(responses) == 1
    return responses[0]


def _listing(rig):
    return sorted(p.name for p in rig.jobs.iterdir())


def test_spawner_guard_is_installed(spawner_guard):
    for obj, name in _guard_targets():
        recorder = getattr(obj, name)
        assert recorder.guard_name == f"{obj.__name__}.{name}"
        with pytest.raises(AssertionError, match="unstubbed spawner reached"):
            recorder()
    assert len(spawner_guard) == len(_guard_targets())
    assert os.environ["HOME"].startswith(str(policy.AUDIT_DIR.parent))
    assert "SSH_AUTH_SOCK" not in os.environ


def test_events_top_level_slash_cluster_down_hostinger_is_refused(rig, spawner_guard):
    before = _listing(rig)
    notices = _events(rig, "/cluster-down hostinger")
    assert notices == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []
    assert len(_listing(rig)) == len(before) + 1
    assert list(rig.jobs.glob("*/action")) == []
    assert spawner_guard == []


@pytest.mark.parametrize("mode", ["thread", "orphan"])
def test_events_thread_replies_for_cluster_down_hostinger_are_refused(rig, mode):
    notices = _events(rig, "cluster-down hostinger", mode=mode)
    assert notices == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []
    assert list(rig.jobs.glob("*/action")) == []


def test_handler_cluster_down_hostinger_is_refused(rig):
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == [] and list(rig.jobs.glob("*/action")) == []


def test_events_slash_down_alias_under_a_job_is_refused(rig):
    notices = _events(rig, "/down hostinger", mode="thread")
    assert notices == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []


def test_events_bare_down_alias_is_ignored(rig):
    assert _handle(rig, "down hostinger") == []
    assert rig.started == []
    notices = _events(rig, "down hostinger")
    assert notices == [] and rig.started == []
    assert _audit_lines() == []


@pytest.mark.parametrize("text", [
    "cluster-down aws hostinger", "cluster-down hostinger aws dry-run", "cluster-down hub gcp",
    "CLUSTER-DOWN HOSTINGER", "cluster-down   hostinger",
])
def test_events_cluster_down_mixed_tokens_with_a_console_word_are_refused(rig, text):
    notices = _handle(rig, text)
    assert len(notices) == 1 and notices[0] in (DOWN_HOSTINGER, DOWN_HUB)
    assert _cluster_targets(rig) == [] and list(rig.jobs.glob("*/action")) == []


@pytest.mark.parametrize("text", [
    "cluster-down aws gcp", "cluster-down aws aws", "cluster-down aws trust-vault-ca",
    f"cluster-down aws {CANARY}", f"cluster-down {CANARY}", "cluster-down k3s-oci", "cluster-down k3s-aws",
])
def test_events_cluster_down_with_other_words_gets_the_unavailable_text(rig, text):
    assert _handle(rig, text) == [DOWN_UNAVAILABLE]
    assert _cluster_targets(rig) == [] and list(rig.jobs.glob("*/action")) == []


@pytest.mark.parametrize(("text", "expected"), [
    ("cluster-down hub", DOWN_HUB), ("cluster-down k3d", DOWN_HUB),
    ("cluster-down k3s-hostinger", DOWN_HOSTINGER),
    ("cluster-down", DOWN_USAGE), ("cluster-down dry-run", DOWN_USAGE),
])
def test_events_cluster_down_hub_k3d_and_usage(rig, text, expected):
    assert _handle(rig, text) == [expected]
    assert _cluster_targets(rig) == []


@pytest.mark.parametrize(("text", "provider", "dry"), [
    ("cluster-down aws dry-run", "aws", True), ("cluster-down gcp", "gcp", False),
    ("/down az", "az", False), ("cluster-down dry az", "az", True),
])
def test_events_cluster_down_acg_providers_still_queue_their_own_provider(rig, text, provider, dry):
    notices = _handle(rig, text)
    targets = _cluster_targets(rig)
    assert len(targets) == 1
    _target, args, kwargs = targets[0]
    assert args[1:] == ("down", provider)
    assert kwargs == {"dry_run": dry}
    assert len(notices) == 1
    assert "ACG lab sandbox (Hostinger and the hub are not affected) — queued" in notices[0]
    assert "lab sandbox only" not in notices[0]


@pytest.mark.parametrize("text", [
    "cluster-up hostinger", "/up hostinger", "cluster-up aws hostinger", "cluster-up k3s-hostinger",
    "cluster-up hostinger --trust-vault-ca", "cluster-up hostinger dry-run",
])
def test_events_cluster_up_hostinger_is_refused(rig, text):
    assert _handle(rig, text) == [UP_HOSTINGER]
    assert _cluster_targets(rig) == [] and list(rig.jobs.glob("*/action")) == []


def test_events_cluster_up_without_a_cluster_gets_the_usage_text(rig):
    assert _handle(rig, "cluster-up") == [UP_USAGE]
    assert _cluster_targets(rig) == []


def test_events_cluster_up_acg_and_trust_only_still_queue(rig):
    notices = _handle(rig, "cluster-up aws dry-run")
    assert [t[1][1:] for t in _cluster_targets(rig)] == [("up", "aws")]
    assert "ACG lab sandbox (aws)" in notices[-1] and "lab sandbox only" not in notices[-1]
    rig.started.clear()
    notices = _handle(rig, "cluster-up --trust-vault-ca")
    targets = _cluster_targets(rig)
    assert len(targets) == 1 and targets[0][2]["trust_vault_ca"] is True
    assert "Vault CA trust on the hub Mac only" in notices[-1]
    assert "Hostinger app cluster" not in notices[-1] and "lab sandbox only" not in notices[-1]


def test_events_role_refusal_precedes_the_console_refusal(rig):
    notices = _handle(rig, "cluster-down hostinger", role="reader", user=READER)
    assert len(notices) == 1 and "requires role" in notices[0]
    assert DOWN_HOSTINGER not in notices


def test_api_cluster_down_outside_the_set_returns_400_without_a_job(rig):
    cases = ["hostinger", "k3s-hostinger", "hub", "k3d", "", None, "k3s-oci", CANARY, "aws hostinger"]
    for provider in cases:
        for trust in (False, True):
            body = {"action": "down", "trust_vault_ca": trust}
            if provider is not None:
                body["provider"] = provider
            before = _listing(rig)
            status, payload = _api(rig, body)
            assert status == 400, (provider, trust, payload)
            assert "operator's laptop console" in payload["error"] or payload["error"] == DOWN_USAGE
            assert _listing(rig) == before
            assert CANARY not in payload["error"]
    assert rig.started == []


def test_api_cluster_down_hostinger_by_trust_action_is_refused(rig):
    status, payload = _api(rig, {"action": "down", "provider": "hostinger", "trust_vault_ca": True})
    assert status == 400 and payload["error"] == DOWN_HOSTINGER
    assert rig.started == []


def test_api_cluster_down_cloud_runner_outside_aws_is_403(rig):
    before = _listing(rig)
    status, _payload = _api(rig, {"action": "down", "provider": "hostinger"}, role="cloud-runner")
    assert status == 403
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize("provider", ["aws", "gcp", "az"])
def test_api_cluster_down_acg_providers_still_queue(rig, provider):
    for trust in (False, True):
        rig.started.clear()
        status, payload = _api(rig, {"action": "down", "provider": provider, "trust_vault_ca": trust})
        assert status == 202, payload
        targets = _cluster_targets(rig)
        assert len(targets) == 1
        assert targets[0][1][1:] == ("down", provider)
        assert "trust_vault_ca" not in targets[0][2].get("kwargs", targets[0][2])
    rig.started.clear()
    status, _ = _api(rig, {"action": "down", "provider": "aws"}, role="cloud-runner")
    assert status == 202


@pytest.mark.parametrize("body", [
    {"action": "up", "provider": "hostinger"},
    {"action": "up", "provider": "hostinger", "trust_vault_ca": True},
    {"action": "trust-vault-ca", "provider": "hostinger"},
    {"action": "up", "provider": "k3s-hostinger"},
])
def test_api_cluster_up_hostinger_is_refused(rig, body):
    before = _listing(rig)
    status, payload = _api(rig, body)
    assert status == 400 and payload["error"] == UP_HOSTINGER
    assert _listing(rig) == before and rig.started == []


def test_api_cluster_up_acg_and_trust_only_are_accepted(rig):
    for body in ({"action": "up", "provider": "aws"}, {"action": "trust-vault-ca"},
                 {"action": "up", "trust_vault_ca": True}):
        rig.started.clear()
        status, payload = _api(rig, body)
        assert status == 202, (body, payload)
        assert len(_cluster_targets(rig)) == 1


def test_k3dm_passthrough_has_no_teardown_target():
    for name, spec in wh.MAKE_TARGETS.items():
        assert name not in ("down", "up", "cluster-down", "cluster-up")
        assert "destroy" not in name and "teardown" not in name
        for key in tuple(spec.get("required", ())) + tuple(spec.get("optional", ())):
            assert key not in ("CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE")


def test_k3dm_rejects_teardown_arguments_and_targets():
    assert wh.parse_make_request("down", {}, True)[1] is not None
    assert wh.parse_make_request("fix-status", {"NS": "x", "KEEP_LOCAL": "0"}, False)[1] is not None
    assert wh.parse_make_request("fix-status", {"NS": "x"}, False)[1] is None


def test_thread_k3dm_down_never_starts_a_job(rig):
    notices = _handle(rig, "k3dm down")
    assert rig.started == []
    assert any("unknown target" in n for n in notices)


def test_cleanup_stale_sandbox_spawns_only_its_local_script(rig):
    assert wh._spawn_capture_text.guard_name == "k3dm_webhook_slack_lifecycle_policy._spawn_capture_text"
    calls = []

    def counting(cmd, **kwargs):
        calls.append(list(cmd))
        return 0, "", False

    rig.mp.setattr(wh, "_spawn_capture_text", counting)
    rig.mp.setattr(wh, "_run_stale_sandbox_cleanup", _REAL_STALE_CLEANUP)
    wh._run_stale_sandbox_cleanup("job", True, "")
    wh._run_stale_sandbox_cleanup("job", False, "")
    assert calls == [[str(ROOT / "bin" / "cleanup-stale-sandbox"), "--confirm"],
                     [str(ROOT / "bin" / "cleanup-stale-sandbox"), "--dry-run"]]


def test_cloud_actions_down_is_aws_only():
    from webhook import cloud_actions
    seen = []
    for name, (_method, path, _params, fixed) in cloud_actions.ACTION_ALLOWLIST.items():
        if path == "/api/v1/cluster":
            seen.append(name)
            assert fixed["provider"] == "aws", name
    assert seen == ["sandbox-up", "sandbox-down"]
    assert policy.CLOUD_RUNNER_LIFECYCLE == {"cluster-up@aws", "cluster-down@aws"}


def test_audit_line_for_queued_cluster_down(rig):
    cases = [("cluster-down aws dry-run", "top", "aws"), ("cluster-down gcp", "thread", "gcp"),
             ("/down az", "thread", "az")]
    for index, (text, mode, provider) in enumerate(cases):
        rig.started.clear()
        _events(rig, text, mode=mode, event_id=f"Ev-test-q{index}",
                extra={"app_id": PROV_A, "client_msg_id": PROV_M})
        lines = _audit_lines()
        assert len(lines) == index + 1
        line = lines[-1]
        queued = _cluster_targets(rig)
        assert line["decision"] == "allowed" and line["allowed"] is True
        assert line["path"] == "/slack/events" and line["action"] == "cluster-down"
        assert line["provider"] == provider == queued[0][1][2]
        assert line["slack_user_id"] == ADMIN and line["channel_id"] == CHAN
        assert line["source_id"] == f"Ev-test-q{index}"
        assert line["provenance"] == {"has_bot_id": False, "has_app_id": True, "has_client_msg_id": True,
                                      "has_bot_profile": False, "subtype": ""}
        for key in ("ts", "actor", "role", "reason", "request_action", "source_command"):
            assert key in line


@pytest.mark.parametrize("text", [
    "cluster-down hostinger", "/cluster-down hostinger", "cluster-down k3s-hostinger", "cluster-down hub",
    "cluster-down aws hostinger",
])
def test_audit_line_for_console_only_refusals(rig, text):
    _handle(rig, text)
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["decision"] == "denied" and lines[0]["allowed"] is False
    assert lines[0]["reason"] == "console-only" and lines[0]["slack_user_id"] == ADMIN
    assert lines[0]["provider"] in ("hostinger", "hub")


def test_audit_line_for_slash_down_alias_hostinger(rig):
    _events(rig, "/down hostinger", mode="thread")
    lines = _audit_lines()
    assert len(lines) == 1 and lines[0]["reason"] == "console-only" and lines[0]["provider"] == "hostinger"


def test_audit_lines_for_other_refusals(rig):
    for text, reason in (("cluster-down aws gcp", "not-from-slack"), ("cluster-down k3s-oci", "not-from-slack"),
                         ("cluster-down", "usage"), ("cluster-up hostinger", "console-only")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1 and lines[-1]["reason"] == reason and lines[-1]["decision"] == "denied"
    rig.mp.setattr(wh, "_running_cluster_job", lambda: ("run1", "up"))
    before = len(_audit_lines())
    _handle(rig, "cluster-down aws")
    lines = _audit_lines()
    assert len(lines) == before + 1 and lines[-1]["reason"] == "job-running" and lines[-1]["provider"] == "aws"
    assert _cluster_targets(rig) == []


def test_audit_line_for_role_refusal(rig):
    _handle(rig, "cluster-down aws", role="reader", user=READER)
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["slack_user_id"] == READER and lines[0]["decision"] == "denied"
    assert lines[0]["reason"].startswith("requires ") and lines[0]["channel_id"] == CHAN


def test_audit_line_for_unallowlisted_sender(rig):
    _events(rig, "cluster-down hostinger", allowlisted=False, user="U-TEST-STRANGER")
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["decision"] == "denied" and lines[0]["reason"] == "unallowlisted"
    assert lines[0]["slack_user_id"] == "U-TEST-STRANGER" and lines[0]["source_id"] == "Ev-test-1"
    assert _cluster_targets(rig) == []
    _events(rig, "/down hostinger", allowlisted=False, user="U-TEST-STRANGER", mode="thread", event_id="Ev-test-2")
    assert len(_audit_lines()) == 2
    _events(rig, "hello there", allowlisted=False, user="U-TEST-STRANGER", event_id="Ev-test-3")
    assert len(_audit_lines()) == 2


def test_audit_lines_for_allowed_cluster_up_resume_and_kill(rig):
    _handle(rig, "cluster-up aws dry-run")
    _handle(rig, "cluster-resume aws")
    (rig.jobs / "deadbeef").mkdir()
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: None)
    _handle(rig, "kill deadbeef")
    lines = _audit_lines()
    assert [(l["action"], l["decision"], l["provider"]) for l in lines] == [
        ("cluster-up", "allowed", "aws"), ("cluster-resume", "allowed", "aws"), ("kill", "allowed", "")]
    assert all(l["slack_user_id"] == ADMIN for l in lines)


def test_audit_lines_for_the_api_route(rig):
    def count():
        return len(_audit_lines())

    for body, role, status, decision, reason, provider in [
        ({"action": "down", "provider": "hostinger"}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "down", "provider": "hostinger", "trust_vault_ca": True}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "down", "provider": "hostinger"}, "cloud-runner", 403, "denied", "requires admin", "hostinger"),
        ({"action": "up", "provider": "hostinger"}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "down", "provider": "aws"}, "admin", 202, "allowed", "", "aws"),
        ({"action": "down", "provider": "gcp"}, "admin", 202, "allowed", "", "gcp"),
        ({"action": "down", "provider": "az"}, "admin", 202, "allowed", "", "az"),
        ({"action": "up", "provider": "aws"}, "admin", 202, "allowed", "", "aws"),
    ]:
        before = count()
        got, _payload = _api(rig, {**body, "slack_user_id": ADMIN, "channel_id": CHAN},
                             role=role, headers={"X-K3DM-Source-Command": "/cluster-down"})
        assert got == status, (body, role, _payload)
        lines = _audit_lines()
        assert len(lines) == before + 1, (body, role)
        line = lines[-1]
        assert line["decision"] == decision and line["provider"] == provider
        assert line["reason"] == reason or reason == "requires admin" and line["reason"].startswith("requires ")
        assert line["slack_user_id"] == ADMIN and line["channel_id"] == CHAN
        assert line["source_command"] == "/cluster-down" and line["path"] == "/api/v1/cluster"


def test_audit_lines_never_contain_text_or_raw_values(rig):
    _handle(rig, f"cluster-down {CANARY}")
    _handle(rig, f"cluster-down hostinger {CANARY}")
    _events(rig, f"cluster-down aws {CANARY}", extra={"bot_profile": {"name": PROV_B}, "app_id": PROV_A,
                                                    "client_msg_id": PROV_M})
    _api(rig, {"action": "down", "provider": CANARY, "slack_user_id": CANARY, "channel_id": CANARY},
         headers={"X-K3DM-Source-Command": CANARY})
    _api(rig, {"action": CANARY, "provider": CANARY, "slack_user_id": CANARY},
         headers={"X-K3DM-Source-Command": CANARY})
    raw = (policy.AUDIT_DIR / "remote-operator.jsonl").read_text(encoding="utf-8")
    assert len(raw.splitlines()) >= 5
    for secret in (CANARY, PROV_A, PROV_B, PROV_M):
        assert secret not in raw
    for line in _audit_lines():
        assert line["provider"] in ("", "aws", "gcp", "az", "hostinger", "hub", "other")
        assert line["request_action"] in ("", "up", "down", "kill", "trust-vault-ca", "other")
        assert line["source_command"] in ("", "direct-api", "other") or line["source_command"].startswith("/")
        assert line["slack_user_id"] in ("", ADMIN, "other")


def test_audit_source_command_vocabulary_keeps_direct_api_and_unknown(rig):
    _api(rig, {"action": "down", "provider": "aws"})
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Source-Command": "unknown"})
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Source-Command": CANARY})
    assert [l["source_command"] for l in _audit_lines()] == ["direct-api", "unknown", "other"]


def test_audit_exactly_one_line_per_attempt(rig):
    attempts = ["cluster-down aws dry-run", "cluster-down gcp", "cluster-down hostinger", "cluster-down hub",
                "cluster-down aws gcp", "cluster-down", "cluster-up hostinger", "cluster-up aws dry-run"]
    for count, text in enumerate(attempts, start=1):
        rig.started.clear()
        _handle(rig, text)
        assert len(_audit_lines()) == count, text


def test_audit_dir_and_file_are_owner_only(rig):
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    audit_dir = policy.AUDIT_DIR
    assert stat.S_IMODE(audit_dir.stat().st_mode) == 0o700
    assert stat.S_IMODE((audit_dir / "remote-operator.jsonl").stat().st_mode) == 0o600
    audit_dir.chmod(0o755)
    (audit_dir / "remote-operator.jsonl").chmod(0o644)
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert stat.S_IMODE(audit_dir.stat().st_mode) == 0o700
    assert stat.S_IMODE((audit_dir / "remote-operator.jsonl").stat().st_mode) == 0o600
    (audit_dir / "remote-operator.jsonl").chmod(0o644)
    errors = []
    rig.mp.setattr(policy._LOG, "error", lambda msg, *a: errors.append(msg % a))

    def boom(fd, mode):
        raise OSError("no")

    rig.mp.setattr(policy.os, "fchmod", boom)
    before = len((audit_dir / "remote-operator.jsonl").read_text().splitlines())
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert len((audit_dir / "remote-operator.jsonl").read_text().splitlines()) == before + 1
    assert len(errors) == 1 and str(audit_dir) in errors[0]


def test_audit_write_failure_does_not_block_a_refusal(rig):
    def boom(path):
        raise OSError("disk full")

    rig.mp.setattr(policy, "_audit_open", boom)
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []
    status, payload = _api(rig, {"action": "down", "provider": "hostinger"})
    assert status == 400 and payload["error"] == DOWN_HOSTINGER


def test_audit_line_keeps_the_old_keys(rig):
    wh._audit_remote_action("/api/v1/x", "act", "actor", "admin", True, body={"provider": "aws", "action": "up",
                                                                           "_source_command": "/cluster-up"},
                            reason="r")
    line = _audit_lines()[0]
    for key in ("ts", "path", "action", "actor", "role", "allowed", "reason", "provider", "request_action",
                "source_command"):
        assert key in line
    assert (line["provider"], line["request_action"], line["source_command"]) == ("aws", "up", "/cluster-up")


def test_audit_context_is_cleared_after_each_command(rig):
    ctx = {"source_id": "Ev-ctx-1", "provenance": {"has_bot_id": False}, "channel_id": CHAN}
    rig.mp.setattr(wh, "_handle_thread_command",
                   lambda *a, **k: wh._audit_slack_attempt("cluster-down", "admin", ADMIN, "denied", "usage"))
    wh._run_thread_command_guarded("job", "cluster-down", "admin", CHAN, user_id=ADMIN, audit_ctx=ctx)
    assert wh._AUDIT_CTX.value == {}
    wh._run_thread_command_guarded("job", "cluster-down", "admin", CHAN, user_id=ADMIN)
    lines = _audit_lines()
    assert lines[0]["source_id"] == "Ev-ctx-1" and lines[1]["source_id"] == ""


def test_events_forged_message_shapes_still_run_acg_down_directly(rig):
    notices = _events(rig, "cluster-down aws dry-run",
                      extra={"app_id": PROV_A, "client_msg_id": PROV_M})
    assert len(_cluster_targets(rig)) == 1 and "queued" in notices[-1]
````



### Edits to existing files

#### `scripts/lib/webhook/policy.py`

##### Edit P1: `scripts/lib/webhook/policy.py` (imports and logger)
Old:
````python
from webhook.config import AUDIT_DIR
from webhook.make_targets import MAKE_TARGETS
````
New:
````python
from webhook.audit_vocab import (
    provider_label,
    request_action_label,
    slack_id_label,
    source_command_label,
    source_id_label,
)
from webhook.config import AUDIT_DIR
from webhook.log import get_logger
from webhook.make_targets import MAKE_TARGETS

_LOG = get_logger("webhook.policy")
````

##### Edit P2: `scripts/lib/webhook/policy.py` (owner-only, vocabulary, new fields)
Old:
````python
def _audit_remote_action(path, action_name, actor, role, allowed, body=None, reason=""):
    try:
        AUDIT_DIR.mkdir(parents=True, exist_ok=True)
        payload = {
            "ts": datetime.datetime.now(tz=datetime.timezone.utc).isoformat(),
            "path": path,
            "action": action_name,
            "actor": actor,
            "role": role if role in _ROLE_CAPABILITIES else _normalize_actor_role(role),
            "allowed": bool(allowed),
            "reason": reason,
            "provider": (body or {}).get("provider", ""),
            "request_action": (body or {}).get("action", ""),
            "source_command": (body or {}).get("_source_command", ""),
        }
        with open(AUDIT_DIR / "remote-operator.jsonl", "a", encoding="utf-8") as handle:
            handle.write(json.dumps(payload, separators=(",", ":")) + "\n")
    except OSError:
        pass
````
New:
````python
def _audit_open(path):
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    try:
        os.fchmod(fd, 0o600)
    except OSError:
        _LOG.error("audit file mode not narrowed path=%s", path)
    return os.fdopen(fd, "a", encoding="utf-8")


def _audit_remote_action(path, action_name, actor, role, allowed, body=None, reason="", *,
                         slack_user_id="", channel_id="", source_id="", decision="",
                         provider="", provenance=None):
    try:
        body = body if isinstance(body, dict) else {}
        decision = decision if decision in ("allowed", "denied") else ("allowed" if allowed else "denied")
        AUDIT_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            os.chmod(AUDIT_DIR, 0o700)
        except OSError:
            _LOG.error("audit directory mode not narrowed path=%s", AUDIT_DIR)
        payload = {
            "ts": datetime.datetime.now(tz=datetime.timezone.utc).isoformat(),
            "path": path,
            "action": action_name,
            "actor": actor,
            "role": role if role in _ROLE_CAPABILITIES else _normalize_actor_role(role),
            "allowed": decision == "allowed",
            "decision": decision,
            "reason": reason,
            "provider": provider_label(provider or body.get("provider", "")),
            "request_action": request_action_label(body.get("action", "")),
            "source_command": source_command_label(body.get("_source_command", "")),
            "slack_user_id": slack_id_label(slack_user_id or body.get("slack_user_id", "")),
            "channel_id": slack_id_label(channel_id or body.get("channel_id", "")),
            "source_id": source_id_label(source_id),
            "provenance": dict(provenance) if isinstance(provenance, dict) else {},
        }
        with _audit_open(AUDIT_DIR / "remote-operator.jsonl") as handle:
            handle.write(json.dumps(payload, separators=(",", ":")) + "\n")
    except OSError:
        pass
````

#### `scripts/lib/webhook/lifecycle.py`

##### Edit L1: `scripts/lib/webhook/lifecycle.py` (import)
Old:
````python
from webhook.redact import mask_env_values, scrub_credentials, tildify_home
from webhook import commands
````
New:
````python
from webhook.redact import mask_env_values, scrub_credentials, tildify_home
from webhook import commands
from webhook import console_only
````

##### Edit L2: `scripts/lib/webhook/lifecycle.py` (refuse before anything else)
Old:
````python
def _run_cluster(job_id, action, provider="aws", dry_run=False, trust_vault_ca=False):
    running = _helpers["running_cluster_job"]()
````
New:
````python
def _run_cluster(job_id, action, provider="aws", dry_run=False, trust_vault_ca=False):
    _refusal = console_only.cluster_refusal(action, provider, trust_vault_ca)
    if _refusal is not None:
        commands.set_status(JOB_DIR / job_id, "refused")
        _notify_job(job_id, _refusal)
        return
    if action == "down":
        trust_vault_ca = False
    running = _helpers["running_cluster_job"]()
````

##### Edit L3: `scripts/lib/webhook/lifecycle.py` (pinned down argv; Hostinger branch deleted)
Old:
````python
        elif action == "up":
            cmd = ["make", "up", f"CLUSTER_PROVIDER={_cluster_provider}"]
        elif _cluster_provider == "k3s-hostinger":
            cmd = ["make", "down", f"CLUSTER_PROVIDER={_cluster_provider}"]
        else:
            cmd = ["make", "down", "KEEP_LOCAL=1"]
````
New:
````python
        elif action == "up":
            cmd = ["make", "up", f"CLUSTER_PROVIDER={_cluster_provider}"]
        else:
            cmd = console_only.down_argv(provider)
````

##### Edit L4: `scripts/lib/webhook/lifecycle.py` (scrub env for down)
Old:
````python
        _spawn_env = dict(os.environ)
        if dry_run:
            _spawn_env["DRY_RUN"] = "1"
        if trust_vault_ca:
            _spawn_env["K3DM_ALLOW_GUI_SECURITY_AGENT"] = "1"
        pid = _posix_spawn_job(cmd, _out_file, cwd=REPO_ROOT, env=_spawn_env)
        with _running_procs_lock:
            _running_procs[job_id] = pid
        commands.record_pid(job_dir, pid)
        commands.set_status(job_dir, "running", kind="child", pid=pid)
        _notify_job(job_id, f"
````
New:
````python
        _spawn_env = dict(os.environ)
        if action == "down":
            _spawn_env = console_only.scrub_env(_spawn_env)
        if dry_run:
            _spawn_env["DRY_RUN"] = "1"
        if trust_vault_ca:
            _spawn_env["K3DM_ALLOW_GUI_SECURITY_AGENT"] = "1"
        pid = _posix_spawn_job(cmd, _out_file, cwd=REPO_ROOT, env=_spawn_env)
        with _running_procs_lock:
            _running_procs[job_id] = pid
        commands.record_pid(job_dir, pid)
        commands.set_status(job_dir, "running", kind="child", pid=pid)
        _notify_job(job_id, f"
````

#### `bin/k3dm-webhook`

##### Edit B1: `bin/k3dm-webhook` (imports)
Old:
````python
from webhook import commands  # noqa: E402
from webhook import notify_routes  # noqa: E402
````
New:
````python
from webhook import commands  # noqa: E402
from webhook import console_only  # noqa: E402
from webhook.audit_vocab import provenance_from_event  # noqa: E402
from webhook import notify_routes  # noqa: E402
````

##### Edit B2: `bin/k3dm-webhook` (thread-local audit context and helper)
Old:
````python
def _handle_thread_command(job_id, command, role="admin", channel_id="", user_id=""):
````
New:
````python
_AUDIT_CTX = threading.local()


def _audit_slack_attempt(action_name, role, user_id, decision, reason, provider="", channel_id=""):
    ctx = getattr(_AUDIT_CTX, "value", None) or {}
    _audit_remote_action(
        "/slack/events", action_name,
        f"slack-thread:{user_id}" if user_id else f"slack-thread:{role}",
        role, decision == "allowed", reason=reason, decision=decision,
        slack_user_id=user_id, channel_id=channel_id or ctx.get("channel_id", ""),
        source_id=ctx.get("source_id", ""), provider=provider,
        provenance=ctx.get("provenance"),
    )


def _handle_thread_command(job_id, command, role="admin", channel_id="", user_id=""):
````

##### Edit B3: `bin/k3dm-webhook` (role refusal carries the sender)
Old:
````python
        _audit_remote_action(
            "/slack/events", f"thread-{cmd or 'unknown'}", actor, role, False,
            reason=f"requires {required}",
        )
````
New:
````python
        _audit_slack_attempt(
            f"thread-{cmd or 'unknown'}", role, user_id, "denied", f"requires {required}",
            channel_id=channel_id,
        )
````

##### Edit B4: `bin/k3dm-webhook` (cluster-down: classify first)
Old:
````python
        _down_provider, _down_dry = _parse_cluster_args(command)
        if _down_provider not in _PROVIDER_TOKENS:
            _notify_job(job_id, "Name the cluster: `cluster-down <aws|gcp|az|hostinger>`")
            return
        running = _running_cluster_job()
        if running:
````
New:
````python
        _down_kind, _down_value = console_only.classify_down(command.strip().split()[1:])
        if _down_kind != "ok":
            _audit_slack_attempt(
                "cluster-down", role, user_id, "denied", console_only.REASONS[_down_kind],
                provider=_down_value or "", channel_id=channel_id,
            )
            _notify_job(job_id, console_only.refusal_text(_down_kind, _down_value, "cluster-down"))
            return
        _down_provider = _down_value
        _down_dry = _parse_cluster_args(command)[1]
        running = _running_cluster_job()
        if running:
            _audit_slack_attempt("cluster-down", role, user_id, "denied", "job-running",
                                 provider=_down_provider, channel_id=channel_id)
````

##### Edit B5: `bin/k3dm-webhook` (cluster-down: allowed line)
Old:
````python
        commands.set_status(new_job_dir, "queued", action="cluster-down", provider=_down_provider, submitter_role=role)
````
New:
````python
        commands.set_status(new_job_dir, "queued", action="cluster-down", provider=_down_provider, submitter_role=role)
        _audit_slack_attempt("cluster-down", role, user_id, "allowed", "",
                             provider=_down_provider, channel_id=channel_id)
````

##### Edit B6: `bin/k3dm-webhook` (cluster-down notice tail)
Old:
````python
{_down_tag} — lab sandbox only — queued — job `{new_job_id}`")
````
New:
````python
{_down_tag} — ACG lab sandbox (Hostinger and the hub are not affected) — queued — job `{new_job_id}`")
````

##### Edit B7: `bin/k3dm-webhook` (cluster-up: refuse Hostinger)
Old:
````python
        _trust_flag = _has_trust_vault_ca_flag(command)
        if _up_provider is None and not _trust_flag:
            _notify_job(job_id, "Name the cluster: `cluster-up <aws|gcp|az|hostinger>`")
            return
        running = _running_cluster_job()
        if running:
````
New:
````python
        _trust_flag = _has_trust_vault_ca_flag(command)
        _up_kind, _up_value = console_only.classify_up(command.strip().split()[1:])
        if _up_kind == "console":
            _audit_slack_attempt("cluster-up", role, user_id, "denied", "console-only",
                                 provider=_up_value, channel_id=channel_id)
            _notify_job(job_id, console_only.refusal_text(_up_kind, _up_value, "cluster-up"))
            return
        if _up_provider is None and not _trust_flag:
            _audit_slack_attempt("cluster-up", role, user_id, "denied", "usage", channel_id=channel_id)
            _notify_job(job_id, console_only.refusal_text("usage", None, "cluster-up"))
            return
        running = _running_cluster_job()
        if running:
            _audit_slack_attempt("cluster-up", role, user_id, "denied", "job-running",
                                 provider=_up_provider or "", channel_id=channel_id)
````

##### Edit B8: `bin/k3dm-webhook` (cluster-up: allowed line)
Old:
````python
        commands.set_status(new_job_dir, "queued", action="cluster-up", provider=_up_provider, submitter_role=role)
````
New:
````python
        commands.set_status(new_job_dir, "queued", action="cluster-up", provider=_up_provider, submitter_role=role)
        _audit_slack_attempt("cluster-up", role, user_id, "allowed", "",
                             provider="" if _trust_flag else _up_provider, channel_id=channel_id)
````

##### Edit B9: `bin/k3dm-webhook` (cluster-up notice tail)
Old:
````python
{_up_tag} — lab sandbox only — queued — job `{new_job_id}`")
````
New:
````python
{_up_tag} — {_up_where} — queued — job `{new_job_id}`")
````

##### Edit B10: `bin/k3dm-webhook` (cluster-up where text)
Old:
````python
        _up_tag = " — DRY_RUN preview" if _up_dry else ""
````
New:
````python
        _up_tag = " — DRY_RUN preview" if _up_dry else ""
        _up_where = (
            "Vault CA trust on the hub Mac only (no cluster is brought up)" if _trust_flag
            else f"ACG lab sandbox ({_up_provider})"
        )
````

##### Edit B11: `bin/k3dm-webhook` (cluster-resume: allowed line)
Old:
````python
        commands.set_status(new_job_dir, "queued", action="cluster-resume", provider=_resume_provider, submitter_role=role)
````
New:
````python
        commands.set_status(new_job_dir, "queued", action="cluster-resume", provider=_resume_provider, submitter_role=role)
        _audit_slack_attempt("cluster-resume", role, user_id, "allowed", "",
                             provider=_resume_provider, channel_id=channel_id)
````

##### Edit B12: `bin/k3dm-webhook` (kill: allowed line)
Old:
````python
            kill_marker.chmod(0o600)
            try:
                _pid = proc if isinstance(proc, int) else proc.pid
                os.killpg(_pid, signal.SIGTERM)
            except Exception:
                pass
````
New:
````python
            kill_marker.chmod(0o600)
            _audit_slack_attempt("kill", role, user_id, "allowed", "", channel_id=channel_id)
            try:
                _pid = proc if isinstance(proc, int) else proc.pid
                os.killpg(_pid, signal.SIGTERM)
            except Exception:
                pass
````

##### Edit B13: `bin/k3dm-webhook` (kill (detached): allowed line)
Old:
````python
                code, payload = _request_detached_kill(job_dir)
                if code == 202:
                    _notify_job(job_id, "
````
New:
````python
                code, payload = _request_detached_kill(job_dir)
                if code == 202:
                    _audit_slack_attempt("kill", role, user_id, "allowed", "", channel_id=channel_id)
                    _notify_job(job_id, "
````

##### Edit B14: `bin/k3dm-webhook` (guarded wrapper sets the context)
Old:
````python
def _run_thread_command_guarded(job_id, command, role, channel_id, user_id=""):
    """Keep daemon worker exceptions correlated with the acknowledged Slack event."""
    try:
        _handle_thread_command(job_id, command, role, channel_id, user_id=user_id)
    except Exception as exc:
````
New:
````python
def _run_thread_command_guarded(job_id, command, role, channel_id, user_id="", audit_ctx=None):
    """Keep daemon worker exceptions correlated with the acknowledged Slack event."""
    _AUDIT_CTX.value = dict(audit_ctx or {})
    try:
        _handle_thread_command(job_id, command, role, channel_id, user_id=user_id)
    except Exception as exc:
````

##### Edit B15: `bin/k3dm-webhook` (guarded wrapper clears the context)
Old:
````python
        _record_notification_delivery(job_id, "handler", channel_id, thread_ts, False,
                                      f"handler_{type(exc).__name__}")
````
New:
````python
        _record_notification_delivery(job_id, "handler", channel_id, thread_ts, False,
                                      f"handler_{type(exc).__name__}")
    finally:
        _AUDIT_CTX.value = {}
````

##### Edit B16: `bin/k3dm-webhook` (unallowlisted sender is audited)
Old:
````python
                if _slack_message_is_command_candidate(ev):
                    _event_command = ev_text.lstrip("/").lower().split()[0]
                    if _event_command in (_THREAD_COMMANDS | _STANDALONE_CMDS):
````
New:
````python
                if _slack_message_is_command_candidate(ev):
                    _event_command = ev_text.lstrip("/").lower().split()[0]
                    if _event_command in (_THREAD_COMMANDS | _STANDALONE_CMDS) or (
                        ev_text.startswith("/") and _event_command in ("down", "up")
                    ):
                        _audit_remote_action(
                            "/slack/events", f"thread-{_event_command}", f"slack-thread:{ev_user}",
                            "reader", False, reason="unallowlisted", decision="denied",
                            slack_user_id=ev_user, channel_id=ev.get("channel", ""),
                            source_id=event_id, provenance=provenance_from_event(ev),
                        )
                    if _event_command in (_THREAD_COMMANDS | _STANDALONE_CMDS):
````

##### Edit B17: `bin/k3dm-webhook` (audit context built once per event)
Old:
````python
            if _slack_message_is_command_candidate(ev):
                ev_channel_id = ev.get("channel", "")
````
New:
````python
            if _slack_message_is_command_candidate(ev):
                ev_channel_id = ev.get("channel", "")
                _audit_ctx = {"source_id": event_id, "provenance": provenance_from_event(ev),
                              "channel_id": ev_channel_id}
````

##### Edit B18: `bin/k3dm-webhook` (call site 1)
Old:
````python
                            args=(job_id, text, slack_role, ev_channel_id),
                            kwargs={"user_id": ev_user},
````
New:
````python
                            args=(job_id, text, slack_role, ev_channel_id),
                            kwargs={"user_id": ev_user, "audit_ctx": _audit_ctx},
````

##### Edit B19: `bin/k3dm-webhook` (call site 2)
Old:
````python
                            args=(anchor_id, text, slack_role, ev_channel_id),
                            kwargs={"user_id": ev_user},
````
New:
````python
                            args=(anchor_id, text, slack_role, ev_channel_id),
                            kwargs={"user_id": ev_user, "audit_ctx": _audit_ctx},
````

##### Edit B20: `bin/k3dm-webhook` (call site 3)
Old:
````python
                        args=(anchor_id, text, slack_role, ev_channel_id),
                        kwargs={"user_id": ev_user},
````
New:
````python
                        args=(anchor_id, text, slack_role, ev_channel_id),
                        kwargs={"user_id": ev_user, "audit_ctx": _audit_ctx},
````

##### Edit B21: `bin/k3dm-webhook` (API: refuse before the allow-audit)
Old:
````python
            self._json(403, {"error": f"forbidden: {policy['name']} requires role {policy['min_role']}"})
            return
        _audit_remote_action(
````
New:
````python
            self._json(403, {"error": f"forbidden: {policy['name']} requires role {policy['min_role']}"})
            return
        if route["handler"] == "cluster":
            _cluster_refusal = console_only.api_cluster_refusal(body.get("action", ""), body.get("provider"))
            if _cluster_refusal is not None:
                _audit_remote_action(
                    self.path, policy["name"], request_actor, request_role, False,
                    body=body, reason=_cluster_refusal[0],
                )
                self._json(400, {"error": _cluster_refusal[1]})
                return
        _audit_remote_action(
````

##### Edit B22: `bin/k3dm-webhook` (API: provider list)
Old:
````python
            provider = body.get("provider")
            if not trust_vault_ca and provider not in ("aws", "gcp", "az", "hostinger"):
                self._json(400, {"error": "provider is required: one of aws, gcp, az, hostinger"})
````
New:
````python
            provider = body.get("provider")
            if not trust_vault_ca and provider not in ("aws", "gcp", "az"):
                self._json(400, {"error": "provider is required: one of aws, gcp, az"})
````

##### Edit B23: `bin/k3dm-webhook` (API: trust flag only for up)
Old:
````python
                **({"kwargs": {"trust_vault_ca": True}} if trust_vault_ca else {}),
````
New:
````python
                **({"kwargs": {"trust_vault_ca": True}} if trust_vault_ca and action == "up" else {}),
````

#### `workers/slack-relay/index.js`

##### Edit W1: `workers/slack-relay/index.js` (constants and refusal texts)
Old:
````javascript
const ALL_PROVIDERS     = new Set(['aws', 'gcp', 'az', 'hostinger'])
````
New:
````javascript
const ALL_PROVIDERS     = new Set(['aws', 'gcp', 'az', 'hostinger'])
const SLACK_TEARDOWN_PROVIDERS = new Set(['aws', 'gcp', 'az'])
const DOWN_CONSOLE_WORDS = { 'hostinger': 'hostinger', 'k3s-hostinger': 'hostinger', 'hub': 'hub', 'k3d': 'hub' }
const UP_CONSOLE_WORDS = { 'hostinger': 'hostinger', 'k3s-hostinger': 'hostinger' }
const LIFECYCLE_TEXTS = Object.freeze({
  '/cluster-down': {
    usage: "Name the cluster: `/cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.",
    hostinger: "`/cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`.",
    hub: "`/cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub).",
    unavailable: "`/cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack.",
  },
  '/cluster-up': {
    usage: "Name the cluster: `/cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack.",
    hostinger: "`/cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`.",
  },
})
const REFUSAL_REASONS = Object.freeze({ console: 'console-only', unavailable: 'not-from-slack', usage: 'usage' })
````

##### Edit W2: `workers/slack-relay/index.js` (classifiers and refusal reply)
Old:
````javascript
const CLUSTER_ARG_USAGE = '`hostinger` is the permanent app cluster; `aws`, `gcp` and `az` are ephemeral lab sandboxes.'
````
New:
````javascript
function lifecycleTokens(text) {
  return (text || '').trim().toLowerCase().split(/\s+/).filter(Boolean).map(t => PROVIDER_ALIASES[t] || t)
}

function classifyDown(text) {
  const tokens = lifecycleTokens(text)
  if (!tokens.length) return { kind: 'usage' }
  for (const t of tokens) if (DOWN_CONSOLE_WORDS[t]) return { kind: 'console', value: DOWN_CONSOLE_WORDS[t] }
  if (tokens.length === 1 && SLACK_TEARDOWN_PROVIDERS.has(tokens[0])) return { kind: 'ok', provider: tokens[0] }
  return { kind: 'unavailable' }
}

function classifyUp(text) {
  const tokens = lifecycleTokens(text)
  for (const t of tokens) if (UP_CONSOLE_WORDS[t]) return { kind: 'console', value: UP_CONSOLE_WORDS[t] }
  return { kind: 'ok' }
}

function refuseLifecycle(command, userId, kind, value, threadTs) {
  const texts = LIFECYCLE_TEXTS[command]
  const text = kind === 'console' ? texts[value] : texts[kind]
  const sender = /^[A-Z0-9_-]{1,32}$/.test(userId) ? userId : (userId ? 'other' : '')
  console.log(JSON.stringify({ event: 'slash-refused', command, user_id: sender, decision: 'denied', reason: REFUSAL_REASONS[kind] }))
  return jsonReply(kind === 'usage' ? `no cluster named\n${text}` : text, threadTs, true)
}

const CLUSTER_ARG_USAGE = '`aws`, `gcp` and `az` are ephemeral lab sandboxes. Hostinger and the hub are operated from the laptop console, never from Slack.'
````

##### Edit W3: `workers/slack-relay/index.js` (/cluster-up refuses Hostinger before anything else)
Old:
````javascript
  if (command === '/cluster-up') {
    const { provider, error } = resolveProviderStrict(text)
````
New:
````javascript
  if (command === '/cluster-up') {
    const upClass = classifyUp(text)
    if (upClass.kind === 'console') return refuseLifecycle(command, userId, upClass.kind, upClass.value, threadTs)
    const { provider, error } = resolveProviderStrict(text)
````

##### Edit W4: `workers/slack-relay/index.js` (/cluster-up usage lists three clusters)
Old:
````javascript
\nClusters: aws, gcp, az, hostinger\nExample: ${command} aws\n${CLUSTER_ARG_USAGE}`, threadTs, true)
    const payload = { action: 'up',
````
New:
````javascript
\nClusters: aws, gcp, az\nExample: ${command} aws\n${CLUSTER_ARG_USAGE}`, threadTs, true)
    const payload = { action: 'up',
````

##### Edit W5: `workers/slack-relay/index.js` (/cluster-down uses the three-provider classifier)
Old:
````javascript
  if (command === '/cluster-down') {
    const { provider, error } = resolveProviderStrict(text)
````
New:
````javascript
  if (command === '/cluster-down') {
    const downClass = classifyDown(text)
    if (downClass.kind !== 'ok') return refuseLifecycle(command, userId, downClass.kind, downClass.value, threadTs)
    const provider = downClass.provider
````

##### Edit W6: `workers/slack-relay/index.js` (delete the dead usage line of /cluster-down (it contains a warning emoji, so it is described, not quoted))
Delete the one line that begins `    if (error) return jsonReply(` and ends `, threadTs, true)` and sits between the lines `    const provider = downClass.provider` and `    const payload = { action: 'down',` (applied in Edit W5). That line carries a warning emoji, so it is described here and not quoted; nothing else changes.
Applied with this pattern (Python `re.subn`, must match exactly once):
````text
pattern: (    const provider = downClass\.provider\n)    if \(error\) return jsonReply\([^\n]*\n(    const payload = \{ action: 'down',)
replace: \1\2
````

#### `scripts/tests/bin/webhook_lifecycle.py`

##### Edit X1: `scripts/tests/bin/webhook_lifecycle.py` (import for the guard)
Old:
````python
import os
import tempfile
````
New:
````python
import os
import subprocess
import tempfile
````

##### Edit X2: `scripts/tests/bin/webhook_lifecycle.py` (existing test: the down argv now names its provider)
Old:
````python
            self.assertEqual(cmd, ["make", "down", "KEEP_LOCAL=1"])
````
New:
````python
            self.assertEqual(cmd, ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"])
````

##### Edit X3: `scripts/tests/bin/webhook_lifecycle.py` (existing test: the failure text shows the new argv)
Old:
````python
        self.assertIn("RuntimeError: make down KEEP_LOCAL=1 exited 1", terminal)
````
New:
````python
        self.assertIn("RuntimeError: make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-aws exited 1", terminal)
````

##### Edit X4: `scripts/tests/bin/webhook_lifecycle.py` (new test class)
Old:
````python


if __name__ == "__main__":
    unittest.main()
````
New:
````python


HOSTINGER_DOWN = "`cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`."
HOSTINGER_UP = "`cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."
CANARY = "CANARY-lemon-42"
SCRUBBED = (
    "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
    "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT",
)


class SlackClusterPolicyTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        snapshot = dict(vars(lifecycle))

        def restore():
            for key in set(vars(lifecycle)) - set(snapshot):
                delattr(lifecycle, key)
            vars(lifecycle).update(snapshot)

        self.addCleanup(restore)
        self.hits = []
        self.notifications = []
        lifecycle.JOB_DIR = Path(self.temp_dir.name)
        self.assertTrue(str(lifecycle.JOB_DIR).startswith(self.temp_dir.name))

        def make(label):
            def recorder(*args, **kwargs):
                self.hits.append(label)
                raise AssertionError("unstubbed spawner reached")
            recorder.guard_name = label
            return recorder

        self.guarded = []
        for obj, name in ((lifecycle.os, "posix_spawn"), (subprocess, "Popen"), (subprocess, "run"),
                          (lifecycle, "write_failure_note")):
            patcher = patch.object(obj, name, make(f"{obj.__name__}.{name}"))
            patcher.start()
            self.addCleanup(patcher.stop)
            self.guarded.append((obj, name))
        ledger = patch.object(lifecycle.commands, "COMMAND_LEDGER", Path(self.temp_dir.name) / "commands.jsonl")
        ledger.start()
        self.addCleanup(ledger.stop)
        self.lock = threading.Lock()
        lifecycle.configure_runtime(
            lambda message: None,
            lambda job_id, text: self.notifications.append((job_id, text)),
            make("lifecycle._push_metrics"),
            lambda lines: "",
            make("lifecycle._analyze_failure"),
            lambda text: text,
            make("lifecycle._spawn_job"),
            {
                "current_label": lambda env: "", "cluster_name": lambda env: "cluster",
                "patch_label": lambda name, version: None, "running_procs": {},
                "running_procs_lock": threading.Lock(), "record_acg_state": lambda provider: None,
                "run_post_provision_check": lambda job_id, provider: None,
                "running_cluster_job": lambda: None, "make_job_lock": self.lock,
                "publish_test_metrics": lambda *args: None,
            },
        )
        for name in ("_posix_spawn_job", "_spawn_job", "_push_metrics", "_analyze_failure"):
            self.guarded.append((lifecycle, name))
        self._assert_guard()

    def _assert_guard(self):
        for obj, name in self.guarded:
            self.assertTrue(hasattr(getattr(obj, name), "guard_name"), f"{name} is not a recorder")

    def _job(self, job_id):
        (lifecycle.JOB_DIR / job_id).mkdir()
        return lifecycle.JOB_DIR / job_id

    def _run_with_stub(self, job_id, action, provider, **kwargs):
        self._assert_guard()
        self._job(job_id)
        spawned = []
        metrics = []

        def spawn(cmd, output_path, cwd=None, env=None):
            spawned.append((list(cmd), dict(env or {})))
            Path(output_path).write_text("")
            return 424242

        recorders = (lifecycle._posix_spawn_job, lifecycle._push_metrics)
        lifecycle._posix_spawn_job = spawn
        lifecycle._push_metrics = lambda *args: metrics.append(args)
        try:
            with patch.object(lifecycle.os, "waitpid", lambda pid, options: (pid, 0)), \
                    patch.object(lifecycle.os, "WIFEXITED", lambda status: True), \
                    patch.object(lifecycle.os, "WEXITSTATUS", lambda status: 0), \
                    patch.object(lifecycle.os, "killpg", lambda pid, sig: None):
                lifecycle._run_cluster(job_id, action, provider, **kwargs)
        finally:
            lifecycle._posix_spawn_job, lifecycle._push_metrics = recorders
        return spawned, metrics

    def test_spawner_guard_is_installed(self):
        self._assert_guard()
        for obj, name in self.guarded:
            with self.assertRaisesRegex(AssertionError, "unstubbed spawner reached"):
                getattr(obj, name)()
        self.assertEqual(len(self.hits), len(self.guarded))

    def test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action(self):
        cases = [("down", "hostinger"), ("down", "k3s-hostinger"), ("down", "hub"), ("down", "k3d"),
                 ("down", ""), ("down", CANARY), (CANARY, "aws"), ("up", "hostinger"), ("up", "k3s-hostinger")]
        for index, (action, provider) in enumerate(cases):
            job_id = f"a1b2c3{index:02x}"
            job_dir = self._job(job_id)
            before = len(self.notifications)
            lifecycle._run_cluster(job_id, action, provider)
            self.assertEqual(self.hits, [], (action, provider))
            self.assertEqual((job_dir / "status").read_text(), "refused", (action, provider))
            self.assertFalse((job_dir / "output").exists(), (action, provider))
            self.assertEqual(len(self.notifications), before + 1)
            text = self.notifications[-1][1]
            self.assertNotIn(CANARY, text)
            if (action, provider) == ("down", "hostinger"):
                self.assertEqual(text, HOSTINGER_DOWN)
            if (action, provider) == ("up", "hostinger"):
                self.assertEqual(text, HOSTINGER_UP)
        self.assertIn("Unsupported cluster action", self.notifications[6][1])

    def test_run_cluster_down_pins_each_acg_provider(self):
        for index, provider in enumerate(("aws", "gcp", "az")):
            spawned, metrics = self._run_with_stub(f"a1b2c4{index:02x}", "down", provider)
            self.assertEqual(len(spawned), 1)
            self.assertEqual(spawned[0][0], ["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER=k3s-{provider}"])
            self.assertNotIn("hostinger", " ".join(spawned[0][0]))
            self.assertEqual(len(metrics), 1)
            self.assertEqual(self.hits, [])

    def test_run_cluster_down_scrubs_inherited_environment(self):
        inherited = {name: "k3s-hostinger" for name in SCRUBBED}
        with patch.dict(os.environ, inherited, clear=False):
            os.environ.pop("DRY_RUN", None)
            dry, _ = self._run_with_stub("a1b2c501", "down", "aws", dry_run=True)
            wet, _ = self._run_with_stub("a1b2c502", "down", "aws")
        for spawned in (dry, wet):
            for name in SCRUBBED:
                self.assertNotIn(name, sorted(spawned[0][1]))
            self.assertIn("PATH", sorted(spawned[0][1]))
        self.assertEqual(dry[0][1]["DRY_RUN"], "1")
        self.assertNotIn("DRY_RUN", sorted(wet[0][1]))

    def test_run_cluster_down_ignores_trust_vault_ca(self):
        with patch.dict(os.environ, {"K3DM_ALLOW_GUI_SECURITY_AGENT": "1", "CLUSTER_PROVIDER": "k3s-hostinger"}):
            spawned, metrics = self._run_with_stub("a1b2c601", "down", "aws", trust_vault_ca=True)
        self.assertEqual(spawned[0][0], ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"])
        self.assertNotIn("K3DM_ALLOW_GUI_SECURITY_AGENT", sorted(spawned[0][1]))
        self.assertNotIn("CLUSTER_PROVIDER", sorted(spawned[0][1]))
        self.assertEqual(len(metrics), 1)
        self._job("a1b2c602")
        lifecycle._run_cluster("a1b2c602", "down", "hostinger", trust_vault_ca=True)
        self.assertEqual(self.hits, [])

    def test_run_cluster_up_is_unchanged_for_acg_providers_and_trust_only(self):
        with patch.dict(os.environ, {"CLUSTER_PROVIDER": "k3s-inherited"}):
            spawned, _ = self._run_with_stub("a1b2c701", "up", "aws", dry_run=True)
            trust, _ = self._run_with_stub("a1b2c702", "up", "hostinger", trust_vault_ca=True)
        self.assertEqual(spawned[0][0], ["make", "up", "CLUSTER_PROVIDER=k3s-aws"])
        self.assertEqual(spawned[0][1]["CLUSTER_PROVIDER"], "k3s-inherited")
        self.assertEqual(spawned[0][1]["DRY_RUN"], "1")
        self.assertEqual(trust[0][0], ["./bin/cluster-up", "--trust-vault-ca"])
        self.assertEqual(trust[0][1]["K3DM_ALLOW_GUI_SECURITY_AGENT"], "1")


if __name__ == "__main__":
    unittest.main()
````

#### `workers/slack-relay/test/relay.test.mjs`

##### Edit R1: `workers/slack-relay/test/relay.test.mjs` (existing test: the /cluster-down typo now gets the fixed unavailable text)
Old:
````javascript
  for (const [command, typo] of [['/cluster-down', 'hostigner'], ['/cluster-up', 'awz']]) {
    const worker = loadWorker()
    const body = `command=${encodeURIComponent(command)}&text=${typo}&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    const response = await worker.dispatch(signed('/slack/commands', body))
    assert.match(await response.text(), /unknown cluster/)
    assert.equal(worker.fetches.length, 0)
  }
````
New:
````javascript
  for (const [command, typo, expected] of [['/cluster-down', 'hostigner', /exactly one of `aws`, `gcp`, `az`/], ['/cluster-up', 'awz', /unknown cluster/]]) {
    const worker = loadWorker()
    const body = `command=${encodeURIComponent(command)}&text=${typo}&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    const response = await worker.dispatch(signed('/slack/commands', body))
    assert.match(await response.text(), expected)
    assert.equal(worker.fetches.length, 0)
  }
````

##### Edit R2: `workers/slack-relay/test/relay.test.mjs` (existing test: /cluster-up hostinger is refused, aws stands in)
Old:
````javascript
    ['/cluster-up', 'hostinger', 'up', 'hostinger'],
    ['/cluster-down', 'azure', 'down', 'az'],
````
New:
````javascript
    ['/cluster-up', 'aws', 'up', 'aws'],
    ['/cluster-down', 'azure', 'down', 'az'],
````

##### Edit R3: `workers/slack-relay/test/relay.test.mjs` (new Worker tests, inserted before an existing test so the file keeps its ending)
Old:
````javascript
test('human Slack event callbacks are forwarded unchanged', async () => {
````
New:
````javascript
const DOWN_HOSTINGER = "`/cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`."
const DOWN_HUB = "`/cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub)."
const DOWN_UNAVAILABLE = "`/cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack."
const DOWN_USAGE = "Name the cluster: `/cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack."
const UP_HOSTINGER = "`/cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."

async function slash(worker, command, text, userId = 'UOP1') {
  const body = `command=${encodeURIComponent(command)}&text=${encodeURIComponent(text)}&user_id=${userId}&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
  const response = await worker.dispatch(signed('/slack/commands', body))
  return (await response.json()).text
}

test('cluster-down hostinger and k3s-hostinger are refused with the console command and never relayed', async () => {
  for (const text of ['hostinger', 'k3s-hostinger', 'HOSTINGER', 'aws hostinger', 'hostinger aws']) {
    const worker = loadWorker()
    assert.equal(await slash(worker, '/cluster-down', text), DOWN_HOSTINGER)
    assert.equal(worker.fetches.length, 0)
  }
})

test('cluster-down hub and k3d are refused with the hub console command and never relayed', async () => {
  for (const text of ['hub', 'k3d', 'hub gcp']) {
    const worker = loadWorker()
    assert.equal(await slash(worker, '/cluster-down', text), DOWN_HUB)
    assert.equal(worker.fetches.length, 0)
  }
})

test('cluster-down aws, gcp, az and azure still relay with their own provider', async () => {
  for (const [text, provider] of [['aws', 'aws'], ['gcp', 'gcp'], ['az', 'az'], ['azure', 'az']]) {
    const worker = loadWorker()
    const reply = await slash(worker, '/cluster-down', text)
    assert.match(reply, /Hostinger/)
    const calls = worker.fetches.filter(item => item.url === 'https://webhook.test/api/v1/cluster')
    assert.equal(calls.length, 1)
    assert.equal(JSON.parse(calls[0].init.body).provider, provider)
    assert.equal(JSON.parse(calls[0].init.body).action, 'down')
  }
})

test('cluster-down with other words or several words gets the fixed text and never relays', async () => {
  for (const [text, expected] of [['k3s-oci', DOWN_UNAVAILABLE], ['aws gcp', DOWN_UNAVAILABLE], ['CANARY-lemon-42', DOWN_UNAVAILABLE],
    ['aws dry', DOWN_UNAVAILABLE], ['aws hostinger', DOWN_HOSTINGER]]) {
    const worker = loadWorker()
    assert.equal(await slash(worker, '/cluster-down', text), expected)
    assert.equal(worker.fetches.length, 0)
  }
  const worker = loadWorker()
  const reply = await slash(worker, '/cluster-down', '')
  assert.match(reply, /no cluster named/)
  assert.ok(reply.includes(DOWN_USAGE))
  assert.equal(worker.fetches.length, 0)
})

test('cluster-up hostinger is refused with the console command; cluster-up aws, cluster-resume and cluster-refresh hostinger still relay', async () => {
  for (const text of ['hostinger', 'k3s-hostinger', 'aws hostinger']) {
    const worker = loadWorker()
    assert.equal(await slash(worker, '/cluster-up', text), UP_HOSTINGER)
    assert.equal(worker.fetches.length, 0)
  }
  for (const [command, text, endpoint] of [
    ['/cluster-up', 'aws', '/api/v1/cluster'], ['/cluster-resume', 'aws', '/api/v1/cluster-resume'],
    ['/cluster-refresh', 'hostinger', '/api/v1/cluster-refresh'],
  ]) {
    const worker = loadWorker()
    await slash(worker, command, text)
    assert.ok(worker.fetches.some(item => item.url === `https://webhook.test${endpoint}`), command)
  }
})

test('cluster-down and cluster-up refusals log user id, command and reason only', async () => {
  const logs = []
  for (const [command, text, reason] of [
    ['/cluster-down', 'hostinger', 'console-only'], ['/cluster-down', 'hub', 'console-only'],
    ['/cluster-down', 'k3s-oci', 'not-from-slack'], ['/cluster-down', '', 'usage'],
    ['/cluster-up', 'hostinger', 'console-only'],
  ]) {
    const worker = loadWorker({ console: { log: line => logs.push(line) } })
    await slash(worker, command, text, 'UREFUSED')
    assert.equal(logs.length, 1, `${command} ${text}`)
    assert.deepEqual(JSON.parse(logs.pop()), { event: 'slash-refused', command, user_id: 'UREFUSED', decision: 'denied', reason })
  }
  const canaryLogs = []
  const worker = loadWorker({ console: { log: line => canaryLogs.push(line) } })
  await slash(worker, '/cluster-down', 'CANARY-lemon-42 hostinger', 'UREFUSED')
  assert.equal(canaryLogs.length, 1)
  assert.ok(!canaryLogs[0].includes('CANARY'))
  const quiet = []
  const allowed = loadWorker({ console: { log: line => quiet.push(line) } })
  await slash(allowed, '/cluster-down', 'aws')
  assert.deepEqual(quiet, [])
})

test('events messages are forwarded by the worker, which does not decide authorship', async () => {
  const forwarded = loadWorker()
  const plain = JSON.stringify({ type: 'event_callback', event: { type: 'message', user: 'UOP1', text: 'cluster-down hostinger' } })
  await forwarded.dispatch(signedJson('/slack/events', plain))
  assert.equal(forwarded.fetches.length, 1)
  const withBot = loadWorker()
  await withBot.dispatch(signedJson('/slack/events', JSON.stringify({ type: 'event_callback', event: { type: 'message', bot_id: 'B-TESTBOT1', user: 'UOP1', text: 'cluster-down hostinger' } })))
  assert.equal(withBot.fetches.length, 0)
  const broadcast = loadWorker()
  await broadcast.dispatch(signedJson('/slack/events', JSON.stringify({ type: 'event_callback', event: { type: 'message', subtype: 'thread_broadcast', user: 'UOP1', text: 'cluster-down hostinger' } })))
  assert.equal(broadcast.fetches.length, 0)
})

test('human Slack event callbacks are forwarded unchanged', async () => {
````

#### `scripts/tests/plugins/slack_slash_commands.bats`

##### Edit S1: `scripts/tests/plugins/slack_slash_commands.bats` (existing bats test: the cluster-up and cluster-down rows name three clusters and the console commands)
Old:
````bash
  run grep -F -- '`/cluster-up <aws\|gcp\|az\|hostinger>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-up hostinger`' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-down <aws\|gcp\|az\|hostinger>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-down hostinger`' "${DOC}"
  [ "${status}" -eq 0 ]
````
New:
````bash
  run grep -F -- '`/cluster-up <aws\|gcp\|az>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-up aws`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make up CLUSTER_PROVIDER=k3s-hostinger' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-down <aws\|gcp\|az>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-down aws`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make down CLUSTER_PROVIDER=k3s-hostinger' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make down CLUSTER_PROVIDER=k3d' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-up hostinger`' "${DOC}"
  [ "${status}" -ne 0 ]
  run grep -F -- '`/cluster-down hostinger`' "${DOC}"
  [ "${status}" -ne 0 ]
````

##### Edit S2: `scripts/tests/plugins/slack_slash_commands.bats` (NEEDS OPERATOR APPROVAL: removes two paths from a git-diff-is-empty assertion)
Old:
````bash
  run git -C "${_repo}" diff --name-only -- bin/k3dm-webhook scripts/lib/webhook/policy.py scripts/lib/webhook/cloud_actions.py scripts/lib/webhook/status.py
````
New:
````bash
  run git -C "${_repo}" diff --name-only -- scripts/lib/webhook/cloud_actions.py scripts/lib/webhook/status.py
````

#### `docs/howto/slack-slash-commands.md`

##### Edit D1: `docs/howto/slack-slash-commands.md` (manifest hint for /cluster-up)
Old:
````markdown
        "description": "Start the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az|hostinger>  e.g. hostinger",
````
New:
````markdown
        "description": "Start the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az>  e.g. aws",
````

##### Edit D2: `docs/howto/slack-slash-commands.md` (manifest hint for /cluster-down)
Old:
````markdown
        "description": "Stop the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az|hostinger>  e.g. hostinger",
````
New:
````markdown
        "description": "Stop the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az>  e.g. aws",
````

##### Edit D3: `docs/howto/slack-slash-commands.md` (command table rows)
Old:
````markdown
| `/cluster-up <aws\|gcp\|az\|hostinger>` | Provision cluster | `/cluster-up hostinger` | Cluster is **required** — there is no default. Hostinger is the permanent app cluster; others are lab sandboxes |
| `/cluster-down <aws\|gcp\|az\|hostinger>` | Tear down cluster | `/cluster-down hostinger` | Cluster is **required** — there is no default. An unrecognized name is rejected, never resolved to a fallback |
````
New:
````markdown
| `/cluster-up <aws\|gcp\|az>` | Provision a lab sandbox | `/cluster-up aws` | Cluster is **required** — there is no default. Hostinger is never brought up from Slack: run `make up CLUSTER_PROVIDER=k3s-hostinger` from the operator's laptop console |
| `/cluster-down <aws\|gcp\|az>` | Tear down a lab sandbox | `/cluster-down aws` | Cluster is **required** — there is no default, and exactly one name is accepted. Hostinger and the hub are never torn down from Slack: run `make down CLUSTER_PROVIDER=k3s-hostinger` (Hostinger) or `make down CLUSTER_PROVIDER=k3d` (hub only) from the operator's laptop console |
````

##### Edit D4: `docs/howto/slack-slash-commands.md` (console-only and audit section)
Old:
````markdown
### Confirming a mutating command
````
New:
````markdown
### Console-only clusters and the audit trail

Hostinger and the hub are operated from the operator's laptop console only. Slack refuses `cluster-down hostinger`, `cluster-down hub` and `cluster-up hostinger` on every path (Slack Events messages, the slash commands, the HTTP API) and replies with the console command. `cluster-refresh hostinger` and the ACG providers (`aws`, `gcp`, `az`) stay available from Slack. The allowed teardown providers are one constant, `SLACK_TEARDOWN_PROVIDERS` in `scripts/lib/webhook/console_only.py`; edit it deliberately if a real cloud account is ever attached to one of them.

Every Slack-originated `cluster-down` attempt, and every allowed `cluster-up`, `cluster-resume` and `kill`, writes one line to `~/.local/share/k3d-manager/audit/remote-operator.jsonl` (directory `0700`, file `0600`) with the sender's Slack user id, the channel, the Slack event id, the decision (`allowed` or `denied`), the reason, the provider (a fixed vocabulary, never raw text) and presence-only provenance flags for the message. The message text is never written. The Worker logs one JSON line (`slash-refused`: user id, command, reason) per refused `/cluster-down` or `/cluster-up`; its retention is the Cloudflare plan's.

### Confirming a mutating command
````

#### `docs/howto/makefile.md`

##### Edit D5: `docs/howto/makefile.md` (makefile how-to)
Old:
````markdown
Slack admin commands also support `cluster-up [provider] [dry-run]` and
`cluster-down [provider] [dry-run]`. Dry-run tokens
````
New:
````markdown
Slack admin commands also support `cluster-up <aws|gcp|az> [dry-run]` and
`cluster-down <aws|gcp|az> [dry-run]`; Hostinger and the hub are console-only
(`make up CLUSTER_PROVIDER=k3s-hostinger`, `make down CLUSTER_PROVIDER=k3s-hostinger`,
`make down CLUSTER_PROVIDER=k3d` for the hub only). Dry-run tokens
````

#### `docs/architecture/cloudflare-slack-relay.md`

##### Edit D6: `docs/architecture/cloudflare-slack-relay.md` (relay architecture)
Old:
````markdown
- **Slash commands** — user types `/cluster-up` etc. in any channel; Slack sends a form POST to the Cloudflare Worker which verifies and forwards.
````
New:
````markdown
- **Slash commands** — user types `/cluster-up` etc. in any channel; Slack sends a form POST to the Cloudflare Worker which verifies and forwards. The Worker itself refuses `/cluster-down hostinger`, `/cluster-down hub` and `/cluster-up hostinger` (ephemeral reply with the console command, nothing relayed) and writes one `slash-refused` log line (user id, command, reason; never the text) per refusal. Worker logs are kept by Cloudflare under the account plan's retention, outside this repository.
````

#### `docs/architecture/webhook-server.md`

##### Edit D7: `docs/architecture/webhook-server.md` (webhook architecture: audit fields)
Old:
````markdown
Auth, Slack I/O, policy, and the `/k3dm` allowlist sit at the package boundary; routing,
job coordination, and some command handling remain monolith-internal.
````
New:
````markdown
Auth, Slack I/O, policy, and the `/k3dm` allowlist sit at the package boundary; routing,
job coordination, and some command handling remain monolith-internal.

The audit line (`~/.local/share/k3d-manager/audit/remote-operator.jsonl`, owner-only) carries `ts`, `path`,
`action`, `actor`, `role`, `allowed`, `decision`, `reason`, `provider`, `request_action`, `source_command`,
`slack_user_id`, `channel_id`, `source_id` and `provenance`. `provider`, `request_action`, `source_command`
and the ids pass through the fixed vocabularies in `webhook/audit_vocab.py`; no request text is written.
Slack-originated lifecycle refusals (`console_only.py`) are written before any job directory exists.
````

#### `docs/howto/webhook-operations.md`

##### Edit D8: `docs/howto/webhook-operations.md` (operations how-to)
Old:
````markdown
Mutating cluster requests must name a provider: `/api/v1/cluster` accepts
`aws`, `gcp`, `az`, or `hostinger`; `/api/v1/cluster-resume` accepts `aws`,
`gcp`, or `az`; and `/api/v1/cluster-refresh` accepts all four. Read-only
status requests keep their defaults.
````
New:
````markdown
Mutating cluster requests must name a provider: `/api/v1/cluster` accepts
`aws`, `gcp`, or `az` (`action=up` or `down` for `hostinger` or `hub` is refused with
HTTP 400 and the console command; `trust-vault-ca` needs no provider);
`/api/v1/cluster-resume` accepts `aws`, `gcp`, or `az`; and
`/api/v1/cluster-refresh` accepts all four. Read-only status requests keep
their defaults.
````



### Tests (child 1; named; the first test of each file is its guard canary)

**`scripts/tests/bin/test_webhook_console_only.py`** (new file; runner: pytest)

| Id | Test | What it proves |
|----|------|----------------|
| T1 | `test_spawner_guard_is_installed` | guard canary: every spawner name is a recorder and calling one raises |
| T2 | `test_classify_down_table` | table of token lists to (usage, console, ok, unavailable), including mixed, upper-case and made-up tokens |
| T3 | `test_classify_up_table` | cluster-up: a Hostinger word anywhere is console; everything else is ok |
| T4 | `test_refusal_texts_are_exact_and_never_echo_input` | the exact texts for both command names; a made-up token never appears in a text; an unknown command name raises |
| T5 | `test_dry_run_tokens_match_the_webhook` | console_only.DRY_RUN_TOKENS equals the webhook's _DRY_RUN_TOKENS |
| T6 | `test_teardown_provider_set_is_pinned_and_everything_else_is_refused` | the set is exactly aws, gcp, az; every other name is refused with the console wording; narrowing the set narrows classify, refusal and argv |
| T7 | `test_up_provider_refusal_and_cluster_refusal` | up and down refusal helpers, the trust-only exemption, unknown action text, API helper cases |
| T8 | `test_down_argv_is_pinned_per_provider` | the three argv lists; Hostinger, hub and empty raise ValueError |
| T9 | `test_scrub_env_removes_every_listed_key_and_keeps_others` | all 12 keys removed, DRY_RUN, PATH, HOME kept, input not mutated |
| T10 | `test_console_only_and_audit_vocab_modules_are_pure` | AST: the two modules import only re, __future__, typing |
| T11 | `test_audit_vocab_maps_provider_action_and_source_command` | provider, action, source-command (including direct-api and unknown), Slack id and source id vocabularies |
| T12 | `test_provenance_is_presence_booleans` | booleans for bot_id, app_id, client_msg_id, bot_profile and a fixed subtype; values never appear |
| T13 | `test_worker_refusal_table_matches_the_python_module` | parses the JS Set from index.js and compares it to the Python constant; the Python texts and console words appear in index.js |

**`scripts/tests/bin/test_webhook_slack_lifecycle_policy.py`** (new file; runner: pytest)

| Id | Test | What it proves |
|----|------|----------------|
| T14 | `test_spawner_guard_is_installed` | guard canary for the handler file; also checks the audit directory is under tmp_path |
| T15 | `test_events_top_level_slash_cluster_down_hostinger_is_refused` | do_POST top-level /cluster-down hostinger: one console text, nothing queued, no action file |
| T16 | `test_events_thread_replies_for_cluster_down_hostinger_are_refused` | thread reply under a job and orphan thread reply |
| T17 | `test_handler_cluster_down_hostinger_is_refused` | handler called directly |
| T18 | `test_events_slash_down_alias_under_a_job_is_refused` | /down hostinger as a thread reply |
| T19 | `test_events_bare_down_alias_is_ignored` | bare down hostinger: no notice, no thread, no audit line (pinned existing behaviour) |
| T20 | `test_events_cluster_down_mixed_tokens_with_a_console_word_are_refused` | five mixed and upper-case forms |
| T21 | `test_events_cluster_down_with_other_words_gets_the_unavailable_text` | seven forms incl. aws gcp, k3s-oci, made-up words |
| T22 | `test_events_cluster_down_hub_k3d_and_usage` | hub, k3d, k3s-hostinger, empty and dry-run only |
| T23 | `test_events_cluster_down_acg_providers_still_queue_their_own_provider` | positive control: aws, gcp, az (and dry) queue exactly that provider; notice has the new phrase and not the old |
| T24 | `test_events_cluster_up_hostinger_is_refused` | six cluster-up forms naming Hostinger, including with the trust flag; console text with make up |
| T25 | `test_events_cluster_up_without_a_cluster_gets_the_usage_text` | usage text lists aws, gcp, az only |
| T26 | `test_events_cluster_up_acg_and_trust_only_still_queue` | positive control: cluster-up aws; trust-only keeps working with an honest notice |
| T27 | `test_events_role_refusal_precedes_the_console_refusal` | a reader gets the existing role refusal, not the console text |
| T28 | `test_api_cluster_down_outside_the_set_returns_400_without_a_job` | nine providers, each with and without trust_vault_ca: 400, no job directory, no thread, text never echoed |
| T29 | `test_api_cluster_down_hostinger_by_trust_action_is_refused` | the trust flag cannot bypass the check |
| T30 | `test_api_cluster_down_cloud_runner_outside_aws_is_403` | control: the capability check still comes first |
| T31 | `test_api_cluster_down_acg_providers_still_queue` | aws, gcp, az, with and without the trust flag, queue their own provider and never pass the trust flag |
| T32 | `test_api_cluster_up_hostinger_is_refused` | four bodies incl. trust-vault-ca and k3s-hostinger: 400 with the up console text |
| T33 | `test_api_cluster_up_acg_and_trust_only_are_accepted` | controls: up aws, trust-vault-ca, up with trust only |
| T34 | `test_k3dm_passthrough_has_no_teardown_target` | no MAKE_TARGETS entry tears down or accepts a provider or hub-deletion argument |
| T35 | `test_k3dm_rejects_teardown_arguments_and_targets` | parse_make_request refuses down and KEEP_LOCAL; control accepts a valid request |
| T36 | `test_thread_k3dm_down_never_starts_a_job` | k3dm down in a thread: unknown target, nothing started |
| T37 | `test_cleanup_stale_sandbox_spawns_only_its_local_script` | with a counting stub (guard identity asserted first) argv is the local script with --confirm or --dry-run |
| T38 | `test_cloud_actions_down_is_aws_only` | the two cloud lifecycle actions fix provider aws; CLOUD_RUNNER_LIFECYCLE pinned |
| T39 | `test_audit_line_for_queued_cluster_down` | three queued forms: exactly one allowed line with sender, channel, event id, provider and provenance booleans |
| T40 | `test_audit_line_for_console_only_refusals` | five forms: exactly one denied line, reason console-only, provider hostinger or hub |
| T41 | `test_audit_line_for_slash_down_alias_hostinger` | alias path writes the same denied line |
| T42 | `test_audit_lines_for_other_refusals` | not-from-slack, usage, console-only (cluster-up), job-running: one line each |
| T43 | `test_audit_line_for_role_refusal` | reader: one denied line that names the sender and channel |
| T44 | `test_audit_line_for_unallowlisted_sender` | denied line reason unallowlisted for a command and for /down; none for plain text |
| T45 | `test_audit_lines_for_allowed_cluster_up_resume_and_kill` | operator decision 6: one allowed line each |
| T46 | `test_audit_lines_for_the_api_route` | eight API cases: statuses, exactly one line each, sender and channel taken from the relayed body, source command |
| T47 | `test_audit_lines_never_contain_text_or_raw_values` | canary text, provider, action, ids, header and provenance values never reach the file; vocab membership |
| T48 | `test_audit_source_command_vocabulary_keeps_direct_api_and_unknown` | direct-api, unknown and an unlisted header give direct-api, unknown, other |
| T49 | `test_audit_exactly_one_line_per_attempt` | eight attempts, one line each |
| T50 | `test_audit_dir_and_file_are_owner_only` | 0700 and 0600 on creation; wide pre-existing modes narrowed; a failing narrowing still writes and logs once |
| T51 | `test_audit_write_failure_does_not_block_a_refusal` | an OSError on open: the refusal is still posted, nothing runs |
| T52 | `test_audit_line_keeps_the_old_keys` | old keys and values unchanged |
| T53 | `test_audit_context_is_cleared_after_each_command` | thread-local empty after a guarded run; the next command has an empty source id |
| T54 | `test_events_forged_message_shapes_still_run_acg_down_directly` | characterization: an app-id message from an allowlisted sender still queues an ACG dry run (child 2's gate is what changes this) |

**`scripts/tests/bin/webhook_lifecycle.py`** (existing file, new tests; runner: unittest)

| Id | Test | What it proves |
|----|------|----------------|
| T55 | `test_spawner_guard_is_installed` | guard canary: lifecycle spawner and failure names are recorders |
| T56 | `test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action` | nine cases: nothing runs, status refused, no output file, one notice; exact Hostinger texts |
| T57 | `test_run_cluster_down_pins_each_acg_provider` | exact argv per provider; metrics push once |
| T58 | `test_run_cluster_down_scrubs_inherited_environment` | all 12 keys inherited, none spawned; DRY_RUN only for a dry run; PATH kept |
| T59 | `test_run_cluster_down_ignores_trust_vault_ca` | trust flag on down: pinned argv, no GUI variable; Hostinger plus trust spawns nothing |
| T60 | `test_run_cluster_up_is_unchanged_for_acg_providers_and_trust_only` | up keeps its argv and whole environment; trust-only with the default Hostinger label still runs the trust command |

**`workers/slack-relay/test/relay.test.mjs`** (existing file, new tests; runner: node)

| Id | Test | What it proves |
|----|------|----------------|
| T61 | `cluster-down hostinger and k3s-hostinger are refused with the console command and never relayed` | five spellings; reply text exact; zero fetches |
| T62 | `cluster-down hub and k3d are refused with the hub console command and never relayed` | hub, k3d, hub gcp |
| T63 | `cluster-down aws, gcp, az and azure still relay with their own provider` | positive control |
| T64 | `cluster-down with other words or several words gets the fixed text and never relays` | five forms plus the empty usage reply |
| T65 | `cluster-up hostinger is refused with the console command; cluster-up aws, cluster-resume and cluster-refresh hostinger still relay` | refusal plus three controls |
| T66 | `cluster-down and cluster-up refusals log user id, command and reason only` | stubbed console.log: one JSON line per refusal, fields exact, text absent, allowed relay logs nothing |
| T67 | `events messages are forwarded by the worker, which does not decide authorship` | characterization of the Worker Events filter: plain message forwarded; bot_id and thread_broadcast dropped at the edge |


### Mutants (child 1; each is one exact replacement applied to the fixed tree; only the named tests were run)

Red list = the tests named below, run one at a time on the fixed tree with the mutation applied and then restored; every one of them went red. The list is what was run, not a claim that no other test goes red.

#### M1-a: the cluster-down branch only refuses a missing cluster, not a console or unavailable one

File: `bin/k3dm-webhook`

Before:

````python
        if _down_kind != "ok":
            _audit_slack_attempt(
                "cluster-down",
````

After:

````python
        if _down_kind == "usage":
            _audit_slack_attempt(
                "cluster-down",
````

Red (proven): `test_handler_cluster_down_hostinger_is_refused` (T17), `test_events_cluster_down_mixed_tokens_with_a_console_word_are_refused` (T20), `test_events_cluster_down_with_other_words_gets_the_unavailable_text` (T21), `test_audit_line_for_console_only_refusals` (T40)

#### M1-b: classify_down becomes a denylist: anything not a console word is ok

File: `scripts/lib/webhook/console_only.py`

Before:

````python
    if len(left) == 1 and left[0] in SLACK_TEARDOWN_PROVIDERS:
        return ("ok", left[0])
````

After:

````python
    return ("ok", left[0])
````

Red (proven): `test_classify_down_table` (T2), `test_teardown_provider_set_is_pinned_and_everything_else_is_refused` (T6), `test_events_cluster_down_with_other_words_gets_the_unavailable_text` (T21)

#### M1-c: the allowed teardown set gains hostinger

File: `scripts/lib/webhook/console_only.py`

Before:

````python
SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az"})
````

After:

````python
SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az", "hostinger"})
````

Red (proven): `test_teardown_provider_set_is_pinned_and_everything_else_is_refused` (T6), `test_down_argv_is_pinned_per_provider` (T8), `test_worker_refusal_table_matches_the_python_module` (T13)

#### M1-d: _run_cluster stops pinning the provider on a Slack-started down

File: `scripts/lib/webhook/lifecycle.py`

Before:

````python
            cmd = console_only.down_argv(provider)
````

After:

````python
            cmd = ["make", "down", "KEEP_LOCAL=1"]
````

Red (proven): `test_run_cluster_down_pins_each_acg_provider` (T57), `test_run_cluster_down_ignores_trust_vault_ca` (T59), `test_short_cluster_down_posts_redacted_bounded_terminal_summary` (existing test), `test_cluster_terminal_summary_handles_empty_output_and_nonzero_exit` (existing test)

#### M1-e: the inherited environment is no longer scrubbed for down

File: `scripts/lib/webhook/lifecycle.py`

Before:

````python
        if action == "down":
            _spawn_env = console_only.scrub_env(_spawn_env)
````

After:

(the lines are deleted)

Red (proven): `test_run_cluster_down_scrubs_inherited_environment` (T58), `test_run_cluster_down_ignores_trust_vault_ca` (T59)

#### M1-f: trust_vault_ca is no longer ignored for down

File: `scripts/lib/webhook/lifecycle.py`

Before:

````python
    if action == "down":
        trust_vault_ca = False
````

After:

(the lines are deleted)

Red (proven): `test_run_cluster_down_ignores_trust_vault_ca` (T59)

#### M1-g: a refused _run_cluster also runs the metrics push

File: `scripts/lib/webhook/lifecycle.py`

Before:

````python
        _notify_job(job_id, _refusal)
        return
````

After:

````python
        _notify_job(job_id, _refusal)
        _push_metrics(action, provider, "refused", 0, job_id)
        return
````

Red (proven): `test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action` (T56)

#### M1-h: MAKEFLAGS leaves the scrub list

File: `scripts/lib/webhook/console_only.py`

Before:

````python
    "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT",
````

After:

````python
    "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT",
````

Red (proven): `test_scrub_env_removes_every_listed_key_and_keeps_others` (T9), `test_run_cluster_down_scrubs_inherited_environment` (T58)

#### M1-i: the API refusal also writes an allowed line first

File: `bin/k3dm-webhook`

Before:

````python
            if _cluster_refusal is not None:
                _audit_remote_action(
````

After:

````python
            if _cluster_refusal is not None:
                _audit_remote_action(self.path, policy["name"], request_actor, request_role, True, body=body)
                _audit_remote_action(
````

Red (proven): `test_audit_lines_for_the_api_route` (T46)

#### M1-j: the API check is skipped when trust_vault_ca is set

File: `bin/k3dm-webhook`

Before:

````python
        if route["handler"] == "cluster":
            _cluster_refusal
````

After:

````python
        if route["handler"] == "cluster" and not body.get("trust_vault_ca"):
            _cluster_refusal
````

Red (proven): `test_api_cluster_down_outside_the_set_returns_400_without_a_job` (T28), `test_api_cluster_down_hostinger_by_trust_action_is_refused` (T29), `test_audit_lines_for_the_api_route` (T46)

#### M1-k: the audit writes the raw provider value

File: `scripts/lib/webhook/policy.py`

Before:

````python
"provider": provider_label(provider or body.get("provider", "")),
````

After:

````python
"provider": provider or body.get("provider", ""),
````

Red (proven): `test_audit_lines_never_contain_text_or_raw_values` (T47)

#### M1-l: provenance carries the field values, not presence booleans

File: `scripts/lib/webhook/audit_vocab.py`

Before:

````python
result = {f"has_{name}": bool(ev.get(name)) for name in PROVENANCE_FIELDS}
````

After:

````python
result = {f"has_{name}": ev.get(name) for name in PROVENANCE_FIELDS}
````

Red (proven): `test_provenance_is_presence_booleans` (T12), `test_audit_line_for_queued_cluster_down` (T39), `test_audit_lines_never_contain_text_or_raw_values` (T47)

#### M1-m: the audit file is not narrowed to 0600

File: `scripts/lib/webhook/policy.py`

Before:

````python
        os.fchmod(fd, 0o600)
    except OSError:
````

After:

````python
        pass
    except OSError:
````

Red (proven): `test_audit_dir_and_file_are_owner_only` (T50)

#### M1-m2: the audit directory is not narrowed to 0700

File: `scripts/lib/webhook/policy.py`

Before:

````python
            os.chmod(AUDIT_DIR, 0o700)
````

After:

````python
            pass
````

Red (proven): `test_audit_dir_and_file_are_owner_only` (T50)

#### M1-n: the guarded wrapper no longer clears the audit context

File: `bin/k3dm-webhook`

Before:

````python
    finally:
        _AUDIT_CTX.value = {}
````

After:

(the lines are deleted)

Red (proven): `test_audit_context_is_cleared_after_each_command` (T53)

#### M1-o: the Worker /cluster-down accepts every provider including hostinger

File: `workers/slack-relay/index.js`

Before:

````javascript
  for (const t of tokens) if (DOWN_CONSOLE_WORDS[t]) return { kind: 'console', value: DOWN_CONSOLE_WORDS[t] }
  if (tokens.length === 1 && SLACK_TEARDOWN_PROVIDERS.has(tokens[0]))
````

After:

````javascript
  if (tokens.length === 1 && ALL_PROVIDERS.has(tokens[0]))
````

Red (proven): `cluster-down hostinger and k3s-hostinger are refused with the console command and never relayed` (T61), `cluster-down hub and k3d are refused with the hub console command and never relayed` (T62), `cluster-down with other words or several words gets the fixed text and never relays` (T64)

#### M1-p: the Worker log line carries the user id and text in the reason

File: `workers/slack-relay/index.js`

Before:

````javascript
decision: 'denied', reason: REFUSAL_REASONS[kind] }
````

After:

````javascript
decision: 'denied', reason: userId + text }
````

Red (proven): `cluster-down and cluster-up refusals log user id, command and reason only` (T66)

#### M1-q: the unallowlisted-sender audit line is not written

File: `bin/k3dm-webhook`

Before:

````python
                        _audit_remote_action(
                            "/slack/events", f"thread-{_event_command}", f"slack-thread:{ev_user}",
````

After:

````python
                        (lambda *a, **k: None)(
                            "/slack/events", f"thread-{_event_command}", f"slack-thread:{ev_user}",
````

Red (proven): `test_audit_line_for_unallowlisted_sender` (T44)

#### M1-r: the role-refusal audit line loses the sender

File: `bin/k3dm-webhook`

Before:

````python
            f"thread-{cmd or 'unknown'}", role, user_id, "denied", f"requires {required}",
````

After:

````python
            f"thread-{cmd or 'unknown'}", role, "", "denied", f"requires {required}",
````

Red (proven): `test_audit_line_for_role_refusal` (T43)

#### M1-s: a queued cluster-down writes two allowed lines

File: `bin/k3dm-webhook`

Before:

````python
        _audit_slack_attempt("cluster-down", role, user_id, "allowed", "",
                             provider=_down_provider, channel_id=channel_id)
````

After:

````python
        _audit_slack_attempt("cluster-down", role, user_id, "allowed", "",
                             provider=_down_provider, channel_id=channel_id)
        _audit_slack_attempt("cluster-down", role, user_id, "allowed", "",
                             provider=_down_provider, channel_id=channel_id)
````

Red (proven): `test_audit_line_for_queued_cluster_down` (T39), `test_audit_exactly_one_line_per_attempt` (T49)

#### M1-t: _run_cluster no longer refuses an unknown action

File: `scripts/lib/webhook/console_only.py`

Before:

````python
    return "Unsupported cluster action; nothing ran."
````

After:

````python
    return None
````

Red (proven): `test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action` (T56), `test_up_provider_refusal_and_cluster_refusal` (T7)

#### M1-u: the Events cluster-up branch no longer refuses hostinger

File: `bin/k3dm-webhook`

Before:

````python
        if _up_kind == "console":
````

After:

````python
        if False:
````

Red (proven): `test_events_cluster_up_hostinger_is_refused` (T24), `test_audit_lines_for_other_refusals` (T42)

#### M1-v: the API route no longer refuses cluster-up hostinger

File: `scripts/lib/webhook/console_only.py`

Before:

````python
        kind, value = classify_up(tokens)
        if kind == "console":
            return (REASONS[kind], refusal_text(kind, value, "cluster-up"))
````

After:

````python
        return None
````

Red (proven): `test_api_cluster_up_hostinger_is_refused` (T32), `test_up_provider_refusal_and_cluster_refusal` (T7)

#### M1-w: the Worker /cluster-up no longer refuses hostinger

File: `workers/slack-relay/index.js`

Before:

````javascript
    if (upClass.kind === 'console') return
````

After:

````javascript
    if (false) return
````

Red (proven): `cluster-up hostinger is refused with the console command; cluster-up aws, cluster-resume and cluster-refresh hostinger still relay` (T65)

#### M1-x: an allowed cluster-up writes no audit line

File: `bin/k3dm-webhook`

Before:

````python
        _audit_slack_attempt("cluster-up", role, user_id, "allowed", "",
                             provider="" if _trust_flag else _up_provider, channel_id=channel_id)
````

After:

(the lines are deleted)

Red (proven): `test_audit_lines_for_allowed_cluster_up_resume_and_kill` (T45)

#### M1-y: _run_cluster also refuses the trust-only run that carries the default hostinger label

File: `scripts/lib/webhook/console_only.py`

Before:

````python
        if trust_vault_ca:
            return None
        return up_provider_refusal(provider)
````

After:

````python
        return up_provider_refusal(provider)
````

Red (proven): `test_run_cluster_up_is_unchanged_for_acg_providers_and_trust_only` (T60), `test_up_provider_refusal_and_cluster_refusal` (T7)

#### M1-z: the audit writes the raw source-command header

File: `scripts/lib/webhook/policy.py`

Before:

````python
"source_command": source_command_label(body.get("_source_command", "")),
````

After:

````python
"source_command": body.get("_source_command", ""),
````

Red (proven): `test_audit_lines_never_contain_text_or_raw_values` (T47), `test_audit_source_command_vocabulary_keeps_direct_api_and_unknown` (T48)

#### M1-za: direct-api and unknown leave the source-command vocabulary (they would read as other)

File: `scripts/lib/webhook/audit_vocab.py`

Before:

````python
    "/codex", "/argocd-upgrade", "/hermes-auth", "/k3dm", "direct-api", "unknown",
````

After:

````python
    "/codex", "/argocd-upgrade", "/hermes-auth", "/k3dm",
````

Red (proven): `test_audit_source_command_vocabulary_keeps_direct_api_and_unknown` (T48), `test_audit_vocab_maps_provider_action_and_source_command` (T11)

#### M1-zb: the API audit line drops the channel id carried in the relayed body

File: `scripts/lib/webhook/policy.py`

Before:

````python
"channel_id": slack_id_label(channel_id or body.get("channel_id", "")),
````

After:

````python
"channel_id": slack_id_label(channel_id),
````

Red (proven): `test_audit_lines_for_the_api_route` (T46)

#### M1-zc: an unallowlisted /down alias is not audited

File: `bin/k3dm-webhook`

Before:

````python
                    if _event_command in (_THREAD_COMMANDS | _STANDALONE_CMDS) or (
                        ev_text.startswith("/") and _event_command in ("down", "up")
                    ):
````

After:

````python
                    if _event_command in (_THREAD_COMMANDS | _STANDALONE_CMDS):
````

Red (proven): `test_audit_line_for_unallowlisted_sender` (T44)



## Child 1 Acceptance

```yaml
must:
  - id: M1
    text: "cluster-down for Hostinger or the hub never runs from Slack by any path: Events top-level, thread reply, orphan reply, slash-prefixed alias, mixed tokens, the Worker slash command, POST /api/v1/cluster (with or without trust_vault_ca) and _run_cluster. The refusal names the console command; nothing is spawned or queued."
  - id: M2
    text: "cluster-down aws, gcp and az stay allowed from Slack and each tears down exactly the provider named: make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-<provider>."
  - id: M3
    text: "The environment inherited by the webhook (CLUSTER_PROVIDER, KEEP_LOCAL, DELETE_HUB, DISCARD_HUB_DATA, CLEANUP_STALE, CONFIRM, MAKEFLAGS, GNUMAKEFLAGS, MAKEFILES, MAKEOVERRIDES, HUB_CLUSTER_NAME, K3DM_ALLOW_GUI_SECURITY_AGENT) cannot change a Slack-started teardown; DRY_RUN is kept for a dry run only."
  - id: M4
    text: "The Slack-allowed teardown providers are one named constant, pinned by a test; every provider outside it is refused with text that points to the operator's laptop console."
  - id: M5
    text: "cluster-up for Hostinger is refused from Slack (Events and API, with the console command in the text); cluster-up for aws, gcp, az, trust-only, and cluster-refresh hostinger still run."
  - id: M6
    text: "Every Slack-originated cluster-down, cluster-up, cluster-resume and kill attempt, a role refusal, an unallowlisted command sender, and each API cluster request writes exactly one audit line through the existing writer with sender id, channel, source id, path, decision, reason, provider (fixed vocabulary) and presence-only provenance booleans."
  - id: M7
    text: "The audit directory and file are owner-only and narrowed when they pre-exist; a failure to narrow or to write never blocks the refusal or the command."
  - id: M8
    text: "The Worker refusal writes one log line with user id, command name and reason (never the text), and its refusal set equals the Python set."
must_not:
  - id: N1
    text: "A Slack message must not start a job, thread or process for cluster-down with a Hostinger or hub target, including with other tokens."
    red_on_pre_fix: "T15, T16, T17, T18, T20 fail on pre-fix code (hostinger is in _PROVIDER_TOKENS, bin/k3dm-webhook:627, and the branch at :1189 queues it)."
  - id: N2
    text: "POST /api/v1/cluster must not accept action=down for a provider outside the set, nor action=up for Hostinger, with or without trust_vault_ca."
    red_on_pre_fix: "T28, T29, T32 fail (pre-fix :2999 accepts hostinger and skips the check under trust_vault_ca)."
  - id: N3
    text: "_run_cluster must not spawn anything for down outside the set, for up on Hostinger, or for an unknown action, and must not run analysis or push metrics for it."
    red_on_pre_fix: "T56 fails (pre-fix lifecycle.py:380 spawns Hostinger; any action but up is down). Runs only under the spawner guard."
  - id: N4
    text: "A Slack-started down must not take its provider, hub deletion or make behaviour from the webhook environment, and gcp or az must not tear down the default provider."
    red_on_pre_fix: "T57, T58, T59 fail (pre-fix argv is [make, down, KEEP_LOCAL=1] and the environment is copied whole, lifecycle.py:385)."
  - id: N5
    text: "The Worker must not relay /cluster-down for Hostinger or the hub, nor /cluster-up for Hostinger."
    red_on_pre_fix: "T61, T62, T65 fail (pre-fix ALL_PROVIDERS includes hostinger, index.js:7)."
  - id: N6
    text: "A refused attempt must not write an allowed audit line, and an attempt must not write two lines."
    red_on_pre_fix: "T46, T49, T39 fail (pre-fix the API writes the allow line at :2879 before any provider check; the Events path writes no line for allowed or refused lifecycle outcomes)."
  - id: N7
    text: "An audit line must not contain message text, command arguments, raw provider, action or source-command values, the values of bot_id, app_id or client_msg_id, or a token."
    red_on_pre_fix: "T47 fails (pre-fix the line carries the raw provider and source command)."
mutants:
  - rule: "every mutant listed under Mutants (M1-a to M1-zc) was applied to the fixed tree and the tests named under it went red; the list of red tests per mutant is what was run, not a completeness claim"
evidence:
  - id: E1
    proves: "Rule H, the pinned provider, the environment scrub and the audit lines, offline, under the spawner guard: the tests named under Tests, red on pre-fix, green on the fix; every mutant red on its named tests."
    kind: offline
    intent: "You asked that Hostinger and the hub are never torn down from Slack, that Hostinger is never brought up from Slack, and that every Slack lifecycle attempt is recorded with who sent it. This proves, without touching any real system, that every Slack route to those commands refuses them and tells you the laptop console command, that gcp and az now tear down the provider you named, and that one audit line is written per attempt."
  - id: E2
    proves: "Child 1 live, after the promote and, for the Worker, after the merge to main: the operator (or Claude with the operator present) sends cluster-down gcp dry-run and cluster-down az dry-run, shows the job log naming the pinned provider and the matching audit line (path, sender, provider, decision); then sends cluster-down hostinger and cluster-up hostinger and sees the console refusals, no job directory and denied audit lines. The read-only reading of bin/cluster-down showing DRY_RUN is safe on the gcp and az branches is already in the parent doc (read-only code at 46988177)."
    kind: live
    intent: "Confirms on the real hub and real Slack that a dry run names the provider you typed, that Hostinger is refused both ways, and that the audit file says who asked, without tearing anything down."
  - id: E3
    proves: "Child 1 live: the operator reads the owner-only audit file on the hub host (mode, then the lines from E2); Claude is shown the lines."
    kind: live
    intent: "Shows you, after one real dry run and two real refusals, exactly who asked and that only your account can read the file."
interface:
  - "Events: POST /slack/events handled by _Handler.do_POST, then _run_thread_command_guarded(job_id, command, role, channel_id, user_id=, audit_ctx=), then _handle_thread_command(job_id, command, role, channel_id, user_id=) (signature unchanged)"
  - "API: POST /api/v1/cluster body {action, provider, trust_vault_ca}; refusal is HTTP 400 {error}"
  - "Worker: POST /slack/commands (/cluster-down, /cluster-up)"
  - "scripts/lib/webhook/console_only.py: SLACK_TEARDOWN_PROVIDERS, classify_down, classify_up, refusal_text, down_provider_refusal, up_provider_refusal, cluster_refusal, api_cluster_refusal, down_argv, scrub_env"
  - "scripts/lib/webhook/audit_vocab.py: provider_label, request_action_label, source_command_label, slack_id_label, source_id_label, provenance_from_event"
  - "scripts/lib/webhook/policy.py: _audit_remote_action(..., slack_user_id=, channel_id=, source_id=, decision=, provider=, provenance=)"
  - "lifecycle._run_cluster(job_id, action, provider, dry_run, trust_vault_ca)"
```

## Child 1 Contract readers

Found by grep at `4660b965` (the real repo HEAD; the scratch copy is its `git archive`); each says what changes. A reader found after dispatch is a spec defect.

- `_handle_thread_command` (`bin/k3dm-webhook:909`): signature UNCHANGED. Callers: `_run_thread_command_guarded` (`:1357`); tests `test_webhook_thread_dispatch.py:91,108,116,127,135,158,170,238,271`, `test_webhook_make_lock_release.py:82`, `test_webhook_thread_actor.py:52-93`, `test_webhook_stale_cleanup.py:297,322,348`, `test_webhook_cluster_status_thread.py:258,306`; monkeypatched in `test_webhook_thread_broadcast.py:81,110,135` (exact kwargs `{"user_id": ...}` asserted; unchanged).
- `_run_thread_command_guarded` (`:1354`): gains `audit_ctx=None`; the three call sites (`:2787`, `:2804`, `:2822`) pass it; the only other caller is `test_webhook_stale_cleanup.py:272`.
- `_DRY_RUN_TOKENS`, `_PROVIDER_TOKENS`, `_parse_cluster_args` (`bin/k3dm-webhook:626-639`, used `:1190-1191`, `:1231`): unchanged; `scripts/tests/lib/webhook.bats:448-451` stays green.
- `_run_cluster` callers: `bin/k3dm-webhook:1207`, `:1251`, `:3032` (API), imported `:65`; tests `webhook_lifecycle.py` (many; two assertions change), `webhook_make_targets.py:72`, `test_webhook_thread_dispatch.py:118,284,309`, `webhook.bats:447-490` (stubs the spawner), `test_make_job_output.py:109` (text only).
- `_audit_remote_action`: writers `bin/k3dm-webhook:919` (changes), `:2868` and `:2879` (vocabulary applies), `scripts/lib/webhook/policy.py:227` (changes), imported `bin/k3dm-webhook:98`. Readers of `remote-operator.jsonl`: none (grep over `bin/`, `scripts/`, `docs/howto`, `docs/architecture`, `Makefile` finds only the writer `policy.py:242`). Tests that read the file: `webhook_policy.py:327-329`, `test_slack_dispatch_policy.py:78-80`, `test_webhook_cluster_status_thread.py:374-380`, `conftest.py:40`; tests that monkeypatch the function: `test_webhook_analyze_routing.py:292,329`, `test_webhook_thread_dispatch.py:186`, `webhook_make_targets.py:65`, `test_role_capabilities.py:84,117`, `test_webhook_thread_actor.py:71`, `test_cloud_bridge.py:1783`, `test_webhook_notify_route.py:127`.
- `/api/v1/cluster` writers that post `action=down` or `up`: the Worker (`index.js:441`, `:457`; changes), the cloud bridge `scripts/lib/webhook/cloud_actions.py:23-24` (`sandbox-up`, `sandbox-down`, provider aws; unchanged), direct bearer holders (operator `curl`; they are refused for Hostinger too, see Open questions). `lifecycle.py:344` mentions `POST /api/v1/cluster` for kill; unchanged.
- Policy: `scripts/lib/webhook/policy.py:35` `CLOUD_RUNNER_LIFECYCLE`, `:190` the cluster branch of `_action_policy`: unchanged.
- Worker: `ALLOWED_COMMANDS`, `ALL_PROVIDERS` (still used by `/cluster-refresh`, `/cluster-status`, `/cluster-resume`'s own check), `resolveProviderStrict` (still used by `/cluster-up`); tests `relay.test.mjs:262-267,345,354-375`.
- Docs and doc tests: `docs/howto/slack-slash-commands.md:353-354`, `docs/howto/makefile.md:102-107`, `docs/howto/webhook-operations.md:81-83`, `docs/architecture/cloudflare-slack-relay.md`, `docs/architecture/webhook-server.md`; bats `slack_slash_commands.bats:64-80,141`.
- Deploy: the Worker deploys on push to `main` only; webhook-side changes are live after `make hub-deploy REF=<commit-ish>` (operator).

## Files (one full repo path per row; existing tests that change are named)

| Path | Change | Notes |
|------|--------|-------|
| `bin/k3dm-webhook` | change | classify first in cluster-down and cluster-up, audit helper and thread-local, unallowlisted audit, API refusal before the allow-audit, provider list, trust flag only for up |
| `scripts/lib/webhook/lifecycle.py` | change | refuse first in `_run_cluster`, pinned down argv, Hostinger branch deleted, scrubbed environment |
| `scripts/lib/webhook/policy.py` | change | owner-only audit directory and file, new fields, fixed vocabulary |
| `scripts/lib/webhook/console_only.py` | new | the pure module: set, classifiers, texts, argv, scrub |
| `scripts/lib/webhook/audit_vocab.py` | new | the pure module: audit labels and provenance booleans |
| `workers/slack-relay/index.js` | change | JS port of the classifiers, refusal reply and log line, `/cluster-up` console check |
| `scripts/tests/bin/test_webhook_console_only.py` | new | file A |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | new | file B |
| `scripts/tests/bin/webhook_lifecycle.py` | change (existing tests change) | X2 and X3 below; the new class `SlackClusterPolicyTests` (X4) |
| `workers/slack-relay/test/relay.test.mjs` | change (existing tests change) | R1 and R2; seven new tests (R3) |
| `scripts/tests/plugins/slack_slash_commands.bats` | change (existing test changes) | S1 doc-example test; S2 git-diff pathspec, NEEDS OPERATOR APPROVAL |
| `docs/howto/slack-slash-commands.md` | change | manifest hints, command rows, console-only and audit section (carries the doc-example strings the bats test checks) |
| `docs/howto/makefile.md` | change | the Slack dry-run paragraph |
| `docs/howto/webhook-operations.md` | change | the provider list of `/api/v1/cluster` |
| `docs/architecture/cloudflare-slack-relay.md` | change | Worker refusal log line and retention |
| `docs/architecture/webhook-server.md` | change | audit paragraph; the generated `webhook-modules` and `webhook-monolith-size` blocks are regenerated by `python3 scripts/docs-regen.py`, run last |


Existing tests that change, and why:

- `scripts/tests/bin/webhook_lifecycle.py`, two assertions (X2, X3): the down argv now names its provider (`["make","down","KEEP_LOCAL=1","CLUSTER_PROVIDER=k3s-aws"]`), and the failure text shows that argv. Both encoded the bug (a teardown that does not name its provider).
- `workers/slack-relay/test/relay.test.mjs`, two tests (R1, R2): the typo `/cluster-down hostigner` now gets the fixed unavailable text instead of the old usage; the explicit-cluster test uses `/cluster-up aws` where it used `hostinger`, which is now refused.
- `scripts/tests/plugins/slack_slash_commands.bats`: S1 changes the doc-example assertions to three clusters plus the console commands (docs changed); S2 narrows the git-diff pathspec (NEEDS OPERATOR APPROVAL, above).
- No pytest suite needed a change (the full webhook pytest set is green, see Proof run).

## Child 1 Rules

- Write the tests first and show them red on pre-fix code, then implement. Both steps only under the spawner guard.
- A test that can reach an unstubbed spawner is a spec defect; stop and report; do not run it. The new lifecycle tests are a separate `TestCase` with its own `setUp` because the existing `WebhookLifecycleTests` tests call `lifecycle.os.posix_spawn` directly (Neon B2).
- `set -euo pipefail` on any new bash; LF only; no inline comments in shell blocks; Python modules pure (no network, no Keychain, no `os` or `subprocess` in `console_only.py` and `audit_vocab.py`).
- Never run `make down`, `make -n down`, `bin/cluster-down` or anything that reaches a live system, in a test or by hand.
- Fixtures first assert their target (fake `JOB_DIR`, `policy.AUDIT_DIR` under `tmp_path`, recorder identity).
- bats under bash 5 and `/bin/bash` 3.2; `make lint-python` before landing Python. The Mac runs warm: one heavy test command at a time, each with `nice -n 15`.
- No realistic credential strings, no live hostnames, IPs or Slack ids; the only non-ASCII characters are the em dashes already used in the Slack notices.
- The allowed teardown set lives in one constant; widening or narrowing it is a deliberate, reviewed change (Approval 4).

## Child 1 What NOT to do

- Do not rely on `bot_id`, `app_id`, `client_msg_id` or any message field for a decision; they appear only in the audit as presence booleans.
- Do not add Hostinger or hub teardown behind an Approve card, a flag or a role: refusal only.
- Do not add a parameter to `_handle_thread_command`; use the thread-local.
- Do not change `_parse_cluster_args`, the role map, the Worker Events filter, `Makefile`, `bin/cluster-down` or `scripts/lib/providers/k3s-hostinger.sh`.
- Do not change `cluster-refresh`, `cluster-status`, reader targets or `cluster-resume` behaviour (only an allowed audit line is added to `cluster-resume`).
- Do not retype existing emoji lines; the dead Hostinger reply branches in the Worker `/cluster-up` and `/cluster-down` ternaries stay untouched (Open questions).
- Do not post to Slack, run the Worker, read the Keychain, deploy, commit to `main`, or dispatch before intent approval.

## Child 1 Definition of Done

All tests named under Tests written and red on pre-fix code where this spec says so, then green; the existing tests named under Files green; each mutant proven applied and red on the tests named under it; `make test-pytest`, `node --test workers/slack-relay/test/`, the bats files under bash 5 and `/bin/bash` 3.2, and `make lint-python` green; `python3 scripts/docs-regen.py --check` clean; an independent verifier writes tests from the Acceptance block only (under the guard); memory-bank updated; Claude verifies the SHA with `git log` and CI. Live evidence E2 and E3 run by the operator or Claude, never Gemini, recorded in the parent doc with the commit.

## Proof run (scratch copy, 2026-12-12)

All runs on scratch trees made from `git archive` of the repo at `4660b965` (plus a scratch-only `git init`, so the bats git-diff test has a repository), scratch `HOME`, no `SSH_AUTH_SOCK`, one command at a time under `nice -n 15`, every lifecycle test under the spawner guard. Nothing ran in the real repository and nothing touched a live system.

Baselines before any change: 814 pytest pass in the webhook set; `webhook_lifecycle` 22, `webhook_policy` 31, `webhook_make_targets` 47, `webhook_status` 13, `webhook_request_hardening` 6 unittest OK; node 62 pass.

**Fixed tree (every block of this spec applied, `docs-regen.py` last):**

| Suite | Result |
|-------|--------|
| the two new pytest files (A and B) | `114 passed` |
| webhook pytest set (earlier full run, `scripts/tests`) | all pass except 4 tests that need git history or release data and fail identically on the pristine scratch copy: `test_cni_ipam_dashboard.py::test_host_disk_dashboard_keeps_its_panels_and_adds_only_orbstack`, `test_release_milestones_drift.py::test_release_milestones_stay_in_sync_with_roadmap`, `test_spec_intent.py::test_all_existing_specs_are_exempt_as_of_this_commit`, `hermes/test_repairs.py::test_r9_requires_stale_values_branch_and_pins_deploy_hub` (not caused by this change; confirm in the real repo) |
| unittest | `webhook_lifecycle` Ran 28 OK; `webhook_policy` Ran 31 OK; `webhook_make_targets` Ran 47 OK; `webhook_status` Ran 13 OK; `webhook_request_hardening` Ran 6 OK |
| node `--test workers/slack-relay/test/` | `tests 69`, `pass 69`, `fail 0` |
| bats `slack_slash_commands.bats` and `webhook.bats` | `1..81`, no `not ok`, under `/bin/bash` 3.2.57 and under bash 5.3.20 |
| `ruff check scripts bin workers` | `All checks passed!` |
| `python3 scripts/docs-regen.py --check` | exit 0 |

**Pre-fix proof (pre-fix code plus only the test edits X, R, S):**

- `test_webhook_slack_lifecycle_policy.py`: `61 failed, 12 passed`. The 12 passes are the controls and characterizations (guard canary, bare `down` ignored, role precedence, cloud-runner 403, ACG and trust-only API accepted, the k3dm, cleanup and cloud_actions pins, the old audit keys, the forged-shape characterization).
- `test_webhook_console_only.py`: collection error, the new modules do not exist (all red).
- `SlackClusterPolicyTests`: 4 failures (`ignores_trust_vault_ca`, `pins_each_acg_provider`, `scrubs_inherited_environment`, `never_spawns_for_non_acg_down_or_unknown_action`); `up_is_unchanged` and the guard canary pass (controls).
- node: `pass 63`, `fail 6`: the five new refusal and log tests and the changed typo test.
- bats: `not ok 4` (doc examples); the rest ok (test 7 is ok only because S2 is applied in that tree).
- S2 proof: the fixed tree without S2 gives `not ok 7 ... [ -z "${output}" ] failed`, because the worktree diff lists `bin/k3dm-webhook` and `scripts/lib/webhook/policy.py`.
- A pre-fix run showed a Hostinger `cluster-down` reaching only the recorder ("(hostinger) — lab sandbox only — queued"); nothing ran.

**Mutants:** 30 mutants (M1-a to M1-zc, including M1-m2), each applied to the fixed tree and restored; the tests named under each were run one at a time and every one went red (`logs/mutants.txt` in the scratch tree). One first-run mistake is recorded: a named test (`test_audit_write_failure_does_not_block_a_refusal`) stayed green for M1-i and was dropped from that mutant's list; the list shown is what was red.

**Safety note found while proving:** a pre-fix failure of the environment-scrub test printed the whole inherited environment (assertion on a dict). The tests in this spec now assert on `sorted(...)` key lists, so a failure prints names only; no spec block contains an environment value.


## Child 1 Open questions (none blocks dispatch; each needs a word from the operator)

1. Trust-only `cluster-up --trust-vault-ca` without a provider stays allowed from Slack: it runs `./bin/cluster-up --trust-vault-ca`, which does not touch Hostinger. Only a Hostinger word in the tokens is refused. Confirm.
2. `{"action":"down","provider":"aws","trust_vault_ca":true}` now tears down aws (the flag is ignored for down); it used to run the trust command. Confirm.
3. The API refuses `cluster-up hostinger` for every caller, including an operator `curl` with the bearer token. Confirm, or name an exception.
4. Allowed audit lines were added for `cluster-up`, `cluster-resume` and `kill` (decision 6), beyond rev 2's `cluster-down` scope. Confirm.
5. The dead Hostinger branches in the Worker's `/cluster-up` and `/cluster-down` reply texts become unreachable and are left in place (their lines hold emoji that must not be retyped). Remove them in a later change?
6. Unknown-provider `up` still defaults to aws (pinned by an existing test). Left as is.
