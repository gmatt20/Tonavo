"""Thin wrapper over the Google Calendar API: read context for intent resolution,
write applied actions, and support one-step undo by remembering the inverse op.
"""

import asyncio
import json
import logging
import threading
import time
from datetime import datetime

from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError

from app.auth.google_tokens import get_refresh_token
from app.calendar.credentials import credentials_from_refresh_token
from app.schemas.actions import Action, BlockTime, CreateEvent, DeleteEvent, EventDetails, UpdateEvent
from app.schemas.undo import (
    UndoAction,
    UndoDeleteEvent,
    UndoDeletePlan,
    UndoRestoreEvent,
    UndoRestorePlan,
    UndoUpdateEvent,
)

logger = logging.getLogger("tonavo")

# A user's calendar list (which calendars exist, their names and colors) almost
# never changes, yet every events read begins by asking Google for it. The
# client now loads a month at a time and several months ahead, so that
# repeated round trip is cached per user for a few minutes.
_CALENDAR_LIST_TTL_SECONDS = 300
_calendar_list_cache: dict[str, tuple[float, list[dict]]] = {}


class NoLinkedGoogleAccount(Exception):
    """Raised when a user has no stored Google refresh token yet."""


def google_error_detail(exc: HttpError) -> str:
    """The actionable cause behind an HttpError.

    `exc.reason` is only the status phrase ("Forbidden"); the useful message —
    "insufficient authentication scopes", "API not enabled", "invalid_grant" —
    lives in Google's JSON body. Surfacing it turns an opaque 502 into
    something the user can act on.
    """
    try:
        payload = json.loads(exc.content)
        message = payload.get("error", {}).get("message")
        if isinstance(message, str) and message:
            return f"Google Calendar error: {message}"
    except (ValueError, AttributeError, TypeError):
        pass
    return f"Google Calendar error: {exc.reason}"


#: CalendarList access roles that can read full events. `freeBusyReader` and
#: `freeBusyWriter` only expose busy/free, so reading their events fails —
#: they're skipped rather than breaking the whole fetch.
READABLE_ROLES = {"owner", "writer", "reader"}


def _event_start_sort_key(event: dict) -> str:
    """Chronological order across all calendars. Google's `orderBy` only
    sorts within a single list call, so the merged result needs its own sort.
    A string key works because an all-day `date` ("2026-11-18") is a prefix
    of a timed `dateTime` on the same day and sorts first.
    """
    start = event.get("start", {})
    return start.get("dateTime") or start.get("date") or ""


def _time_zone_name(dt: datetime) -> str | None:
    """The IANA zone name off an aware datetime, when it has one. A real
    ZoneInfo carries it on `.key`; a fixed-offset `datetime.timezone` (e.g.
    after a confirm/undo round-trip through JSON, which can only carry a
    numeric offset, never a zone name) does not — omit the field rather
    than guess at one in that case. Google's dateTime offset alone is still
    enough to place the event correctly; only recurrence expansion loses
    its DST-correctness without a name here.
    """
    return getattr(dt.tzinfo, "key", None)


def _event_body(details: EventDetails, fallback_zone: str | None = None) -> dict:
    body: dict = {
        "summary": details.title,
        "start": {"dateTime": details.start.isoformat()},
        "end": {"dateTime": details.end.isoformat()},
    }
    # Google's Events resource requires "timeZone" for a recurring event (it's
    # what recurrence expansion uses to handle DST transitions across
    # occurrences correctly) and accepts it as a useful extra otherwise.
    if zone := _time_zone_name(details.start):
        body["start"]["timeZone"] = zone
    if zone := _time_zone_name(details.end):
        body["end"]["timeZone"] = zone
    if details.recurrence and fallback_zone:
        # A confirmed action has been through JSON, which keeps only a numeric
        # offset. Google refuses a repeating event without a zone name, so
        # name one rather than fail the booking.
        body["start"].setdefault("timeZone", fallback_zone)
        body["end"].setdefault("timeZone", fallback_zone)
    if details.recurrence:
        # Google's Event resource takes recurrence as a list of RRULE/EXRULE/
        # RDATE/EXDATE lines, even for a single rule.
        body["recurrence"] = [details.recurrence]
    if details.color_id:
        body["colorId"] = details.color_id
    if details.attendees:
        body["attendees"] = [{"email": attendee.email} for attendee in details.attendees]
    if details.location:
        body["location"] = details.location
    if details.description:
        body["description"] = details.description
    return body


