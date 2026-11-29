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
HEAD = "0004"  # latest Alembic revision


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


# --- API tests (B2) ---------------------------------------------------------

CLEAN_SQL = (
    "DELETE FROM sessions; DELETE FROM otp_codes; DELETE FROM auth_tickets; "
    "DELETE FROM auth_attempts; DELETE FROM house_photos; DELETE FROM household_members; DELETE FROM parcels; "
    "DELETE FROM houses; DELETE FROM delivery_partners; DELETE FROM users;"
)


class FakeClock:
    def __init__(self) -> None:
        import datetime as dt

        self.now = dt.datetime(2026, 11, 27, 10, 0, tzinfo=dt.UTC)

    def advance(self, **kwargs) -> None:
        import datetime as dt

        self.now += dt.timedelta(**kwargs)


class CapturingSender:
    """Keeps sent codes in memory for the test (nothing is logged)."""

    def __init__(self) -> None:
        self.sent: list[tuple[str, str, str]] = []

    def send(self, phone: str, purpose: str, code: str) -> None:
        self.sent.append((phone, purpose, code))

    def last_code(self) -> str:
        return self.sent[-1][2]


class Api:
    def __init__(self, client, clock, sender, engine) -> None:
        self.client, self.clock, self.sender, self.engine = client, clock, sender, engine

    def post(self, path: str, json=None, token: str | None = None, **kw):
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        return self.client.post("/api/v1" + path, json=json, headers=headers, **kw)

    def get(self, path: str, token: str | None = None):
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        return self.client.get("/api/v1" + path, headers=headers)

    def delete(self, path: str, json=None, token: str | None = None):
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        return self.client.request("DELETE", "/api/v1" + path, json=json, headers=headers)

    def request(self, method: str, path: str, token: str | None = None, json=None,
                content=None, headers: dict | None = None):
        """Any method; `content` sends raw bytes (photos)."""
        h = {"Authorization": f"Bearer {token}"} if token else {}
        h.update(headers or {})
        kw = {"json": json} if content is None else {"content": content}
        return self.client.request(method, "/api/v1" + path, headers=h, **kw)

    def sql(self, query: str, **params):
        with self.engine.begin() as c:
            return c.execute(text(query), params)

    def scalar(self, query: str, **params):
        with self.engine.begin() as c:
            return c.execute(text(query), params).scalar()


@pytest.fixture
def clock() -> FakeClock:
    return FakeClock()


@pytest.fixture
def api(use_database_url, test_database_url, migrated_engine, monkeypatch, clock, tmp_path):
    """App on geopost_test (empty tables), APP_ENV=dev, fake clock, capturing sender,
    photos in a temporary folder (never the real PHOTO_DIR)."""
    from app.api import auth as auth_api
    from app.auth.common import get_now
    from app.main import create_app

    monkeypatch.setenv("APP_ENV", "dev")
    monkeypatch.setenv("PHOTO_DIR", str(tmp_path / "photos"))
    use_database_url(test_database_url)
    with migrated_engine.begin() as c:
        c.execute(text(CLEAN_SQL))
    sender = CapturingSender()
    app = create_app()
    app.dependency_overrides[get_now] = lambda: clock.now
    app.dependency_overrides[auth_api.get_otp_sender] = lambda: sender
    with TestClient(app) as client:
        yield Api(client, clock, sender, migrated_engine)
    with migrated_engine.begin() as c:
        c.execute(text(CLEAN_SQL))
