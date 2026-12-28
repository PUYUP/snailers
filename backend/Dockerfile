# syntax=docker/dockerfile:1.7

# ---------- builder: resolve & install locked deps into /app/.venv ----------
FROM python:3.14-slim-bookworm AS builder
COPY --from=ghcr.io/astral-sh/uv:0.11 /uv /uvx /bin/
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never
WORKDIR /app
RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    uv sync --locked --no-dev --no-install-project

# ---------- runtime: minimal, non-root ----------
FROM python:3.14-slim-bookworm AS runtime
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PATH="/app/.venv/bin:$PATH" \
    DJANGO_SETTINGS_MODULE=config.settings.production
# pg_dump and pg_restore for the backups. At least as new as the server (compose.yaml).
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates postgresql-common \
    && /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y \
    && apt-get install -y --no-install-recommends postgresql-client-18 \
    && rm -rf /var/lib/apt/lists/*
RUN groupadd --system app && useradd --system --gid app --home /app app
WORKDIR /app
RUN chown app:app /app
# Apart from the code, which is another one each time: this is most of the image.
COPY --from=builder --chown=app:app /app/.venv /app/.venv
COPY --chown=app:app . .
# collectstatic needs importable settings, not real secrets.
RUN DJANGO_SECRET_KEY=build DJANGO_ALLOWED_HOSTS=build JWT_PRIVATE_KEY=build \
    DATABASE_URL=postgres://build@localhost/build \
    python manage.py collectstatic --noinput
# Release id (CI passes the image tag); reported to Sentry and logs. Down here, as it's another
# one each time: whatever comes after it is built, and kept in the cache, again.
ARG APP_RELEASE=dev
ENV APP_RELEASE=${APP_RELEASE}
USER app
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s \
    CMD python -c "import urllib.request,sys; sys.exit(urllib.request.urlopen('http://127.0.0.1:8000/healthz').status != 200)"
CMD ["gunicorn", "config.wsgi:application", "-c", "gunicorn.conf.py"]
