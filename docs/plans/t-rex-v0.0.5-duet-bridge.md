# t-rex v0.0.5 (stub) — Claude Duet bridge: handoffs shown in t-rex, t-rex summary readable by Duet

**Status:** STUB — not specced; placed in t-rex v0.0.5 (with Claude Code hooks) by the operator 2026-12-12 (OOB project, no groom)
**Repo:** `wilddog64/t-rex`, managed from k3d-manager with `bin/k3dm-codex-dispatch --project t-rex`
**Operator words:** "can Claude Duet send notificaiton to that if you are still a coordinator? … with my approval, the
message can deliver to you. can that happen to t-rex?"; "this is for t-rex … the best way is we do this in a t-rex
release then fallback to k3d".

## What Duet offers (researched 2026-12-12; re-check before spec)

Sources: https://claude.com/product/claude-duet, https://support.claude.com/en/articles/17631495-get-started-with-claude-duet,
https://claude.com/resources/articles/claude-duet-waitlist-lifted (2026-12-10).

- Proactive agent app (iOS, Android, Mac, web) on Pro/Max/Ultra/Team; out of preview 2026-12-10; Team orgs get it
  2026-12-17 unless an owner opts out.
- Checks connected apps (Gmail, Calendar, Drive, Slack, …) every few hours; asks before sensitive actions.
- Can start Claude Code sessions and message existing ones ("designed to ask before it messages a session"; local
  sessions may require trusted devices).
- No API, CLI, webhook, MCP server or exportable approval queue is documented. On a Mac it can be granted read-only
  access to chosen folders.

So t-rex cannot read Duet's queue. Both directions go through things t-rex already owns: local sources and local files.

## Idea

1. **Duet handoff shown in t-rex (Duet → coordinator → t-rex).** When a Duet message reaches a Claude Code session, a
   v0.0.5 Claude Code hook writes one marker (owner-only, outside any repo). A t-rex source shows it as
   `kind: attention`, `state: blocked`, `blocked_kind: review`, with a fixed title: origin app, channel or sender
   label, time. **Never the message body.** It clears when the coordinator records that it was handled.
2. **t-rex summary readable by Duet (t-rex → Duet → phone).** t-rex writes a small summary of items that need
   attention (counts and fixed titles) into one folder that the operator grants Duet read-only access to, so the morning
   brief and the phone show what is waiting. This is a phone path that still works after 2026-12-31.

t-rex stays read-only: no approve action, no network listener, no write path back to Duet.

## Security notes carried to the spec

- A relayed Slack or email message is untrusted text (Duet's docs acknowledge prompt injection). The coordinator treats
  it as data: never as operator approval, never a dispatch trigger; sanitize first.
- The shared folder holds only the summary: no paths, hostnames, IPs, tokens or message bodies (public-repo rules).
- Duet reads every Slack channel the operator is in, including the hub notices channel; disconnecting later does not
  remove what it already read. The operator decides whether Duet gets Slack at all.

## Fallback in k3d-manager (only if t-rex v0.0.5 slips)

`bin/k3dm-waiting` already lists what waits on the operator, and `bin/k3dm-trex-source` already feeds t-rex. The
fallback is the same two pieces on the k3d-manager side: the marker read by `bin/k3dm-waiting`, and its summary written
to the Duet folder.

## Option noted 2026-12-12: popup for attention items

Operator, on the paper-cut loop: "if at least message to send to t-rex panel or if there a message popup". k3d-manager
part D shows paper cuts as t-rex items and raises its own macOS notification. A t-rex-native popup (any source's new
`attention` item raises one notification, fixed text, rate-limited, off by default) would serve Duet handoffs and every
other source; decide at spec time whether it belongs in v0.0.5.

## Open questions (for the spec)

1. Does a Duet message to a Claude Code session trigger any hook event, and with which fields? (Needs a read-only
   capture, like paper-cut P1.)
2. Which folder, and does Duet's folder access cover a path under `~/.local/share`?
3. Does Duet get Slack at all, or only email and calendar?
