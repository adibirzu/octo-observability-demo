# ── Builder stage: install Python dependencies ──────────────────
FROM docker.io/library/python:3.15-slim AS builder

RUN find /etc/apt -type f \( -name '*.list' -o -name '*.sources' \) \
        -exec sed -i 's|http://|https://|g' {} + && \
    apt-get update && apt-get install -y --no-install-recommends \
    gcc && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /build
COPY crm/requirements.txt crm/requirements.txt
COPY services/cache/client services/cache/client
RUN pip install --no-cache-dir --prefix=/install --ignore-installed -r crm/requirements.txt && \
    pip install --no-cache-dir --prefix=/install --ignore-installed --no-deps ./services/cache/client

# ── Runtime stage: slim image with non-root user ────────────────
FROM docker.io/library/python:3.15-slim

RUN find /etc/apt -type f \( -name '*.list' -o -name '*.sources' \) \
        -exec sed -i 's|http://|https://|g' {} + && \
    apt-get update && apt-get install -y --no-install-recommends \
    curl && \
    rm -rf /var/lib/apt/lists/*

# Non-root user for container security. Keep the UID aligned with the OKE
# pod securityContext so Kubernetes can enforce runAsNonRoot deterministically.
RUN useradd --create-home --shell /bin/bash --uid 10001 appuser

COPY --from=builder /install /usr/local

WORKDIR /app
COPY crm/server/ ./server/

RUN chmod -R a+rX /app && chown -R appuser:appuser /app
USER appuser

EXPOSE 8080

CMD ["python", "-m", "uvicorn", "server.main:app", "--host", "0.0.0.0", "--port", "8080"]
