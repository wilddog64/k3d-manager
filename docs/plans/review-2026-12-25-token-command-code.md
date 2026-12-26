# Code review: one command renews the webhook token in all four places (blind)

**Status:** review brief, 2026-12-25
**Intent approved:** standing approval, 2026-12-25
**Type:** review only. Change no file, run no program that reads the Keychain, the cluster, GitHub or Cloudflare.

The change is the last commit of the local branch `task/v1.51.2/v1512-token-luna`: read it with `git show task/v1.51.2/v1512-token-luna`, whole files with `git show task/v1.51.2/v1512-token-luna:<path>`. Its plan is `docs/plans/v1.51.2-rotate-webhook-token-all-readers.md`, already approved.

Answer with READY or NOT READY, then at most eight findings, most severe first, each with file and line, a concrete case that goes wrong (what is called, what comes back, what happens then), and the smallest change. Look for:

1. An order of failures after which a place keeps an old token and the report does not say so, or says something that is not true.
2. A way for the token or the Cloudflare token to get into an argument, a trace, an output or a file. The error output of `npx wrangler`, `gh` and `make` is shown on purpose: can it hold a secret?
3. A step that behaves differently on the real Mac than with the stubs: bash 3.2 or 5, `set -e` with functions in conditions, BSD tools, `gh --json` output, `kubectl` with a pipe.
4. Something that is written before every place was found reachable, or in the current kubectl context.
5. A test that would stay green if the behaviour in its name was lost.

## Files

- `bin/rotate-webhook-token`, `bin/k3dm-webhook-setup`, `bin/k3dm-worker-setup`, `scripts/tests/bin/rotate_webhook_token.bats` (read only)
