"""The hook that loads a handoff after /clear: each agent gets its own, and never the one of another agent."""
import json
import os
import subprocess
from pathlib import Path

import pytest

HOOK = Path(__file__).resolve().parents[3] / ".claude/hooks/handoff-on-clear.sh"


@pytest.fixture
def places(tmp_path):
    project, home = tmp_path / "project", tmp_path / "home"
    (project / "memory-bank").mkdir(parents=True)
    (project / "memory-bank/activeContext.md").write_text("# Context\n\n## Handoff one\nTEXT-OF-K3DM\n\n## Log\nold\n")
    for name in ("seccheck", "other"):
        folder = home / ".local/share/agent-handoff" / name
        folder.mkdir(parents=True)
        (folder / "current.md").write_text(f"TEXT-OF-{name.upper()}\n")
    return project, home


def loaded(places, agent=None):
    project, home = places
    env = {"HOME": str(home), "CLAUDE_PROJECT_DIR": str(project), "PATH": os.environ["PATH"]}
    if agent is not None:
        env["K3DM_AGENT"] = agent
    done = subprocess.run(["/bin/bash", str(HOOK)], env=env, cwd=project, input="{}", capture_output=True, text=True, check=True)
    return json.loads(done.stdout)["hookSpecificOutput"]["additionalContext"]


@pytest.mark.parametrize("agent", [None, "", "k3dm"])
def test_without_a_name_the_repository_handoff_is_loaded(places, agent):
    text = loaded(places, agent)
    assert "TEXT-OF-K3DM" in text and "SECCHECK" not in text and "OTHER" not in text


def test_a_named_agent_gets_only_its_own_handoff(places):
    text = loaded(places, "seccheck")
    assert "TEXT-OF-SECCHECK" in text and "TEXT-OF-K3DM" not in text and "OTHER" not in text


def test_a_named_agent_without_a_handoff_does_not_get_another_one(places):
    text = loaded(places, "new-agent")
    assert "There is no handoff of yours" in text and "TEXT-OF" not in text


@pytest.mark.parametrize("agent", ["../seccheck", "seccheck/../other", "A", "x" * 33, "a b"])
def test_a_bad_name_loads_nothing(places, agent):
    text = loaded(places, agent)
    assert "not a valid agent name" in text and "TEXT-OF" not in text


def test_a_long_handoff_is_cut_and_names_the_file(places):
    path = places[1] / ".local/share/agent-handoff/seccheck/current.md"
    path.write_text("a" * 9000 + "THE-END")
    text = loaded(places, "seccheck")
    assert "THE-END" not in text and f"read {path} for the rest" in text and len(text) < 10000
