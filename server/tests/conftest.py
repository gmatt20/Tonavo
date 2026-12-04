import pytest

from app.rate_limit import (
    command_limiter, global_limiter, global_search_limiter, search_limiter, voice_limiter,
)


@pytest.fixture(autouse=True)
def fresh_rate_limits():
    """The limiters are module-level, so without this one test's commands
    would count against the next test's user.
    """
    limiters = (command_limiter, voice_limiter, global_limiter, search_limiter, global_search_limiter)
    for limiter in limiters:
        limiter.clear()
    yield
    for limiter in limiters:
        limiter.clear()


@pytest.fixture(autouse=True)
def one_shot_resolver_unless_asked(monkeypatch):
    """Endpoint tests mock the one-shot parser; with the agent as the default
    resolver they would otherwise call the real model. Agent tests opt in."""
    from app.config import settings

    monkeypatch.setattr(settings, "resolver", "oneshot")
