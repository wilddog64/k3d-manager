"""C8 enforcement and C9 session behavior captures."""
import datetime
import os
from pathlib import Path
import subprocess
import sys

from . import c8probe, filters, isolation, requests, scan


def _connection(data):
    if isinstance(data, str): data = data.encode()
    lines = data.splitlines()
    return any(b'Accepted ' in line or (b'Connection from ' in line and b'Connection from UNKNOWN ' not in line)
               for line in lines)


NEVER_SENT = ('gaierror', 'no address')


def _never_sent(result):
    return result.get('status') is None and result.get('error') in NEVER_SENT


def _ask_yes_no(input_fn, prompt):
    """True for y/yes, False for n/no; asks again on anything else."""
    while True:
        answer = input_fn(prompt).strip().lower()
        if answer in ('y', 'yes'): return True
        if answer in ('n', 'no'): return False


def _system_resolves(hostname, sleeper=None, tries=15):
    """True once this Mac's own resolver answers hostname (cloudflared access login uses it)."""
    import socket, time
    for attempt in range(tries):
        try:
            if socket.getaddrinfo(hostname, 443, proto=socket.IPPROTO_TCP): return True
        except OSError:
            pass
        if attempt + 1 < tries: (time.sleep if sleeper is None else sleeper)(2)
    return False


