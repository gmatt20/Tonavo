"""The one place the server asks what time it is.

Everything that needs "now" calls `now()` rather than `datetime.now()`, so an
evaluation run can pin the clock and replay a conversation against the same
Monday morning every time — a scenario about "tomorrow" means nothing if
tomorrow keeps moving.
"""

from contextlib import contextmanager
from datetime import datetime, timezone, tzinfo

_frozen: datetime | None = None


def now(tz: tzinfo = timezone.utc) -> datetime:
    return (_frozen or datetime.now(timezone.utc)).astimezone(tz)


@contextmanager
def frozen_at(moment: datetime):
    """Pins `now()` to `moment` (timezone-aware) for the duration."""
    global _frozen
    previous, _frozen = _frozen, moment
    try:
        yield
    finally:
        _frozen = previous
