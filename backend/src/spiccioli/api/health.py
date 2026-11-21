"""Liveness and database connectivity check."""

from typing import Literal

from fastapi import APIRouter, Response, status
from pydantic import BaseModel
from sqlalchemy import text
from sqlalchemy.exc import OperationalError

from spiccioli.api.deps import SessionDep

router = APIRouter(tags=["health"])


class HealthResponse(BaseModel):
    status: Literal["ok", "degraded"]
    db: Literal["ok", "unavailable"]


@router.get("/health")
def health(session: SessionDep, response: Response) -> HealthResponse:
    try:
        session.execute(text("SELECT 1"))
    except OperationalError:
        response.status_code = status.HTTP_503_SERVICE_UNAVAILABLE
        return HealthResponse(status="degraded", db="unavailable")
    return HealthResponse(status="ok", db="ok")
