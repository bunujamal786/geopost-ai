"""Settings, read from environment variables and backend/.env.

Secrets are SecretStr, so they never show up in repr() or logs.
"""

import re
from functools import lru_cache
from pathlib import Path

from pydantic import SecretStr, ValidationError, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parent.parent
ENV_FILE = BACKEND_DIR / ".env"

# Backend build label, shown by /api/v1/health. The app's label is separate.
BUILD_LABEL = "full-structure · 2026-11-27 · B2"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=ENV_FILE,
        env_file_encoding="utf-8",
        extra="ignore",  # backend/.env holds other keys too
    )

    app_env: str = "dev"
    database_url: SecretStr
    test_database_url: SecretStr | None = None

    # Reviewer test number for the Play / App Store reviewers (B2). Off by default;
    # the owner sets these in backend/.env only, before store review.
    review_login_enabled: bool = False
    review_phone: str | None = None
    review_otp: SecretStr | None = None

    # Resident photos (B3): outside Git (backend/storage/ is git-ignored), file
    # names are random UUIDs. No .env line needed; PHOTO_DIR may override it.
    photo_dir: Path = BACKEND_DIR / "storage" / "photos"

    @field_validator("review_phone", "review_otp", mode="before")
    @classmethod
    def _empty_is_missing(cls, value):
        return None if isinstance(value, str) and not value.strip() else value

    @model_validator(mode="after")
    def _review_values(self):
        if not self.review_login_enabled:
            return self
        if self.review_phone is None or self.review_otp is None:
            raise ValueError("REVIEW_LOGIN_ENABLED needs REVIEW_PHONE and REVIEW_OTP")
        if not re.fullmatch(r"[0-9]{6}", self.review_otp.get_secret_value()):
            raise ValueError("REVIEW_OTP must be exactly 6 digits")
        fake_ok = self.app_env == "dev" and re.fullmatch(r"\+999[0-9]{8}", self.review_phone)
        if not (re.fullmatch(r"\+91[6-9][0-9]{9}", self.review_phone) or fake_ok):
            raise ValueError("REVIEW_PHONE must be a +91 mobile number")
        return self


class SettingsError(RuntimeError):
    """Settings are missing or invalid. The message never contains values."""


def load_settings(env_file: Path | None = ENV_FILE) -> Settings:
    try:
        return Settings(_env_file=env_file)
    except ValidationError as exc:
        missing = sorted(
            str(err["loc"][0]).upper() for err in exc.errors() if err.get("loc")
        )
        # Messages from our own checks name settings only, never their values.
        own = [str(err.get("ctx", {}).get("error", "")) for err in exc.errors() if not err.get("loc")]
        if own:
            raise SettingsError("Invalid settings: " + "; ".join(own) + ".") from None
        raise SettingsError(
            f"Missing or invalid setting(s): {', '.join(missing)}. "
            "Copy backend/.env.example to backend/.env and fill in the values."
        ) from None


@lru_cache
def get_settings() -> Settings:
    return load_settings()
