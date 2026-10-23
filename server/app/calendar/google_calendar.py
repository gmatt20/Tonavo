"""Thin wrapper over the Google Calendar API: read context for intent resolution,
write applied actions, and support one-step undo by remembering the inverse op.
"""

from datetime import datetime

from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build

from app.auth.google_tokens import get_refresh_token
from app.calendar.credentials import credentials_from_refresh_token
from app.schemas.actions import Action, BlockTime, CreateEvent, DeleteEvent, MoveEvent


class NoLinkedGoogleAccount(Exception):
    """Raised when a user has no stored Google refresh token yet."""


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
            case CreateEvent():
                created = self._service.events().insert(
                    calendarId=self._calendar_id,
                    body={
                        "summary": action.title,
                        "start": {"dateTime": action.start.isoformat()},
                        "end": {"dateTime": action.end.isoformat()},
                    },
                ).execute()
                return {"undo": {"type": "delete_event", "event_id": created["id"]}}

            case BlockTime():
                created = self._service.events().insert(
                    calendarId=self._calendar_id,
                    body={
                        "summary": action.title,
                        "start": {"dateTime": action.start.isoformat()},
                        "end": {"dateTime": action.end.isoformat()},
                    },
                ).execute()
                return {"undo": {"type": "delete_event", "event_id": created["id"]}}

            case MoveEvent():
                before = self._service.events().get(
                    calendarId=self._calendar_id, eventId=action.event_id
                ).execute()
                self._service.events().patch(
                    calendarId=self._calendar_id,
                    eventId=action.event_id,
                    body={
                        "start": {"dateTime": action.new_start.isoformat()},
                        "end": {"dateTime": action.new_end.isoformat()},
                    },
                ).execute()
                return {
                    "undo": {
                        "type": "move_event",
                        "event_id": action.event_id,
                        "new_start": before["start"]["dateTime"],
                        "new_end": before["end"]["dateTime"],
                    }
                }

            case DeleteEvent():
                before = self._service.events().get(
                    calendarId=self._calendar_id, eventId=action.event_id
                ).execute()
                self._service.events().delete(
                    calendarId=self._calendar_id, eventId=action.event_id
                ).execute()
                return {"undo": {"type": "restore_event", "event": before}}

            case _:
                raise ValueError(f"{action.type} is not an applyable write action")
