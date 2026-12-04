import asyncio
import base64
import contextlib
import logging
import re
from collections.abc import Awaitable, Callable
from datetime import datetime, timedelta, timezone

from fastapi import Depends, FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from googleapiclient.errors import HttpError
from websockets.exceptions import ConnectionClosed
from pydantic import BaseModel, Field

from app.auth.dependencies import current_user
from app.auth.supabase import verify_session
from app.agent.loop import AgentUnavailable, run_agent
from app.calendar.brief import morning_fix
from app.calendar.context import fetch_calendar_context
from app.calendar.free_time import find_alternative_slots, find_candidate_slots
from app.calendar.google_calendar import GoogleCalendarClient, NoLinkedGoogleAccount, google_error_detail
from app.calendar.plan_report import describe_unplaced, unplaced_from_results
from app.calendar.planner import BlockGoal, plan_goals
from app import clock
from app.config import settings
from app.intent.calendar_view import CalendarView, parse_calendar_view
from app.intent.claude import ClaudeIntentParser
from app.intent.conversation import ConversationTurn, parse_conversation, parse_profile
from app.rate_limit import admit, refund, usage_warning
from app.routes.actions import router as actions_router
from app.routes.auth import router as auth_router
from app.routes.calendar import router as calendar_router
from app.routes.history import router as history_router
from app.routes.speak import router as speak_router
from app.schemas.actions import Action, ActionType, BlockTime, CreateEvent, DeleteEvent, FindFreeTime, PlanWeek, QuerySchedule, UpdateEvent
from app.stt.deepgram import DeepgramTranscriber
from app.tts.deepgram import DeepgramSpeaker
from app.usage import CommandUsage
from app.validator import ActionValidator, ValidatedAction, ValidationStatus, proposed_interval

logger = logging.getLogger("tonavo")

#: Shown when the model could not tell what was meant and gave nothing fit to show.
_ASK_AGAIN = "I want to be sure I get that right. Which one do you mean, and what should I do with it?"

app = FastAPI(title="Tonavo server")
app.include_router(actions_router)
app.include_router(auth_router)
app.include_router(calendar_router)
app.include_router(history_router)
app.include_router(speak_router)

_intent_parser = ClaudeIntentParser()
_validator = ActionValidator()
_speaker = DeepgramSpeaker()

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


async def _apply_validated(
    calendar: GoogleCalendarClient, validated: list[ValidatedAction], events: list[dict]
) -> list[dict]:
    """Writes every action the validator marked "ok" to the real calendar.
    needs_confirmation/rejected actions are left untouched — they need a
    confirmation round-trip with the user that doesn't exist yet.

    find_free_time never writes anything — instead it gets real candidate
    slots attached (`events` is the same already-fetched calendar context
    used for intent grounding), so the client can highlight them on the
    grid instead of only speaking them in the reply.

    Anything held back for a conflict gets the same treatment, for the same
    reason: saying "that's taken" is only half an answer, and the slots ride
    the field the client already renders as a picker.
    """
    # The Google writes are the slow part and are independent of one another,
    # so run them all at once — a two-action command ("move my 3pm and block
    # Friday") shouldn't pay two sequential Calendar round-trips.
    async def apply_one(v: ValidatedAction) -> dict:
        try:
            applied = await asyncio.to_thread(calendar.apply, v.action)
            return {"status": "applied", "undo": applied["undo"]}
        except HttpError as exc:
            return {"status": "failed", "reason": f"Google Calendar error: {exc.reason}"}

    write_jobs = [
        apply_one(v) if v.status == ValidationStatus.OK and v.action.type in _WRITE_ACTIONS else None
        for v in validated
    ]
    write_results = await asyncio.gather(*(job for job in write_jobs if job is not None))

    results = []
    write_iter = iter(write_results)
    for v, job in zip(validated, write_jobs):
        result = v.model_dump(mode="json")
        if job is not None:
            result.update(next(write_iter))
        elif v.status == ValidationStatus.OK and isinstance(v.action, FindFreeTime):
            slots = find_candidate_slots(v.action.window_start, v.action.window_end, v.action.duration_minutes, events)
            if slots:
                result["candidate_slots"] = _slot_payload(slots)
        elif v.status == ValidationStatus.OK and isinstance(v.action, PlanWeek):
            result.update(_plan_payload(v.action, events))
        elif v.status == ValidationStatus.NEEDS_CONFIRMATION:
            slots = _alternatives_for(v.action, events)
            if slots:
                result["candidate_slots"] = _slot_payload(slots)
        results.append(result)
    return results


