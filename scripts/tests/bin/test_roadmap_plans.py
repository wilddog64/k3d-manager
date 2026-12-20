import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
from roadmap_plans import normalize_version, release_sections, validate  # noqa: E402

TAGS = ["v1.0.0"]


def check(roadmap, plans=None, bugs=None, tags=TAGS):
    plans = plans or {}
    bugs = bugs or set()
    paths = set(plans) | set(bugs)
    return validate(roadmap, plans, paths, bugs, tags)


def plan(version, name="plan", extra=""):
    return f"docs/plans/{version}-{name}.md"


def roadmap(version="v1.2.0", entry="none", count=0, heading="Candidate milestone"):
    return f"### {heading} — {version}\n**Plans {version} ({count} of 5):** {entry}\n"


def test_versions_normalise():
    assert normalize_version("v2.2") == "v2.2.0"
    assert normalize_version("v2.7.x") == "v2.7.0"
    assert normalize_version("v1.63.0") == "v1.63.0"
    assert normalize_version("v2.x") is None
    errors, _ = check(roadmap("v1.2.0"), tags=["v1.2.0"])
    assert not errors
    errors, _ = check(roadmap("v1.2.0"), tags=["v1.3.0"])
    assert not errors


def test_release_heading_forms():
    forms = ["Candidate milestone", "Candidate milestones", "Candidate major", "Patch release"]
    for form in forms:
        assert "v1.2.0" in release_sections(roadmap(heading=form))
    assert "v2.0.0" in release_sections("### Candidate major — v2.0.0: X\n")
    assert "v2.2.0" in release_sections("### Candidate milestone — v2.2: X\n")
    assert "v2.7.0" in release_sections("### Candidate milestone — v2.7.x: X\n")
    assert not release_sections("### Candidate theme — v2.x: X\n")
    assert not release_sections("### Post-v3.0.0 candidate — X\n")
    section = release_sections("### Candidate milestone — v1.2.0\nbody\n## Later\n**Plans v1.2.0 (0 of 5):** none\n")
    assert section["v1.2.0"][0][1] == ["body"]
    doubled = roadmap() + "### Patch release — v1.2.0\n"
    errors, _ = check(doubled)
    assert any("exactly one" in e for e in errors)


def test_plans_line_rules():
    path = plan("v1.2.0")
    good = "[plan](plans/v1.2.0-plan.md)"
    assert any("Plans" in e for e in check("### Candidate milestone — v1.2.0\n")[0])
    errors, _ = check(roadmap(entry=good, count=1) + roadmap("v1.2.0", good, 1).split("\n", 1)[1], {path: "# plan"})
    assert any("exactly one" in e for e in errors)
    assert any("stale prefix" in e for e in check(roadmap("v1.3.0", good, 1), {path: "# plan"})[0])
    bad_version_line = "### Candidate milestone — v1.2.0\n**Plans v1.3.0 (0 of 5):** none\n"
    assert any("not named by heading" in e for e in check(bad_version_line)[0])
    assert any("count" in e for e in check(roadmap(entry=good, count=0), {path: "# plan"})[0])
    dup = "[plan](plans/v1.2.0-plan.md); [plan](plans/v1.2.0-plan.md)"
    assert any("duplicate" in e for e in check(roadmap(entry=dup, count=2), {path: "# plan"})[0])
    comma = "(unwritten) Alpha, beta"
    assert not check(roadmap(entry=comma, count=1))[0]
    anchored = "[plan](plans/v1.2.0-plan.md#part)"
    assert not check(roadmap(entry=anchored, count=1), {path: "# plan"})[0]
    six = "; ".join(f"(unwritten) P{i}" for i in range(6))
    assert any("at most 5" in e for e in check(roadmap(entry=six, count=6))[0])
    five = "; ".join(f"(unwritten) P{i}" for i in range(5))
    assert not check(roadmap(entry=five, count=5))[0]
    assert not check(roadmap())[0]


def test_two_version_heading_needs_a_line_per_version():
    text = "### Candidate milestones — v1.2.0 and v1.3.0\n**Plans v1.2.0 (0 of 5):** none\n"
    assert any("v1.3.0" in e and "Plans" in e for e in check(text)[0])


def test_unwritten_entries_count_but_need_no_file():
    assert not check(roadmap(entry="(unwritten) Work", count=1))[0]


def test_bad_plan_file_name():
    bad = "docs/plans/v1.2.0-Foo_bar.md"
    assert any("bad plan file name" in e for e in check(roadmap(), {bad: "# bad"})[0])
    bad_x = "docs/plans/v1.2.x-bad.md"
    assert any("bad plan file name" in e for e in check(roadmap("v1.2.0"), {bad_x: "# bad"})[0])
    closed = "docs/plans/v0.9.0-Foo_bar.md"
    assert not check(roadmap(), {closed: "# old"})[0]
    unversioned = "docs/plans/unversioned.md"
    assert not check(roadmap(), {unversioned: "# old"})[0]
    assert any("bad plan file name" in e for e in
               check(roadmap(entry="[bad](plans/unversioned.md)", count=1), {unversioned: "# bad"})[0])


