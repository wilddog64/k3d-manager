# Review verdict — NOT READY

Reviewed revision `18c969e8` against the working-tree code, following the blind, read-only review brief. I found **5 blocking findings, 5 SHOULD findings, and 3 NITs**.

## BLOCKING

### B1. Pre-commit can accept an invalid staged glob

**Change §4, `.githooks/pre-commit:65–70`, `scripts/docs-regen.py:164–167`**

The hook examines staged content to decide whether to run the checker. The checker then reads working-tree content.

Concrete failure:

1. Stage a doc containing `<!-- covers: nonexistent/** -->`.
2. Correct the glob in the working tree without staging the correction.
3. Commit.

The trigger fires, but validation sees the corrected glob. The invalid staged version passes. This violates M3 and N4.

### B2. A successful Slack post can be repeated after a poll failure

**Change §§5–6, `bin/k3dm-hermes:1054–1090,1158–1165`**

The advisory stamps the week in memory. The poll persists state much later.

If Slack accepts the digest and `pager.health_events()` subsequently raises, the exception handler reloads the previous state from disk. The next poll posts the same digest again.

Test 7 reuses an in-memory dictionary and cannot detect this failure. N1 requires a persistence and restart test.

### B3. Two existing poll tests are missing from Files

**Tests, Files, Regression tests**

| Missing file | Failure scenario |
|---|---|
| `scripts/tests/hermes/test_inventory_push.py:173–179,205–213` | Calls `_poll_cycle` twice with fresh state. The new advisory executes real Git against the checkout. |
| `scripts/tests/hermes/test_slack_sensors.py:807–819,836` | Replaces `subprocess.run` with a function that raises `AssertionError("un-stubbed poll command attempted")`. The new advisory breaks this test. |

Both require advisory stubs. The current Files restriction prohibits those fixes.

The other exceptional poll paths I checked terminate before reaching the advisory or replace the poll implementation entirely.

### B4. Slack escaping and redaction omit document paths

**Change §5, `scripts/lib/hermes/slack.py:26–44`**

Only commit subjects receive redaction and escaping. Document paths also reach the Slack message.

A tracked, covered document named `docs/<!channel>.md` introduces an unescaped Slack control sequence. A path containing a GitHub-token-shaped value similarly bypasses redaction.

The renderer must sanitize dynamic document paths as well as subjects. Test 6 needs corresponding cases.

### B5. Test 12 does not reliably kill M-d

**Tests §12, Acceptance N2**

Git's default path-limited history simplification can omit a merge even without `--no-merges`. Confirming that a merge exists in repository history is insufficient.

Read-only reproduction using historical commits predating the review cutoff:

```text
$ git log --merges --format=%h 122701c5..bee7446b
bee7446b

$ git log --format=%h 122701c5..bee7446b -- scripts/lib/
3475db07

$ git log --no-merges --format=%h 122701c5..bee7446b -- scripts/lib/
3475db07
```

Both path-limited counts are one. M-d survives this topology.

The fixture must establish that its merge appears in the exact path-limited query without `--no-merges`, with a different count when the flag is present.

## SHOULD

### S1. Malformed coverage markers can escape validation

**Change §§1, 2, 4, Acceptance M3**

The exact-format parser and proposed trigger leave malformed-marker handling underspecified.

For example, `<!-- covers:-->` has no globs and does not match the proposed trigger. A parser accepting only well-formed markers could also silently ignore it.

The trigger prototype produced:

```text
2:<!-- covers: -->
3:<!-- covers: bad -->
```

The first input, `<!-- covers:-->`, was missed.

Define malformed-marker detection separately from successful parsing and cover it in both Python and hook tests.

### S2. Existing BATS fixture can mask the intended failure

**Test 19, `scripts/tests/plugins/precommit_docs_check.bats:16–26`**

The fixture deliberately commits a stale generated block. Once the new trigger runs, that stale block independently causes failure, including for the matching-glob positive control.

Test 19 needs a current generated-block fixture before exercising coverage validation. Its negative assertion should identify the missing glob diagnostic.

The fixture also configures `core.hooksPath /dev/null`, so an ordinary successful fixture commit alone does not prove the hook passed.