def _slot_payload(slots: list[dict]) -> list[dict]:
    return [{"start": slot["start"].isoformat(), "end": slot["end"].isoformat()} for slot in slots]


def _alternatives_for(action: Action, events: list[dict]) -> list[dict]:
    """Other times that would work for an action that clashed.

    Skipped for a repeating event: the openings here are all on one day,
    and moving a single occurrence of a series is a different decision from
    moving the series, so offering one-day slots would quietly suggest the
    wrong thing.
    """
    if isinstance(action, (CreateEvent, BlockTime)) and action.event.recurrence is not None:
        return []
    interval = proposed_interval(action, events)
    if interval is None:
        return []
    return find_alternative_slots(
        interval[0],
        interval[1],
        events,
        now=clock.now(),
        ignoring_event_id=action.event_id if isinstance(action, UpdateEvent) else None,
    )


def _plan_payload(action: PlanWeek, events: list[dict]) -> dict:
    """Turn a planning goal into concrete, conflict-free blocks — the "see it
    before it happens" half of a plan — plus anything that did not fit.
    Nothing is written here."""
    goals = [
        BlockGoal(
            title=goal.title,
            count=goal.count,
            duration_minutes=goal.duration_minutes,
            time_of_day=goal.time_of_day,
            preferred_days=tuple(goal.preferred_days) if goal.preferred_days else None,
        )
        for goal in action.goals
    ]
    keep_free = [(window.start, window.end) for window in action.keep_free]
    plan = plan_goals(
        action.window_start,
        action.window_end,
        goals,
        events=events,
        now=clock.now(),
        keep_free=keep_free,
    )
    payload: dict = {
        "proposed_blocks": [
            {"title": block.title, "start": block.start.isoformat(), "end": block.end.isoformat()}
            for block in plan.blocks
        ]
    }
    if plan.unplaced:
        payload["unplaced"] = [
            {
                "title": goal.title,
                "requested": goal.requested,
                "placed": goal.placed,
                "duration_minutes": goal.duration_minutes,
                "time_of_day": goal.time_of_day,
            }
            for goal in plan.unplaced
        ]
    return payload


def _planning_status(plans: list[PlanWeek]) -> str:
    """"Finding time in your day…" for a one-day plan, "…your week…" otherwise."""
    one_day = bool(plans) and all(plan.window_end - plan.window_start <= timedelta(days=1, hours=1) for plan in plans)
    return "Finding time in your day…" if one_day else "Finding time in your week…"


