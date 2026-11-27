"""Settings, read from environment variables and backend/.env.

Secrets are SecretStr, so they never show up in repr() or logs.
"""

from functools import lru_cache
from pathlib import Path

from pydantic import SecretStr, ValidationError
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parent.parent
ENV_FILE = BACKEND_DIR / ".env"

# Backend build label, shown by /api/v1/health. The app's label is separate.
BUILD_LABEL = "full-structure · 2026-11-27 · B1"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=ENV_FILE,
        env_file_encoding="utf-8",
        extra="ignore",  # backend/.env holds other keys too
    )

    app_env: str = "dev"
    database_url: SecretStr
    test_database_url: SecretStr | None = None


class SettingsError(RuntimeError):
    """Settings are missing or invalid. The message never contains values."""


def load_settings(env_file: Path | None = ENV_FILE) -> Settings:
    try:
        return Settings(_env_file=env_file)
    except ValidationError as exc:
        missing = sorted(
            str(err["loc"][0]).upper() for err in exc.errors() if err.get("loc")
        )
        raise SettingsError(
            f"Missing or invalid setting(s): {', '.join(missing)}. "
            "Copy backend/.env.example to backend/.env and fill in the values."
        ) from None


@lru_cache
def get_settings() -> Settings:
    return load_settings()
