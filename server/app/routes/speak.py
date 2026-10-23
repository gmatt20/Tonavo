"""Text-to-speech for the client's spoken-replies toggle: turns a short
result/error summary into audio using Deepgram's Flux TTS.
"""

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel

from app.auth.dependencies import current_user
from app.tts.deepgram import DeepgramSpeaker

router = APIRouter(tags=["speak"])
_speaker = DeepgramSpeaker()


class SpeakPayload(BaseModel):
    text: str


@router.post("/speak")
async def speak(payload: SpeakPayload, user: dict = Depends(current_user)) -> Response:
    audio = await _speaker.synthesize(payload.text)
    return Response(content=audio, media_type="audio/mpeg")
