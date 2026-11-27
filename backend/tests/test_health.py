from fastapi.testclient import TestClient
from sqlalchemy.engine import make_url

from app.config import BUILD_LABEL


def _secret_parts(url: str) -> list[str]:
    u = make_url(url)
    return [p for p in (u.password, u.host, u.username, "localhost", "127.0.0.1") if p]


def _leaks(url: str, text: str) -> list[int]:
    """Indexes (not values) of secret parts found, so a failure never prints a secret."""
    return [i for i, part in enumerate(_secret_parts(url)) if part in text]


def test_health_ok_when_database_is_up(client):
    r = client.get("/api/v1/health")
    assert r.status_code == 200
    body = r.json()
    assert body["status"] == "ok"
    assert body["database"] == "ok"
    assert body["postgis_version"] and body["postgis_version"][0].isdigit()
    assert body["build"] == BUILD_LABEL
    assert set(body) == {"status", "database", "postgis_version", "build"}


def test_health_has_no_password_host_or_user(client, test_database_url):
    text = client.get("/api/v1/health").text
    assert _leaks(test_database_url, text) == []


def test_health_error_hides_details(use_database_url, test_database_url, caplog):
    # Same user/password, but a port nobody listens on.
    bad = make_url(test_database_url).set(port=1).render_as_string(hide_password=False)
    use_database_url(bad)
    from app.main import create_app

    with TestClient(create_app()) as c:
        r = c.get("/api/v1/health")
    assert r.status_code == 503
    assert r.json()["database"] == "error"
    assert r.json()["postgis_version"] is None
    assert _leaks(bad, r.text) == []
    assert _leaks(bad, caplog.text) == []
