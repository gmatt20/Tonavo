"""A seeded, isolated calendar plus the production client pointed at it."""

from __future__ import annotations

from datetime import date, datetime, time, timedelta
from zoneinfo import ZoneInfo

from app.calendar.google_calendar import GoogleCalendarClient
from evals.sim.google_fake import FakeCalendarService

WEEKDAYS = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")


class SimCalendarClient(GoogleCalendarClient):
    """The real client, talking to the fake service from every thread."""

    def __init__(self, service: FakeCalendarService) -> None:
        super().__init__(credentials=None, calendar_id="primary")
        self._fake = service

    @property
    def _service(self):
        return self._fake


class World:
    """A user's calendar at a fixed moment.

    `now` is a Monday morning by default so "tomorrow", "Friday" and "next
    week" each have one right answer. Days are addressed by offset from that
    Monday (0 = this Monday, 4 = this Friday, 7 = next Monday).
    """

    def __init__(self, now: datetime | None = None, tz: str = "America/Los_Angeles") -> None:
        self.zone = ZoneInfo(tz)
        self.tz = tz
        self.now = now or datetime(2026, 11, 16, 9, 0, tzinfo=self.zone)
        self.monday = (self.now - timedelta(days=self.now.weekday())).date()
        self.service = FakeCalendarService(tz)
        self.client = SimCalendarClient(self.service)

    # --- addressing ---------------------------------------------------------

    def day(self, offset: int) -> date:
        return self.monday + timedelta(days=offset)

    def at(self, offset: int, hour: int, minute: int = 0) -> datetime:
        return datetime.combine(self.day(offset), time(hour, minute), tzinfo=self.zone)

    # --- seeding --------------------------------------------------------------

    def add(self, title: str, offset: int, start: float, hours: float, *, days: str | None = None,
            location: str | None = None, attendees: list[str] | None = None, description: str | None = None,
            calendar: str = "primary", count: int | None = None, color: str | None = None,
            interval: int = 1) -> str:
        """One event, or a weekly series when `days` is given ("MO,WE")."""
        begin = self.at(offset, int(start), round((start % 1) * 60))
        body: dict = {
            "summary": title,
            "start": {"dateTime": begin.isoformat(), "timeZone": self.tz},
            "end": {"dateTime": (begin + timedelta(hours=hours)).isoformat(), "timeZone": self.tz},
        }
        if days:
            rule = (f"RRULE:FREQ=WEEKLY;BYDAY={days}" + (f";INTERVAL={interval}" if interval > 1 else "")
                    + (f";COUNT={count}" if count else ""))
            body["recurrence"] = [rule]
        if location:
            body["location"] = location
        if description:
            body["description"] = description
        if attendees:
            body["attendees"] = [{"email": email} for email in attendees]
        if color:
            body["colorId"] = color
        return self.service.events().insert(calendarId=calendar, body=body).execute()["id"]

    def all_day(self, title: str, offset: int, days: int = 1) -> str:
        body = {"summary": title, "start": {"date": self.day(offset).isoformat()},
                "end": {"date": self.day(offset + days).isoformat()}}
        return self.service.events().insert(calendarId="primary", body=body).execute()["id"]

    # --- reading back --------------------------------------------------------

    def events(self, first: int = -7, last: int = 70) -> list[dict]:
        """Every event and instance between two day offsets, in the user's zone."""
        lo = datetime.combine(self.day(first), time(0), tzinfo=self.zone)
        hi = datetime.combine(self.day(last), time(0), tzinfo=self.zone)
        items = []
        for cid in self.service.calendars:
            listed = self.service.events().list(calendarId=cid, timeMin=lo.isoformat(), timeMax=hi.isoformat(),
                                                singleEvents=True, timeZone=self.tz).execute()["items"]
            items += [{**event, "calendarId": cid} for event in listed]
        return items
