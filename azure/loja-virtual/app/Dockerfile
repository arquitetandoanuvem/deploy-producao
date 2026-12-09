FROM python:3.12-slim-bookworm AS construcao

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_ROOT_USER_ACTION=ignore

RUN python -m venv /opt/venv
COPY requirements.txt /tmp/requirements.txt
RUN /opt/venv/bin/pip install -r /tmp/requirements.txt
RUN /opt/venv/bin/pip uninstall -y pip setuptools wheel

FROM python:3.12-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH=/opt/venv/bin:$PATH

RUN python -m pip uninstall -y pip setuptools wheel \
    && groupadd --gid 10001 loja \
    && useradd --uid 10001 --gid 10001 --no-create-home --shell /usr/sbin/nologin loja

COPY --from=construcao /opt/venv /opt/venv
COPY loja /app/loja

WORKDIR /app
USER 10001:10001

EXPOSE 8000

CMD ["uvicorn", "--factory", "loja.principal:app_do_ambiente", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers", "--forwarded-allow-ips", "*", "--no-server-header"]
