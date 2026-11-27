"""Tests run against the geopost_test database, never the dev database."""

import os

import pytest
from fastapi.testclient import TestClient

from app import config, db


def _clear_caches() -> None:
    config.get_settings.cache_clear()
    db.get_engine.cache_clear()
    db._session_factory.cache_clear()


@pytest.fixture(scope="session")
def test_database_url() -> str:
    settings = config.load_settings()
    if settings.test_database_url is None:
        pytest.fail("TEST_DATABASE_URL is not set in backend/.env")
    return settings.test_database_url.get_secret_value()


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
