
# vLLM-specific extension appended to the shared ROCm template by the renderer.

# GLM-5.x's sparse attention runs on ROCm only through AITER, which vLLM leaves off. The
# upstream base already ships AITER's kernels built for gfx942.
ENV VLLM_ROCM_USE_AITER=1
