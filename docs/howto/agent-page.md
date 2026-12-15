# Agent page maintenance

`docs/artifacts/agent-line/facts.json` declares the repository facts shown in the English and Traditional Chinese pages.
Each fact names a source file and a regular expression with one capture group, the expected value, the sentences that
must appear in each language, and any old sentences that must not appear. The structure section lists Chinese-only
sections by their exact class attribute or first `h2` text. Keep the declared sentences in both pages when changing facts.

Run `bin/k3dm-agent-page check` (or `make check-agent-page`) after editing. Add `--only FACT_ID` to check one fact while
still checking page structure. `check --release` also requires the footer stamps to match the first version heading in
`CHANGELOG.md`. It uses Python 3's standard library and does not run JavaScript or require Node.

`K3DM_AGENT_PAGE_ROOT` points checks at a repository copy. `K3DM_AGENT_PAGE_URL` sets the served page base URL (default
`https://wilddog64.github.io/k3d-manager/`). `K3DM_AGENT_PAGE_WAIT` sets the serving wait in seconds (default 900).
The site cache can serve old bytes for 600 seconds; a browser may keep its own old copy for up to 600 seconds after the
tool succeeds.

For every release PR, patch releases included, update both pages and their stamps, then run `make agent-page-preview`.
Send the operator both pages and the printed content hash. Record the operator's approval words and hash in the PR
description. After `/post-merge` creates the release tag, publish with:

```sh
make agent-page-publish TAG=vX.Y.Z HASH=<approved>
```

The publisher reads the two approved files from the highest release tag on `origin`, confirms the tag is on `origin/main`,
checks the release tree, updates only those two files on `gh-pages`, and polls both served pages until their bytes match.
A timed-out publish exits unsuccessfully; rerun it to check serving again. It never uses cache-busting queries.

Rollback on the operator's word:

```sh
bin/k3dm-agent-page rollback --yes
```

Rollback restores both pages from the first parent of the latest `gh-pages` commit that changed either page. A second
rollback restores what the first rollback withdrew. The restored content was public before.

The checker only checks declared sentences and fact values; undeclared wording can become stale unnoticed. Changing a
setting and its declared expected value in the same commit is an intentional author assertion. Run-band arrays `M` and
`T`, and rules, are compared by count. Checks read the current branch; between merge and operator promotion the page can
describe a release that the hub does not yet run. The hub itself is not proved here; its next webhook `test-pytest` run
after `make hub-deploy` exercises the check.
