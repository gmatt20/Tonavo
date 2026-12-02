from datetime import datetime, timedelta, timezone

import pytest

from app.rate_limit import Quota, RateLimiter

START = datetime(2026, 12, 1, 9, 0, tzinfo=timezone.utc)
HOUR = timedelta(hours=1)
DAY = timedelta(days=1)
WEEK = timedelta(days=7)


def test_a_limiter_with_no_quotas_is_refused():
    with pytest.raises(ValueError):
        RateLimiter()


def test_allows_up_to_the_limit_then_refuses():
    limiter = RateLimiter(Quota(3, HOUR))

    assert [limiter.allow("ann", now=START) for _ in range(4)] == [True, True, True, False]


def test_a_refused_request_does_not_count_against_the_next_one():
    limiter = RateLimiter(Quota(2, HOUR))
    limiter.allow("ann", now=START)
    limiter.allow("ann", now=START)

    for _ in range(10):
        assert not limiter.allow("ann", now=START + timedelta(minutes=30))

    # Only the two real events are in the window, so it clears on schedule.
    assert limiter.allow("ann", now=START + HOUR + timedelta(seconds=1))


def test_the_window_rolls_rather_than_resetting_on_a_clock_boundary():
    limiter = RateLimiter(Quota(2, HOUR))
    limiter.allow("ann", now=START)
    limiter.allow("ann", now=START + timedelta(minutes=40))

    # The first event has aged out; the second has not.
    assert limiter.allow("ann", now=START + timedelta(minutes=61))
    assert not limiter.allow("ann", now=START + timedelta(minutes=62))


def test_users_do_not_share_a_budget():
    limiter = RateLimiter(Quota(1, HOUR))

    assert limiter.allow("ann", now=START)
    assert not limiter.allow("ann", now=START)
    assert limiter.allow("ben", now=START)


def test_every_quota_applies_and_the_tightest_one_wins():
    limiter = RateLimiter(Quota(2, HOUR), Quota(3, DAY))

    assert limiter.allow("ann", now=START)
    assert limiter.allow("ann", now=START)
    assert not limiter.allow("ann", now=START + timedelta(minutes=5))  # hourly
    assert limiter.allow("ann", now=START + timedelta(hours=2))  # third of the day
    assert not limiter.allow("ann", now=START + timedelta(hours=4))  # daily


def test_a_weekly_allowance_outlasts_the_daily_burst_guard():
    limiter = RateLimiter(Quota(2, DAY), Quota(3, WEEK))

    assert limiter.allow("ann", now=START)
    assert limiter.allow("ann", now=START + timedelta(hours=1))
    assert limiter.allow("ann", now=START + timedelta(days=1, hours=2))
    # A fresh day, but the week's allowance is spent.
    assert not limiter.allow("ann", now=START + timedelta(days=2))
    # The first event leaves the week window, which frees one.
    assert limiter.allow("ann", now=START + WEEK + timedelta(minutes=1))


def test_retry_after_is_none_when_not_limited():
    limiter = RateLimiter(Quota(2, HOUR))

    assert limiter.retry_after("ann", now=START) is None
    limiter.allow("ann", now=START)
    assert limiter.retry_after("ann", now=START) is None


def test_retry_after_is_the_wait_until_the_oldest_event_ages_out():
    limiter = RateLimiter(Quota(2, HOUR))
    limiter.allow("ann", now=START)
    limiter.allow("ann", now=START + timedelta(minutes=10))

    assert limiter.retry_after("ann", now=START + timedelta(minutes=20)) == timedelta(minutes=40)


def test_retry_after_reports_the_longest_wait_when_several_quotas_are_over():
    limiter = RateLimiter(Quota(1, HOUR), Quota(2, DAY))
    limiter.allow("ann", now=START)
    limiter.allow("ann", now=START + timedelta(hours=2))

    # Both are over: the hourly frees in 1h after the 2nd event, the daily only
    # when the first event is 24h old.
    assert limiter.retry_after("ann", now=START + timedelta(hours=3)) == timedelta(hours=21)


def test_waiting_the_reported_time_makes_the_next_request_succeed():
    limiter = RateLimiter(Quota(1, HOUR), Quota(2, DAY))
    limiter.allow("ann", now=START)
    limiter.allow("ann", now=START + timedelta(hours=2))
    now = START + timedelta(hours=3)
    wait = limiter.retry_after("ann", now=now)

    assert wait is not None
    assert limiter.allow("ann", now=now + wait + timedelta(seconds=1))


def test_forget_clears_one_user_only():
    limiter = RateLimiter(Quota(1, HOUR))
    limiter.allow("ann", now=START)
    limiter.allow("ben", now=START)

    limiter.forget("ann")

    assert limiter.allow("ann", now=START)
    assert not limiter.allow("ben", now=START)
    limiter.forget("nobody")  # unknown keys are fine


def test_old_events_are_dropped_so_memory_does_not_grow_without_bound():
    limiter = RateLimiter(Quota(1000, HOUR))
    for minute in range(120):
        limiter.allow("ann", now=START + timedelta(minutes=minute))

    assert len(limiter._hits["ann"]) <= 61


def test_has_room_records_nothing():
    limiter = RateLimiter(Quota(1, HOUR))

    assert limiter.has_room("ann", now=START)
    assert limiter.has_room("ann", now=START)
    assert limiter.allow("ann", now=START)
    assert not limiter.has_room("ann", now=START)


# --- admit: the budgets a command draws on ---------------------------------


