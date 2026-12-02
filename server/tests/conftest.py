import pytest

from app.rate_limit import command_limiter, voice_limiter


@pytest.fixture(autouse=True)
def fresh_rate_limits():
    """The limiters are module-level, so without this one test's commands
    would count against the next test's user.
    """
    command_limiter.clear()
    voice_limiter.clear()
    yield
    command_limiter.clear()
    voice_limiter.clear()
