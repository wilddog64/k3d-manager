"""Read the events of one call; no process here, so real captures can test it."""
from __future__ import annotations

import math
from typing import Optional

VERDICTS = ("VERDICT: READY", "VERDICT: READY WITH FIXES", "VERDICT: NOT READY")
_TOKENS = ("inputTokens", "outputTokens", "cacheCreationInputTokens", "cacheReadInputTokens")


def is_init(event) -> bool:
    return event.get("type") == "system" and event.get("subtype") == "init"


def valid_init(event: dict, version: Optional[str]) -> bool:
    """Everything as fixed; a missing list of additional folders is judged by the caller."""
    return (event.get("tools") == ["Read"] and event.get("mcp_servers") == []
            and event.get("additional_directories", []) == []
            and event.get("permissionMode") == "dontAsk"
            and (version is None or event.get("claude_code_version") == version))


class Stream:
    def __init__(self, version: Optional[str]) -> None:
        self.version = version
        self.wall_failed = False
        self.stream_failed = False
        self.cost_usd: Optional[float] = None
        self.tokens: Optional[tuple[int, ...]] = None
        self._init_seen = False
        self._only_error = False
        self._error_seen = False
        self._result: Optional[dict] = None
        self._texts: list[str] = []

    @property
    def answer(self) -> str:
        if self._result is not None:
            text = self._result.get("result")
            return text if isinstance(text, str) else ""
        return "\n".join(self._texts)

    @property
    def verdict(self) -> str:
        last = next((line for line in reversed(self.answer.split("\n")) if line.strip()), "")
        return last if last in VERDICTS else "incomplete"

    def _wall(self) -> bool:
        self.wall_failed = True
        return True

    def broken(self) -> bool:
        self.stream_failed = True
        return True

    def feed(self, event) -> bool:
        """True: stop the child now."""
        if not isinstance(event, dict) or self._result is not None:
            return self.broken()
        kind = event.get("type")
        if is_init(event):
            if self._init_seen or not valid_init(event, self.version):
                return self._wall()
            self._init_seen = True
            self._only_error = "additional_directories" not in event
            return False
        if kind not in ("assistant", "user", "result"):
            return False
        if not self._init_seen:
            return self._wall()
        if self._only_error:
            fits = (kind == "result" and self._error_seen and event.get("is_error") is True
                    or kind == "assistant" and not self._error_seen and bool(event.get("error")))
            if not fits:
                return self._wall()
            self._error_seen = True
        if kind == "assistant":
            return self._assistant(event)
        if kind == "result":
            self._take_result(event)
        return False

    def _assistant(self, event: dict) -> bool:
        message = event.get("message")
        content = message.get("content") if isinstance(message, dict) else None
        if not isinstance(content, list) or not all(isinstance(block, dict) for block in content):
            return self.broken()
        for block in content:
            kind = block.get("type")
            if isinstance(kind, str) and kind.endswith("tool_use"):
                if self._only_error or kind != "tool_use" or block.get("name") != "Read":
                    return self._wall()
            elif kind == "text" and isinstance(block.get("text"), str):
                self._texts.append(block["text"])
        return False

    def _take_result(self, event: dict) -> None:
        self._result = event
        cost = event.get("total_cost_usd")
        if type(cost) in (int, float) and math.isfinite(cost) and cost >= 0:
            self.cost_usd = float(cost)
        usage = event.get("modelUsage")
        if isinstance(usage, dict) and usage:
            rows = [[model.get(name) if isinstance(model, dict) else None for name in _TOKENS]
                    for model in usage.values()]
            if all(type(value) is int and value >= 0 for row in rows for value in row):
                self.tokens = tuple(sum(column) for column in zip(*rows))

    def code(self, returncode: Optional[int]) -> str:
        """returncode: of a child that ended by itself, None when the service ended it."""
        if self.wall_failed:
            return "wall-not-proven"
        result = self._result
        if self.stream_failed or result is None:
            return "api-error"
        if result.get("subtype") == "error_max_budget_usd":
            return "price-limit"
        if result.get("api_error_status") == 401:
            return "key-refused"
        if (result.get("subtype") != "success" or result.get("is_error") is not False
                or result.get("api_error_status") is not None or returncode not in (0, None)):
            return "api-error"
        return "complete" if self.verdict in VERDICTS else "incomplete"
