"""FastAPI app.

Run from backend/:
    uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
Phone on home Wi-Fi (dev only): tool/run_lan.sh
"""

from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.api import auth, delivery, health, houses, me
from app.auth import users
from app.auth.common import AuthError, Utf8JSONResponse, error
from app.config import get_settings
from app.db import get_engine
from app.lan import bind_host, check_bind_host


async def _invalid_request(request: Request, exc: RequestValidationError):
    # FastAPI's default answer echoes the input (phone numbers, passwords).
    return error(422, "invalid_request")


async def _auth_error(request: Request, exc: AuthError):
    return error(exc.status, exc.code)


_HTTP_CODES = {404: "not_found", 405: "method_not_allowed"}


async def _http_error(request: Request, exc: StarletteHTTPException):
    # Same short-code style (and UTF-8 header) as every other answer.
    return error(exc.status_code, _HTTP_CODES.get(exc.status_code, "http_error"))


class StartupError(RuntimeError):
    """The server refuses to start. The message names settings, never values."""


def check_review_account() -> None:
    """REVIEW_PHONE must never belong to a delivery partner or admin."""
    settings = get_settings()
    if not settings.review_login_enabled:
        return
    with get_engine().connect() as conn:
        user = users.by_phone(conn, settings.review_phone)
    if user is not None and user.role != "resident":
        raise StartupError(
            "REVIEW_PHONE belongs to a delivery partner or admin account. "
            "The review account must be a resident: use another number."
        )


@asynccontextmanager
async def _lifespan(app: FastAPI):
    check_review_account()
    yield


def create_app() -> FastAPI:
    settings = get_settings()  # fail at start-up, clearly, if settings are missing or invalid
    check_bind_host(bind_host(), settings.app_env)  # home Wi-Fi only in dev (A1)
    app = FastAPI(
        title="GEOPOST AI backend",
        version="B4",
        lifespan=_lifespan,
        default_response_class=Utf8JSONResponse,
    )
    app.add_exception_handler(RequestValidationError, _invalid_request)
    app.add_exception_handler(AuthError, _auth_error)
    app.add_exception_handler(StarletteHTTPException, _http_error)
    app.include_router(health.router, prefix="/api/v1", tags=["health"])
    app.include_router(auth.router, prefix="/api/v1")
    app.include_router(me.router, prefix="/api/v1")
    app.include_router(houses.router, prefix="/api/v1")
    app.include_router(delivery.router, prefix="/api/v1")
    return app


app = create_app()
