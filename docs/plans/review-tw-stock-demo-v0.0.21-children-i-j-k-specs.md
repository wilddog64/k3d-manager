# Review brief — tw-stock-demo v0.0.21 children I, J, K, plans (blind, read-only)

**Status:** READY — 2026-12-13 (Claude)
**Reviewers:** Neon (`gemini-4-neon-high`) and Fable, each blind. Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator, 2026-12-13
**Intent approval words:** "yes, add Fable too" (2026-12-13, this review only)
**Intent approved:** operator, 2026-12-13
**Intent:** An independent reviewer looks for a way the live chart plan can leak or lock the customer's broker login, or show a wrong price as live, before anything is built.

## What to review

`docs/plans/tw-stock-demo-v0.0.21-child-i-kgi-collector.md`, `...-child-j-index-live-writer.md`, `...-child-k-live-kline-dashboard.md`, against the parent `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` and the code of
`wilddog64/tw-stock-demo` at the head of `v0.0.21`. Answer:

1. Can the KGI login leave the collector pod, or be read by the deployer account, the writer, Grafana, a log, a backup that leaves the VM, or the process list?
2. Can any sequence (crash loop, pod restart, node reboot, network loss, wrong password, holiday) cause repeated refused logins? Is "one refusal" really one?
3. Can the chart show a wrong open, high or low, or an old value as live? Check the 15-second hole rule, the page's delay, the 15% rule on a first tick, midnight, and a holiday.
4. Do the manifests satisfy Pod Security `restricted`, and do the network rules really allow only the stated traffic with the k3s network policy controller?
5. Does any change reach the public demo copy? Does an existing test break that the Files tables do not list?
6. Which Acceptance item has no test that would fail without the change?

Report only findings that make a plan wrong, unsafe or not buildable, each with the section and a way to show it.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-i-kgi-collector.md`
- `docs/plans/tw-stock-demo-v0.0.21-child-j-index-live-writer.md`
- `docs/plans/tw-stock-demo-v0.0.21-child-k-live-kline-dashboard.md`
- `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`

The code is in the sibling checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21` (read with `git -C`).

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Use made-up secrets only. Never print an environment. One test command at a time, started with `nice -n 15`.
