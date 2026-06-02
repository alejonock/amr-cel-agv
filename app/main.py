"""
hello-platform: A minimal production-oriented Hello World API.

Designed to run in a containerised environment (ECS Fargate) and expose
configuration via environment variables, following 12-Factor App principles.
"""

import logging
import os
import time
from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import JSONResponse

# ---------------------------------------------------------------------------
# Structured logging setup
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=logging.INFO,
    format='{"time": "%(asctime)s", "level": "%(levelname)s", "message": "%(message)s"}',
)
logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# Configuration (populated from environment variables)
# ---------------------------------------------------------------------------
class Settings:
    APP_NAME: str = os.getenv("APP_NAME", "hello-platform")
    ENVIRONMENT: str = os.getenv("ENVIRONMENT", "dev")
    APP_VERSION: str = os.getenv("APP_VERSION", "1.0.0")
    PORT: int = int(os.getenv("PORT", "8080"))


settings = Settings()


# ---------------------------------------------------------------------------
# Application lifecycle
# ---------------------------------------------------------------------------
@asynccontextmanager
async def lifespan(app: FastAPI):
    """Startup/shutdown hooks — useful for DB connections, warm-up tasks."""
    logger.info(
        "Starting %s v%s in '%s' environment",
        settings.APP_NAME,
        settings.APP_VERSION,
        settings.ENVIRONMENT,
    )
    yield
    logger.info("Shutting down %s", settings.APP_NAME)


# ---------------------------------------------------------------------------
# App factory
# ---------------------------------------------------------------------------
app = FastAPI(
    title=settings.APP_NAME,
    version=settings.APP_VERSION,
    docs_url=None if settings.ENVIRONMENT == "prod" else "/docs",  # hide Swagger in prod
    redoc_url=None,
    lifespan=lifespan,
)


# ---------------------------------------------------------------------------
# Middleware: request logging
# ---------------------------------------------------------------------------
@app.middleware("http")
async def log_requests(request: Request, call_next):
    start = time.perf_counter()
    response: Response = await call_next(request)
    duration_ms = (time.perf_counter() - start) * 1000
    logger.info(
        '{"method": "%s", "path": "%s", "status": %d, "duration_ms": %.1f}',
        request.method,
        request.url.path,
        response.status_code,
        duration_ms,
    )
    return response


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------
@app.get("/", summary="Hello World endpoint", response_class=JSONResponse)
async def root():
    """Returns application metadata. Used by upstream consumers to verify routing."""
    return {
        "application": settings.APP_NAME,
        "environment": settings.ENVIRONMENT,
        "version": settings.APP_VERSION,
    }


@app.get("/health", summary="Health check endpoint", response_class=JSONResponse)
async def health():
    """
    Liveness / readiness probe used by the ALB target group and ECS health checks.
    Extend this to check downstream dependencies (DB, cache) when they exist.
    """
    return {"status": "healthy", "application": settings.APP_NAME}


@app.get("/info", summary="Extended application info", response_class=JSONResponse)
async def info():
    """Exposes non-sensitive runtime context; useful for debugging in non-prod."""
    if settings.ENVIRONMENT == "prod":
        raise HTTPException(status_code=404, detail="Not found")
    return {
        "application": settings.APP_NAME,
        "environment": settings.ENVIRONMENT,
        "version": settings.APP_VERSION,
        "port": settings.PORT,
    }
