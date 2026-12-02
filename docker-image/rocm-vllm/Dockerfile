# syntax=docker/dockerfile:1.7
# Generated from templates/rocm.Dockerfile; run scripts/render-dockerfiles.
ARG BASE_IMAGE=vllm/vllm-openai-rocm:v0.23.0@sha256:3813e31cc3ab56f71ba83a72da77a84f3c75030e54c9c316951a99317b818ce4
FROM ${BASE_IMAGE}
ARG BASE_IMAGE

LABEL org.opencontainers.image.source="https://github.com/featherless-ai/featherless-cloud-docker-hub" \
      org.opencontainers.image.description="Featherless AI ROCm vLLM image for AMD Instinct MI325X" \
      com.featherless.gpu.arch="gfx942" \
      com.featherless.gpu.model="AMD Instinct MI325X"

ENV DEBIAN_FRONTEND=noninteractive \
    VIRTUAL_ENV=/opt/venv \
    PATH=/opt/venv/bin:/usr/local/bin:${PATH}

USER root
# Featherless Cloud mounts its instance init, which installs and serves SSH and
# brings tmux and the login banner. The image adds the tools people expect at
# the prompt.
RUN case "${BASE_IMAGE}" in *mi300x*) echo "Refusing an MI300X-specific base for an MI325X image: ${BASE_IMAGE}" >&2; exit 1;; esac \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
         bash-completion btop ca-certificates curl dnsutils git htop iproute2 \
         iputils-ping jq less lsof nano net-tools numactl nvtop \
         pciutils procps python3 python3-pip python3-venv rsync strace tini \
    && if ! command -v uv >/dev/null 2>&1; then \
         curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh; \
       fi \
    && rm -rf /var/lib/apt/lists/* \
    && printf '%s\n' 'export VIRTUAL_ENV=/opt/venv' 'export PATH=/opt/venv/bin:$PATH' \
         > /etc/profile.d/00-featherless-rocm.sh \
    && chmod 0644 /etc/profile.d/00-featherless-rocm.sh \
    && mkdir -p /workspace

WORKDIR /workspace
# An instance's start command replaces CMD. tini passes the stop signal on,
# which a bare PID 1 would ignore.
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["vllm", "serve", "Qwen/Qwen3-4B", "--host", "0.0.0.0", "--port", "8000", "--gpu-memory-utilization", "0.05", "--max-model-len", "8192"]

# vLLM-specific extension appended to the shared ROCm template by the renderer.

# GLM-5.x's sparse attention runs on ROCm only through AITER, which vLLM leaves off. The
# upstream base already ships AITER's kernels built for gfx942.
ENV VLLM_ROCM_USE_AITER=1
COPY docker-image/rocm-vllm/profile.sh /etc/profile.d/20-featherless-vllm.sh
RUN chmod 0644 /etc/profile.d/20-featherless-vllm.sh
