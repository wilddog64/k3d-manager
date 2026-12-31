# Private projects keep their own documents

**Status:** LANDED — a115c222, 2026-12-30 (Luna; three gaps repaired and verified by Claude: PP-E1, 17 tests, 8 of 8 planted mistakes caught). PP-E2: 3 bugs, 4 t-rex plans and 5 ideas moved, 5 bugs closed as repaired
**Decided:** operator, 2026-12-30: "so can we have private/business repo manage its own spec instead of using k3d-manager?", then "yes" to "Shall I plan it this way: move the open items, leave the finished ones, and add the check?"
**Release:** none: a rule and a check of our own documents, asked by the operator; lands on the open version branch when it is ready
**Branch:** `k3d-manager-v1.52.1`
**Intent approval words:** "yes" to "Do you approve these two checks, PP-E1 and PP-E2, so that I can move the documents and Luna can build the check?" (checks-998c0812ae)
**Intent approved:** operator, 2026-12-30

## Rule

Specs, plans, bugs, issues and ideas of a private project live in its own repository, from the first line. k3d-manager keeps what is about the platform and the shared tools, also when a private project was the reason. Progress notes here name no work of a private project.

## Part 1: move the open ones (Claude, documents only)

| From here | To |
|---|---|
| `docs/bugs/2026-12-17-tw-stock-make-demo-host-install-host-var-shell-injection.md` (first) | tw-stock `docs/bugs/` |
| `docs/bugs/2026-12-04-tw-stock-demo-bars-axis-test-cannot-fail.md` | the same |
| `docs/bugs/2026-12-10-tw-stock-demo-readme-grafana-grant-excludes-tagged-operator-devices.md` | the same |
| the five open ones in `docs/tw-stock-demo/bugs/` | the same |
| `docs/plans/t-rex-waiting-page.md`, `docs/plans/t-rex-waiting-on-you-stub.md` | t-rex `docs/plans/` |
| rows of `docs/ideas.md` that are only about t-rex or tw-stock and are not decided: 2026-12-13 (Chinese, "your turn" card, Slack output, Slack workspace), 2026-12-26 (low memory) | the ideas list or roadmap of that project |

First each bug is compared with the code of today; one that is repaired is closed and not moved. A link to a moved document becomes plain text; `t-rex-waiting-page.md` has 23 readers, so a file of three lines stays there and says where it went.

Four t-rex plans say OPEN, SPEC or DRAFT although their release is out (`v0.0.2-child-a2b`, `-child-e1`, `-panes`, `v0.0.3-saved-layout`). They stay; only their status line gets right.

**Not done:** finished documents stay. Nothing is taken out of the public history: that needs a rewrite of it, and is a decision of its own if one text turns out to be sensitive.

## Part 2: the check (Luna)

`scripts/check-private-projects.py`, called by `.githooks/pre-commit` as the other document checks, and by `make test-pytest` on a scratch repository:

- looks at files that are **new** in the commit under `docs/plans/`, `docs/bugs/` and `docs/issues/`, and at **added** rows of `docs/ideas.md`;
- refuses one whose file name, or first heading, or bold title of the row, names a project of `scripts/etc/projects-private.list`; whole words, any case;
- the text names the file, the project and the repository where it belongs;
- a document that really belongs here says so in its header: `**Belongs here:** <reason>`, at least three words. A row says it in the same way.

The list has a name and other names on each line: `tw-stock-demo|tw-stock,ai-stock`, `t-rex|trex`, `raptor|`, `security-checks|seccheck`. A list that is missing or empty refuses the commit.

## Acceptance

```yaml
must:
  - a new plan, bug, issue or ideas row about a listed project is refused, with the name of the right repository
  - a document with a Belongs-here line and a reason passes
  - a change or deletion of an old document passes, and so does a new document that only mentions a project in its text
must_not:
  - a missing or empty list lets everything pass
  - a rename of an old document inside k3d-manager counts as new
  - an open item is lost in the move
evidence:
  - id: PP-E1
    kind: offline
    proves: all must and the first two must_not, in scratch repositories; each must_not red with a planted mistake
    intent: A new plan or bug of a private project can no longer land in the public repo by mistake.
  - id: PP-E2
    kind: offline
    proves: must_not 3; a list of every open item before and after the move, each with its new place or the reason why it is closed
    intent: Every open item of the stock project and t-rex is in its own repo, and none got lost.
interface:
  - scripts/etc/projects-private.list
  - "**Belongs here:** <reason>"
```

## Files

`scripts/check-private-projects.py`, `scripts/etc/projects-private.list`, `.githooks/pre-commit`, `scripts/tests/bin/test_check_private_projects.py`, `docs/howto/codex-dispatch.md`

## What not to do

- No check of the whole text for project names: shared documents mention them with reason.
- The checks of other documents in the hook stay as they are.