def _final_reply(model_reply: str, results: list[dict]) -> str:
    """The model's reply is grounded in calendar context fetched before the
    command ran, so it can't know about a rejected or failed write — those
    only surface once the real calendar is touched. Surface those reasons
    instead of letting the model's reply claim something that didn't happen.

    The same applies to anything held for confirmation. The model writes its
    reply believing its actions will be applied, so when the validator holds
    one back it will happily narrate a write that never occurred ("I've put
    Pizza Party on for 7 anyway") while the event does not exist. Nothing
    pending may be described by the model's own text.
    """
    failure_reasons = [
        r["reason"] for r in results if r["status"] in ("rejected", "failed") and r.get("reason")
    ]
    if failure_reasons:
        return " ".join(dict.fromkeys(failure_reasons))

    pending_reasons = [
        r["reason"] for r in results if r["status"] == "needs_confirmation" and r.get("reason")
    ]
    if any(r["status"] == "needs_clarification" for r in results):
        # The model's reply is written to the user and, when it was unsure, asks
        # the question. Its ambiguity_reason is a note to the server and often
        # reads as one ("…but the user didn't say which") — so it is only the
        # fallback, for a reply that doesn't ask anything.
        if "?" in model_reply:
            pending_reasons.append(model_reply)
        else:
            notes = [r["reason"] for r in results if r["status"] == "needs_clarification" and r.get("reason")]
            # A note that talks about "the user" was written to the server, not to
            # the person reading it — better a plain question than that.
            pending_reasons += [n for n in notes if not re.search(r"\buser\b", n, re.IGNORECASE)] or [_ASK_AGAIN]
    if pending_reasons:
        return " ".join(dict.fromkeys(pending_reasons))

    # The model wrote "here's your plan" before the planner looked at the
    # calendar. If nothing fit at all that is simply false; if some did, say
    # what was left out.
    if note := describe_unplaced(unplaced_from_results(results)):
        placed_any = any(r.get("proposed_blocks") for r in results)
        return f"{model_reply} {note}" if placed_any else note

    return model_reply


def _compute_focus_window(actions: list[Action]) -> tuple[datetime, datetime] | None:
    """The date range this command was actually about, so the client can
    show a calendar preview centered on it — every action already carries
    resolved absolute times, so no new interpretation is needed here.
    delete_event carries no date of its own (just an event_id) and is
    skipped; previewing the calendar around an event you just deleted
    isn't very useful anyway.
    """
    dates: list[datetime] = []
    for action in actions:
        match action:
            case CreateEvent() | BlockTime():
                dates += [action.event.start, action.event.end]
            case UpdateEvent():
                if action.new_start is not None:
                    dates.append(action.new_start)
                if action.new_end is not None:
                    dates.append(action.new_end)
            case FindFreeTime() | QuerySchedule():
                dates += [action.window_start, action.window_end]
            case PlanWeek():
                dates += [action.window_start, action.window_end]
            case DeleteEvent():
                pass
    if not dates:
        return None
    return min(dates), max(dates)


def _focus_window_label(window: tuple[datetime, datetime] | None) -> str | None:
    """A short, spoken-sounding name for a focus window — "today," a
    weekday, "this week," or a month — for the "Looking at ___…" status, so
    it says what Tonavo is actually looking at instead of a generic label.
    """
    if window is None:
        return None
    start, end = window
    span = end - start
    if span <= timedelta(days=1):
        if start.date() == clock.now().date():
            return "today"
        return start.strftime("%A")
    if span <= timedelta(days=14):
        return "this week"
    return start.strftime("%B")


async def _synthesize_safely(text: str) -> bytes:
    """TTS is a nice-to-have on top of the text reply, never load-bearing —
    a Deepgram failure here must not take down a session that otherwise
    completed successfully.
    """
    try:
        return await _speaker.synthesize(text)
    except Exception:
        logger.exception("TTS synthesis failed for %r", text)
        return b""


