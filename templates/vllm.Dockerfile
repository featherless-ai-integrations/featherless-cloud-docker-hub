
# vLLM-specific extension appended to the shared ROCm template by the renderer.

# GLM-5.x's sparse attention runs on ROCm only through AITER, which vLLM leaves off. The
# upstream base ships AITER with its kernels already built.
ENV VLLM_ROCM_USE_AITER=1
