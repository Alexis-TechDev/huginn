FROM python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64
LABEL org.opencontainers.image.source="https://github.com/ethanplusai/sellbird" \
      org.opencontainers.image.revision="8c743f1c475f61f7b2c04e50501cf6938a126ed6"
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 SELLBIRD_HOME=/state
COPY wheels /wheels
COPY requirements.lock /requirements.lock
RUN python -m pip install --no-index --no-deps --no-compile --require-hashes --find-links=/wheels -r /requirements.lock && python -m pip check
WORKDIR /opt/service
COPY sellbird sellbird
COPY LICENSE NOTICE /usr/share/licenses/sellbird/
COPY relay.py .
RUN mkdir /state && chmod 1777 /state
USER 20001:20001
ENTRYPOINT ["python","-B","relay.py"]
