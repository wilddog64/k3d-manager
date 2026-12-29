from __future__ import annotations


class Refused(Exception):
    """An order cannot safely be processed."""

    def __init__(self, reason: str):
        self.reason = reason
        super().__init__(reason)
