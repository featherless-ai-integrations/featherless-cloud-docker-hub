# syntax=docker/dockerfile:1.7
# Generated from templates/rocm.Dockerfile; run scripts/render-dockerfiles.
ARG BASE_IMAGE=rocm/sgl-dev:v0.5.17-rocm720-mi30x-20260819@sha256:3d48aacbd9c445cc55e02ad1431cb5173a603baf17b6acf9e4378858f2d70aa3
FROM ${BASE_IMAGE}
ARG BASE_IMAGE

LABEL org.opencontainers.image.source="https://github.com/featherless-ai/featherless-cloud-docker-hub" \
      org.opencontainers.image.description="Featherless AI ROCm SGLang image for AMD Instinct MI325X" \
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
CMD ["python3", "-m", "sglang.launch_server", "--model-path", "Qwen/Qwen3-4B", "--host", "0.0.0.0", "--port", "8000"]
