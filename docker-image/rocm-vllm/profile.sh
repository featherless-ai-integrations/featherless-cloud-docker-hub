# vLLM shares its port with any other vLLM server on it, so a second server on 8000
# silently gets half the demo's requests instead of failing to start.
case $- in
  *i*)
    if tr '\0' ' ' < /proc/1/cmdline 2>/dev/null | grep -q 'vllm serve Qwen/Qwen3-4B .*--port 8000'; then
      printf '%s\n' \
        'The template'"'"'s demo server is serving Qwen/Qwen3-4B on port 8000.' \
        'A second vLLM server on port 8000 shares it silently; use another port,' \
        'or set the instance'"'"'s start command to run your own model instead.'
    fi
    ;;
esac
