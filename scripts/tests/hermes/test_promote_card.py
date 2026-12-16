"""Slack-card rendering tests with a fixed clock."""
import importlib.machinery
import importlib.util
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
loader = importlib.machinery.SourceFileLoader("promote_card_test", str(ROOT / "scripts/lib/hermes/promote_card.py"))
spec = importlib.util.spec_from_loader("promote_card_test", loader)
promote_card_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(promote_card_module)

APPROVAL = "p1765800000-1234abcd"
NONCE = "0123456789abcdef"
CHECK = "ABCD"
SHA = "a" * 40
NOW = 1797372000


@pytest.fixture
def card(tmp_path):
    scratch_home = tmp_path / "home"
    scratch_home.mkdir()
    assert scratch_home.is_dir()
    return lambda facts: promote_card_module.promote_card(APPROVAL, NONCE, CHECK, NOW + 900, SHA, facts, NOW)


def test_card_fields(card):
    text, blocks = card({"branch": "k3d-manager-v1.51.0", "subject": "Release", "ahead": ["a", "b"], "ahead_count": 4})
    assert "Promote request" in text and SHA[:7] in text and SHA in text
    assert "Branch: k3d-manager-v1.51.0" in text and "Subject: Release" in text
    assert "and 2 more" in text and "Expires" in text and CHECK in text
    assert "After Approve" in text and "10 s" in text and "/hermes-auth" not in text
    assert blocks[0]["type"] == "section"


def test_card_buttons(card):
    text, blocks = card({"branch": "k3d-manager-v1.51.0", "subject": "Release", "ahead": [], "ahead_count": 0})
    actions = [block for block in blocks if block["type"] == "actions"]
    assert len(actions) == 1 and actions[0]["block_id"] == APPROVAL
    approve, deny = actions[0]["elements"]
    assert approve["action_id"] == "hermes_approve" and approve["style"] == "primary"
    assert approve["confirm"]["title"]["text"] == "Approve promote?"
    assert deny["action_id"] == "hermes_deny" and deny["style"] == "danger"
    assert approve["value"] == deny["value"] == f"{APPROVAL}|{NONCE}"
    assert NONCE not in text


def test_card_escapes_untrusted_text(card):
    plain = card({"branch": "k3d-manager-v1.51.0", "subject": "plain", "ahead": [], "ahead_count": 0})[0]
    assert "Subject: plain" in plain
    text = card({"branch": "k3d-manager-v1.51.0", "subject": "<!channel> <@U123|x> &", "ahead": [], "ahead_count": 0})[0]
    assert "&lt;!channel&gt; &lt;@U123|x&gt; &amp;" in text
    text = card({"branch": "k3d-manager-v1.51.0", "subject": "x" * 119 + "&" + "y" * 180, "ahead": [], "ahead_count": 0})[0]
    assert "x" * 119 + "&amp;" in text and "&am\n" not in text
    text = card({"branch": "k3d-manager-v1.51.0", "subject": "one`two\x01", "ahead": [], "ahead_count": 0})[0]
    subject = next(line for line in text.splitlines() if line.startswith("Subject:"))
    assert "`" not in subject and "\x01" not in subject


def test_card_size_cap(card):
    text, _ = card({"branch": "k3d-manager-v1.51.0", "subject": "&" * 120,
                    "ahead": ["&" * 120 for _ in range(5)], "ahead_count": 8})
    assert len(text) < 2900
    ahead_lines = [line for line in text.splitlines() if line.startswith("Ahead:")]
    remainder = int(next(line for line in text.splitlines() if line.endswith("more")).split()[1])
    assert len(ahead_lines) + remainder == 8
