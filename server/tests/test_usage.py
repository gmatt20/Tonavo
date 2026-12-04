from datetime import datetime, timedelta, timezone
from unittest.mock import AsyncMock, MagicMock, patch

import pytest

from app import rate_limit
from app.main import _resolve_command
from app.rate_limit import Quota, RateLimiter, usage_warning
from app.schemas.actions import IntentResult
from app.usage import CommandUsage

START = datetime(2026, 12, 1, 9, 0, tzinfo=timezone.utc)
DAY = timedelta(days=1)
WEEK = timedelta(days=7)


# --- the allowance warning ---------------------------------------------------


def test_tightest_is_none_without_history():
    assert RateLimiter(Quota(5, DAY)).tightest("ann", now=START) is None


def test_tightest_picks_the_quota_closest_to_running_out():
    limiter = RateLimiter(Quota(10, DAY), Quota(100, WEEK))
    for _ in range(8):
        limiter.allow("ann", now=START)

    quota, left = limiter.tightest("ann", now=START)

    assert quota.per == DAY
    assert left == 2


@pytest.fixture
def voice_of_ten(monkeypatch):
    monkeypatch.setattr(rate_limit, "voice_limiter", RateLimiter(Quota(10, DAY)))
    return rate_limit.voice_limiter


def test_no_warning_while_the_allowance_is_comfortable(voice_of_ten):
    for _ in range(7):
        voice_of_ten.allow("ann")

    assert usage_warning("ann", voice=True) is None


def test_warns_once_within_a_fifth_of_the_allowance(voice_of_ten):
    for _ in range(8):
        voice_of_ten.allow("ann")

    assert usage_warning("ann", voice=True) == "2 voice commands left today."


def test_warning_is_singular_for_the_last_but_one(voice_of_ten):
    for _ in range(9):
        voice_of_ten.allow("ann")

    assert usage_warning("ann", voice=True) == "1 voice command left today."


def test_the_last_command_says_so(voice_of_ten):
    for _ in range(10):
        voice_of_ten.allow("ann")

    assert usage_warning("ann", voice=True) == "That was your last voice command today."


def test_a_weekly_allowance_is_described_as_this_week(monkeypatch):
    monkeypatch.setattr(rate_limit, "voice_limiter", RateLimiter(Quota(5, WEEK)))
    for _ in range(5):
        rate_limit.voice_limiter.allow("ann")

    assert usage_warning("ann", voice=True) == "That was your last voice command this week."


def test_typed_commands_are_judged_against_the_command_budget(monkeypatch):
    monkeypatch.setattr(rate_limit, "command_limiter", RateLimiter(Quota(5, timedelta(hours=1))))
    monkeypatch.setattr(rate_limit, "voice_limiter", RateLimiter(Quota(1, DAY)))
    for _ in range(4):
        rate_limit.command_limiter.allow("ann")

    assert usage_warning("ann", voice=False) == "1 command left this hour."


# --- the usage log -----------------------------------------------------------


def test_the_log_line_has_counts_and_no_content():
    usage = CommandUsage("user_1", "voice", audio_seconds=4.26)
    usage.tokens = {"input_tokens": 1800, "output_tokens": 120, "cache_read_input_tokens": 1500}

    assert usage.line() == (
        "command_usage user=user_1 kind=voice audio_seconds=4.3"
        " input_tokens=1800 output_tokens=120 cache_read_tokens=1500 cache_write_tokens=0"
        " web_searches=0 web_fetches=0"
    )


def test_a_command_that_never_reached_the_model_still_logs_zeroes():
    assert "input_tokens=0 output_tokens=0" in CommandUsage("user_1", "text").line()


def test_token_counts_never_reach_the_client():
    result = IntentResult(transcript="hi", actions=[], reply="Hello.", usage={"input_tokens": 5})

    assert "usage" not in result.model_dump()
    assert "usage" not in result.model_dump(mode="json")


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
async def test_resolve_command_records_the_models_token_counts(mock_parse):
    mock_parse.return_value = IntentResult(
        transcript="hi", actions=[], reply="Hello.", usage={"input_tokens": 900, "output_tokens": 40}
    )
    usage = CommandUsage("user_1", "text")

    await _resolve_command("hi", MagicMock(), {"events": []}, set(), "UTC", [], None, False, usage=usage)

    assert usage.tokens == {"input_tokens": 900, "output_tokens": 40}


@patch("app.main._intent_parser.parse", new_callable=AsyncMock)
async def test_resolve_command_attaches_the_warning_only_when_there_is_one(mock_parse, voice_of_ten):
    mock_parse.return_value = IntentResult(transcript="hi", actions=[], reply="Hello.")
    usage = CommandUsage("ann", "voice")
    args = ("hi", MagicMock(), {"events": []}, set(), "UTC", [], None, False)

    voice_of_ten.allow("ann")
    quiet = await _resolve_command(*args, usage=usage)
    for _ in range(7):
        voice_of_ten.allow("ann")
    warned = await _resolve_command(*args, usage=usage)

    assert "usage_warning" not in quiet
    assert warned["usage_warning"] == "2 voice commands left today."
