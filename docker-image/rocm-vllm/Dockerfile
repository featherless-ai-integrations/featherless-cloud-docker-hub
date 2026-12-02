# syntax=docker/dockerfile:1.7
# Generated from templates/rocm.Dockerfile; run scripts/render-dockerfiles.
ARG BASE_IMAGE=rocm/vllm:rocm7.14.0_cdna_ubuntu24.04_py3.14_pytorch_2.11.0_vllm_0.23.0@sha256:ac1be45dac88db3fd32c1aa45ecd043c0efad7a809c1bcb36960e369d9dbb8a6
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
ARG MAX_JOBS=4

# AITER compiles a kernel the first time a model needs it, on the customer's billed GPUs
# (16 minutes on 4 GPUs for GLM-5.3). Build the ones common models need here. The builder
# has no GPU to ask, so GPU_ARCHS and CU_NUM name MI325X's (rocminfo: gfx942, 304 CUs).
COPY docker-image/rocm-vllm/aiter-modules.txt /opt/featherless/vllm/aiter-modules.txt
COPY scripts/prebuild-aiter /tmp/prebuild-aiter
RUN GPU_ARCHS=gfx942 CU_NUM=304 MAX_JOBS="${MAX_JOBS}" python3 /tmp/prebuild-aiter /opt/featherless/vllm/aiter-modules.txt \
    && rm /tmp/prebuild-aiter

# GLM-5.x's sparse attention runs on ROCm only through AITER, which vLLM leaves off.
ENV VLLM_ROCM_USE_AITER=1
COPY docker-image/rocm-vllm/profile.sh /etc/profile.d/20-featherless-vllm.sh
RUN chmod 0644 /etc/profile.d/20-featherless-vllm.sh
