#!/bin/sh
set -eu
model=/models/gemma-4-E2B-it-Q4_K_M.gguf
checksum=a67d147c4b461fd5ad394acffa954ecc8686970671d2de8562d6db8888181011
url=https://huggingface.co/unsloth/gemma-4-E2B-it-GGUF/resolve/e7e394a7fadc6e35a40e728e524b7d4f186d5b1f/${model##*/}
if [ -f "$model" ] && printf '%s  %s\n' "$checksum" "$model" | sha256sum -c -; then
  exit 0
fi
curl --fail --location --retry 5 --continue-at - "$url" --output "$model.part"
if ! printf '%s  %s\n' "$checksum" "$model.part" | sha256sum -c -; then
  rm -f "$model.part"
  exit 1
fi
mv "$model.part" "$model"
chmod 644 "$model"
