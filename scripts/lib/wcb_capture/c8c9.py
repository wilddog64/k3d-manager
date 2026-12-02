"""C8 enforcement and C9 session behavior captures."""
import datetime
import os
from pathlib import Path
import subprocess
import sys

from . import c8probe, filters, isolation, requests, scan


def _connection(data):
    if isinstance(data, str): data = data.encode()
    return b'Connection from ' in data or b'Accepted ' in data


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
    output('Close every iPad tab on the throwaway hostname before starting C8.')
    input_fn('After closing every matching iPad tab, press Return: ')
    requests.submit('up-c8')
    _, root = isolation.scratch_dirs()
    steps, sshlog, connector = root / 'root-steps.log', root / 'sshd.log', scratch / 'connector.log'
    if not (wait_for or _wait_line)(steps, 'up c8'):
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
        h1 = hostname_prompt('H1 (Access app)')
        home = scratch / 'cfhome'; isolation.check_write(home); home.mkdir(mode=0o700, exist_ok=True)
    except BaseException:
        requests.submit('down')
        raise
    results, sshd_slices, connector_slices, attempts = {}, {}, {}, {}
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
        h2 = None
        output('Request (a): Add H2 route now, service ssh://127.0.0.1:42723, Protect with Access ON using H1 AUD.')
        h2 = hostname_prompt('H2 (uncovered hostname)')
        if not reload_prompt('Add the route, then wait for connector reload.'):
            attempts['a'] = 'void: config not updated'
            _store_c8(directory, 'a', 'status=None\nerror=config not updated', b'', b'', hosts)
            for key in ('b', 'b2', 'c', 'd'): attempts[key] = 'not run: config not updated'
        else:
            output('Request (a): send no-JWT WebSocket probe to H2.')
            capture('a', lambda: c8probe.probe(h2))
            output('Request (b): login with Access app H1; run access ssh to reach sshd.')
            _delete_tokens(home); input_fn('Complete cloudflared access login for H1, then press Return: ')
            capture('b')
            output('Request (b2): send H1 app token as positive control to H2.')
            token_argv = ['cloudflared', 'access', 'token', '--app=https://' + h1]
            token_env = dict(os.environ); token_env['HOME'] = str(home)
            isolation.check_cloudflared(token_argv, token_env)
            try: token_run = runner(token_argv, env=token_env, capture_output=True, text=True, check=False)
            except Exception as exc: token_run = None; attempts['b2'] = 'not run: ' + type(exc).__name__
            token = (token_run.stdout.strip() if token_run and token_run.returncode == 0 else '')
            if __import__('re').fullmatch(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*', token): capture('b2', lambda: c8probe.probe(h2, jwt=token))
            else: attempts['b2'] = 'not run: no token'
            unprotected = True
            output('Request (c): turn Protect with Access OFF on H2.')
            if not reload_prompt('Turn H2 protection OFF.'):
                attempts['c'] = 'void: config not updated'
                attempts['d'] = 'not run: config not updated'
            else:
                capture('c', lambda: c8probe.probe(h2))
                turn_protection_on()
                if reload_prompt('Turn H2 protection ON.'):
                    unprotected = False
                    answer = input_fn('Run request (d) with a second app? y/n: ').strip().lower()
                    if answer == 'y':
                        h3 = hostname_prompt('H3 (second Access app)')
                        output('Create the second Access app and http_status:404 route. In a second plain Terminal run: HOME=<cfhome> cloudflared access login https://H3')
                        input_fn('After login, press Return: ')
                        argv3 = ['cloudflared', 'access', 'token', '--app=https://' + h3]
                        isolation.check_cloudflared(argv3, token_env)
                        try: third = runner(argv3, env=token_env, capture_output=True, text=True, check=False)
                        except Exception as exc: third = None; attempts['d'] = 'not run: ' + type(exc).__name__
                        jwt = third.stdout.strip() if third and third.returncode == 0 else ''
                        if __import__('re').fullmatch(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*', jwt): capture('d', lambda: c8probe.probe(h2, jwt=jwt))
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
        output('Cleanup: delete H2 route, H3 route and H3 app.')
        return verdicts['exit']
    finally:
        try: requests.submit('down')
        finally:
            try: _delete_tokens(home)
            finally:
                if unprotected:
                    if not turn_on_prompted:
                        try: turn_protection_on()
                        except BaseException:
                            output('H2 IS STILL UNPROTECTED: turn Protect with Access ON for %s or delete the route now' % h2)
                            raise
                    output('H2 IS STILL UNPROTECTED: turn Protect with Access ON for %s or delete the route now' % h2)


def _wait_line(path, needle, timeout=60):
    import time
    until = time.monotonic() + timeout
    while time.monotonic() < until:
        if Path(path).exists() and needle in Path(path).read_text(errors='replace'): return True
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