@pytest.fixture
def small_budgets(monkeypatch):
    """Two typed commands, one of which may be spoken."""
    from app import rate_limit

    monkeypatch.setattr(rate_limit, "command_limiter", RateLimiter(Quota(2, DAY)))
    monkeypatch.setattr(rate_limit, "voice_limiter", RateLimiter(Quota(1, DAY)))
    return rate_limit


def test_a_typed_command_spends_only_the_command_budget(small_budgets):
    assert small_budgets.admit("ann", voice=False) is None
    assert small_budgets.admit("ann", voice=False) is None
    refusal = small_budgets.admit("ann", voice=False)

    assert refusal is not None
    assert not refusal.typing_still_works
    # Voice was never touched.
    assert small_budgets.voice_limiter.has_room("ann")


def test_a_voice_command_spends_both_budgets(small_budgets):
    assert small_budgets.admit("ann", voice=True) is None

    assert not small_budgets.voice_limiter.has_room("ann")
    assert small_budgets.command_limiter.has_room("ann")  # 1 of 2 used


def test_an_exhausted_voice_budget_still_lets_the_user_type(small_budgets):
    small_budgets.admit("ann", voice=True)

    refusal = small_budgets.admit("ann", voice=True)

    assert refusal is not None
    assert refusal.typing_still_works
    assert "Typing still works" in refusal.message
    assert small_budgets.admit("ann", voice=False) is None


def test_being_refused_by_voice_does_not_spend_the_command_budget(small_budgets):
    small_budgets.admit("ann", voice=True)
    for _ in range(5):
        small_budgets.admit("ann", voice=True)

    assert small_budgets.command_limiter.has_room("ann")


def test_a_refusal_says_how_long_to_wait(small_budgets):
    small_budgets.admit("ann", voice=True)

    refusal = small_budgets.admit("ann", voice=True)

    assert timedelta(hours=23) < refusal.retry_after <= DAY
    assert "24 hours" in refusal.message


def test_when_everything_is_spent_the_message_does_not_promise_typing(small_budgets):
    small_budgets.admit("ann", voice=False)
    small_budgets.admit("ann", voice=False)

    refusal = small_budgets.admit("ann", voice=True)

    assert not refusal.typing_still_works
    assert "Typing still works" not in refusal.message


@pytest.mark.parametrize(
    ("wait", "expected"),
    [
        (timedelta(seconds=10), "1 minute"),
        (timedelta(minutes=5), "5 minutes"),
        (timedelta(minutes=90), "about 2 hours"),
        (timedelta(hours=26), "about 26 hours"),
        (timedelta(days=5), "about 5 days"),
    ],
)
def test_waits_are_described_in_plain_words(wait, expected):
    from app.rate_limit import Refusal

    assert expected in Refusal(retry_after=wait, typing_still_works=False).message


# --- the global ceiling ------------------------------------------------------


def test_the_global_ceiling_refuses_everyone_once_it_is_spent(monkeypatch):
    from app import rate_limit

    monkeypatch.setattr(rate_limit, "global_limiter", RateLimiter(Quota(2, DAY)))

    assert rate_limit.admit("ann", voice=False) is None
    assert rate_limit.admit("ben", voice=True) is None
    refusal = rate_limit.admit("cat", voice=False)

    assert refusal is not None
    assert refusal.at_capacity
    assert "for everyone" in refusal.message
    assert not refusal.typing_still_works


def test_a_user_refused_by_their_own_limit_does_not_use_up_the_global_ceiling(monkeypatch):
    from app import rate_limit

    monkeypatch.setattr(rate_limit, "command_limiter", RateLimiter(Quota(1, DAY)))
    monkeypatch.setattr(rate_limit, "global_limiter", RateLimiter(Quota(2, DAY)))
    rate_limit.admit("ann", voice=False)

    for _ in range(5):
        rate_limit.admit("ann", voice=False)

    assert rate_limit.admit("ben", voice=False) is None  # the second and last global slot


def test_limits_come_from_settings():
    from app.config import settings
    from app.rate_limit import command_limiter, global_limiter, voice_limiter

    assert command_limiter._quotas == (
        Quota(settings.command_limit_per_hour, HOUR),
        Quota(settings.command_limit_per_day, DAY),
    )
    assert voice_limiter._quotas == (
        Quota(settings.voice_limit_per_day, DAY),
        Quota(settings.voice_limit_per_week, WEEK),
    )
    assert global_limiter._quotas == (Quota(settings.global_command_limit_per_day, DAY),)


def test_refund_takes_back_the_latest_event():
    limiter = RateLimiter(Quota(2, HOUR))
    limiter.allow("ann", now=START)
    limiter.allow("ann", now=START)

    limiter.refund("ann")

    assert limiter.allow("ann", now=START)
    assert not limiter.allow("ann", now=START)


def test_refund_with_nothing_to_take_back_is_harmless():
    limiter = RateLimiter(Quota(1, HOUR))

    limiter.refund("ann")

    assert limiter.allow("ann", now=START)


def test_refunding_a_voice_command_restores_every_budget_it_spent(small_budgets, monkeypatch):
    monkeypatch.setattr(small_budgets, "global_limiter", RateLimiter(Quota(1, DAY)))
    small_budgets.admit("ann", voice=True)
    assert small_budgets.admit("ann", voice=True) is not None  # voice and global both spent

    small_budgets.refund("ann", voice=True)

    assert small_budgets.admit("ann", voice=True) is None
