# Blind spec review — tw-stock-demo v0.0.21 child M, deploy key setup and rotation (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`) and Fable, each blind. Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the make target for setting up and rotating the demo VM's read-only deploy key never leaks the private key, never grants write access, pins GitHub's identity, and always leaves a working key, before anything is built.

Review `docs/plans/tw-stock-demo-v0.0.21-child-m-private-repo-deploy-key.md` against tw-stock-demo `v0.0.21`
(`/Users/cliang/src/gitrepo/personal/tw-stock-demo`, read-only; `deploy/demo-host/install-remote.sh`, `Makefile`,
`tests/test_demo_host.py`). Do not contact kgi-vm or change anything on GitHub.

Report, each with file:line and severity (blocker / should-fix / nit):
1. Security: any path where the private key is read, printed or copied; any way a write key is registered or kept; host-key
   pinning; injection through values from `gh` or the VM; ssh options.
2. Rotation safety: every failure point leaves a working key; the old key is found and deleted correctly; idempotence of setup.
3. install-remote.sh: the URL rule is exact; the existing validations and remote-command quoting still hold.
4. Tests: each must_not red on today's code; any test that can pass with the bug present; fake ssh/gh realism.
5. Contract readers, Files, What NOT to do, Acceptance intents: anything wrong or missing.

End with a one-line verdict: ready / ready after fixes / not ready.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-m-private-repo-deploy-key.md`
