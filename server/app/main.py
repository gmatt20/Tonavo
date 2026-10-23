from fastapi import FastAPI, WebSocket, WebSocketDisconnect

from app.intent.claude import ClaudeIntentParser
from app.routes.auth import router as auth_router
from app.stt.deepgram import DeepgramTranscriber
from app.validator import ActionValidator

app = FastAPI(title="Tonavo server")
app.include_router(auth_router)

_intent_parser = ClaudeIntentParser()
_validator = ActionValidator()


@app.get("/health")
async def health() -> dict:
    return {"status": "ok"}


@app.websocket("/ws/voice")
async def voice_session(ws: WebSocket) -> None:
    """One push-to-talk session: client streams raw audio in, server streams
    interim transcripts back, then on the final transcript runs intent parsing
    and validation and sends the resulting actions back for apply/confirm.

    First message from the client must be a JSON calendar-context payload
    (current events + existing event IDs); every message after that is a raw
    audio chunk until the client sends the sentinel text message "__end__".
    """
    await ws.accept()
    calendar_context = await ws.receive_json()
    existing_event_ids = set(calendar_context.get("event_ids", []))

    transcriber = DeepgramTranscriber()
    final_transcript_parts: list[str] = []

    async def on_transcript(text: str, is_final: bool) -> None:
        await ws.send_json({"type": "transcript", "text": text, "is_final": is_final})
        if is_final:
            final_transcript_parts.append(text)

    async def audio_chunks():
        while True:
            message = await ws.receive()
            if message.get("text") == "__end__":
                return
            data = message.get("bytes")
            if data is not None:
                yield data

    try:
        await transcriber.stream(audio_chunks(), on_transcript)
    except WebSocketDisconnect:
        return

    transcript = " ".join(final_transcript_parts).strip()
    if not transcript:
        await ws.send_json({"type": "error", "message": "No speech detected."})
        await ws.close()
        return

    intent_result = await _intent_parser.parse(transcript, calendar_context)
    validated = _validator.validate_all(intent_result.actions, existing_event_ids)

    await ws.send_json(
        {
            "type": "actions",
            "transcript": transcript,
            "actions": [v.model_dump(mode="json") for v in validated],
        }
    )
    await ws.close()
