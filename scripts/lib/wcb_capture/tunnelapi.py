"""Narrow write API for the throwaway capture tunnel and DNS records."""
import json
import os
import re
import stat
import uuid

from . import api, isolation


class TunnelAPI:
    def __init__(self, runner=None, binary_dir=None, zone_id=None):
        self.api = api.Api(runner=runner, binary_dir=binary_dir)
        scratch, _ = isolation.scratch_dirs()
        self.values = self.api._read_terms(scratch / 'terms')
        if not self.values:
            raise isolation.Refused('terms missing; run api first')
        self.scratch = scratch
        self.account, self.app, self.tunnel, self.h1, self.team = self.values
        self.token = self.api._token()
        if zone_id is not None:
            self.write_zone(zone_id)
        self.zone = self.read_zone()

    def read_zone(self):
        path = self.scratch / 'zone'
        try:
            fd = os.open(path, os.O_RDONLY | getattr(os, 'O_NOFOLLOW', 0))
        except OSError as exc:
            raise isolation.Refused('zone file missing or unsafe') from exc
        try:
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode) or stat.S_IMODE(info.st_mode) != 0o600 or info.st_uid != os.getuid():
                raise isolation.Refused('zone file missing or unsafe')
            value = os.read(fd, 128).decode('ascii').strip()
        finally:
            os.close(fd)
        if not re.fullmatch(r'[0-9a-f]{32}', value):
            raise isolation.Refused('zone id invalid')
        return value

    def write_zone(self, value):
        if not re.fullmatch(r'[0-9a-f]{32}', value):
            raise isolation.Refused('zone id invalid')
        path = self.scratch / 'zone'
        isolation.check_write(path)
        if path.exists() or path.is_symlink():
            raise isolation.Refused('zone file already exists')
        tmp = path.with_name('.zone-' + uuid.uuid4().hex)
        isolation.check_write(tmp)
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, 'O_NOFOLLOW', 0), 0o600)
        try:
            payload = (value + '\n').encode('ascii')
            offset = 0
            while offset < len(payload):
                count = os.write(fd, payload[offset:])
                if count <= 0:
                    raise OSError('short zone write')
                offset += count
        finally:
            os.close(fd)
        os.replace(tmp, path)

    def _request(self, method, url, body=None):
        config = ['url = "' + url + '"', 'header = "Authorization: Bearer ' + self.token + '"',
                  'header = "Content-Type: application/json"', 'request = "' + method + '"',
                  'proto = "=https"', 'fail-with-body', 'max-time = 30', 'silent', 'show-error']
        if body is not None:
            config.append('data = ' + json.dumps(json.dumps(body), ensure_ascii=True))
        try:
            result = self.api._run([self.api._binary('curl'), '-q', '--config', '-'],
                                   input='\n'.join(config) + '\n')
            data = json.loads(result.stdout or '')
            if result.returncode or not isinstance(data, dict) or data.get('success') is False:
                raise ValueError('request failed')
            return data.get('result')
        except Exception as exc:
            status = getattr(exc, 'returncode', None)
            raise ValueError('Cloudflare request failed' + ('' if status is None else ' (HTTP status unavailable)')) from None

    @property
    def config_url(self):
        return api.BASE + '/accounts/' + self.account + '/cfd_tunnel/' + self.tunnel + '/configurations'

    def get_config(self):
        return self._request('GET', self.config_url)

    def put_config(self, config, expect_version):
        current = self.get_config()
        if not isinstance(current, dict) or current.get('version') != expect_version:
            raise ValueError('tunnel config version changed')
        ingress = config.get('ingress') if isinstance(config, dict) else None
        if not isinstance(ingress, list) or not ingress or ingress[-1].get('service') != 'http_status:404' or not any(
                isinstance(rule, dict) and rule.get('hostname') == self.h1 for rule in ingress):
            raise ValueError('tunnel config must keep H1 and the catch-all')
        result = self._request('PUT', self.config_url, {'config': config})
        version = result.get('version') if isinstance(result, dict) else None
        if not isinstance(version, int):
            raise ValueError('tunnel config response invalid')
        return version

    def app_aud(self):
        result = self._request('GET', api.BASE + '/accounts/' + self.account + '/access/apps/' + self.app)
        aud = result.get('aud') if isinstance(result, dict) else None
        if not isinstance(aud, str) or not re.fullmatch(r'[0-9a-fA-F]{64}', aud):
            raise ValueError('application audience unavailable')
        return aud

    def find_records(self, name):
        result = self._request('GET', api.BASE + '/zones/' + self.zone + '/dns_records?name.exact=' + name)
        return result if isinstance(result, list) else []

    def create_cname(self, name):
        result = self._request('POST', api.BASE + '/zones/' + self.zone + '/dns_records',
                               {'type': 'CNAME', 'name': name, 'content': self.tunnel + '.cfargotunnel.com',
                                'proxied': True, 'ttl': 1})
        return result.get('id') if isinstance(result, dict) else None

    def delete_record(self, record_id):
        return self._request('DELETE', api.BASE + '/zones/' + self.zone + '/dns_records/' + record_id)
