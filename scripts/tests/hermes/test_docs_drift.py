from datetime import datetime
import subprocess
import importlib.machinery
import importlib.util
from pathlib import Path

import pytest

from hermes import docs_drift

ROOT = Path(__file__).resolve().parents[3]
_loader = importlib.machinery.SourceFileLoader('docs_regen_test_module', str(ROOT / 'scripts/docs-regen.py'))
_spec = importlib.util.spec_from_loader(_loader.name, _loader)
docs_regen = importlib.util.module_from_spec(_spec)
_loader.exec_module(docs_regen)


def test_parse_covers_first_line_after_h1():
    assert docs_drift.parse_covers('# Title\n\n<!-- covers: src/** -->\n') == ['src/**']
    for text in ('# T\n\ntext\n<!-- covers: x -->', 'text\n<!-- covers: x -->', '<!-- covers: x -->'):
        with pytest.raises(ValueError):
            docs_drift.parse_covers(text)
    assert docs_drift.parse_covers('# T\n\ntext\n') is None


def test_threshold_from_env():
    assert docs_drift.threshold_from_env({}) == 10
    assert docs_drift.threshold_from_env({'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': '0'}) == 0
    assert docs_drift.threshold_from_env({'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': '25'}) == 25
    for value in ('abc', '-3', ''):
        assert docs_drift.threshold_from_env({'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': value}) == 10


def test_iso_week_uses_iso_year():
    assert docs_drift.iso_week(datetime(2026, 12, 31)) == '2026-W53'
    assert docs_drift.iso_week(datetime(2027, 1, 1)) == '2026-W53'
    assert docs_drift.iso_week(datetime(2027, 1, 4)) == '2027-W01'


@pytest.mark.parametrize('text', [
    '# T\n\n<!-- covers: a b -->',
    '# T\r\n\r\n<!-- covers: a b -->',
    '# T\n\n<!-- covers: a b --> ',
    '# T\n\n<!-- covers: a\tb -->',
    '# T\n\n<!-- covers: a  b -->',
    '```\n# Fake\n```\n# T\n\n<!-- covers: a -->',
    '# T\n\n```\n<!-- covers: a -->\n```',
    '# T\n\ntext\n<!-- covers: a -->',
    'no H1 here\n\n',
])
def test_parsers_agree(text):
    regen, errors = docs_regen.parse_covers(text)
    try:
        drift = docs_drift.parse_covers(text)
    except ValueError:
        drift = None
    regen_value = regen[0][1] if regen and not errors else None
    assert drift == regen_value


def test_parsers_agree_on_real_covered_docs():
    for doc in ('webhook-server.md', 'cloud-bridge.md', 'vector-store.md', 'hermes-phase1-monitoring-scope.md'):
        rel = f'docs/architecture/{doc}'
        text = (ROOT / rel).read_text()
        assert docs_drift.parse_covers(text) == docs_regen.parse_covers(text)[0][0][1]


def test_drift_report_argv_and_counts():
    calls = []
    def git(args):
        calls.append(args)
        return 'abc123 2026-01-01' if len(calls) == 1 else '123 fix one\n456 fix two\n'
    rows = docs_drift.drift_report(git, ['covered.md', 'plain.md'],
        lambda doc: '# T\n\n<!-- covers: src/** -->' if doc == 'covered.md' else '# Plain\n')
    assert rows[0]['commits'] == 2 and rows[0]['subjects'] == ['123 fix one', '456 fix two']
    assert '--no-merges' in calls[1] and 'abc123..HEAD' in calls[1]
    assert calls[1][calls[1].index('--') + 1:] == ['src/**']
    assert len(calls) == 2


def test_drift_report_real_git(tmp_path):
    root = tmp_path / 'repo'
    root.mkdir()
    def git(*args):
        return subprocess.run(['git', '-C', str(root), *args], check=True,
                              capture_output=True, text=True).stdout
    git('init', '-q')
    git('config', 'user.email', 'test@example.invalid')
    git('config', 'user.name', 'test')
    (root / 'docs').mkdir(); (root / 'src').mkdir()
    (root / 'docs/d.md').write_text('# D\n\n<!-- covers: src/** -->\n')
    (root / 'src/a').write_text('base')
    git('add', '.'); git('commit', '-qm', 'base')
    base = git('rev-parse', 'HEAD').strip()
    main_branch = git('branch', '--show-current').strip()
    git('checkout', '-qb', 'side')
    (root / 'src/b').write_text('side')
    git('add', 'src/b')
    git('commit', '-qam', 'side src')
    git('checkout', '-q', main_branch)
    (root / 'src/c').write_text('main')
    git('add', 'src/c')
    git('commit', '-qam', 'main src')
    (root / 'other').write_text('other')
    git('add', 'other'); git('commit', '-qm', 'other path')
    git('merge', '--no-ff', '-m', 'merge side', 'side')
    assert git('rev-parse', 'HEAD').strip() != base
    rows = docs_drift.drift_report(lambda args: git(*args), ['docs/d.md'],
                                   lambda doc: (root / doc).read_text())
    assert rows[0]['commits'] == 2
    without = git('log', '--format=%h %s', f'{base}..HEAD', '--', 'src/**')
    assert len(without.splitlines()) == 3


def test_render_digest_threshold_boundary_and_order():
    rows = [{'doc': 'z.md', 'commits': 3, 'last_edited': '2026-01-01', 'subjects': []},
            {'doc': 'a.md', 'commits': 4, 'last_edited': '2026-01-02', 'subjects': []},
            {'doc': 'b.md', 'commits': 2, 'last_edited': '2026-01-03', 'subjects': []}]
    digest = docs_drift.render_digest(rows, 3, '2026-W50')
    assert digest.index('a.md') < digest.index('z.md') and '2 docs' in digest
    assert docs_drift.render_digest(rows, 5, '2026-W50') is None


