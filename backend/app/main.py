import logging
import sys
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy.exc import IntegrityError
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.api.router import api_router
from app.core.config import settings
from app.core.errors import (
    AppError,
    app_error_handler,
    http_exception_handler,
    integrity_error_handler,
    unhandled_exception_handler,
    validation_error_handler,
)
from app.core.logging import SafeRequestLoggingMiddleware
from app.core.telemetry import install_telemetry
from app.db.session import engine
from app.services.detection import get_detection_strategy

logging.basicConfig(
    level=logging.INFO, format="%(levelname)s %(name)s %(message)s", stream=sys.stdout
)


@asynccontextmanager
async def lifespan(application: FastAPI) -> AsyncIterator[None]:
    # A new startup must validate the current configuration and artifact bytes.
    get_detection_strategy.cache_clear()
    application.state.detection_strategy = None
    try:
        application.state.detection_strategy = get_detection_strategy()
        yield
    finally:
        application.state.detection_strategy = None
        await engine.dispose()


app = FastAPI(
    title=settings.app_name,
    debug=settings.app_debug,
    version="0.1.0",
    lifespan=lifespan,
)
install_telemetry(app)
app.add_middleware(SafeRequestLoggingMiddleware)
if settings.cors_allowed_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_allowed_origins,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
        allow_headers=["Authorization", "Content-Type", "If-Match", "X-Deletion-Key"],
        expose_headers=["X-Total-Count", "X-Limit", "X-Offset"],
    )
app.add_exception_handler(AppError, app_error_handler)
app.add_exception_handler(RequestValidationError, validation_error_handler)
app.add_exception_handler(IntegrityError, integrity_error_handler)
app.add_exception_handler(StarletteHTTPException, http_exception_handler)
app.add_exception_handler(Exception, unhandled_exception_handler)
app.include_router(api_router, prefix=settings.api_v1_prefix)
