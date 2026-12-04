"""What each command actually cost, as one log line per command.

Counts and sizes only — never a transcript, a reply or anything from the
calendar. Enough to turn the daily ceiling from a guess into a measurement:
sum `audio_seconds` and the token fields over a few days, price them, and
divide by the number of commands.
"""

import logging
from dataclasses import dataclass, field
from typing import Literal

_log = logging.getLogger("tonavo.usage")
_log.setLevel(logging.INFO)
_log.propagate = False
if not _log.handlers:
    _handler = logging.StreamHandler()
    _handler.setFormatter(logging.Formatter("%(asctime)s %(message)s"))
    _log.addHandler(_handler)


@dataclass
class CommandUsage:
    user_id: str
    kind: Literal["voice", "text"]
    audio_seconds: float = 0.0
    #: Token counts from the intent model call; empty until it runs.
    tokens: dict[str, int] = field(default_factory=dict)

    def line(self) -> str:
        return (
            f"command_usage user={self.user_id} kind={self.kind} audio_seconds={self.audio_seconds:.1f}"
            f" input_tokens={self.tokens.get('input_tokens', 0)}"
            f" output_tokens={self.tokens.get('output_tokens', 0)}"
            f" cache_read_tokens={self.tokens.get('cache_read_input_tokens', 0)}"
            f" cache_write_tokens={self.tokens.get('cache_creation_input_tokens', 0)}"
            f" web_searches={self.tokens.get('web_search_requests', 0)}"
            f" web_fetches={self.tokens.get('web_fetch_requests', 0)}"
        )

    def log(self) -> None:
        _log.info(self.line())
