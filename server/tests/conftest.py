import pytest

from app.rate_limit import command_limiter, global_limiter, voice_gate, voice_limiter


@pytest.fixture(autouse=True)
def fresh_rate_limits():
    """The limiters are module-level, so without this one test's commands
    would count against the next test's user.
    """
    limiters = (command_limiter, voice_limiter, global_limiter, voice_gate)
    for limiter in limiters:
        limiter.clear()
    yield
    for limiter in limiters:
        limiter.clear()
