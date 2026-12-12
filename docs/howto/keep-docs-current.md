# Keep docs current

Use generated blocks for facts derived directly from code. Their `<!-- generated:name -->` and
`<!-- /generated:name -->` markers are updated by `make docs-regen`; `make docs-check` verifies they
are current without writing files.

Architecture docs can also declare the code they describe. Put one line immediately after the H1,
with a blank line after it:

```markdown
<!-- covers: bin/k3dm-hermes scripts/lib/hermes/pager.py -->
```

Separate git pathspec globs with whitespace. Use ordinary (non-magic) pathspecs. Each glob must
match a tracked file and must not start with `:`, `-`, or `/`, or contain `..`. The line must be the
first non-blank line after the H1; malformed or misplaced covers comments fail `make docs-check` and
the pre-commit check. Lines inside fenced code blocks are ignored.

Hermes counts non-merge commits to those covered paths since the doc's latest commit. Once per ISO
week, it posts docs at or above the threshold, most behind first, with up to five commit subjects.
Rewrite a listed doc and commit it; its drift count then starts over. `webhook-server.md` also holds
generated line counts, so most webhook commits update that doc and reset its drift. It will rarely
reach the threshold, which is expected.

Run `bin/k3dm-hermes docs-drift` for a read-only JSON report and digest preview. Add `--post` to send
the digest through the existing Hermes Slack relay. `K3DM_HERMES_DOCS_DRIFT_ENABLED=0` disables the
weekly digest and makes the command print `disabled`; `K3DM_HERMES_DOCS_DRIFT_THRESHOLD=N` sets the
minimum commit count (default 10).
