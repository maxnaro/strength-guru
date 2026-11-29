#!/bin/sh
set -eu
model=/models/gemma-4-E4B-it-Q4_K_M.gguf
checksum=85a896a047553e842f25297ee5b031d64ff30147d9c4af17b1e4b394cd1fab87
url=https://huggingface.co/unsloth/gemma-4-E4B-it-GGUF/resolve/bfc15c382204943c3a8fff0c750b94ae2364d7a3/${model##*/}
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
