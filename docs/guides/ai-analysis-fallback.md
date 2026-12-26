# Webhook AI analysis fallback

The webhook tries the configured AI candidates in order. The default order is `gemini,agy`.
`agy` and `gemini-cli` have separate credentials: agy uses OAuth through
`antigravity.google/oauth-callback`, while the webhook reads the Gemini API key from Keychain item
`k3dm-gemini-api-key` (account `k3dm`) for each Gemini analysis. It gives the key only to a child
whose resolved program name is `gemini`; it does not put the key in the webhook environment. A
working credential for one does not prove that the other works.

## Vault is checked first (ArgoCD alerts)

Before asking an AI candidate about an ArgoCD alert, the webhook makes two read-only kubectl calls once
per job, each with `--request-timeout=10s`. They read the Vault pod labels (`vault-sealed`,
`vault-initialized`, `vault-active`) and the `vault-backend` ClusterSecretStore status. There is no exec
and no Secret read. kubectl `Warning:` lines are dropped before the JSON is parsed. A pod missing a label
shows as `<pod> state unavailable` and is not counted as sealed. The line reads `Vault pods: state
unavailable` only when no pod has all three labels.

When any fully labelled pod is sealed, the analysis says Vault is sealed and skips the AI candidates and
the per-alert diagnostics. Otherwise both summaries go into the prompt, so the model does not blame app
configuration or probes for a failure that comes from Vault.

## Configuration

- `K3DM_AI_BIN_ORDER` sets the comma-separated candidate order.
- `K3DM_GEMINI_BIN` pins one candidate and disables fallback, preserving smoke-test behavior.
- `K3DM_ANALYSIS_MODEL` selects the agy model; the default is `gemini-4-neon-medium`.
- `K3DM_ANALYSIS_MODEL_GEMINI` optionally selects gemini-cli's model.
- `K3DM_AI_TOTAL_BUDGET_S` bounds the total candidate time.

Gemini runs only when its Keychain key is available (`no-key`) and the repository policy file
`scripts/etc/webhook/gemini-no-tools.toml` exists (`no-policy`). That policy denies every tool.
If a candidate's output contains the Keychain key, the answer is discarded as `leaked-key` and
the next candidate is tried. With another candidate after the current one, it receives 60% of the
remaining time; the last candidate receives all remaining time. A candidate needs at least 10
seconds to start. Startup (`[STARTUP]`) and `Warning:` lines are removed from answers; if no answer
text remains, the result is `no-output`.

The webhook does not invent a gemini-cli model ID. When `K3DM_ANALYSIS_MODEL_GEMINI` is unset,
it omits `--model` and lets gemini-cli use its own default. It passes `--skip-trust` because a
headless invocation from an untrusted working directory otherwise exits before reaching the API.

When a candidate fails, the webhook writes one timestamped `webhook.agent` WARNING or ERROR line
to `~/Library/Logs/k3dm-webhook.log`. The line contains candidate labels and failure reasons only;
a fallback line means the primary candidate is failing, even though a later candidate answered.

Known unavailable-candidate signatures are classified as `not-logged-in`, `auth-timeout`,
`bad-api-key`, `untrusted-dir`, `unknown-model`, or `headless-tool-denied`. Nonzero exits and
missing binaries are also unavailable. If no candidate serves, the webhook returns only a
reason-bearing sentinel; raw CLI output, including OAuth URLs, is never returned.

| Slack sentinel | Meaning | Triage |
| --- | --- | --- |
| `AI analysis unavailable — agy: not-logged-in` | agy needs login | Authenticate agy from a real TTY |
| `… bad-api-key` | gemini-cli's key is invalid | Repair the Keychain API key |
| `… no-key` | The Gemini Keychain item is missing or unavailable | Unlock the login Keychain. If the item is missing: make a key at `aistudio.google.com/apikey`, then on the hub `security add-generic-password -U -s k3dm-gemini-api-key -a k3dm -w` and type the key at the prompt, never in the command |
| `… no-policy` | The Gemini no-tools policy is missing | Restore `scripts/etc/webhook/gemini-no-tools.toml` |
| `… leaked-key` | A candidate returned the API key in its output | Investigate that candidate; its answer was discarded |
| `… unknown-model` | The requested agy model is retired | Run `agy models` and update the configured model |

Hermes' `K3DM_HERMES_LLM_PROVIDER` is inert because Hermes does not pass an LLM to its
correlator. This guide does not apply to Hermes.

## `agy` prompts for the login password on every run

**Symptom.** Every `agy` run, including the webhook's under launchd, pops up a macOS dialog for your
login password. "Always Allow" does not stop it.

**Cause.** `agy` decrypts its credentials with two keychain items, both with service
`Antigravity Safe Storage` (accounts `Antigravity` and `Antigravity Key`). The Antigravity desktop app
created them, so their trusted-application list holds only `identifier "com.google.antigravity"`. The
CLI at `~/.local/bin/agy` is signed with `Identifier=cli` (team `EQHXZ8M8AV`), so it never matches. The
partition list (`apple-tool:, apple:, teamid:EQHXZ8M8AV`) is already correct and is not the problem.

**Fix (once, in Keychain Access on the M4).** For **each** of the two items: Access Control → keep
"Confirm before allowing access" → **+** → ⌘⇧G → `~/.local/bin/agy` → Add → Save Changes. Do not
choose "Allow all applications".

**Check.** `security dump-keychain -a ~/Library/Keychains/login.keychain-db | grep -A25 '"Antigravity Safe Storage"'`
lists a second requirement (identifier `cli`, team `EQHXZ8M8AV`) on both items. Then run it the way
launchd does:

```bash
launchctl submit -l k3dm.agy-test -o /tmp/agy-test.out -e /tmp/agy-test.err -- \
  ~/.local/bin/agy --model gemini-4-neon-medium --prompt 'Reply with exactly: PONG'
sleep 20; cat /tmp/agy-test.out /tmp/agy-test.err; launchctl remove k3dm.agy-test
```

`PONG` with no dialog means it is fixed (verified 2026-10-01). The requirement is tied to the signing
identity, not the build, so it should survive `agy` updates. If the prompt returns, the `cli` entry is
gone; repeat the fix.
