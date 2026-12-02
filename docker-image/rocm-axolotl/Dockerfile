# syntax=docker/dockerfile:1.7
# Generated from templates/rocm.Dockerfile; run scripts/render-dockerfiles.
ARG BASE_IMAGE=rocm/pytorch:rocm7.14_ubuntu24.04_py3.12_pytorch_release_2.12.0@sha256:c38eeda81d85f00fbe35d3d50ce42ce59c524e87d810624f4eb5c52fddb3b9ad
FROM ${BASE_IMAGE}
ARG BASE_IMAGE

LABEL org.opencontainers.image.source="https://github.com/featherless-ai/featherless-cloud-docker-hub" \
      org.opencontainers.image.description="Featherless Cloud Axolotl ROCm training image for AMD Instinct MI325X" \
      com.featherless.gpu.arch="gfx942" \
      com.featherless.gpu.model="AMD Instinct MI325X"

ENV DEBIAN_FRONTEND=noninteractive \
    VIRTUAL_ENV=/opt/venv \
    PATH=/opt/venv/bin:/usr/local/bin:${PATH}

USER root
# Featherless Cloud mounts its instance init, which serves SSH, tmux and the
# login banner. The image adds sshd, so SSH is up without a package install at
# boot, and the tools people expect at the prompt. Installing openssh-server
# generates host keys, which every container would share; the init makes each
# container its own.
RUN case "${BASE_IMAGE}" in *mi300x*) echo "Refusing an MI300X-specific base for an MI325X image: ${BASE_IMAGE}" >&2; exit 1;; esac \
    && had_host_keys=false \
    && if ls /etc/ssh/ssh_host_*_key >/dev/null 2>&1; then had_host_keys=true; fi \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
         bash-completion btop ca-certificates curl dnsutils git htop iproute2 \
         iputils-ping jq less lsof nano net-tools numactl nvtop openssh-server \
         pciutils procps python3 python3-pip python3-venv rsync strace tini \
    && if ! command -v uv >/dev/null 2>&1; then \
         curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh; \
       fi \
    && if [ "$had_host_keys" = false ]; then rm -f /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub; fi \
    && rm -rf /var/lib/apt/lists/* \
    && printf '%s\n' 'export VIRTUAL_ENV=/opt/venv' 'export PATH=/opt/venv/bin:$PATH' \
         > /etc/profile.d/00-featherless-rocm.sh \
    && chmod 0644 /etc/profile.d/00-featherless-rocm.sh \
    && mkdir -p /workspace /root/.ssh \
    && chmod 0700 /root/.ssh

WORKDIR /workspace
EXPOSE 22
# An instance's start command replaces CMD. tini passes the stop signal on,
# which a bare PID 1 would ignore.
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["sleep", "infinity"]

# Axolotl-specific extension appended to the shared ROCm template by the renderer.
ARG AXOLOTL_COMMIT=2f5cb9da62a0fe763a1ddeb7798fc9acb2f4a417
# FlashAttention is a pinned wheel; only the smaller DeepSpeed build uses MAX_JOBS.
ARG MAX_JOBS=8
LABEL org.opencontainers.image.source="https://github.com/featherless-ai-integrations/featherless-cloud-docker-hub" \
      com.featherless.axolotl.version="0.18.0" \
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
