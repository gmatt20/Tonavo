"""Speaker interface. Mirrors Transcriber — kept behind an interface so the
TTS vendor can be swapped without touching callers.
"""

from abc import ABC, abstractmethod


class Speaker(ABC):
    @abstractmethod
    async def synthesize(self, text: str) -> bytes:
        """Return a complete MP3 clip for the given text."""
        raise NotImplementedError
