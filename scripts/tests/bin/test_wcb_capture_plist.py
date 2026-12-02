"""Tests for capture-sshd.plist template."""
import plistlib
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
TEMPLATE_PATH = REPO / 'scripts' / 'lib' / 'wcb_capture' / 'templates' / 'capture-sshd.plist'


def test_capture_sshd_plist_render(tmp_path):
    assert tmp_path.is_absolute()
    template = TEMPLATE_PATH.read_text()
    rendered = template.replace('{root}', str(tmp_path))
    parsed = plistlib.loads(rendered.encode('utf-8'))

    # Expected ProgramArguments list comes from real capture:
    # docs/captures/2026-11-19-web-console/c17a-before.txt:11 (m4-air, 2026-11-19)
    expected_args = ['/usr/sbin/sshd', '-D', '-e', '-f', str(tmp_path / 'sshd_config')]
    assert parsed['ProgramArguments'] == expected_args
    assert parsed['StandardErrorPath'] == str(tmp_path / 'sshd.log')
    assert parsed['Label'] == 'com.k3d-manager.capture-sshd'
    assert parsed['RunAtLoad'] is True
    assert set(parsed) == {'Label', 'ProgramArguments', 'RunAtLoad', 'StandardErrorPath'}
