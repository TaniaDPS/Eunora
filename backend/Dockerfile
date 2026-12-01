FROM python:3.12-slim AS base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

RUN addgroup --system app && adduser --system --ingroup app app

COPY pyproject.toml constraints.txt requirements-linux.lock README.md ./
COPY app ./app
COPY alembic.ini ./
COPY alembic ./alembic
COPY scripts/purge_wellbeing.py ./scripts/purge_wellbeing.py
COPY scripts/privacy_maintenance.py ./scripts/privacy_maintenance.py
COPY scripts/local_database.py ./scripts/local_database.py
COPY scripts/demo/seed_demo_account.py ./scripts/demo/seed_demo_account.py

RUN pip install --no-cache-dir \
    -c constraints.txt \
    -c requirements-linux.lock \
    .

# Public CA certificate only: never pass a PostgreSQL key or password as a build arg.
ARG POSTGRES_SSL_CA=""
RUN if [ -n "$POSTGRES_SSL_CA" ]; then \
      printf '%s\n' "$POSTGRES_SSL_CA" > /usr/local/share/ca-certificates/eunora-postgres.crt \
      && update-ca-certificates; \
    fi
ENV PGSSLROOTCERT=/etc/ssl/certs/ca-certificates.crt

USER app

EXPOSE 8000

CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port \"${PORT:-8000}\" --proxy-headers --forwarded-allow-ips=\"${FORWARDED_ALLOW_IPS:-100.64.0.0/10,127.0.0.1}\" --no-access-log"]


FROM base AS development

USER root

COPY tests ./tests
COPY scripts ./scripts

RUN pip install --no-cache-dir \
    -c constraints.txt \
    -c requirements-linux.lock \
    ".[dev]"

USER app


FROM base AS runtime
