"""Per-user caps on the paths that cost real money.

The exposure here is spend, not traffic: every voice session is a Deepgram
transcription plus a Claude call plus a speech synthesis, and every one of
those is billed. So the limits are counted per authenticated user rather
than per IP — an IP cap would punish a shared network while doing nothing
about one signed-in account looping a script.

Held in memory, which means the limits are per process. One small instance
is the intended deployment and that is fine; running several would give
each its own allowance, and enforcing a shared limit then needs Redis or
equivalent. Deliberately not built yet.
"""

from collections import deque
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone


@dataclass(frozen=True)
class Quota:
    """At most `limit` events in any rolling `per` window."""

    limit: int
    per: timedelta


class RateLimiter:
    def __init__(self, *quotas: Quota) -> None:
        if not quotas:
            raise ValueError("A limiter with no quotas would allow everything.")
        self._quotas = quotas
        self._longest = max(quota.per for quota in quotas)
        self._hits: dict[str, deque[datetime]] = {}

    def allow(self, key: str, *, now: datetime | None = None) -> bool:
        """Records and permits one event, or returns False having recorded
        nothing — a refused request must not count against the next one.
        """
        moment = now or datetime.now(timezone.utc)
        hits = self._hits.setdefault(key, deque())

        # Anything older than the widest window can never matter again.
        while hits and moment - hits[0] > self._longest:
            hits.popleft()

        for quota in self._quotas:
            if sum(1 for hit in hits if moment - hit <= quota.per) >= quota.limit:
                if not hits:
                    del self._hits[key]
                return False

        hits.append(moment)
        return True

    def retry_after(self, key: str, *, now: datetime | None = None) -> timedelta | None:
        """How long until this key could succeed, if it is currently over."""
        moment = now or datetime.now(timezone.utc)
        hits = self._hits.get(key)
        if not hits:
            return None
        waits = [
            quota.per - (moment - sorted(h for h in hits if moment - h <= quota.per)[0])
            for quota in self._quotas
            if sum(1 for hit in hits if moment - hit <= quota.per) >= quota.limit
        ]
        return max(waits) if waits else None

    def forget(self, key: str) -> None:
        self._hits.pop(key, None)


#: Generous enough that ordinary use never notices, low enough that a stuck
#: client or a leaked token cannot run up an unbounded bill overnight.
COMMAND_QUOTAS = (Quota(limit=40, per=timedelta(hours=1)), Quota(limit=200, per=timedelta(days=1)))

#: Speech is cheaper per call and fires alongside commands, so it gets more
#: headroom — it should never be the thing that blocks a real request.
SPEECH_QUOTAS = (Quota(limit=80, per=timedelta(hours=1)), Quota(limit=400, per=timedelta(days=1)))

command_limiter = RateLimiter(*COMMAND_QUOTAS)
speech_limiter = RateLimiter(*SPEECH_QUOTAS)