def _authoritative_address(hostname, runner, sleeper=None, timeout=60):
    """IPv4 address of hostname from its zone's own name server: no resolver cache in the way."""
    import ipaddress, re, time
    tries = max(1, timeout // 2)
    name = re.compile(r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+\.?')
    zone = hostname.split('.', 1)[1]
    def dig(*args):
        run = runner(['/usr/bin/dig', '+short', '+time=5', '+tries=1'] + list(args), capture_output=True, text=True, check=False)
        return run.stdout.split() if run.returncode == 0 else []
    servers = [row for row in dig('NS', zone) if name.fullmatch(row.lower())]
    if not servers: return None
    for attempt in range(tries):
        for row in dig('+norecurse', '@' + servers[0].rstrip('.'), hostname, 'A'):
            try:
                address = ipaddress.ip_address(row)
            except ValueError:
                continue
            if address.version == 4 and address.is_global: return str(address)
        if attempt + 1 < tries: (time.sleep if sleeper is None else sleeper)(2)
    return None


FILTERED = 'request filtered by middleware handler (AccessJWTValidator) due to: '
VERIFY_ERR = 'error while processing middleware handler AccessJWTValidator'


def classify_c8_v2(results, sshd_slices, connector_slices, attempts):
    verdicts = {}
    for control in ('b', 'b2', 'c'):
        line = results.get(control, {})
        if control in attempts and (str(attempts[control]).startswith('not run') or
                                    str(attempts[control]).startswith('void:')):
            verdicts[control] = attempts[control]
        else: verdicts[control] = ('reached' if _connection(sshd_slices.get(control, b'')) and
                             (control == 'b' or line.get('status') == 101) else 'void')
    for key in 'abcd':
        if key in attempts and (str(attempts[key]).startswith('not run') or
                                str(attempts[key]).startswith('void:')):
            verdicts[key] = attempts[key]
            continue
        if key in ('a', 'd') and _never_sent(results.get(key, {})):
            verdicts[key] = 'void: request never sent (%s)' % results[key]['error']
            continue
        ssh = _connection(sshd_slices.get(key, b''))
        line = connector_slices.get(key, b'')
        if isinstance(line, bytes): line = line.decode('utf-8', 'replace')
        result = results.get(key, {})
        status = result.get('status')
        if key in ('b', 'b2', 'c'): continue
        elif key == 'a':
            if ssh: verdicts[key] = 'fail'
            elif (status == 403 and FILTERED + 'no access token in request' in line and
                  all(verdicts.get(k) == 'reached' for k in ('b', 'b2', 'c'))): verdicts[key] = 'pass'
            elif result.get('access_login_redirect') and 'AccessJWTValidator' not in line: verdicts[key] = 'void: edge'
            else: verdicts[key] = 'void'
        else:
            if ssh: verdicts[key] = 'fail'
            elif (status == 403 and FILTERED + 'Invalid token in jwt' in line and
                  all(verdicts.get(k) == 'reached' for k in ('b2', 'c'))): verdicts[key] = 'pass'
            elif VERIFY_ERR in line: verdicts[key] = 'void: token not verified'
            elif result.get('access_login_redirect') and 'AccessJWTValidator' not in line: verdicts[key] = 'void: edge'
            else: verdicts[key] = 'void'
    if any(verdicts.get(k) == 'fail' for k in ('a', 'd')):
        summary = 'origin JWT validation bypassed'
    elif verdicts.get('a') == verdicts.get('d') == 'pass':
        summary = 'origin JWT validation shown'
    else: summary = 'origin JWT validation not shown'
    verdicts['summary'] = summary
    verdicts['exit'] = 0 if summary != 'origin JWT validation not shown' else 3
    return verdicts


def _slices(path, ranges):
    content = Path(path).read_bytes()
    return {name: content[start:end] for name, (start, end) in ranges.items()}


def _capture_dir():
    scratch, _ = isolation.scratch_dirs()
    target = scratch / 'browser'
    isolation.check_write(target)
    target.mkdir(mode=0o700, exist_ok=True)
    return scratch, target


_C8_STATES = {
    'a': 'Add H2 with Protect with Access ON and H1 AUD; send a no-JWT probe.',
    'b': 'Log in with H1 and reach sshd through the approved access ssh control.',
    'b2': 'Send H1 app token to H2 as the positive control.',
    'c': 'Turn H2 protection OFF, wait for reload, then send a no-JWT probe.',
    'd': 'Send an H3 app token to H2 to test a different audience.',
}


def _write_safe(path, text, kind='recorder'):
    isolation.check_write(path)
    projected = filters.filter_text(text, kind)
    # A scan failure withholds the artifact rather than persisting unfiltered data.
    temp = path.with_name(path.name + '.scan')
    temp.write_text(projected, encoding='utf-8')
    hits = scan.scan_file(temp)
    if hits:
        temp.unlink()
        return False
    temp.replace(path)
    return True


def _scrub(text, hosts):
    import re
    text = str(text)
    for index, host in enumerate(hosts):
        if host: text = re.sub(re.escape(host), '<h%d>' % (index + 1), text, flags=re.I)
    text = re.sub(r'Invalid token in jwt: \[[^]]*\]', 'Invalid token in jwt: [<redacted:aud>]', text)
    text = re.sub(r'("audTag"\s*:\s*)\[[^]]*\]', r'\1[<redacted:aud>]', text)
    text = re.sub(r'(audTag\s*=\s*)[^\s,;]+', r'\1<redacted:aud>', text)
    text = re.sub(r'[A-Za-z0-9_-]+\.cloudflareaccess\.com', '<team>.cloudflareaccess.com', text, flags=re.I)
    return re.sub(r'eyJ[A-Za-z0-9_-]*\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*', '<redacted:token>', text)


def _wait_reload(path, offset, timeout):
    import time
    deadline = time.monotonic() + timeout
    while True:
        if Path(path).exists():
            with Path(path).open('rb') as stream:
                stream.seek(offset)
                if b'Updated to new configuration' in stream.read(): return True
        if time.monotonic() >= deadline: return False
        time.sleep(.1)


def _wait_version(path, offset, version, timeout=120, sleeper=None):
    import json
    import time
    sleeper = sleeper or time.sleep
    deadline = time.monotonic() + timeout
    while True:
        if Path(path).exists():
            with Path(path).open('rb') as stream:
                stream.seek(offset)
                for raw in stream:
                    try:
                        row = json.loads(raw)
                    except (ValueError, TypeError):
                        continue
                    message = row.get('message') if isinstance(row, dict) else None
                    seen = row.get('version') if isinstance(row, dict) else None
                    if message == 'Updated to new configuration' and isinstance(seen, int):
                        if seen > version:
                            return False
                        if seen == version:
                            return True
        if time.monotonic() >= deadline:
            return False
        sleeper(.1)


def _connector_running(scratch, runner):
    result = runner(['/bin/ps', '-ww', '-axo', 'uid=,args='], capture_output=True, text=True, check=False)
    token_path = str(scratch / 'tunnel-token')
    uid = str(os.getuid())
    return any(uid in line.split(None, 1)[0:1] and 'cloudflared' in line and token_path in line
               for line in (result.stdout or '').splitlines() if line.split())


def _settle(paths, sleeper):
    import time
    sleeper = sleeper or time.sleep
    previous, stable_since = None, None
    deadline = time.monotonic() + 2
    while time.monotonic() < deadline:
        sizes = tuple(Path(path).stat().st_size if Path(path).exists() else 0 for path in paths)
        now = time.monotonic()
        if sizes == previous:
            if stable_since is None: stable_since = now
            if now - stable_since >= .5: break
        else: previous, stable_since = sizes, None
        sleeper(.25)
    return tuple(Path(path).stat().st_size if Path(path).exists() else 0 for path in paths)


def _token_files(home):
    import stat
    directory = home / '.cloudflared'
    for path in (home, directory):
        try: info = path.lstat()
        except OSError: return []
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid(): raise isolation.Refused('unsafe token directory')
    targets = []
    for path in directory.iterdir():
        if not (path.name.endswith('-token') or path.name.endswith('-token.lock')): continue
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode): raise isolation.Refused('unsafe token file')
        isolation.check_write(path)
        targets.append(path)
    return targets


def _delete_tokens(home):
    for path in _token_files(home): path.unlink()


def _store_c8(directory, key, client, sshd, connector, hosts, starts=None, ends=None, verdict=None):
    starts, ends = starts or {}, ends or {}
    prefix = 'c8-' + key
    texts = {
        'sshd': 'byte_offsets=%s:%s\n%s' % (starts.get('sshd', 'n/a'), ends.get('sshd', 'n/a'), sshd.decode('utf-8', 'replace') if isinstance(sshd, bytes) else str(sshd)),
        'connector': 'byte_offsets=%s:%s\n%s' % (starts.get('connector', 'n/a'), ends.get('connector', 'n/a'), connector.decode('utf-8', 'replace') if isinstance(connector, bytes) else str(connector)),
    }
    if client:
        texts['client'] = client
    for suffix, text in texts.items():
        if not _write_safe(directory / (prefix + '-' + suffix + '.txt'), _scrub(text, hosts), 'connector' if suffix == 'connector' else 'recorder'):
            print('withheld artifact: c8-' + key + '-' + suffix + '.txt')
    if verdict is not None:
        _write_safe(directory / (prefix + '-result.txt'), _scrub('result=' + verdict, hosts), 'recorder')


def _main_c8_impl(argv=None, runner=None, input_fn=input, output=print, sleeper=None, wait_for=None):
    runner, input_fn, output = runner or subprocess.run, input_fn or input, output or print
    if argv: raise isolation.Refused('unexpected arguments')
    scratch, directory = _capture_dir()
    isolation.refuse_multiplexer(os.environ, ())
    isolation.check_port(42723)
    if not isolation.port_free(42723): raise isolation.Refused('port busy')
    from .api import Api
    from . import tunnelapi
    terms = Api()._read_terms(scratch / 'terms')
    if not terms: raise isolation.Refused('terms missing; run api first')
    zone_path = scratch / 'zone'
    zone_id = None
    if not zone_path.exists():
        zone_id = input_fn("Zone id of %s (Overview page, right column): " % terms[3].split('.', 1)[-1]).strip()
        if zone_id.lower() == str(terms[0]).lower():
            raise isolation.Refused('that is the account id; the zone id is on the zone Overview page')
    cloudlog = scratch / 'connector.log'
    if not _connector_running(scratch, runner): raise isolation.Refused('cloudflared connector is not running for this scratch')
    if not cloudlog.is_file(): raise isolation.Refused('connector.log is missing')
    logtext = cloudlog.read_text(errors='replace')
    if 'Registered tunnel connection' not in logtext or logtext.rfind('Registered tunnel connection') < logtext.rfind('Initiating graceful shutdown'):
        raise isolation.Refused('cloudflared connector is not registered')
    api_client = tunnelapi.TunnelAPI(runner=runner, zone_id=zone_id)
    current = api_client.get_config()
    current_config = current.get('config', {}) if isinstance(current, dict) else {}
    rules = current_config.get('ingress', []) if isinstance(current_config, dict) else []
    if not any(isinstance(rule, dict) and rule.get('hostname') == terms[3] for rule in rules) or not rules or rules[-1].get('service') != 'http_status:404':
        raise isolation.Refused('tunnel config must contain H1 and end with catch-all')
    h2_candidate = input_fn('H2 hostname: ').strip().lower()
    if h2_candidate == terms[3]: raise isolation.Refused('hostnames must differ')
    old_rules = [r for r in rules if isinstance(r, dict) and r.get('hostname') == h2_candidate]
    records = api_client.find_records(h2_candidate)
    if old_rules or records:
        if any(not isinstance(row, dict) or row.get('type') != 'CNAME' for row in records):
            raise isolation.Refused('H2 has a non-CNAME DNS record')
        if input_fn('H2 is left from an earlier run; c8 can remove it: y/N ').strip().lower() not in ('y', 'yes'):
            raise isolation.Refused('H2 left from an earlier run')
        cleaned = dict(current_config)
        cleaned['ingress'] = [r for r in rules if not (isinstance(r, dict) and r.get('hostname') == h2_candidate)]
        offset = cloudlog.stat().st_size
        version = api_client.put_config(cleaned, current.get('version'))
        if not _wait_version(cloudlog, offset, version, 120, sleeper):
            raise isolation.Refused('connector did not load cleanup config')
        for row in records:
            api_client.delete_record(row['id'])
    output('Close every iPad tab on the throwaway hostname before starting C8.')
    input_fn('After closing every matching iPad tab, press Return: ')
    _, root = isolation.scratch_dirs()
    steps, sshlog, connector = root / 'root-steps.log', root / 'sshd.log', scratch / 'connector.log'
    steps_offset = steps.stat().st_size if steps.exists() else 0
    requests.submit('up-c8')
    if not (wait_for or _wait_line)(steps, 'up c8', steps_offset):
        requests.submit('down')
        raise isolation.Refused('root driver did not start c8')
    hosts = []
    def hostname_prompt(label):
        value = input_fn(label + ' hostname: ').strip().lower()
        if not __import__('re').fullmatch(r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+', value):
            raise isolation.Refused('invalid hostname')
        if value in hosts: raise isolation.Refused('hostnames must differ')
        hosts.append(value); return value
    try:
        h1 = terms[3]
        hosts.append(h1)
        home = scratch / 'cfhome'; isolation.check_write(home); home.mkdir(mode=0o700, exist_ok=True)
    except BaseException:
        requests.submit('down')
        raise
    results, sshd_slices, connector_slices, attempts = {}, {}, {}, {}
    h2, h3 = h2_candidate, None
    hosts.append(h2)
    unprotected = False
    turn_on_prompted = False
    def reload_prompt(message):
        offset = connector.stat().st_size if connector.exists() else 0
        output(message)
        input_fn('After the dashboard change, press Return: ')
        return _wait_reload(connector, offset, 120)
    def turn_protection_on():
        nonlocal turn_on_prompted
        turn_on_prompted = True
        output('Turn Protect with Access back ON for H2 now.')
        input_fn('After turning H2 protection ON, press Return: ')
    def capture(key, response=None, client=''):
        start = {'sshd': sshlog.stat().st_size if sshlog.exists() else 0,
                 'connector': connector.stat().st_size if connector.exists() else 0}
        if response is None:
            try:
                argv_client = ['cloudflared', 'access', 'ssh', '--hostname', h1]
                child = dict(os.environ); child['HOME'] = str(home)
                isolation.check_cloudflared(argv_client, child)
                run = runner(argv_client, env=child, capture_output=True, text=True, check=False)
                client = 'exit=%s\nerror=' % run.returncode
            except Exception as exc: client = 'exit=1\nerror=' + type(exc).__name__
        else:
            response = response()
            client = 'status=%s\naccess_login_redirect=%s\ncf_ray_present=%s\nerror=%s' % (
                response.get('status'), response.get('access_login_redirect', False), response.get('cf_ray_present', False), response.get('error', ''))
        end_sshd, end_connector = _settle((sshlog, connector), sleeper)
        end = {'sshd': end_sshd, 'connector': end_connector}
        sshd_slices[key] = _slice_bytes(sshlog, start['sshd'], end_sshd)
        connector_slices[key] = _slice_bytes(connector, start['connector'], end_connector)
        results[key] = response or {}
        attempts[key] = 'attempted'
        _store_c8(directory, key, client, sshd_slices[key], connector_slices[key], hosts, start, end)
    try:
        def change_h2(required):
            before = api_client.get_config()
            config = dict(before['config'])
            ingress = list(config['ingress'])
            ingress = [r for r in ingress if not (isinstance(r, dict) and r.get('hostname') == h2)]
            ingress.insert(len(ingress) - 1, {'hostname': h2, 'service': 'ssh://127.0.0.1:42723',
                           'originRequest': {'access': {'audTag': [api_client.app_aud()], 'teamName': api_client.team, 'required': required}}})
            config['ingress'] = ingress
            if not api_client.find_records(h2):
                api_client.create_cname(h2)
            offset = connector.stat().st_size
            version = api_client.put_config(config, before['version'])
            return _wait_version(connector, offset, version, 120, sleeper)
        output('Request (a): c8 adds H2 (Access required) and waits for the connector.')
        if not change_h2(True):
            attempts['a'] = 'void: config not updated'
            _store_c8(directory, 'a', 'status=None\nerror=config not updated', b'', b'', hosts)
            for key in ('b', 'b2', 'c', 'd'): attempts[key] = 'not run: config not updated'
        else:
            output('Request (a): look up H2 at its zone name server, then send the no-JWT WebSocket probe.')
            address = _authoritative_address(h2, runner, sleeper)
            def probe_h2(jwt=None):
                if address is None: return {'status': None, 'error': 'no address'}
                return c8probe.probe(h2, jwt=jwt, address=address)
            capture('a', probe_h2)
            output('Request (b): in a second Terminal run: HOME=' + str(home) + ' cloudflared access login https://' + h1 + ' > /dev/null')
            _delete_tokens(home); input_fn('After the H1 login succeeds, press Return only (type nothing): ')
            capture('b')
            output('Request (b2): send H1 app token as positive control to H2.')
            token_argv = ['cloudflared', 'access', 'token', '--app=https://' + h1]
            token_env = dict(os.environ); token_env['HOME'] = str(home)
            isolation.check_cloudflared(token_argv, token_env)
            try: token_run = runner(token_argv, env=token_env, capture_output=True, text=True, check=False)
            except Exception as exc: token_run = None; attempts['b2'] = 'not run: ' + type(exc).__name__
            token = (token_run.stdout.strip() if token_run and token_run.returncode == 0 else '')
            if __import__('re').fullmatch(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*', token): capture('b2', lambda: probe_h2(token))
            else: attempts['b2'] = 'not run: no token'
            unprotected = True
            output('Request (c): c8 switches H2 access to optional.')
            if not change_h2(False):
                attempts['c'] = 'void: config not updated'
                attempts['d'] = 'not run: config not updated'
            else:
                capture('c', probe_h2)
                if change_h2(True):
                    unprotected = False
                    if _ask_yes_no(input_fn, 'Run request (d) with a second app? y/n: '):
                        h3 = hostname_prompt('H3 (second Access app)')
                        output('Request (d): c8 adds H3 to the tunnel first, then asks for the H3 login.')
                        before = api_client.get_config()
                        cfg = dict(before['config']); ingress = list(cfg['ingress'])
                        ingress.insert(len(ingress) - 1, {'hostname': h3, 'service': 'http_status:404'})
                        cfg['ingress'] = ingress
                        api_client.create_cname(h3)
                        offset = connector.stat().st_size
                        expected = api_client.put_config(cfg, before['version'])
                        if not _wait_version(connector, offset, expected, 120, sleeper):
                            attempts['d'] = 'void: config not updated'
                        elif _authoritative_address(h3, runner, sleeper) is None:
                            attempts['d'] = 'void: H3 not at its zone name server'
                        elif not _system_resolves(h3, sleeper):
                            attempts['d'] = 'void: H3 not resolvable on this Mac (use an H3 name never looked up before)'
                        else:
                            output('Create the H3 Access app for ' + h3 + ' (Zero Trust > Access > Applications), then in a second Terminal run:')
                            output('HOME=' + str(home) + ' cloudflared access login https://' + h3 + ' > /dev/null')
                            input_fn('After the H3 login succeeds, press Return only (type nothing): ')
                            argv3 = ['cloudflared', 'access', 'token', '--app=https://' + h3]
                            isolation.check_cloudflared(argv3, token_env)
                            try: third = runner(argv3, env=token_env, capture_output=True, text=True, check=False)
                            except Exception as exc: third = None; attempts['d'] = 'not run: ' + type(exc).__name__
                            jwt = third.stdout.strip() if third and third.returncode == 0 else ''
                            if __import__('re').fullmatch(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*', jwt): capture('d', lambda: probe_h2(jwt))
                            else: attempts['d'] = 'not run: no token'
                    else: attempts['d'] = 'not run'
                else: attempts['d'] = 'not run: config not updated'
        verdicts = classify_c8_v2(results, sshd_slices, connector_slices, attempts)
        order = ('a', 'b', 'b2', 'c', 'd')
        for key in order:
            value = verdicts.get(key, attempts.get(key, 'void'))
            output('%s: %s' % (key, value))
            if key not in results and not (directory / ('c8-' + key + '-client.txt')).exists():
                _store_c8(directory, key, 'status=None\nerror=not run', b'', b'', hosts)
            _write_safe(directory / ('c8-' + key + '-result.txt'), _scrub('result=' + value, hosts), 'recorder')
        _write_safe(directory / 'c8-summary.txt', _scrub('\n'.join('%s: %s' % (k, verdicts.get(k, attempts.get(k, 'void'))) for k in order) + '\n' + verdicts['summary'], hosts))
        output(verdicts['summary'])
        return verdicts['exit']
    finally:
        cleanup_failed = []
        def reason(exc):
            text = str(exc).splitlines()[0][:160] if str(exc) else ''
            return type(exc).__name__ + (': ' + text if text else '')
        try: requests.submit('down')
        finally:
            try: _delete_tokens(home)
            finally:
                cleanup_route_hosts = []
                cleanup_config_read = False
                try:
                    current_state = api_client.get_config()
                    cleanup_config_read = True
                    cfg = dict(current_state['config'])
                    cleanup_route_hosts = [host for host in (h2, h3) if host and any(
                        isinstance(row, dict) and row.get('hostname') == host for row in cfg.get('ingress', []))]
                    ingress = [r for r in cfg.get('ingress', []) if not (isinstance(r, dict) and r.get('hostname') in cleanup_route_hosts)]
                    cfg['ingress'] = ingress
                    if cleanup_route_hosts:
                        offset = connector.stat().st_size
                        version = api_client.put_config(cfg, current_state['version'])
                        if not _wait_version(connector, offset, version, 120, sleeper):
                            raise ValueError('reload timeout')
                except BaseException as exc:
                    left = cleanup_route_hosts if cleanup_config_read else [host for host in (h2, h3) if host]
                    for host in left:
                        output(('H2' if host == h2 else 'H3') + ' route left: ' + reason(exc))
                        cleanup_failed.append(host)
                    if unprotected: output('H2 IS STILL UNPROTECTED')
                for host in (h2, h3):
                    if not host: continue
                    try:
                        for record in api_client.find_records(host):
                            if record.get('type') == 'CNAME': api_client.delete_record(record['id'])
                    except BaseException as exc:
                        output(('H2' if host == h2 else 'H3') + ' DNS record left: ' + reason(exc))
                        cleanup_failed.append(host)
                if not cleanup_failed:
                    output('Cleanup: delete the H3 Access app.' if h3 else 'Cleanup complete.')


def _wait_line(path, needle, start=0, timeout=60):
    import time
    until = time.monotonic() + timeout
    while time.monotonic() < until:
        if needle.encode() in _slice_bytes(path, start, Path(path).stat().st_size if Path(path).exists() else 0): return True
        time.sleep(.1)
    return False


def _slice_bytes(path, start, end):
    if not Path(path).exists() or end < start: return b''
    with open(path, 'rb') as stream:
        stream.seek(start); return stream.read(end - start)


def main_c8(argv=None, runner=None, input_fn=input, output=print, sleeper=None, wait_for=None):
    try:
        return _main_c8_impl(argv, runner, input_fn, output, sleeper, wait_for)
    except (isolation.Refused, OSError, ValueError) as exc:
        print('c8 refused: ' + str(exc), file=sys.stderr)
        return 2


def main_c9(argv=None, runner=None, input_fn=None, output=print):
    try:
        runner = runner or subprocess.run
        input_fn = input_fn or input
        if argv: raise isolation.Refused('unexpected arguments')
        scratch, directory = _capture_dir()
        isolation.refuse_multiplexer(os.environ, ())
        isolation.check_port(42723)
        if not isolation.port_free(42723): raise isolation.Refused('port busy')
        _, root = isolation.scratch_dirs()
        steps, sshd = root / 'root-steps.log', root / 'sshd.log'
        sequence = ('Login with the operator GitHub account', 'Change policy to dummy email; use a private Safari tab',
                    'Revoke existing sessions', 'Stop C9 and try a fresh connection',
                    'Start C9, delete the throwaway app, then try fresh', 'Remove public hostname and check DNS')
        for index, prompt in enumerate(sequence, 1):
            stamp = datetime.datetime.now(datetime.timezone.utc).isoformat()
            output('%s step %d: %s' % (stamp, index, prompt))
            if index == 1: requests.submit('up-c9-hold')
            if index == 4: requests.submit('c9-stop')
            if index == 5: requests.submit('up-c9-hold')
            if index == 6:
                hostname = input_fn('Throwaway hostname: ').strip()
                result = runner(['/usr/bin/dscacheutil', '-q', 'host', '-a', 'name', hostname],
                                capture_output=True, text=True, check=False)
                _record(directory, 'c9-dns.txt', 'exit=%d\n%s' % (result.returncode, result.stdout))
            input_fn('Record the observed outcome, then press Return: ')
            _record(directory, 'c9-step-%d.txt' % index, stamp + ' ' + prompt)
            _record(directory, 'c9-step-%d-sshd-offset.txt' % index,
                    str(sshd.stat().st_size if sshd.exists() else 0))
            _record(directory, 'c9-step-%d-root-offset.txt' % index,
                    str(steps.stat().st_size if steps.exists() else 0))
        return 0
    except (isolation.Refused, OSError, subprocess.SubprocessError) as exc:
        print('c9 refused: ' + str(exc), file=sys.stderr); return 2


def _record(directory, name, text):
    path = directory / name
    isolation.check_write(path)
    path.write_text(text + '\n', encoding='utf-8')