def test_render_digest_caps_subjects_at_five():
    row = {'doc': 'a', 'commits': 7, 'last_edited': 'd', 'subjects': [str(i) for i in range(7)]}
    assert '\n    4' in docs_drift.render_digest([row], 0, 'w')
    assert '\n    5' not in docs_drift.render_digest([row], 0, 'w')


def test_render_digest_redacts_and_escapes():
    row = {'doc': 'a&b', 'commits': 1, 'last_edited': 'd', 'subjects': ['ghp_abcdefghijk1234567890', '<!channel> & plain']}
    digest = docs_drift.render_digest([row], 0, 'w')
    assert 'ghp_abcdefghijk1234567890' not in digest and '&lt;redacted&gt;' in digest
    assert '&lt;!channel&gt; &amp; plain' in digest and 'a&amp;b' in digest


def test_weekly_advisory_once_per_week():
    state, posts, calls = {}, [], []
    def git(args):
        calls.append(args); return 'abc 2026-01-01' if calls[-1][1] == '-1' else 'x subject'
    read = lambda _: '# T\n\n<!-- covers: src/** -->'
    post = lambda text: posts.append(text) or True
    env = {'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': '0'}
    assert docs_drift.weekly_docs_drift_advisory(git, read, lambda: ['d'], state, '2026-W01', env, post) == 'posted'
    before = len(calls)
    assert docs_drift.weekly_docs_drift_advisory(git, read, lambda: ['d'], state, '2026-W01', env, post) == 'already'
    assert len(calls) == before and len(posts) == 1
    assert docs_drift.weekly_docs_drift_advisory(git, read, lambda: ['d'], state, '2026-W02', env, post) == 'posted'


def test_weekly_advisory_quiet_week_stamps():
    state, posts = {}, []
    assert docs_drift.weekly_docs_drift_advisory(lambda _: '',
        lambda _: '# no cover', lambda: ['d'], state, 'w', {}, lambda text: posts.append(text) or True) == 'quiet'
    assert state['last_docs_drift_week'] == 'w'
    assert posts == []


def test_weekly_advisory_post_failure_not_stamped():
    git = lambda args: 'abc 2026-01-01' if args[1] == '-1' else 'x subject'
    args = (git, lambda _: '# T\n\n<!-- covers: src/** -->', lambda: ['d'])
    state = {}
    env = {'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': '0'}
    assert docs_drift.weekly_docs_drift_advisory(*args, state, 'w', env, lambda _: False) == 'post_failed'
    assert 'last_docs_drift_week' not in state
    assert docs_drift.weekly_docs_drift_advisory(*args, state, 'w', env, lambda _: True) == 'posted'


def test_weekly_advisory_disabled():
    state = {'a': 1}; calls = []
    assert docs_drift.weekly_docs_drift_advisory(lambda a: calls.append(a), lambda _: '', lambda: [], state, 'w', {'K3DM_HERMES_DOCS_DRIFT_ENABLED': '0'}, lambda _: True) == 'disabled'
    assert not calls and state == {'a': 1}
    posts = []
    def git(args):
        return 'abc123 2026-01-01' if args[1] == '-1' else 'def456 covered change'
    status = docs_drift.weekly_docs_drift_advisory(
        git, lambda _: '# T\n\n<!-- covers: src/** -->', lambda: ['d'], {}, 'w',
        {'K3DM_HERMES_DOCS_DRIFT_ENABLED': '1', 'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': '0'},
        lambda text: posts.append(text) or True)
    assert status == 'posted' and len(posts) == 1


# agent-audit: allow assert-removed test 11 rewritten to the spec's three cases (stronger asserts); stray iso_week assert lives in test 18
@pytest.mark.parametrize('failure', ['git', 'read_text', 'malformed_git_output'])
def test_weekly_advisory_errors_record_warning_and_never_raise(failure):
    state, posts = {}, []

    def git(args):
        if failure == 'git':
            raise subprocess.CalledProcessError(1, 'git')
        if failure == 'malformed_git_output':
            return 'only-one-field'
        return 'abc123 2026-01-01'

    def read_text(_doc):
        if failure == 'read_text':
            raise UnicodeDecodeError('utf-8', b'\xff', 0, 1, 'invalid start byte')
        return '# T\n\n<!-- covers: src/** -->'

    post = lambda text: posts.append(text) or True
    assert docs_drift.weekly_docs_drift_advisory(
        git, read_text, lambda: ['d'], state, 'error-week',
        {'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': '0'}, post) == 'error'
    assert state.get('docs_drift_warning')
    assert 'last_docs_drift_week' not in state and posts == []

    assert docs_drift.weekly_docs_drift_advisory(
        lambda _args: '', lambda _doc: '# T without covers', lambda: ['d'], state,
        'quiet-week', {}, post) == 'quiet'
    assert state['last_docs_drift_week'] == 'quiet-week'
    assert 'docs_drift_warning' not in state and posts == []

    state['docs_drift_warning'] = 'PreviousError'
    def good_git(args):
        return 'abc123 2026-01-01' if args[1] == '-1' else 'def456 covered change'
    assert docs_drift.weekly_docs_drift_advisory(
        good_git, lambda _doc: '# T\n\n<!-- covers: src/** -->', lambda: ['d'],
        state, 'posted-week', {'K3DM_HERMES_DOCS_DRIFT_THRESHOLD': '0'}, post) == 'posted'
    assert state['last_docs_drift_week'] == 'posted-week'
    assert 'docs_drift_warning' not in state and len(posts) == 1
