import asyncio
import contextlib
from collections.abc import AsyncIterator, Callable, Awaitable

from deepgram import AsyncDeepgramClient
from deepgram.listen.v1.types.listen_v1results import ListenV1Results

from app.config import settings
from app.stt.base import Transcriber


class DeepgramTranscriber(Transcriber):
    """Deepgram Nova-3 streaming STT, behind the Transcriber interface."""

    def __init__(self) -> None:
        self._client = AsyncDeepgramClient(api_key=settings.deepgram_api_key)

    async def stream(
        self,
        audio_chunks: AsyncIterator[bytes],
        on_transcript: Callable[[str, bool], Awaitable[None]],
    ) -> None:
        async with self._client.listen.v1.connect(
            model="nova-3",
            language="en-US",
            smart_format=True,
            interim_results=True,
            encoding="linear16",
            sample_rate=16000,
        ) as socket:
            async def send_audio() -> None:
                async for chunk in audio_chunks:
                    await socket.send_media(chunk)
                await socket.send_close_stream()

            sender = asyncio.ensure_future(send_audio())
            try:
                async for message in socket:
                    if isinstance(message, ListenV1Results):
                        alt = message.channel.alternatives[0]
                        if alt.transcript:
                            await on_transcript(alt.transcript, bool(message.is_final))
            finally:
                sender.cancel()
                with contextlib.suppress(asyncio.CancelledError):
                    await sender
