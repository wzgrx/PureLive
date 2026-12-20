"""Pairing state stays on the companion desktop. No inline credentials in settings."""
from __future__ import annotations

import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import tempfile
import time


class Pairing:
    def __init__(self, path: Path, *, clock=time.monotonic):
        self.path = path
        self.clock = clock
        self.digests = set()
        self._pin = self._ticket = ""
        self._expires = self._tries = 0
        if path.exists():
            data = json.loads(path.read_text(encoding="utf-8"))
            if not isinstance(data, list) or not all(
                isinstance(x, str) and len(x) == 64 and all(c in "0123456789abcdef" for c in x)
                for x in data
            ):
                raise ValueError("主机配对记录格式错误")
            self.digests.update(data)

    def _save(self, values):
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=self.path.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as out:
                json.dump(sorted(values), out)
                out.flush()
                os.fsync(out.fileno())
            os.replace(tmp, self.path)
            self.digests = values
        finally:
            Path(tmp).unlink(missing_ok=True)

    def revoke_all(self):
        self._save(set())
        self._pin = self._ticket = ""

    def begin(self):
        self._pin = f"{secrets.randbelow(1_000_000):06d}"
        self._ticket = "qr1_" + secrets.token_urlsafe(24)
        self._expires = self.clock() + 120
        self._tries = 5
        return self._pin, self._ticket

    def exchange(self, code):
        # All calls run on the server event loop. No await between matching
        # and retiring both ways of claiming the same grant.
        if (not self._pin or not isinstance(code, str) or not code.isascii()
                or not self._tries or self.clock() >= self._expires):
            return None
        self._tries -= 1
        if not (hmac.compare_digest(code, self._pin) or hmac.compare_digest(code, self._ticket)):
            return None
        self._pin = self._ticket = ""
        token = "plct1_" + secrets.token_urlsafe(32)
        self._save(self.digests | {self._hash(token)})
        return token

    @staticmethod
    def _hash(token):
        return hashlib.sha256(token.encode("ascii")).hexdigest()

    def accepts(self, header):
        scheme, _, token = header.partition(" ")
        return (scheme.lower() == "bearer" and token.isascii() and token.startswith("plct1_")
                and self._hash(token) in self.digests)
