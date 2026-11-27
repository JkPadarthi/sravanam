# Build context is the repository root (see compose.yml) so the web client ships in the image.
FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

COPY api/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY api/app ./app
COPY api/alembic.ini .
COPY api/alembic ./alembic
COPY web ./web

EXPOSE 8110
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8110", "--workers", "2", "--proxy-headers", "--forwarded-allow-ips", "*"]
