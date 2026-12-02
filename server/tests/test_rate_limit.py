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
