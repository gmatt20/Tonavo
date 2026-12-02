"""Text-to-speech for the client's spoken-replies toggle: turns a short
result/error summary into audio using Deepgram's Flux TTS.
"""

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel

from app.auth.dependencies import current_user
from app.config import settings
from app.tts.deepgram import DeepgramSpeaker

router = APIRouter(tags=["speak"])
_speaker = DeepgramSpeaker()


class SpeakPayload(BaseModel):
    text: str


@router.post("/speak")
async def speak(payload: SpeakPayload, user: dict = Depends(current_user)) -> Response:
    # Checked before anything is synthesized: this endpoint turns any text a
    # signed-in user sends into billed audio.
    if not settings.tts_enabled:
        raise HTTPException(status_code=403, detail="Spoken replies are turned off.")
    audio = await _speaker.synthesize(payload.text)
    return Response(content=audio, media_type="audio/mpeg")
