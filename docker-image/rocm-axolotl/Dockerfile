# syntax=docker/dockerfile:1.7
# CI passes BASE_IMAGE, the pinned AXOLOTL_BASE from versions.env.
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

ARG AXOLOTL_VERSION=0.18.0
ARG AXOLOTL_COMMIT=2f5cb9da62a0fe763a1ddeb7798fc9acb2f4a417
# FlashAttention is a pinned wheel; only the smaller DeepSpeed build uses MAX_JOBS.
ARG MAX_JOBS=8
LABEL org.opencontainers.image.source="https://github.com/featherless-ai-integrations/featherless-cloud-docker-hub" \
      com.featherless.axolotl.version="${AXOLOTL_VERSION}" \
      com.featherless.axolotl.revision="${AXOLOTL_COMMIT}" \
      com.featherless.gpu.compatibility="mi325x-only"

ENV AXOLOTL_DO_NOT_TRACK=1 \
    HF_HOME=/workspace/.cache/huggingface \
    TRITON_CACHE_DIR=/workspace/.cache/triton \
    TORCHINDUCTOR_CACHE_DIR=/workspace/.cache/torchinductor

# Native training extensions and the CPU audio/video decoding stack.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
         build-essential cmake ffmpeg git-lfs libaio-dev libsndfile1 ninja-build \
    && git lfs install --system \
    && rm -rf /var/lib/apt/lists/*

COPY docker-image/rocm-axolotl/*.lock docker-image/rocm-axolotl/axolotl-rocm.patch /opt/featherless/axolotl/
COPY scripts/install-axolotl /tmp/install-axolotl
RUN MAX_JOBS="${MAX_JOBS}" AXOLOTL_COMMIT="${AXOLOTL_COMMIT}" bash /tmp/install-axolotl \
    && rm /tmp/install-axolotl

ENV ROCM_HOME=/opt/rocm ROCM_PATH=/opt/rocm HIP_PATH=/opt/rocm
# SSH login shells do not retain arbitrary container environment variables.
RUN printf '%s\n' \
      'export ROCM_HOME=/opt/rocm ROCM_PATH=/opt/rocm HIP_PATH=/opt/rocm' \
      'export HF_HOME="${HF_HOME:-/workspace/.cache/huggingface}"' \
      'export TRITON_CACHE_DIR="${TRITON_CACHE_DIR:-/workspace/.cache/triton}"' \
      'export TORCHINDUCTOR_CACHE_DIR="${TORCHINDUCTOR_CACHE_DIR:-/workspace/.cache/torchinductor}"' \
      'export AXOLOTL_DO_NOT_TRACK="${AXOLOTL_DO_NOT_TRACK:-1}"' \
      > /etc/profile.d/20-featherless-axolotl.sh \
    && chmod 0644 /etc/profile.d/20-featherless-axolotl.sh

COPY docker-image/rocm-axolotl/recipes/ /opt/axolotl-recipes/
COPY scripts/axolotl-workspace scripts/axolotl-doctor scripts/verify-axolotl /usr/local/bin/
RUN chmod 0755 /usr/local/bin/axolotl-workspace /usr/local/bin/axolotl-doctor /usr/local/bin/verify-axolotl
CMD ["sleep", "infinity"]
