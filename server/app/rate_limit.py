"""Per-user caps on the paths that cost real money.

The exposure here is spend, not traffic: every voice session is a Deepgram
transcription plus a Claude call, and every one of those is billed. So the
limits are counted per authenticated user rather than per IP — an IP cap would
punish a shared network while doing nothing about one signed-in account
looping a script.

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

    def has_room(self, key: str, *, now: datetime | None = None) -> bool:
        """Whether one more event would be permitted, recording nothing."""
        moment = now or datetime.now(timezone.utc)
        hits = self._hits.get(key)
        if hits is not None:
            # Anything older than the widest window can never matter again.
            while hits and moment - hits[0] > self._longest:
                hits.popleft()
            if not hits:
                del self._hits[key]
                hits = None
        return all(
            sum(1 for hit in hits or () if moment - hit <= quota.per) < quota.limit for quota in self._quotas
        )

    def allow(self, key: str, *, now: datetime | None = None) -> bool:
        """Records and permits one event, or returns False having recorded
        nothing — a refused request must not count against the next one.
        """
        moment = now or datetime.now(timezone.utc)
        if not self.has_room(key, now=moment):
            return False
        self._hits.setdefault(key, deque()).append(moment)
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

    def clear(self) -> None:
        self._hits.clear()


#: Every AI command, typed or spoken, costs a model call. Generous enough that
#: ordinary use never notices, low enough that a stuck client or a leaked token
#: cannot run up an unbounded bill overnight.
COMMAND_QUOTAS = (Quota(limit=40, per=timedelta(hours=1)), Quota(limit=200, per=timedelta(days=1)))

#: Speech is the expensive half — a Deepgram stream on top of the model call —
#: so voice gets a weekly allowance with a daily burst guard. It is counted
#: *in addition to* the command quota above, never instead of it.
VOICE_QUOTAS = (Quota(limit=30, per=timedelta(days=1)), Quota(limit=120, per=timedelta(days=7)))

command_limiter = RateLimiter(*COMMAND_QUOTAS)
voice_limiter = RateLimiter(*VOICE_QUOTAS)


@dataclass(frozen=True)
class Refusal:
    """Why a command was not admitted, and what the user can do about it."""

    retry_after: timedelta
    #: True when only the voice allowance is spent, so typing still works.
    typing_still_works: bool

    @property
    def message(self) -> str:
        wait = _describe_wait(self.retry_after)
        if self.typing_still_works:
            return f"You've used your voice commands for now. Typing still works, and voice is back in {wait}."
        return f"You're going a little fast. Try again in {wait}."


def admit(user_id: str, *, voice: bool) -> Refusal | None:
    """Spends one command from the user's budgets, or says why it can't.

    A voice command draws on both the command and voice budgets, and nothing is
    recorded unless both have room — being refused by one must not use up the
    other. Call this just before the paid work, after anything that can fail
    for free, so a failed attempt costs the user nothing.
    """
    limiters = (command_limiter, voice_limiter) if voice else (command_limiter,)
    if all(limiter.has_room(user_id) for limiter in limiters):
        for limiter in limiters:
            limiter.allow(user_id)
        return None

    waits = [wait for limiter in limiters if (wait := limiter.retry_after(user_id))]
    return Refusal(
        retry_after=max(waits, default=timedelta(minutes=1)),
        typing_still_works=voice and command_limiter.has_room(user_id),
    )


def _describe_wait(wait: timedelta) -> str:
    minutes = max(round(wait.total_seconds() / 60), 1)
    if minutes < 60:
        return f"{minutes} minute{'s' if minutes != 1 else ''}"
    hours = round(minutes / 60)
    if hours < 48:
        return f"about {hours} hour{'s' if hours != 1 else ''}"
    return f"about {round(hours / 24)} days"
