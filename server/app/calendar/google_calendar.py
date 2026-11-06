"""Thin wrapper over the Google Calendar API: read context for intent resolution,
write applied actions, and support one-step undo by remembering the inverse op.
"""

from datetime import datetime

from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build

from app.auth.google_tokens import get_refresh_token
from app.calendar.credentials import credentials_from_refresh_token
from app.schemas.actions import Action, BlockTime, CreateEvent, DeleteEvent, EventDetails, UpdateEvent
from app.schemas.undo import UndoAction, UndoDeleteEvent, UndoRestoreEvent, UndoUpdateEvent


class NoLinkedGoogleAccount(Exception):
    """Raised when a user has no stored Google refresh token yet."""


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


def _event_body(details: EventDetails) -> dict:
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
    if details.recurrence:
        # Google's Event resource takes recurrence as a list of RRULE/EXRULE/
        # RDATE/EXDATE lines, even for a single rule.
        body["recurrence"] = [details.recurrence]
    if details.color_id:
        body["colorId"] = details.color_id
    return body


def _restorable_body(event: dict) -> dict:
    """The subset of a fetched Google event worth re-inserting on undo —
    its own id, etag, and other read-only fields can't be reused, and
    passing the full resource back to insert() would fail or silently
    drop them anyway.
    """
    body: dict = {"summary": event.get("summary", "")}
    body["start"] = {"dateTime": event["start"]["dateTime"]} if "dateTime" in event["start"] else {
        "date": event["start"]["date"]
    }
    body["end"] = {"dateTime": event["end"]["dateTime"]} if "dateTime" in event["end"] else {
        "date": event["end"]["date"]
    }
    if event.get("colorId"):
        body["colorId"] = event["colorId"]
    if event.get("recurrence"):
        body["recurrence"] = event["recurrence"]
    return body


class GoogleCalendarClient:
    def __init__(self, credentials: Credentials, calendar_id: str = "primary") -> None:
        self._service = build("calendar", "v3", credentials=credentials)
        self._calendar_id = calendar_id

    @classmethod
    async def for_user(cls, user_id: str, calendar_id: str = "primary") -> "GoogleCalendarClient":
        refresh_token = await get_refresh_token(user_id)
        if refresh_token is None:
            raise NoLinkedGoogleAccount(f"No Google account linked for user {user_id}.")
        return cls(credentials_from_refresh_token(refresh_token), calendar_id=calendar_id)

    def list_events(self, window_start: datetime, window_end: datetime) -> list[dict]:
        result = (
            self._service.events()
            .list(
                calendarId=self._calendar_id,
                timeMin=window_start.isoformat(),
                timeMax=window_end.isoformat(),
                singleEvents=True,
                orderBy="startTime",
            )
            .execute()
        )
        return result.get("items", [])

    def apply(self, action: Action) -> dict:
        """Apply a validated action and return enough info to undo it."""
        match action:
            case CreateEvent() | BlockTime():
                created = self._service.events().insert(
                    calendarId=self._calendar_id,
                    body=_event_body(action.event),
                ).execute()
                return {"undo": {"type": "delete_event", "event_id": created["id"]}}

            case UpdateEvent():
                before = self._service.events().get(
                    calendarId=self._calendar_id, eventId=action.event_id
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
                if action.color_id is not None:
                    patch_body["colorId"] = action.color_id

                self._service.events().patch(
                    calendarId=self._calendar_id,
                    eventId=action.event_id,
                    body=patch_body,
                ).execute()

                undo: dict = {"type": "update_event", "event_id": action.event_id}
                if action.new_start is not None:
                    undo["new_start"] = before["start"]["dateTime"]
                if action.new_end is not None:
                    undo["new_end"] = before["end"]["dateTime"]
                if action.color_id is not None:
                    undo["color_id"] = before.get("colorId")
                return {"undo": undo}

            case DeleteEvent():
                before = self._service.events().get(
                    calendarId=self._calendar_id, eventId=action.event_id
                ).execute()
                self._service.events().delete(
                    calendarId=self._calendar_id, eventId=action.event_id
                ).execute()
                return {"undo": {"type": "restore_event", "event": _restorable_body(before)}}

            case _:
                raise ValueError(f"{action.type} is not an applyable write action")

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
                return self.apply(DeleteEvent(confidence=1.0, event_id=action.event_id))

            case UndoUpdateEvent():
                return self.apply(
                    UpdateEvent(
                        confidence=1.0,
                        event_id=action.event_id,
                        new_start=action.new_start,
                        new_end=action.new_end,
                        color_id=action.color_id,
                    )
                )

            case UndoRestoreEvent():
                created = self._service.events().insert(
                    calendarId=self._calendar_id, body=action.event
                ).execute()
                return {"undo": {"type": "delete_event", "event_id": created["id"]}}
