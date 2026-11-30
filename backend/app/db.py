"""SQLAlchemy 2 engine and sessions."""

import logging
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from functools import lru_cache

from sqlalchemy import Connection, Engine, create_engine
from sqlalchemy.orm import Session, sessionmaker

from app.config import get_settings

logger = logging.getLogger(__name__)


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


_HOOKS = "geopost_hooks"


def get_db() -> Iterator[Connection]:
    """FastAPI dependency: one connection and transaction per request.

    Commits when the endpoint returns (also for error answers it returns, so
    counters like wrong OTP tries are kept); rolls back if it raises.
    Work registered with after_commit / after_rollback (photo files) runs
    once the transaction has really committed or rolled back.
    """
    with transaction() as conn:
        yield conn


@contextmanager
def transaction() -> Iterator[Connection]:
    """One connection and transaction with after_commit / after_rollback hooks
    (used by get_db and by the server console)."""
    hooks: dict[str, list[Callable[[], None]]] = {"commit": [], "rollback": []}
    try:
        with get_engine().begin() as conn:
            conn.info[_HOOKS] = hooks
            try:
                yield conn
            finally:
                conn.info.pop(_HOOKS, None)  # info belongs to the pooled connection
    except BaseException:
        _run(hooks["rollback"])
        raise
    _run(hooks["commit"])


def _run(callbacks: list[Callable[[], None]]) -> None:
    for callback in callbacks:
        try:
            callback()
        except OSError as exc:  # hooks do file work; the transaction is over, log the type only
            logger.warning("db hook failed (%s)", type(exc).__name__)


def after_commit(conn: Connection, callback: Callable[[], None]) -> None:
    """Run callback after this request's transaction commits (never on rollback)."""
    conn.info[_HOOKS]["commit"].append(callback)


def after_rollback(conn: Connection, callback: Callable[[], None]) -> None:
    """Run callback if this request's transaction rolls back."""
    conn.info[_HOOKS]["rollback"].append(callback)


def get_session() -> Iterator[Session]:
    """FastAPI dependency: one session per request."""
    with _session_factory()() as session:
        yield session
