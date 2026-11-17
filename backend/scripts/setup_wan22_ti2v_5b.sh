#!/usr/bin/env bash
set -euo pipefail

COMFYUI_HOME="/workspace/runpod-slim/ComfyUI"
MODEL_ROOT="\${COMFYUI_HOME}/models"

fetch_model() {
  local relative_path="$1"
  local url="$2"
  local target="\${MODEL_ROOT}/\${relative_path}"
  local temporary="\${target}.download"

  mkdir -p "$(dirname "$target")"
  if [[ -s "$target" ]]; then
    echo "Model already present: $relative_path"
    return
  fi

  echo "Downloading model: $relative_path"
  rm -f "$temporary"
  curl --fail --location --retry 5 --retry-delay 3 \
    --connect-timeout 30 --max-time 7200 \
    "$url" --output "$temporary"
  test -s "$temporary"
  mv "$temporary" "$target"
  echo "Downloaded: $relative_path"
}

if ! command -v curl >/dev/null 2>&1; then
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl
  rm -rf /var/lib/apt/lists/*
fi

fetch_model \
  "diffusion_models/wan2.2_ti2v_5B_fp16.safetensors" \
  "https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/diffusion_models/wan2.2_ti2v_5B_fp16.safetensors"

fetch_model \
  "vae/wan2.2_vae.safetensors" \
  "https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/vae/wan2.2_vae.safetensors"

fetch_model \
  "text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" \
  "https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors"

echo "Wan 2.2 TI2V 5B model files are ready."