async def _resolve_command(
    transcript: str, calendar: GoogleCalendarClient, calendar_context: dict, existing_event_ids: set[str],
    user_timezone: str, conversation: list[ConversationTurn], calendar_view: CalendarView | None,
    speak_replies: bool, on_status: Callable[[str], Awaitable[None]] | None = None,
    usage: CommandUsage | None = None, profile: list[str] | None = None,
) -> dict:
    """Resolves one already-known transcript — spoken or typed — into the
    {"transcript", "actions", "reply", "focus_window"?, "speech_audio_base64"?}
    shape both /ws/voice and POST /commands/text send back. The pipeline
    doesn't care how the transcript was produced; only /ws/voice has a
    persistent connection worth streaming progress over, so `on_status`
    is optional and POST /commands/text leaves it unset. `usage`, when given,
    is filled in with the model's token counts and the user's allowance warning.
    """
    if settings.resolver == "agent":
        try:
            message = await run_agent(
                transcript, calendar, user_timezone, conversation, calendar_view,
                usage=usage, on_status=on_status, events=calendar_context["events"], profile=profile,
            )
        except AgentUnavailable:
            logger.exception("Agent unavailable before any change; using the one-shot resolver")
        else:
            if usage is not None and (warning := usage_warning(usage.user_id, voice=usage.kind == "voice")):
                message["usage_warning"] = warning
            return message

    async def status(message: str) -> None:
        if on_status is not None:
            await on_status(message)

    # A client may still ask for spoken replies; the server decides whether
    # it will ever synthesize one.
    speak_replies = speak_replies and settings.tts_enabled

    await status("Checking your calendar…")
    intent_result = await _intent_parser.parse(transcript, calendar_context, user_timezone, conversation, calendar_view)
    if usage is not None:
        usage.tokens = intent_result.usage or {}

    speculative_audio: asyncio.Task[bytes] | None = None
    try:
        # Start speaking the model's optimistic reply now, concurrently
        # with actually applying the actions (real Google Calendar API
        # calls) — by the time that finishes, the audio is often already
        # synthesized instead of only starting after a separate round trip.
        if speak_replies and intent_result.reply:
            speculative_audio = asyncio.create_task(_synthesize_safely(intent_result.reply))

        focus_window = _compute_focus_window(intent_result.actions)
        focus_label = _focus_window_label(focus_window)
        if focus_label is not None:
            await status(f"Looking at {focus_label}…")

        validated = _validator.validate_all(
            intent_result.actions, existing_event_ids, calendar_context["events"]
        )
        has_writes = any(
            v.status == ValidationStatus.OK and v.action.type in _WRITE_ACTIONS for v in validated
        )
        if has_writes:
            await status("Updating your calendar…")
        if any(v.status == ValidationStatus.OK and isinstance(v.action, PlanWeek) for v in validated):
            await status(_planning_status([v.action for v in validated if isinstance(v.action, PlanWeek)]))
        results = await _apply_validated(calendar, validated, calendar_context["events"])
        reply = _final_reply(intent_result.reply, results)
        # One short, concrete nudge when today is actually back to back — the
        # thing that makes a morning rundown worth asking for.
        if fix := morning_fix(intent_result.actions, calendar_context["events"], user_timezone):
            reply = f"{reply} {fix}"
        await status("Responding…")
    except Exception:
        if speculative_audio is not None:
            speculative_audio.cancel()
        raise

    audio = b""
    if speak_replies and reply:
        if speculative_audio is not None and reply == intent_result.reply:
            audio = await speculative_audio
        else:
            if speculative_audio is not None:
                speculative_audio.cancel()
            audio = await _synthesize_safely(reply)
    elif speculative_audio is not None:
        speculative_audio.cancel()

    message: dict = {"transcript": transcript, "actions": results, "reply": reply}
    if focus_window is not None:
        message["focus_window"] = {"start": focus_window[0].isoformat(), "end": focus_window[1].isoformat()}
    if audio:
        message["speech_audio_base64"] = base64.b64encode(audio).decode("ascii")
    if usage is not None and (warning := usage_warning(usage.user_id, voice=usage.kind == "voice")):
        message["usage_warning"] = warning
    return message


