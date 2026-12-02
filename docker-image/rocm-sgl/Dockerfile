# syntax=docker/dockerfile:1.7
# CI passes BASE_IMAGE, the pinned SGL_BASE from versions.env.
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG BASE_IMAGE
LABEL org.opencontainers.image.source="https://github.com/featherless-ai/featherless-cloud-docker-hub" \
      com.featherless.gpu.arch="gfx942" \
      com.featherless.gpu.model="AMD Instinct MI325X"

ENV DEBIAN_FRONTEND=noninteractive \
    VIRTUAL_ENV=/opt/venv \
    PATH=/opt/venv/bin:/usr/local/bin:${PATH}

USER root
COPY scripts/install-tools /tmp/install-tools
RUN /tmp/install-tools && rm /tmp/install-tools

WORKDIR /workspace
# An instance's start command replaces CMD. tini passes the stop signal on,
# which a bare PID 1 would ignore.
ENTRYPOINT ["/usr/bin/tini", "--"]

CMD ["python3", "-m", "sglang.launch_server", "--model-path", "Qwen/Qwen3-4B", "--host", "0.0.0.0", "--port", "8000"]
