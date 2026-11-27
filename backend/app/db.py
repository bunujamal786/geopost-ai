"""SQLAlchemy 2 engine and sessions."""

from collections.abc import Iterator
from functools import lru_cache

from sqlalchemy import Connection, Engine, create_engine
from sqlalchemy.orm import Session, sessionmaker

from app.config import get_settings


@lru_cache
def get_engine() -> Engine:
    url = get_settings().database_url.get_secret_value()
    return create_engine(
        url,
        pool_pre_ping=True,
        hide_parameters=True,  # never put query values in error messages
        connect_args={"connect_timeout": 3},
    )


@lru_cache
def _session_factory() -> sessionmaker[Session]:
    return sessionmaker(bind=get_engine(), expire_on_commit=False)


def get_db() -> Iterator[Connection]:
    """FastAPI dependency: one connection and transaction per request.

    Commits when the endpoint returns (also for error answers it returns, so
    counters like wrong OTP tries are kept); rolls back if it raises.
    """
    with get_engine().begin() as conn:
        yield conn


def get_session() -> Iterator[Session]:
    """FastAPI dependency: one session per request."""
    with _session_factory()() as session:
        yield session
