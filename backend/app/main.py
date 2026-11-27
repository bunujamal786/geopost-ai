"""FastAPI app.

Run from backend/:
    uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
"""

from fastapi import FastAPI

from app.api import health
from app.config import get_settings


def create_app() -> FastAPI:
    get_settings()  # fail at start-up, clearly, if settings are missing
    app = FastAPI(title="GEOPOST AI backend", version="B1")
    app.include_router(health.router, prefix="/api/v1", tags=["health"])
    return app


app = create_app()
