"""GET /api/v1/health: status, database ok/error, PostGIS version, build label.

Never returns or logs URLs, hosts, user names, passwords or error text
(database error text can contain the host).
"""

import logging

from fastapi import APIRouter, Response, status
from pydantic import BaseModel
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.config import BUILD_LABEL
from app.db import get_engine

logger = logging.getLogger(__name__)

router = APIRouter()


class Health(BaseModel):
    status: str
    database: str
    postgis_version: str | None
    build: str


@router.get("/health", response_model=Health)
def health(response: Response) -> Health:
    try:
        with get_engine().connect() as conn:
            version = conn.execute(text("SELECT postgis_lib_version()")).scalar_one()
    except SQLAlchemyError as exc:  # report only the error type, never its text
        logger.warning("health: database check failed (%s)", type(exc).__name__)
        response.status_code = status.HTTP_503_SERVICE_UNAVAILABLE
        return Health(status="error", database="error", postgis_version=None, build=BUILD_LABEL)
    return Health(status="ok", database="ok", postgis_version=str(version), build=BUILD_LABEL)
