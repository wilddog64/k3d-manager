"""Sitting-three local SSH checks; all commands are injectable for offline tests."""
import os
from pathlib import Path
import re
import subprocess
import sys
import time

from . import isolation, requests


class RootChecks:
    def __init__(self, runner=None, output=print):
        self.runner, self.output = runner or subprocess.run, output
        self.scratch, self.root = isolation.scratch_dirs()
        self.ca = self.scratch / 'ca'
        isolation.check_write(self.ca); self.ca.mkdir(mode=0o700, exist_ok=True)

    def call(self, argv, **kwargs):
        return self.runner(argv, capture_output=True, text=True, check=False, **kwargs)

    def generate_user(self, name):
        private = self.ca / name
        isolation.check_write(private)
        private.unlink(missing_ok=True); Path(str(private) + '.pub').unlink(missing_ok=True)
        result = self.call(['/usr/bin/ssh-keygen', '-q', '-t', 'ed25519', '-N', '', '-f', str(private)],
                           stdin=subprocess.DEVNULL)
        if result.returncode: raise isolation.Refused('key generation failed')
        os.chmod(private, 0o600); os.chmod(str(private) + '.pub', 0o644)
        return private

    def c13(self, login):
        key1 = self.generate_user('c13_user1'); key2 = self.generate_user('c13_user2')
        driverlog = self.root / 'root-steps.log'
        offset = _offset(driverlog); requests.submit('up-c13-ca1')
        _wait(driverlog, r'c13 pid before none after \d+', offset)
        results = []
        for user, private in ((1, key1), (2, key2)):
            results.append(self.local_c13(1, user, private, login))
        for profile, pairs in (('c13-ca2', ((2, key2), (1, key1))),
                               ('c13-ca1', ((1, key1), (2, key2)))):
            offset = _offset(driverlog); requests.submit('up-' + profile)
            _wait(driverlog, r'c13 pid before (\d+) after (\d+)', offset, equal=True)
            ca = int(profile[-1])
            for user, private in pairs:
                results.append(self.local_c13(ca, user, private, login))
        return results

    def local_c13(self, ca, user, private, login):
        cert = self.root / 'c13' / ('c13_user%d-cert.pub' % user)
        known = self.scratch / 'known_hosts'
        isolation.check_write(known); known.touch(mode=0o600, exist_ok=True)
        argv = ['/usr/bin/ssh', '-F', '/dev/null', '-o', 'IdentitiesOnly=yes', '-o', 'StrictHostKeyChecking=accept-new',
                '-o', 'IdentityFile=' + str(private), '-o', 'CertificateFile=' + str(cert),
                '-o', 'UserKnownHostsFile=' + str(known), '-p', '42723', login + '@127.0.0.1', 'true']
        result = self.call(argv)
        self.output('c13 ca%d user%d exit=%d' % (ca, user, result.returncode))
        return result.returncode

    def c7(self, login):
        key = self.generate_user('c7_key')
        request = self.scratch / 'ca' / 'c7_key.pub'
        request.write_bytes(Path(str(key) + '.pub').read_bytes()); os.chmod(request, 0o644)
        offset = _offset(self.root / 'root-steps.log'); requests.submit('install-c7-key')
        _wait(self.root / 'root-steps.log', r'install-c7-key ok', offset)
        known = self.scratch / 'known_hosts'
        known.touch(mode=0o600, exist_ok=True)
        argv = ['/usr/bin/ssh', '-F', '/dev/null', '-o', 'IdentitiesOnly=yes', '-o', 'StrictHostKeyChecking=accept-new',
                '-o', 'IdentityFile=' + str(key), '-o', 'UserKnownHostsFile=' + str(known), '-p', '42723',
                login + '@127.0.0.1', 'true']
        result = self.call(argv)
        self.output('c7 exit=%d' % result.returncode)
        return result.returncode

    def run(self, login=None):
        login = login or os.getlogin()
        driverlog = self.root / 'root-steps.log'
        try:
            c13 = self.c13(login)
            offset = _offset(driverlog); requests.submit('down')
            _wait(driverlog, r'^\[root [^\]]+\] down$', offset)
            offset = _offset(driverlog); requests.submit('up-c7')
            _wait(driverlog, r'up c7', offset)
            c7 = self.c7(login)
            expected = (0, 255, 0, 255, 0, 255)
            return 0 if tuple(c13) == expected and c7 == 0 else 3
        finally:
            offset = _offset(driverlog); requests.submit('down')
            _wait(driverlog, r'^\[root [^\]]+\] down$', offset)


def _offset(path):
    return Path(path).stat().st_size if Path(path).exists() else 0


def _wait(path, pattern, offset, timeout=60, equal=False):
    end = time.monotonic() + timeout
    regex = re.compile(pattern.encode())
    while time.monotonic() < end:
        try:
            with Path(path).open('rb') as stream:
                stream.seek(offset); data = stream.read()
        except OSError:
            data = b''
        if b' refused ' in data: raise isolation.Refused('request refused')
        for match in regex.finditer(data):
            if not equal or match.group(1) == match.group(2): return match
        time.sleep(.1)
    raise isolation.Refused(pattern + ' not seen')


def main(argv=None, runner=None, output=print):
    try:
        if argv: raise isolation.Refused('unexpected arguments')
        return RootChecks(runner=runner, output=output).run()
    except (isolation.Refused, OSError, subprocess.SubprocessError) as exc:
        print('root-checks refused: ' + str(exc), file=sys.stderr); return 2