@app.websocket("/ws/voice")
async def voice_session(ws: WebSocket) -> None:
    """One push-to-talk session: the client authenticates, the server fetches
    the user's real calendar for context, then streams audio in and
    transcript/action events back out.

    First client message must be {"access_token": "<supabase session token>",
    "speak_replies": bool, "timezone": "<IANA name, e.g. America/Los_Angeles>",
    "conversation": [<recent widget turns, optional>],
    "calendar_view": {"mode": "day"|"week"|"month"|"year", "window_start": ...,
    "window_end": ...} | null}. Every message after that is a raw audio chunk
    until the client sends the sentinel text message "__end__".
    """
    await ws.accept()
    try:
        handshake = await asyncio.wait_for(ws.receive_json(), settings.voice_handshake_timeout_seconds)
    except asyncio.TimeoutError:
        await ws.close()
        return
    speak_replies = bool(handshake.get("speak_replies", False))
    # Resolving "Thursday" or deciding what weekday a timestamp falls on has
    # to happen in the user's own timezone — UTC (the only thing the server
    # otherwise knows) is wrong for this the moment someone isn't in it.
    # Validated against a real zone at the intent parser, not here; an
    # unrecognized name just falls back to UTC rather than failing the call.
    user_timezone = str(handshake.get("timezone") or "UTC")

    try:
        user = await _authenticate(handshake.get("access_token", ""))
        conversation = parse_conversation(handshake.get("conversation", []))
        profile = parse_profile(handshake.get("profile"))
        calendar_view = parse_calendar_view(handshake.get("calendar_view"))
        calendar = await GoogleCalendarClient.for_user(user["id"])
        additional_window = (calendar_view.window_start, calendar_view.window_end) if calendar_view else None
        calendar_context, existing_event_ids = await fetch_calendar_context(calendar, additional_window, user_timezone)
    except (ValueError, NoLinkedGoogleAccount) as exc:
        await ws.send_json({"type": "error", "message": str(exc)})
        await ws.close()
        return
    except HttpError as exc:
        # e.g. the Calendar API isn't enabled yet, or the grant was revoked.
        await ws.send_json({"type": "error", "message": google_error_detail(exc)})
        await ws.close()
        return

    # Just before the paid work, after everything that can fail for free.
    if refusal := admit(user["id"], voice=True):
        await ws.send_json({
            "type": "error", "message": refusal.message,
            "code": "rate_limited", "retry_after_seconds": int(refusal.retry_after.total_seconds()),
        })
        await ws.close()
        return

    usage = CommandUsage(user["id"], "voice")
    try:
        await _listen_and_answer(
            ws, calendar, calendar_context, existing_event_ids, user_timezone, conversation, calendar_view,
            speak_replies, usage, profile,
        )
    finally:
        if usage.audio_seconds == 0:
            refund(user["id"], voice=True)  # opened and abandoned: nothing was spent
        usage.log()


#: Raw linear16 at 16 kHz — what the client sends and Deepgram is told to expect.
_AUDIO_BYTES_PER_SECOND = 16_000 * 2
#: Past the audio cap, how much longer to wait for the client to say it is done.
_AUDIO_GRACE_SECONDS = 10


async def _transcribe(ws: WebSocket, usage: CommandUsage | None = None) -> str:
    """Streams the socket's audio through STT and returns the final transcript.

    Bounded two ways, since a client decides how long it keeps talking: audio
    past the cap is ignored, and a client that never sends "__end__" is cut off
    on the clock. Either way what was heard so far is still used. The audio
    that was actually taken is recorded on `usage`.

    A client that hangs up ends the stream at once rather than leaving STT
    waiting for audio that will never come, and raises WebSocketDisconnect so
    nothing paid runs for a session nobody is listening to. Deepgram closing an
    idle stream (no audio within its timeout) is just "nothing was said".
    """
    transcriber = DeepgramTranscriber()
    final_transcript_parts: list[str] = []
    audio_cap = settings.voice_max_seconds * _AUDIO_BYTES_PER_SECOND
    received = 0
    hung_up = False

    async def on_transcript(text: str, is_final: bool) -> None:
        await ws.send_json({"type": "transcript", "text": text, "is_final": is_final})
        if is_final:
            final_transcript_parts.append(text)

    async def audio_chunks():
        nonlocal received, hung_up
        while received < audio_cap:
            message = await ws.receive()
            if message.get("type") == "websocket.disconnect":
                hung_up = True
                return
            if message.get("text") == "__end__":
                return
            data = message.get("bytes")
            if data is not None:
                received += len(data)
                yield data

    with contextlib.suppress(asyncio.TimeoutError, ConnectionClosed):
        await asyncio.wait_for(
            transcriber.stream(audio_chunks(), on_transcript),
            settings.voice_max_seconds + _AUDIO_GRACE_SECONDS,
        )
    if usage is not None:
        usage.audio_seconds = received / _AUDIO_BYTES_PER_SECOND
    if hung_up:
        raise WebSocketDisconnect()
    return " ".join(final_transcript_parts).strip()


