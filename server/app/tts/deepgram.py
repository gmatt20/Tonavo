from deepgram import AsyncDeepgramClient

from app.config import settings
from app.tts.base import Speaker


class DeepgramSpeaker(Speaker):
    """Deepgram Flux TTS via the batch (REST) /v2/speak endpoint — built for
    exactly our case: the whole text is known upfront, no incremental
    playback or interruption needed, unlike the streaming socket API.
    """

    def __init__(self) -> None:
        self._client = AsyncDeepgramClient(api_key=settings.deepgram_api_key)

    async def synthesize(self, text: str) -> bytes:
        chunks = [
            chunk
            async for chunk in self._client.speak.v2.audio.generate(
                model=settings.tts_model,
                text=text,
                encoding="mp3",
            )
        ]
        return b"".join(chunks)
