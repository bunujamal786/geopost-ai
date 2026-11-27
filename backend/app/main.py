"""FastAPI app.

Run from backend/:
    uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
"""

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError

from app.api import auth, health
from app.auth.common import error
from app.config import get_settings


async def _invalid_request(request: Request, exc: RequestValidationError):
    # FastAPI's default answer echoes the input (phone numbers, passwords).
    return error(422, "invalid_request")


def create_app() -> FastAPI:
    get_settings()  # fail at start-up, clearly, if settings are missing
    app = FastAPI(title="GEOPOST AI backend", version="B2")
    app.add_exception_handler(RequestValidationError, _invalid_request)
    app.include_router(health.router, prefix="/api/v1", tags=["health"])
    app.include_router(auth.router, prefix="/api/v1")
    return app


app = create_app()