async def _listen_and_answer(
    ws: WebSocket,
    calendar: GoogleCalendarClient,
    calendar_context: dict,
    existing_event_ids: set[str],
    user_timezone: str,
    conversation: list[ConversationTurn],
    calendar_view: CalendarView | None,
    speak_replies: bool,
    usage: CommandUsage,
    profile: list[str] | None = None,
) -> None:
    """The paid half of a voice session: audio in, transcript, then the answer."""
    try:
        transcript = await _transcribe(ws, usage)
    except WebSocketDisconnect:
        return

    if not transcript:
        await ws.send_json({"type": "error", "message": "No speech detected."})
        await ws.close()
        return

    async def on_status(message: str) -> None:
        await ws.send_json({"type": "status", "message": message})

    try:
        result = await _resolve_command(
            transcript, calendar, calendar_context, existing_event_ids, user_timezone, conversation,
            calendar_view, speak_replies, on_status=on_status, usage=usage, profile=profile,
        )
    except Exception:
        # Anything unexpected here (a malformed model response, a transient
        # API error) must become a clean message, not a dropped connection —
        # the alternative is a session that silently does nothing.
        logger.exception("Voice session failed while resolving %r", transcript)
        await ws.send_json({"type": "error", "message": "Something went wrong understanding that. Try again?"})
        await ws.close()
        return

    audio_base64 = result.pop("speech_audio_base64", None)
    await ws.send_json({"type": "actions", **result})
    if audio_base64:
        await ws.send_json({"type": "speech", "audio_base64": audio_base64})
    await ws.close()


class TextCommandPayload(BaseModel):
    transcript: str = Field(min_length=1, max_length=4000)
    timezone: str = "UTC"
    speak_replies: bool = False
    # Loosely typed here and validated below via the exact same
    # parse_conversation/parse_calendar_view the websocket handshake uses —
    # one validation path for both, rather than a second Pydantic shape
    # that could silently drift from it.
    conversation: list = Field(default_factory=list)
    calendar_view: dict | None = None
    #: What the app remembers about the user, sent with every request.
    profile: list = Field(default_factory=list)


@app.post("/commands/text")
async def text_command(payload: TextCommandPayload, user: dict = Depends(current_user)) -> dict:
    """The typed equivalent of /ws/voice — same intent pipeline, same
    response shape (plus "type": "actions" for a uniform client-side
    decode), just no audio in either direction. Voice stays the primary
    input; this is the lower-friction fallback for a quick edit or a
    question that doesn't need the overlay, hitting the identical server
    path so the two can never drift apart in behavior.
    """
    try:
        conversation = parse_conversation(payload.conversation)
        calendar_view = parse_calendar_view(payload.calendar_view)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    try:
        calendar = await GoogleCalendarClient.for_user(user["id"])
        additional_window = (calendar_view.window_start, calendar_view.window_end) if calendar_view else None
        calendar_context, existing_event_ids = await fetch_calendar_context(calendar, additional_window, payload.timezone)
    except NoLinkedGoogleAccount as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    except HttpError as exc:
        raise HTTPException(status_code=502, detail=google_error_detail(exc)) from exc

    if refusal := admit(user["id"], voice=False):
        raise HTTPException(
            status_code=429, detail=refusal.message,
            headers={"Retry-After": str(int(refusal.retry_after.total_seconds()))},
        )

    usage = CommandUsage(user["id"], "text")
    try:
        result = await _resolve_command(
            payload.transcript.strip(), calendar, calendar_context, existing_event_ids,
            payload.timezone, conversation, calendar_view, payload.speak_replies, usage=usage,
            profile=parse_profile(payload.profile),
        )
    except Exception as exc:
        logger.exception("Text command failed while resolving %r", payload.transcript)
        raise HTTPException(
            status_code=500, detail="Something went wrong understanding that. Try again?"
        ) from exc
    finally:
        usage.log()

    return {"type": "actions", **result}
