import re
import subprocess
from pathlib import Path
from urllib.parse import unquote, urlsplit

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[3]
CONFIG = ROOT / 'scripts/etc/cloudflared/config.yml'
GRAFANA = ['/', '/api/health', '/d/abc', '/d/abc/metrics', '/metricsfoo', '/metrics%0a']
KEYCLOAK = ['/', '/realms/shopping-cart', '/realms/shopping-cart/protocol/openid-connect/token', '/health/ready', '/admin/master/console/']
BLOCK_G = ['/metrics', '/metrics/', '/metrics?x=1', '/%6detrics', '/metrics%2f', '//metrics', '/./metrics', '/a/../metrics']
BLOCK_K = ['/x/../y', '/realms/../health', '/METRICS', '/metrics;x', '/x/..;/metrics', '/metrics', '//metrics', '///metrics', '/./metrics', '/metrics/', '/metrics/foo', '/x/../metrics', '/realms/../metrics', '/x/./../metrics', '/%2e%2e/metrics', '/x/%2e%2e/metrics', '/%2e/metrics']


def go_pattern(pattern):
    assert not re.search(r'\(\?(?:[=!]|<[=!])|\\[1-9]', pattern)
    result = []
    escaped = False
    in_class = False
    for char in pattern:
        if not escaped and char == '[':
            in_class = True
        elif not escaped and char == ']':
            in_class = False
        result.append(r'\Z' if char == '$' and not escaped and not in_class else char)
        if char == '\\':
            escaped = not escaped
        else:
            escaped = False
    return ''.join(result)


def cases():
    for host, allowed, blocked in [('grafana', GRAFANA, BLOCK_G), ('keycloak', KEYCLOAK, BLOCK_K)]:
        for path in allowed + blocked:
            yield host + '.3ai-talk.org', path, path in blocked


@pytest.mark.parametrize('host,path,blocked', list(cases()))
def test_metrics_paths_are_blocked_before_origin_rules(host, path, blocked):
    rules = yaml.safe_load(CONFIG.read_text())['ingress']
    for rule in rules:
        if 'path' in rule:
            go_pattern(rule['path'])
    origin = next(r['service'] for r in rules if r.get('hostname') == host and 'path' not in r)
    decoded = unquote(urlsplit('https://' + host + path).path)
    match = next(r for r in rules if r.get('hostname') == host and ('path' not in r or re.search(go_pattern(r['path']), decoded)))
    assert match['service'] == ('http_status:404' if blocked else origin), (host, path)


def test_cloudflared_agrees_when_installed():
    import shutil
    resolved = shutil.which('cloudflared')
    if not resolved:
        pytest.skip('cloudflared is not installed')
    if 'k3dm-tripwire.' in resolved:
        pytest.skip('cloudflared is replaced by the test tripwire shim')
    rules = yaml.safe_load(CONFIG.read_text())['ingress']
    for host, path, blocked in cases():
        origin = next(r['service'] for r in rules if r.get('hostname') == host and 'path' not in r)
        result = subprocess.run(['cloudflared', 'tunnel', '--config', str(CONFIG), 'ingress', 'rule', 'https://' + host + path], capture_output=True, text=True, check=True)
        assert ('http_status:404' if blocked else origin) in result.stdout + result.stderr


def test_renderer_keeps_the_deny_rules(tmp_path):
    original = yaml.safe_load(CONFIG.read_text())['ingress']
    for provider in ('k3d', 'k3s-hostinger', 'k3s-aws'):
        for fixture in (False, True):
            table = tmp_path / 'origins.tsv'
            table.write_text((ROOT / 'scripts/etc/cloudflared/origins.tsv').read_text() + (''.join(f'{host}.3ai-talk.org\t{provider}\thttp://fixture-{host}:1234\n' for host in ('grafana', 'keycloak')) if fixture else ''))
            result = subprocess.run(['bash', '-c', 'source scripts/lib/cloudflared_render.sh; _hub_recovery_render_cloudflared_config "$1" "$2" "$3"', '_', provider, str(CONFIG), str(table)], cwd=ROOT, capture_output=True, text=True, check=True)
            rules = yaml.safe_load(result.stdout)['ingress']
            assert rules[:2] == original[:2]
            assert [r['service'] for r in rules[:2]] == ['http_status:404'] * 2
            assert next(r['service'] for r in rules if r.get('hostname') == 'argocd.3ai-talk.org') == next(r['service'] for r in original if r.get('hostname') == 'argocd.3ai-talk.org')
            if fixture:
                for host in ('grafana', 'keycloak'):
                    assert next(r['service'] for r in rules if r.get('hostname') == host + '.3ai-talk.org' and 'path' not in r) == f'http://fixture-{host}:1234'


def test_template_has_keycloak_deny():
    text = (ROOT / 'scripts/etc/cloudflared-config.yml.tmpl').read_text()
    assert 'ingress:\n  - hostname: keycloak.${CLOUDFLARE_DOMAIN}\n    path: (?i)(^|/)metrics(/|;|$)|(^|/)\\.\\.(/|;|$)\n    service: http_status:404\n' in text