def _restorable_time(when: dict) -> dict:
    """A start/end for re-insert: the instant, plus the zone name when Google
    gave one — a repeating event cannot be restored without it.
    """
    if "dateTime" not in when:
        return {"date": when["date"]}
    restored = {"dateTime": when["dateTime"]}
    if when.get("timeZone"):
        restored["timeZone"] = when["timeZone"]
    return restored


def _restorable_body(event: dict) -> dict:
    """The subset of a fetched Google event worth re-inserting on undo —
    its own id, etag, and other read-only fields can't be reused, and
    passing the full resource back to insert() would fail or silently
    drop them anyway.
    """
    body: dict = {"summary": event.get("summary", "")}
    body["start"] = _restorable_time(event["start"])
    body["end"] = _restorable_time(event["end"])
    if event.get("colorId"):
        body["colorId"] = event["colorId"]
    if event.get("recurrence"):
        body["recurrence"] = event["recurrence"]
    if event.get("attendees"):
        body["attendees"] = [
            {"email": attendee["email"]} for attendee in event["attendees"] if attendee.get("email")
        ]
    if event.get("location"):
        body["location"] = event["location"]
    if event.get("description"):
        body["description"] = event["description"]
    return body


def _block_body(block: dict) -> dict:
    """The Google body for one proposed plan block. Plans are never recurring,
    so the ISO offset alone places the event — no separate timeZone needed.
    """
    return {
        "summary": block["title"],
        "start": {"dateTime": block["start"]},
        "end": {"dateTime": block["end"]},
    }


