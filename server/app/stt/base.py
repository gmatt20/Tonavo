"""Transcriber interface. STT is swappable — no vendor details
outside the concrete adapters in this package.
"""

from abc import ABC, abstractmethod
from collections.abc import AsyncIterator, Callable, Awaitable


class Transcriber(ABC):
    @abstractmethod
    async def stream(
        self,
        audio_chunks: AsyncIterator[bytes],
        on_transcript: Callable[[str, bool], Awaitable[None]],
    ) -> None:
        """Feed audio chunks in, call on_transcript(text, is_final) as results arrive."""
        raise NotImplementedError
