# =============================================================================
# Stage 1 — dependency resolver
# =============================================================================
# Use a pinned, minimal Python image to keep the dependency-resolution layer
# reproducible and to allow layer caching on CI (requirements.txt rarely changes).
FROM python:3.12-slim AS builder

WORKDIR /build

# Install only what pip needs to resolve packages; no build-time extras end up
# in the final image.
COPY requirements.txt .
RUN pip install --no-cache-dir --upgrade pip==24.3.1 \
 && pip install --no-cache-dir --prefix=/install -r requirements.txt


# =============================================================================
# Stage 2 — production runtime
# =============================================================================
FROM python:3.12-slim AS runtime

# Security: run as a non-root user; uid/gid 1001 avoids conflicts with common
# system users while remaining portable across Linux distributions.
RUN groupadd --gid 1001 appgroup \
 && useradd --uid 1001 --gid appgroup --no-create-home --shell /sbin/nologin appuser

WORKDIR /app

# Copy resolved packages from the builder stage — no compiler toolchain needed.
COPY --from=builder /install /usr/local

# Copy application source. The COPY is placed after the packages layer so that
# code-only changes do not invalidate the expensive package layer in Docker's
# build cache.
COPY --chown=appuser:appgroup main.py .

# Expose the application port (informational; actual port binding is via ECS task
# definition and ALB target group).
EXPOSE 8080

# Drop to non-root user before the process starts.
USER appuser

# Use exec-form CMD so that the process receives signals directly (SIGTERM for
# graceful shutdown by ECS) rather than being wrapped in a shell.
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8080", "--workers", "1", "--log-level", "info"]