class GoogleCalendarClient:
    def __init__(self, credentials: Credentials, calendar_id: str = "primary", cache_key: str | None = None) -> None:
        self._credentials = credentials
        self._calendar_id = calendar_id
        self._cache_key = cache_key
        # googleapiclient's underlying httplib2 connection is not thread-safe,
        # and list_events reads several calendars in parallel worker threads.
        # Sharing one service across them corrupts the TLS session
        # (SSL: RECORD_LAYER_FAILURE), so each thread gets its own service.
        self._local = threading.local()

    @property
    def _service(self):
        service = getattr(self._local, "service", None)
        if service is None:
            service = build("calendar", "v3", credentials=self._credentials)
            self._local.service = service
        return service

    @classmethod
    async def for_user(cls, user_id: str, calendar_id: str = "primary") -> "GoogleCalendarClient":
        refresh_token = await get_refresh_token(user_id)
        if refresh_token is None:
            raise NoLinkedGoogleAccount(f"No Google account linked for user {user_id}.")
        return cls(credentials_from_refresh_token(refresh_token), calendar_id=calendar_id, cache_key=user_id)

    def list_calendars(self) -> list[dict]:
        """Every calendar the user can see, each carrying its id, summary,
        color, and access role — the list that tells `list_events` which
        calendars to read (and, on the client, what color each is).
        """
        if self._cache_key is not None:
            cached = _calendar_list_cache.get(self._cache_key)
            if cached and time.monotonic() - cached[0] < _CALENDAR_LIST_TTL_SECONDS:
                return cached[1]
        result = self._service.calendarList().list().execute()
        items = result.get("items", [])
        if self._cache_key is not None:
            _calendar_list_cache[self._cache_key] = (time.monotonic(), items)
        return items

    def _list_events_for(
        self, calendar_id: str, window_start: datetime, window_end: datetime, time_zone: str | None = None
    ) -> list[dict]:
        result = (
            self._service.events()
            .list(
                calendarId=calendar_id,
                timeMin=window_start.isoformat(),
                timeMax=window_end.isoformat(),
                singleEvents=True,
                orderBy="startTime",
                # Without this Google answers in the *calendar's* zone, which for
                # a fresh account is often UTC — and "your 4 PM class" then
                # reads back as "12:00 AM".
                **({"timeZone": time_zone} if time_zone else {}),
            )
            .execute()
        )
        return result.get("items", [])

    async def list_events(
        self, window_start: datetime, window_end: datetime, time_zone: str | None = None
    ) -> list[dict]:
        """Every event across every readable calendar in the window, tagged
        with the calendar it came from (`calendarId`/`calendarSummary`/
        `calendarColor`) so later code can tell work from personal — the
        thing that keeps "you're free at 3" from missing a work meeting.

        Google's event ids are only unique *within* a calendar, so the tag is
        also what lets an update/delete target the right calendar later.

        `time_zone` (an IANA name) is the zone the returned times are expressed
        in; omitted, they come back in each calendar's own zone.
        """
        calendars = await asyncio.to_thread(self.list_calendars)
        readable = [cal for cal in calendars if cal.get("accessRole") in READABLE_ROLES]
        if not readable:
            # A valid account always lists its primary calendar; this only
            # guards an empty/odd response so reads never return nothing
            # silently and skip the user's own events.
            readable = [{"id": self._calendar_id}]

        fetched = await asyncio.gather(
            *(
                asyncio.to_thread(self._list_events_for, cal["id"], window_start, window_end, time_zone)
                for cal in readable
            ),
            return_exceptions=True,
        )

        events: list[dict] = []
        for cal, items in zip(readable, fetched):
            if isinstance(items, BaseException):
                # One unreadable calendar shouldn't sink the whole fetch —
                # the user still gets primary and every other readable one.
                logger.warning("Skipping unreadable calendar %r: %s", cal.get("id"), items)
                continue
            for item in items:
                item["calendarId"] = cal["id"]
                if cal.get("summary"):
                    item["calendarSummary"] = cal["summary"]
                if cal.get("backgroundColor"):
                    item["calendarColor"] = cal["backgroundColor"]
                events.append(item)

        events.sort(key=_event_start_sort_key)
        return events

    def _calendar_time_zone(self) -> str | None:
        """The zone this calendar is set to, off the calendar list — no extra call."""
        for entry in self.list_calendars():
            if entry.get("id") == self._calendar_id or (self._calendar_id == "primary" and entry.get("primary")):
                return entry.get("timeZone")
        return None

    def _zone_for_recurrence(self, details: EventDetails) -> str | None:
        """Only a repeating event whose times carry no zone name needs one
        supplied; everything else is placed correctly by its offset alone.
        """
        if details.recurrence and _time_zone_name(details.start) is None:
            return self._calendar_time_zone()
        return None

    def apply(self, action: Action) -> dict:
        """Apply a validated action and return enough info to undo it."""
        match action:
            case CreateEvent() | BlockTime():
                insert_args: dict = {
                    "calendarId": self._calendar_id,
                    "body": _event_body(action.event, self._zone_for_recurrence(action.event)),
                }
                # Adding a guest only actually invites them if Google sends the
                # notification — the API's default is to add them silently.
                if action.event.attendees:
                    insert_args["sendUpdates"] = "all"
                created = self._service.events().insert(**insert_args).execute()
                return {"undo": {"type": "delete_event", "event_id": created["id"]}}

            case UpdateEvent():
                cal = action.calendar_id
                before = self._service.events().get(
                    calendarId=cal, eventId=action.event_id
                ).execute()

                patch_body: dict = {}
                if action.new_start is not None:
                    patch_body["start"] = {"dateTime": action.new_start.isoformat()}
                    if zone := _time_zone_name(action.new_start):
                        patch_body["start"]["timeZone"] = zone
                if action.new_end is not None:
                    patch_body["end"] = {"dateTime": action.new_end.isoformat()}
                    if zone := _time_zone_name(action.new_end):
                        patch_body["end"]["timeZone"] = zone
                if action.new_title is not None:
                    patch_body["summary"] = action.new_title
                if action.color_id is not None:
                    patch_body["colorId"] = action.color_id

                self._service.events().patch(
                    calendarId=cal,
                    eventId=action.event_id,
                    body=patch_body,
                ).execute()

                undo: dict = {"type": "update_event", "event_id": action.event_id, "calendar_id": cal}
                if action.new_start is not None:
                    undo["new_start"] = before["start"]["dateTime"]
                if action.new_end is not None:
                    undo["new_end"] = before["end"]["dateTime"]
                if action.new_title is not None:
                    undo["new_title"] = before.get("summary", "")
                if action.color_id is not None:
                    undo["color_id"] = before.get("colorId")
                return {"undo": undo}

            case DeleteEvent():
                cal = action.calendar_id
                before = self._service.events().get(
                    calendarId=cal, eventId=action.event_id
                ).execute()
                delete_args: dict = {"calendarId": cal, "eventId": action.event_id}
                # Guests were invited, so tell them it's off rather than leaving
                # a meeting on their calendar that no longer exists.
                if before.get("attendees"):
                    delete_args["sendUpdates"] = "all"
                self._service.events().delete(**delete_args).execute()
                return {"undo": {"type": "restore_event", "event": _restorable_body(before), "calendar_id": cal}}

            case _:
                raise ValueError(f"{action.type} is not an applyable write action")

    def apply_plan(self, blocks: list[dict], calendar_id: str | None = None) -> dict:
        """Create every proposed block as an event, returning one undo that
        removes the whole plan as a unit — accept and undo are one act."""
        cal = calendar_id or self._calendar_id
        created_ids = self._create_blocks(cal, blocks)
        return {
            "undo": {
                "type": "delete_plan",
                "calendar_id": cal,
                "event_ids": created_ids,
                "blocks": blocks,
            }
        }

    def _create_blocks(self, calendar_id: str, blocks: list[dict]) -> list[str]:
        created_ids: list[str] = []
        for block in blocks:
            created = self._service.events().insert(
                calendarId=calendar_id, body=_block_body(block)
            ).execute()
            created_ids.append(created["id"])
        return created_ids

    def undo(self, action: UndoAction) -> dict:
        """Runs the inverse of a previously applied action, and returns the
        inverse of *that* too — so undoing an undo redoes the original
        action, in case it turns out it wasn't a mistake after all. Each
        case is the exact same operation apply() already knows how to run
        and build an undo for, just entered from the other direction, so
        two of the three delegate straight back into it rather than
        duplicating that logic.
        """
        match action:
            case UndoDeleteEvent():
                return self.apply(
                    DeleteEvent(confidence=1.0, event_id=action.event_id, calendar_id=action.calendar_id)
                )

            case UndoUpdateEvent():
                return self.apply(
                    UpdateEvent(
                        confidence=1.0,
                        event_id=action.event_id,
                        calendar_id=action.calendar_id,
                        new_start=action.new_start,
                        new_end=action.new_end,
                        new_title=action.new_title,
                        color_id=action.color_id,
                    )
                )

            case UndoRestoreEvent():
                insert_args: dict = {"calendarId": action.calendar_id, "body": action.event}
                if action.event.get("attendees"):
                    insert_args["sendUpdates"] = "all"
                created = self._service.events().insert(**insert_args).execute()
                return {"undo": {"type": "delete_event", "event_id": created["id"], "calendar_id": action.calendar_id}}

            case UndoDeletePlan():
                for event_id in action.event_ids:
                    try:
                        self._service.events().delete(
                            calendarId=action.calendar_id, eventId=event_id
                        ).execute()
                    except HttpError:
                        # One already-gone block shouldn't abort the whole undo.
                        continue
                return {
                    "undo": {
                        "type": "restore_plan",
                        "calendar_id": action.calendar_id,
                        "blocks": action.blocks,
                    }
                }

            case UndoRestorePlan():
                created_ids = self._create_blocks(action.calendar_id, action.blocks)
                return {
                    "undo": {
                        "type": "delete_plan",
                        "calendar_id": action.calendar_id,
                        "event_ids": created_ids,
                        "blocks": action.blocks,
                    }
                }
