import pytest

from app.intent.calendar_view import CalendarView, parse_calendar_view


def test_parse_calendar_view_returns_none_when_absent():
    assert parse_calendar_view(None) is None


def test_parse_calendar_view_parses_a_valid_payload():
    view = parse_calendar_view({
        "mode": "week",
        "window_start": "2026-11-01T00:00:00Z",
        "window_end": "2026-11-08T00:00:00Z",
    })
    assert isinstance(view, CalendarView)
    assert view.mode == "week"
    assert view.window_start.isoformat() == "2026-11-01T00:00:00+00:00"


@pytest.mark.parametrize("value", [
    {"mode": "decade", "window_start": "2026-11-01T00:00:00Z", "window_end": "2026-11-08T00:00:00Z"},
    {"mode": "week", "window_start": "not-a-date", "window_end": "2026-11-08T00:00:00Z"},
    {"mode": "week"},
    "week",
])
def test_parse_calendar_view_rejects_malformed_payloads(value):
    with pytest.raises(ValueError):
        parse_calendar_view(value)