def test_stale_prefix_on_plans_line_and_children():
    closed = "docs/plans/v0.9.0-closed.md"
    unversioned = "docs/plans/unversioned.md"
    for bad in (closed, unversioned):
        label = Path(bad).name
        entry = f"[plan](plans/{label})"
        errors, _ = check(roadmap(entry=entry, count=1), {bad: "# plan"})
        assert any("stale prefix" in e for e in errors)
    good_entry = "[plan](plans/v1.2.0-good.md)"
    assert not check(roadmap(entry=good_entry, count=1), {"docs/plans/v1.2.0-good.md": "# plan"})[0]
    parent, child = "docs/plans/v1.2.0-parent.md", "docs/plans/v1.3.0-child.md"
    errors, _ = check(roadmap(entry="[p](plans/v1.2.0-parent.md)", count=1),
                      {parent: "# parent", child: "**Parent:** [p](v1.2.0-parent.md)"})
    assert any("stale prefix" in e for e in errors)


def test_child_forms():
    parent = "docs/plans/v1.2.0-parent.md"
    text = roadmap(entry="[p](plans/v1.2.0-parent.md)", count=1)
    for field in ("Parent", "Parent plan", "Parents"):
        child = "docs/plans/unversioned-child.md"
        grandchild = "docs/plans/unversioned-grandchild.md"
        plans = {parent: "# parent", child: f"**{field}:** [p](v1.2.0-parent.md)",
                 grandchild: f"**Parent:** [c]({child.rsplit('/', 1)[1]})"}
        errors, membership = check(text, plans)
        assert not errors, errors
        assert membership[child] == membership[grandchild] == "v1.2.0"
    status_child = "docs/plans/unversioned-status-child.md"
    legacy = "docs/plans/v1.2.0-legacy.md"
    errors, membership = check(text, {parent: "# parent", status_child:
        "**Status:** SPEC child of [parent](v1.2.0-parent.md)", legacy:
        "**Release:** v1.2.0 plan 1 part A"})
    assert not errors
    assert membership[status_child] == "v1.2.0" and membership[legacy] == "v1.2.0"
    backlog_parent, backlog_child = "docs/plans/v1.4.0-future.md", "docs/plans/unversioned-future-child.md"
    backroad = roadmap() + "### Ordered backlog\n[future](plans/v1.4.0-future.md)\n"
    errors, membership = check(backroad, {backlog_parent: "# future", backlog_child:
                                         "**Parent:** [future](v1.4.0-future.md)"})
    assert not errors and membership[backlog_child] == "backlog"
    orphan = "docs/plans/v1.2.0-orphan-child.md"
    assert any("orphan" in e for e in check(text, {parent: "# parent", orphan:
                                                      "**Parent:** [missing](v1.2.0-missing.md)"})[0])
    wrong = "docs/plans/v1.3.0-versioned-child.md"
    assert any("stale prefix" in e for e in check(text, {parent: "# parent", wrong:
                                                            "**Parent:** [p](v1.2.0-parent.md)"})[0])


def test_backlog_membership():
    closed = "docs/plans/v0.9.0-old.md"
    discarded = "docs/plans/v0.8.0-discarded.md"
    text = roadmap() + "### Ordered backlog\n~~[discard](plans/v0.8.0-discarded.md) trailing~~\n[old](plans/v0.9.0-old.md)\n"
    errors, membership = check(text, {closed: "# old", discarded: "# discarded"})
    assert not errors and membership[closed] == "backlog"
    both = roadmap(entry="[old](plans/v0.9.0-old.md)", count=1) + "### Ordered backlog\n[old](plans/v0.9.0-old.md)\n"
    assert any("also in backlog" in e for e in check(both, {closed: "# old"})[0])


def test_fixes_header():
    patch = "docs/plans/v1.2.1-fix.md"
    bug1, bug2 = "docs/bugs/one.md", "docs/bugs/two.md"
    assert any("requires **Fixes:**" in e for e in check(roadmap(), {patch: "# fix"})[0])
    assert any("existing bug" in e for e in check(roadmap(), {patch: "**Fixes:** docs/bugs/missing.md"})[0])
    errors, membership = check(roadmap(), {patch: "**Fixes:** docs/bugs/one.md, docs/bugs/two.md"},
                               {bug1, bug2})
    assert not errors and membership[patch] == "fix"
    body = "# Fix\n## Body\n**Fixes:** docs/bugs/one.md"
    assert any("requires **Fixes:**" in e for e in check(roadmap(), {patch: body}, {bug1})[0])


def test_orphan_plan_file():
    path = "docs/plans/v1.2.0-orphan.md"
    assert any("orphan" in e for e in check(roadmap(), {path: "# orphan"})[0])
    assert not check(roadmap(entry="[p](plans/v1.2.0-orphan.md)", count=1), {path: "# p"})[0]
    assert not check(roadmap(), {"docs/plans/v0.9.0-historical.md": "# history"})[0]
    assert not check(roadmap(), {"docs/plans/v1.2.0-backlog.md": "# backlog"},
                     tags=["v1.3.0"])[0]


def test_every_roadmap_plans_link_resolves():
    text = roadmap() + "[missing](plans/v1.2.0-missing.md#x)\n"
    assert any("missing roadmap plan link" in e for e in check(text)[0])


def test_no_tags_fails_loudly():
    assert check(roadmap(), tags=[])[0] == ["no release tags: fetch tags (fetch-depth 0)"]
