# Fewer approvals: small changes go ahead, the operator gets a daily list (draft for the groom of 2026-12-20)

**Status:** ACCEPTED FOR TRIAL — groom 2026-12-20; until the file check is built and landed, every change is asked as before
**Asked by:** operator, 2026-12-20: "yes", to "Should I draft a rule for which small changes no longer need your approval, so you can decide on it at today's 2 pm grooming?"
**Decision:** operator, groom 2026-12-20: "Two-week trial (Recommended)" (question card: build the file check first, then two weeks; daily list in chat, later in t-rex)
**Changes when accepted:** `docs/process/rules.md` (Intent approval), `scripts/lib/spec_intent.py`, the spec header

## The rule in three lines

1. **Green: goes ahead.** Small, offline, undone with one `git revert`. The operator sees it in the daily list.
2. **Yellow: one card.** Everything that is not clearly green. As today.
3. **Red: always the operator, also later.** Live systems, security, money, publishing, merging, deleting.

In doubt yellow. Claude may move a change up, never down.

## Green needs all of these

- It is a test, a document, or code that only reads and shows something (for example the t-rex page and its data), or a child of a plan whose direction the operator approved.
- It runs offline. Nothing on the hub, Hostinger, a Mac or an account changes when it lands.
- One `git revert` takes it back completely.
- No question of taste or policy is open: what the operator sees on a screen, who may do what, what loss is acceptable.
- It touches nothing on the red list.
- Neon reviewed the plan; Claude broke the result on purpose and the tests noticed.

## Red, always asked

- The hub, Hostinger, `kgi-vm`, the Macs, Slack posts to others, any account; also code that writes to one of them when it runs later.
- Security: logins, secrets, permissions, hooks, guards, gates, CI workflows, adversary-checks, and text that could show a secret.
- This rule, its check and the approval machinery itself.
- Opening and merging a pull request, a release, publishing a page, deleting anything that git cannot bring back.
- Money, quotas, new outside tools, anything for a customer, P0 and P1.

## Tried on real cases

The 33 builds approved on 2026-12-19 and 2026-12-20 (reviews not counted):

| Result | Number | Examples |
|---|---|---|
| Green | 10 | three t-rex and hook test repairs, the reason for a failed start in t-rex, four t-rex pane parts, eight steps and P0/P1 bugs on the t-rex page |
| Asked as before | 23 | Argo CD, Hostinger, Slack commands, CVE re-scan, adversary-checks, CI file, the DNS fix of today, error lines and chat excerpts (could show a secret) |

So about a third of the cards would go away, not more. In the seven days to 2026-12-20, 126 documents were marked approved; 51 of them were reviews, which already run without a question.

## What keeps it safe

- **Honest record:** the spec says `Standing rule (green)`, never "approved by the operator".
- **A program decides too:** `spec_intent.py` refuses green when a file in `## Files` is on a fixed red list. Landing checks the files that were really changed. Claude's word alone is not enough.
- **Daily list**, one message: what went ahead, why it was green, how to undo it. Nothing in it needs an answer.
- **Stop:** when a green change has to be taken back, or should have been asked, the rule is off at once and every check is asked again until the operator turns it on.
- **Trial:** two weeks from the day the check is built, then a decision with numbers: green changes, taken back, wrongly green, cards left.

## Where the operator sees it

t-rex, as soon as the page exists (operator, 2026-12-20: "that's another reason why we need t-rex"): yellow and red as cards under "needs you", green as a quiet "went ahead" list with
"how to undo". Until then one message a day. Both come from the same record, so nothing is built twice.

## Three numbers a month

The operator's answers per release; errors found after a release; builds finished without a question.

## Next

1. Claude writes the spec of the file check (`scripts/lib/spec_intent.py`, the `land` scope check, the spec header `Standing rule (green)`), with Acceptance and intents; red list as above. It changes the approval
   machinery, so the operator approves it as usual.
2. The trial starts on the day the check lands and runs two weeks; the daily list goes to the chat.
3. At the end: green changes, taken back, wrongly green, cards left; the operator decides.
