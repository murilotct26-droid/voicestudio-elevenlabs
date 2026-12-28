# ==========================================
# Stage 1: Build React Web UI
# ==========================================
FROM oven/bun:1.4.2-alpine AS frontend-builder
WORKDIR /app

COPY package.json bun.lock ./
COPY electron/package.json ./electron/
COPY patches/ ./patches/
COPY config/ ./config/

RUN bun install --frozen-lockfile

COPY CHANGELOG.md ./
COPY electron/ ./electron/
RUN bun run --cwd electron build:web

# ==========================================
# Stage 2: Python CPU Runtime (Railway)
# ==========================================
FROM python:3.11-slim AS runtime
WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    ORT_DISABLE_TELEMETRY=1 \
    HF_HOME=/app/omnivoice_data/huggingface \
    OMNIVOICE_DATA_DIR=/app/omnivoice_data \
    PYTHONPATH=/app/backend \
    OMNIVOICE_SERVER_MODE=1 \
    OMNIVOICE_BIND_HOST=0.0.0.0 \
    PIP_BREAK_SYSTEM_PACKAGES=1 \
    UV_BREAK_SYSTEM_PACKAGES=1

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ffmpeg \
    libsndfile1 \
    curl \
    libopus-dev \
    pkg-config \
    cmake \
    && rm -rf /var/lib/apt/lists/*

RUN python3 -m pip install --no-cache-dir uv

COPY pyproject.toml uv.lock README.md ./
COPY vendor/wheels/ ./vendor/wheels/
COPY deploy/torch-constraints.txt ./deploy/torch-constraints.txt
COPY deploy/uv-overrides.txt ./deploy/uv-overrides.txt
COPY deploy/security-constraints.txt deploy/security_floors.py ./deploy/

# Install CPU-only PyTorch stack so the container stays lightweight on Railway
RUN uv pip install --system --no-cache \
    --index-url https://download.pytorch.org/whl/cpu \
    torch==2.10.0+cpu torchaudio==2.10.0+cpu torchvision==0.25.0+cpu

RUN uv pip install --system --no-cache \
    --constraint deploy/torch-constraints.txt \
    --constraint deploy/security-constraints.txt \
    --override deploy/uv-overrides.txt .

COPY backend/ ./backend/
COPY omnivoice/ ./omnivoice/
COPY config/ ./config/
COPY alembic.ini ./
COPY --from=frontend-builder /app/frontend/dist ./frontend/dist

EXPOSE 3900

CMD ["sh", "-c", "exec python3 backend/docker_entrypoint.py --port \"${PORT:-3900}\""]
