"""Tests run against the geopost_test database, never the dev database."""

import os

import pytest
from alembic.config import Config as AlembicConfig
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url
from sqlalchemy.pool import NullPool

from alembic import command
from app import config, db


def _clear_caches() -> None:
    config.get_settings.cache_clear()
    db.get_engine.cache_clear()
    db._session_factory.cache_clear()


TEST_DB_NAME = "geopost_test"


@pytest.fixture(scope="session")
def test_database_url() -> str:
    """TEST_DATABASE_URL, refused unless it points at geopost_test (never the main DB)."""
    settings = config.load_settings()
    if settings.test_database_url is None:
        pytest.fail("TEST_DATABASE_URL is not set in backend/.env")
    url = settings.test_database_url.get_secret_value()
    test_db = make_url(url).database
    main_db = make_url(settings.database_url.get_secret_value()).database
    if test_db != TEST_DB_NAME or test_db == main_db:
        pytest.exit(
            f"Refusing to run: TEST_DATABASE_URL must point at {TEST_DB_NAME} "
            f"(it points at {test_db!r}).",
            returncode=2,
        )
    return url


@pytest.fixture(scope="session")
def test_engine(test_database_url):
    engine = create_engine(test_database_url, poolclass=NullPool, hide_parameters=True)
    with engine.connect() as conn:
        if conn.execute(text("SELECT current_database()")).scalar_one() != TEST_DB_NAME:
            pytest.exit("Refusing to run: connected database is not geopost_test.", returncode=2)
    yield engine
    engine.dispose()


def alembic_config(connection) -> AlembicConfig:
    cfg = AlembicConfig(str(config.BACKEND_DIR / "alembic.ini"))
    cfg.attributes["connection"] = connection
    cfg.attributes["configure_logger"] = False
    return cfg


def migrate(engine, target: str) -> None:
    """Run alembic upgrade/downgrade on the test engine (never the settings URL)."""
    with engine.begin() as conn:
        cfg = alembic_config(conn)
        if target == "base":
            command.downgrade(cfg, "base")
        else:
            command.upgrade(cfg, target)


def migrate_to(engine, revision: str) -> None:
    """Downgrade the test engine to a given revision (e.g. "0001")."""
    with engine.begin() as conn:
        command.downgrade(alembic_config(conn), revision)


@pytest.fixture(scope="session")
def migrated_engine(test_engine):
    """geopost_test, freshly migrated from base to head."""
    migrate(test_engine, "base")
    migrate(test_engine, "head")
    return test_engine


@pytest.fixture
def conn(migrated_engine):
    """A connection in a transaction that is always rolled back."""
    with migrated_engine.connect() as c:
        trans = c.begin()
        try:
            yield c
        finally:
            trans.rollback()


@pytest.fixture
def use_database_url(monkeypatch):
    """Point the app at a given DATABASE_URL for one test."""

    def _use(url: str) -> None:
        monkeypatch.setenv("DATABASE_URL", url)
        _clear_caches()

    yield _use
    _clear_caches()


@pytest.fixture
def client(use_database_url, test_database_url):
    use_database_url(test_database_url)
    from app.main import create_app

    with TestClient(create_app()) as c:
        yield c


@pytest.fixture(autouse=True)
def _no_real_database_url_leak():
    """Make sure no test changes the process env for the next one."""
    before = os.environ.get("DATABASE_URL")
    yield
    assert os.environ.get("DATABASE_URL") == before