### S3. The existing scrubber does not cover every token shape

**Change §5, Acceptance N3, `scripts/lib/webhook/redact.py:10–29`**

A read-only prototype using synthetic credential-shaped values returned:

```text
fix <redacted> <!channel> xoxb-123-456-EXAMPLE
```

The GitHub-shaped value was scrubbed. The Slack-shaped value survived. Escaping the angle brackets afterward does not remove that value.

N3 promises broader protection than test 6 and the existing scrubber establish. Specify the supported credential shapes and add a redaction regression case.

### S4. CLI behavior conflicts with the weekly and disabled contracts

**Change §§5–6, Acceptance N1/N5, E3**

With `K3DM_HERMES_DOCS_DRIFT_ENABLED=0`, the specified `docs-drift --post` path still runs Git and can post. Repeating the command twice can also post twice in one week because it deliberately leaves state unchanged.

Clarify whether N1 and N5 apply exclusively to scheduled polling or also govern manual invocations. E3 currently requires the manual override behavior.

### S5. A tracked but missing document can abort the poll

**Change §§5–6, `scripts/docs-regen.py:26`, `bin/k3dm-hermes:1158–1165`**

The existing `tracked_docs()` excludes missing files. The proposed `_covered_docs()` returns every indexed Markdown path.

With a tracked document deleted locally, `_read_doc()` can raise `FileNotFoundError`. Invalid UTF-8 can similarly raise `UnicodeDecodeError`. The specified error handling addresses Git failures without defining these document-read failures.

Specify the failure behavior and test that a damaged document cannot terminate unrelated Hermes processing.

## NIT

1. **Before You Start / Change §4** — The grep trigger is `.githooks/pre-commit:65`, not line 64.
2. **Regression tests** — `test_docs_regen.py` has nine test functions and **14 collected cases** because the marker-error test has six parameters.
3. **Proof / Change §3** — The supplied proof file does not record every listed glob individually. I independently confirmed the proposed paths exist, including 24 webhook files and four VectorDB manifests.

## Test and mutant assessment

| Mutants | Named tests | Assessment |
|---|---|---|
| M-a, M-b, M-c | 7, 9, 11 | Implementable offline for in-memory transitions |
| M-d | 12 | **Unreliable**, see B5 |
| M-e | 12 | Caught if unrelated commit is in the tested range |
| M-f | 4 | Boundary case sufficient |
| M-g, M-h | 6 | Sufficient for the specified GitHub token and Slack control example |
| M-i | 14, 19 | Python test sufficient. Hook fixture needs S2 |
| M-j | 10 | Sufficient if all Git-producing callbacks are instrumented |

Tests 1–18 are otherwise implementable offline with injected dependencies and isolated fixtures. Test 17 must distinguish the JSON portion of stdout from the subsequent human-readable digest and stub relay credential retrieval.

The missing module makes tests 1–13 fail at import on pre-fix code. That establishes absence of implementation, while the mutants provide the meaningful behavioral evidence.

The scope remains reasonable for one worker after resolving the blockers and expanding the Files table.

## Gate output

The dispatched review brief has no separate Rules section. Its read-only and blindness requirements govern this review. I ran the compatible checks.

```text
$ shellcheck .githooks/pre-commit
shellcheck exit 0

$ _agent_audit
audit exit 0

$ ruff check --no-cache scripts/docs-regen.py scripts/tests/bin/test_docs_regen.py bin/k3dm-hermes scripts/lib/hermes/{audit,slack,e2e_triage}.py scripts/tests/hermes
All checks passed!
ruff exit 0

$ git status --short
status exit 0
```

`_agent_audit` examines staged shell changes. There were none, so its success provides no additional hook validation.

**Not run:** `make test`, `make test-pytest`, full `make lint-python`, `make docs-check`, BATS, and mutation runs. The review brief prohibits edits, network activity, and reading the later spec or memory-bank contents. Repository-wide checks can traverse those excluded files. The proposed implementation and new tests are also absent.

No networked commands, Git staging, commits, pushes, or file edits were performed.

**Changed files: None.**