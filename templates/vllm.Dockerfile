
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
