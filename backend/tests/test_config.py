import pytest

from app.config import SettingsError, load_settings


def test_settings_fail_clearly_without_database_url(monkeypatch):
    monkeypatch.delenv("DATABASE_URL", raising=False)
    with pytest.raises(SettingsError, match="DATABASE_URL"):
        load_settings(env_file=None)


def test_settings_repr_hides_database_url(monkeypatch):
    monkeypatch.setenv("DATABASE_URL", "postgresql+psycopg://u:s3cret@db.example:5432/x")
    settings = load_settings(env_file=None)
    assert "s3cret" not in repr(settings)
    assert "db.example" not in repr(settings)
