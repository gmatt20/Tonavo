import asyncio
from datetime import datetime, timedelta, timezone

from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from googleapiclient.errors import HttpError

from app.auth.supabase import verify_session
from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount
from app.intent.claude import ClaudeIntentParser
from app.routes.auth import router as auth_router
from app.routes.speak import router as speak_router
from app.schemas.actions import ActionType
from app.stt.deepgram import DeepgramTranscriber
from app.validator import ActionValidator, ValidationStatus

app = FastAPI(title="Tonavo server")
app.include_router(auth_router)
app.include_router(speak_router)

_intent_parser = ClaudeIntentParser()
_validator = ActionValidator()

# How far around "now" to pull events for resolving references like "my 3pm"
# or "next Thursday" against the user's real calendar.
_CONTEXT_WINDOW_PAST = timedelta(days=1)
_CONTEXT_WINDOW_FUTURE = timedelta(days=14)

# Action types that actually write to the calendar. find_free_time and
# query_schedule only ever read it, so a validator "ok" for those means
# nothing more needs to happen here.
_WRITE_ACTIONS = {ActionType.CREATE_EVENT, ActionType.UPDATE_EVENT, ActionType.DELETE_EVENT, ActionType.BLOCK_TIME}


@app.get("/health")
async def health() -> dict:
    return {"status": "ok"}


async def _authenticate(access_token: str) -> dict:
    """Returns {"id", "email"} for the handshake's Supabase session token.
    Raises ValueError if it's missing or invalid.
    """
    if not access_token:
        raise ValueError("Missing access_token in handshake.")
    return await verify_session(access_token)


async def _fetch_calendar_context(user_id: str) -> tuple[dict, set[str]]:
    """The server resolves calendar context itself, from the user's real
    Google Calendar, rather than trusting whatever the client claims, since
    calendar context beats prompting. Raises NoLinkedGoogleAccount
    if the user hasn't completed Google sign-in yet.
    """
    calendar = await GoogleCalendarClient.for_user(user_id)
    now = datetime.now(timezone.utc)
    events = await asyncio.to_thread(
        calendar.list_events, now - _CONTEXT_WINDOW_PAST, now + _CONTEXT_WINDOW_FUTURE
    )
    calendar_context = {"now": now.isoformat(), "events": events}
    existing_event_ids = {event["id"] for event in events}
    return calendar_context, existing_event_ids


@app.websocket("/ws/voice")
async def voice_session(ws: WebSocket) -> None:
    """One push-to-talk session: the client authenticates, the server fetches
    the user's real calendar for context, then streams audio in and
    transcript/action events back out.

    First client message must be {"access_token": "<supabase session token>"}.
    Every message after that is a raw audio chunk until the client sends the
    sentinel text message "__end__".
    """
    await ws.accept()
    handshake = await ws.receive_json()

    try:
        user = await _authenticate(handshake.get("access_token", ""))
        calendar_context, existing_event_ids = await _fetch_calendar_context(user["id"])
    except (ValueError, NoLinkedGoogleAccount) as exc:
        await ws.send_json({"type": "error", "message": str(exc)})
        await ws.close()
        return
    except HttpError as exc:
        # e.g. the Calendar API isn't enabled yet, or the grant was revoked.
        await ws.send_json({"type": "error", "message": f"Google Calendar error: {exc.reason}"})
        await ws.close()
        return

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
