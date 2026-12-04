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

from app.config import settings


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

    def tightest(self, key: str, *, now: datetime | None = None) -> tuple[Quota, int] | None:
        """The quota this key is closest to exhausting, with how many events it
        has left — None if the key has no history to speak of.
        """
        moment = now or datetime.now(timezone.utc)
        hits = self._hits.get(key)
        if not hits:
            return None
        left = [
            (quota, max(quota.limit - sum(1 for hit in hits if moment - hit <= quota.per), 0))
            for quota in self._quotas
        ]
        return min(left, key=lambda pair: pair[1] / pair[0].limit)

    def forget(self, key: str) -> None:
        self._hits.pop(key, None)

    def refund(self, key: str) -> None:
        """Takes back the most recent event — for work that turned out not to
        happen. Events are recorded in order, so the last one is it.
        """
        hits = self._hits.get(key)
        if hits:
            hits.pop()
            if not hits:
                del self._hits[key]

    def clear(self) -> None:
        self._hits.clear()


HOUR, DAY, WEEK = timedelta(hours=1), timedelta(days=1), timedelta(days=7)

#: Every AI command, typed or spoken, costs a model call. Generous enough that
#: ordinary use never notices, low enough that a stuck client or a leaked token
#: cannot run up an unbounded bill overnight.
command_limiter = RateLimiter(
    Quota(settings.command_limit_per_hour, HOUR), Quota(settings.command_limit_per_day, DAY)
)

#: Speech is the expensive half — a Deepgram stream on top of the model call —
#: so voice gets a weekly allowance with a daily burst guard. It is counted
#: *in addition to* the command quota above, never instead of it.
voice_limiter = RateLimiter(Quota(settings.voice_limit_per_day, DAY), Quota(settings.voice_limit_per_week, WEEK))

#: The spend backstop: every command from every user, under one key. Whatever
#: the per-user numbers add up to, the bill cannot pass this.
global_limiter = RateLimiter(Quota(settings.global_command_limit_per_day, DAY))
_EVERYONE = "everyone"


@dataclass(frozen=True)
class Refusal:
    """Why a command was not admitted, and what the user can do about it."""

    retry_after: timedelta
    #: True when only the voice allowance is spent, so typing still works.
    typing_still_works: bool
    #: True when the global daily ceiling was hit — nothing the user did.
    at_capacity: bool = False

    @property
    def message(self) -> str:
        wait = _describe_wait(self.retry_after)
        if self.at_capacity:
            return f"Tonavo has hit its limit for today, for everyone. Try again in {wait}."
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
    if not global_limiter.has_room(_EVERYONE):
        wait = global_limiter.retry_after(_EVERYONE) or timedelta(minutes=1)
        return Refusal(retry_after=wait, typing_still_works=False, at_capacity=True)

    limiters = (command_limiter, voice_limiter) if voice else (command_limiter,)
    if all(limiter.has_room(user_id) for limiter in limiters):
        for limiter in limiters:
            limiter.allow(user_id)
        global_limiter.allow(_EVERYONE)
        return None

    waits = [wait for limiter in limiters if (wait := limiter.retry_after(user_id))]
    return Refusal(
        retry_after=max(waits, default=timedelta(minutes=1)),
        typing_still_works=voice and command_limiter.has_room(user_id),
    )


#: Searches, per user and for everyone: each costs about ten commands.
search_limiter = RateLimiter(Quota(settings.search_limit_per_day, DAY))
global_search_limiter = RateLimiter(Quota(settings.global_search_limit_per_day, DAY))


def can_search(user_id: str) -> bool:
    """Whether a command may offer the model web search at all."""
    return search_limiter.has_room(user_id) and global_search_limiter.has_room(_EVERYONE)


def spend_searches(user_id: str, count: int) -> None:
    """Records searches the model made. Server-side searches can't be refused
    after the fact, so the cap works by withholding the tool once it's reached."""
    for _ in range(count):
        search_limiter.allow(user_id)
        global_search_limiter.allow(_EVERYONE)


def refund(user_id: str, *, voice: bool) -> None:
    """Gives back a command that `admit` spent but that never did anything
    paid — a voice session opened and abandoned before a word was said.
    """
    for limiter in (command_limiter, voice_limiter) if voice else (command_limiter,):
        limiter.refund(user_id)
    global_limiter.refund(_EVERYONE)


#: Tell the user once they are this close to the end of an allowance.
_WARN_AT_FRACTION_LEFT = 0.2


def usage_warning(user_id: str, *, voice: bool) -> str | None:
    """A heads-up like "6 voice commands left today", once the user is within a
    fifth of an allowance — so the limit is a surprise to nobody. Call it after
    `admit`, which is what spent the command being reported on.
    """
    limiter, noun = (voice_limiter, "voice command") if voice else (command_limiter, "command")
    tightest = limiter.tightest(user_id)
    if tightest is None:
        return None
    quota, left = tightest
    if left / quota.limit > _WARN_AT_FRACTION_LEFT:
        return None
    when = "this hour" if quota.per <= HOUR else "today" if quota.per <= DAY else "this week"
    if left == 0:
        return f"That was your last {noun} {when}."
    return f"{left} {noun}{'' if left == 1 else 's'} left {when}."


def _describe_wait(wait: timedelta) -> str:
    minutes = max(round(wait.total_seconds() / 60), 1)
    if minutes < 60:
        return f"{minutes} minute{'s' if minutes != 1 else ''}"
    hours = round(minutes / 60)
    if hours < 48:
        return f"about {hours} hour{'s' if hours != 1 else ''}"
    return f"about {round(hours / 24)} days"
