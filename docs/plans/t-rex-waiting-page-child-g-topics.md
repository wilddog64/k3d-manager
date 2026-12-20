# t-rex page, child G (stub): topics, like threads in Slack

**Status:** STUB — not specced, not dispatchable
**Parent:** [`t-rex-waiting-page.md`](t-rex-waiting-page.md)
**Operator words (2026-12-20):** "another one for t-rex is that can we have a thread model like slack? this can help me to manage different topic easily"; then "One Claude, sorted", tapped on a question card that offered this, one Claude per topic, or no plan
**Target:** landed by 2027-01-20, with the conversation and the input box (January)
**Repos:** k3d-manager (topic in the data), t-rex (the page)
**Intent approved:** pending

## What the operator gets

- A list of topics: name, project, and "waiting for you", "Claude is working" or "done". Topics that wait for the operator come first.
- A topic holds its own messages, decision cards, builds and results. A reply written there belongs to that topic.
- A new topic with one tap. A message can be moved to another topic. Done topics fold up and can be searched.

## Decided

- **One Claude stands behind all topics** (operator, 2026-12-20). It knows how they connect and takes them in turn. A large topic that stands alone can get its own Claude later;
  that is a separate decision.
- The page is still sorted by project first (parent, "One tab per repo"); topics are inside a project. A topic without a project is allowed.

## Shape

1. **The topic is in the data first.** A small record in k3d-manager: id, name, project, state, opened, closed. Questions (`bin/k3dm-question`) and dispatches get an optional topic id.
   Nothing is sorted afterwards by guessing.
2. **Claude assigns the topic** when it asks, answers or starts a build. Without one, the item is shown under "Not sorted", never hidden.
3. **A reply carries its topic.** The page puts the topic's name before the text that Claude receives, so "done" is never taken for another topic.
4. The topic's name in a message is a hint for sorting, not a permission: approvals keep their own ids and checks.
5. Terminal and phone app stay usable: a message without a topic works as today.

## To find out before a spec

- How a topic is marked in Claude's saved conversation, so that answers can be put back into their topic.
- What happens when several topics wait: one question at a time stays the rule; the page shows the others as "next".
- What a compaction of the conversation does to old topics: the record must be enough to show them.

## Not in this plan

One Claude for each topic, topics shared with other people, copying topics to Slack.
