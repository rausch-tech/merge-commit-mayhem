# syntax=docker/dockerfile:1

FROM python:3.12-slim AS deps
RUN pip install --no-cache-dir --disable-pip-version-check uv==0.10.12
WORKDIR /app
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project --no-cache

FROM python:3.12-slim
LABEL org.opencontainers.image.source="https://github.com/rausch-tech/merge-commit-mayhem" \
      org.opencontainers.image.description="Merge Conflict Mayhem game server with browser and Godot web client"

RUN useradd --system --uid 10001 --user-group --no-create-home --home-dir /nonexistent app \
    && install -d -o app -g app /data

WORKDIR /app
# The app code stays root-owned, so the server process cannot modify it.
# /data is the only writable place (for MCM_METRICS_DIR, see docs/DEPLOY.md).
COPY --from=deps /app/.venv ./.venv
COPY images ./images
COPY sounds ./sounds
COPY godot-3d/assets ./godot-3d/assets
# Gitignored build output of scripts/godot-web-export.sh. The build fails here
# on purpose when it is missing: an image without the main client is useless.
COPY godot-3d/exports ./godot-3d/exports
COPY maps ./maps
COPY static ./static
COPY app ./app

# FORWARDED_ALLOW_IPS=*: the container is only reachable through the reverse
# proxy, whose address inside the Docker network is not stable.
ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    FORWARDED_ALLOW_IPS="*"

# The slim base ships the standard library without bytecode, and the running
# user cannot cache any. Importing once here caches exactly the modules that the
# server and the healthcheck use, and fails the build if the app does not import.
RUN PYTHONDONTWRITEBYTECODE= python -c "import app.main, urllib.request"

USER app
EXPOSE 8000

HEALTHCHECK --interval=15s --timeout=5s --start-period=40s --start-interval=2s --retries=3 \
    CMD ["python", "-c", "import urllib.request as r; r.urlopen('http://127.0.0.1:8000/healthz', timeout=4)"]

# Exactly one process: all rooms live in its memory.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1", "--proxy-headers", "--no-access-log", "--ws-max-size", "65536", "--ws-ping-timeout", "60", "--timeout-graceful-shutdown", "5"]
