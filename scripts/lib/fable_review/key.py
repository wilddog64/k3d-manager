"""Keychain access and output scanning helpers."""
from __future__ import annotations

import json
import re
import subprocess
import base64
from urllib.parse import quote


class KeyMissing(Exception):
    pass


class KeychainLocked(Exception):
    pass


def read_key(run=subprocess.run) -> str:
    try:
        result = run(["/usr/bin/security", "find-generic-password", "-s", "k3dm-anthropic-api-key",
                      "-a", "k3dm", "-w"], capture_output=True, text=True, timeout=10, check=False)
    except subprocess.TimeoutExpired:
        timed_out = True
    except Exception:
        failed = True
    else:
        timed_out = False
        failed = False
    if timed_out:
        raise KeychainLocked("Keychain request timed out") from None
    if failed:
        raise KeyMissing("Key unavailable") from None
    if result.returncode in (36, 51):
        raise KeychainLocked("Keychain is locked")
    if result.returncode == 44:
        raise KeyMissing("Key is missing")
    if result.returncode != 0:
        raise KeyMissing("Key unavailable")
    value = result.stdout
    if isinstance(value, bytes):
        value = value.decode("utf-8", errors="ignore")
    value = value.rstrip("\r\n") if isinstance(value, str) else ""
    if not value:
        raise KeyMissing("Key is missing")
    return value


def contains_key(data, key) -> bool:
    if isinstance(data, bytes):
        blob = data
    elif isinstance(data, str):
        blob = data.encode("utf-8", errors="ignore")
    else:
        raise TypeError("data must be str or bytes")
    if key is None:
        secret = ""
    elif isinstance(key, bytes):
        secret = key.decode("utf-8", errors="ignore")
    else:
        secret = str(key)
    if secret:
        variants = {secret, quote(secret, safe=""), json.dumps(secret, ensure_ascii=True)[1:-1]}
        raw = secret.encode()
        for offset, start_at in ((0, 0), (1, 2), (2, 3)):
            for alphabet in (base64.b64encode, base64.urlsafe_b64encode):
                encoded = alphabet(b"\0" * offset + raw).decode("ascii")
                start = encoded[start_at:]
                for drop in range(4):
                    candidate = start[:-drop] if drop else start
                    if candidate:
                        variants.add(candidate)
        for variant in variants:
            if variant and variant.encode() in blob:
                return True
    return re.search(rb"sk-ant-[A-Za-z0-9_-]{20,}", blob) is not None
