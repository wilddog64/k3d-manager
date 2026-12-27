# Code review: gemini analyses alerts, agy is second (blind)

**Status:** review brief, 2026-12-25
**Intent approved:** standing approval, 2026-12-25
**Type:** review only. Change no file, run no program that reads the Keychain, the cluster, GitHub or Cloudflare.

The change is the last commit of the local branch `task/v1.51.2/v1512-gemini-luna`: read it with `git show task/v1.51.2/v1512-gemini-luna`, whole files with `git show task/v1.51.2/v1512-gemini-luna:<path>`. Its plan is `docs/plans/v1.51.2-alert-analysis-gemini-key.md`, already approved.

Answer with READY or NOT READY, then at most eight findings, most severe first, each with file and line, a concrete case that goes wrong (what is called, what comes back, what happens then), and the smallest change. Look for:

1. A way for the key to reach another program than `gemini`, an argument, the log, the answer in Slack, the metadata, or a temporary file that stays.
2. A state in which neither program is asked although one of them could answer, or in which the total time limit is exceeded.
3. A way for `gemini` to run with tools although the policy file is missing, empty or not read.
4. A filter that removes a part of a real answer.
5. Another caller of `_call_gemini` or `_ai_candidates` that now behaves differently in a way that the plan does not name.
6. A test that depends on the folder, the Keychain or the order of the tests, or that would stay green if the behaviour in its name was lost.

## Files

- `scripts/lib/webhook/agent.py`, `scripts/tests/bin/test_webhook_ai_fallback.py`, `scripts/tests/bin/test_webhook_agent_env.py` (read only)
