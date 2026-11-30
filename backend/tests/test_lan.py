"""A1 item 2: phone access on home Wi-Fi (dev only)."""

import pytest
from fastapi.testclient import TestClient

from app import config, lan
from tests.authdata import phone


@pytest.mark.parametrize("addr", ["192.168.1.5", "10.0.0.2", "172.20.1.1", "172.16.0.1",
                                  "172.31.255.254", "192.168.0.1"])
def test_private_addresses_are_accepted(addr):
    assert lan.is_private_lan(addr)


@pytest.mark.parametrize("addr", ["8.8.8.8", "172.32.0.1", "172.15.0.1", "0.0.0.0", "", None,
                                  "127.0.0.1", "169.254.1.1", "::1", "fd00::1", "localhost",
                                  "192.168.1", "192.168.1.5.6", "192.168.1.5:8000", "not an ip"])
def test_other_addresses_are_refused(addr):
    assert not lan.is_private_lan(addr)


@pytest.mark.parametrize("argv,host", [
    (["uvicorn", "app.main:app"], None),
    (["uvicorn", "app.main:app", "--host", "0.0.0.0"], "0.0.0.0"),
    (["uvicorn", "app.main:app", "--host=192.168.1.5", "--port", "8000"], "192.168.1.5"),
    (["uvicorn", "--host", "127.0.0.1", "--host", "10.0.0.2"], "10.0.0.2"),
    (["uvicorn", "--host"], None),
])
def test_host_from_the_command_line(argv, host):
    assert lan.host_from_argv(argv) == host


def test_bind_host_prefers_the_run_lan_variable():
    argv = ["uvicorn", "--host", "0.0.0.0"]
    assert lan.bind_host({"GEOPOST_BIND_HOST": "192.168.1.5"}, argv) == "192.168.1.5"
    assert lan.bind_host({}, argv) == "0.0.0.0"
    assert lan.bind_host({}, ["pytest"]) == "127.0.0.1"  # uvicorn's default


@pytest.mark.parametrize("env", ["dev", "prod", "staging"])
@pytest.mark.parametrize("host", ["127.0.0.1", "localhost", "::1"])
def test_loopback_is_always_allowed(host, env):
    lan.check_bind_host(host, env)


def test_home_wifi_only_in_dev():
    lan.check_bind_host("192.168.1.5", "dev")
    for env in ("prod", "staging", "", "Dev"):
        with pytest.raises(lan.BindHostError, match="APP_ENV=dev"):
            lan.check_bind_host("192.168.1.5", env)


@pytest.mark.parametrize("host", ["0.0.0.0", "8.8.8.8", "::", "172.32.0.1", "example.com"])
@pytest.mark.parametrize("env", ["dev", "prod"])
def test_any_other_address_is_refused_even_in_dev(host, env):
    with pytest.raises(lan.BindHostError) as exc:
        lan.check_bind_host(host, env)
    assert host not in str(exc.value)  # the message names no address


# --- the start-up guard in create_app -----------------------------------------------

def _start(monkeypatch, use_database_url, test_database_url, env: str, host: str | None):
    monkeypatch.setenv("APP_ENV", env)
    if host is None:
        monkeypatch.delenv(lan.BIND_HOST_ENV, raising=False)
    else:
        monkeypatch.setenv(lan.BIND_HOST_ENV, host)
    use_database_url(test_database_url)
    from app.main import create_app

    return create_app()


def test_startup_refuses_wifi_address_outside_dev(monkeypatch, use_database_url, test_database_url):
    with pytest.raises(lan.BindHostError, match="APP_ENV=dev"):
        _start(monkeypatch, use_database_url, test_database_url, "prod", "192.168.1.5")


def test_startup_refuses_all_addresses(monkeypatch, use_database_url, test_database_url):
    with pytest.raises(lan.BindHostError):
        _start(monkeypatch, use_database_url, test_database_url, "dev", "0.0.0.0")


def test_startup_refuses_host_from_the_command_line(monkeypatch, use_database_url, test_database_url):
    monkeypatch.setattr("sys.argv", ["uvicorn", "app.main:app", "--host", "0.0.0.0"])
    with pytest.raises(lan.BindHostError):
        _start(monkeypatch, use_database_url, test_database_url, "dev", None)


@pytest.mark.parametrize("env,host", [("dev", "192.168.1.5"), ("prod", "127.0.0.1"), ("prod", None)])
def test_startup_allowed(monkeypatch, use_database_url, test_database_url, env, host):
    monkeypatch.setattr("sys.argv", ["uvicorn", "app.main:app"])
    app = _start(monkeypatch, use_database_url, test_database_url, env, host)
    assert config.get_settings().app_env == env
    assert app.title == "GEOPOST AI backend"


# --- the per-IP limit (B2) with phones on home Wi-Fi -----------------------------------

def test_ip_limit_counts_each_phone_address_separately(api):
    app = api.client.app
    phone_a = TestClient(app, client=("192.168.1.23", 51000))
    phone_b = TestClient(app, client=("192.168.1.24", 51000))

    def ask(c, n):
        return c.post("/api/v1/auth/otp/request", json={"phone": phone(n), "purpose": "signup"})

    for n in range(20):
        assert ask(phone_a, 300 + n).status_code == 202
        api.clock.advance(seconds=30)
    r = ask(phone_a, 400)
    assert r.status_code == 429 and r.json()["error"] == "too_many_tries"
    assert ask(phone_b, 401).status_code == 202  # another phone on the same Wi-Fi is not blocked
    hashes = [k for (k,) in api.sql("SELECT key_hash FROM auth_attempts")]
    assert all("192.168" not in k for k in hashes)  # only hashes stored
