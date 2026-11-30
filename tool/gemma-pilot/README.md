# Gemma 4 E4B coaching pilot

The pilot fine-tunes the text decoder of Google’s instruction-tuned E4B checkpoint. The training and merge scripts share a fixed [base revision](https://huggingface.co/google/gemma-4-E4B-it/tree/4ecc2ba63bcac23ba4a767fc87025b1450f84c9c). The [corpus](DATASET.md) contains synthetic examples with family-disjoint train, validation, and held-out splits.

## Local FP16 smoke

Use the RTX 2070 first. Run on a Linux x86-64 Python 3.12 host with an NVIDIA driver compatible with CUDA 12.8. Give the run exclusive use of the GPU and keep the inference service idle or stopped. From the repository root, check CUDA and build the environment.

```sh
nvidia-smi
cd tool/gemma-pilot
python3.12 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
python -m pip check
python -c 'import torch; print(torch.version.cuda, torch.cuda.get_device_name())'
python dataset.py --check
python train.py --check-data
python train.py --stage smoke --precision fp16 --output-dir runs/smoke
```

The smoke run uses 10 optimizer steps, 1,024 tokens, batch size 1, and one microbatch per step. It uses Unsloth and TRL for 4-bit NF4 QLoRA with gradient checkpointing and rank-16 attention and MLP adapters. The base model and PLE weights stay frozen. Unsloth’s Gemma 4 FP16 path keeps precision-sensitive operations in FP32. The checkpoint’s native chat template masks every prompt token and supervises the full completion and closing turn. The smoke run reports and skips overlength rows whole. A run succeeds after 10 steps with finite loss and gradient norms and a finite validation loss. Keep its console output and `runs/smoke/pilot_run.json`.

## Representative run

After a successful smoke test, check the full data at 2,304 tokens and start a fresh adapter from the same base. The representative run uses 50 optimizer steps with four microbatches per step. Every train and validation example must fit untruncated. Check loss, reserved CUDA memory and runtime using the log and `pilot_run.json`. Compare outputs against stock using the held-out benchmark after export.

```sh
python train.py --stage representative --max-length 2304 --check-data
python train.py --stage representative --max-length 2304 --steps 50 \
  --precision fp16 --output-dir runs/representative
```

If CUDA is unavailable or the local smoke or representative run exceeds local resources, record the failing step and seek separate approval before provisioning compute. The fallback is one G2 NVIDIA L4 with 24 GB VRAM in London (`europe-west2-a` or `europe-west2-b`). Confirm quota and capacity, estimate VM and disk costs, and get a spend and runtime cap approved before creating resources. Use at least 32 GiB host RAM for CPU export, choose a boot disk with at least 70 GiB free for software and model files, and run the same smoke and representative stages with `--precision bf16`. Preserve the adapter and logs before deleting the approved temporary VM and disks. [Google Cloud GPU locations](https://docs.cloud.google.com/compute/docs/regions-zones/gpu-regions-zones), [G2 machine types](https://docs.cloud.google.com/compute/docs/gpus#g2-vms).

## BF16 merge and Q4_K_M export

Allow at least 32 GiB host RAM and 55 GiB free disk for the merge and export by themselves, including the original checkpoint and GGUF intermediates. Run from `tool/gemma-pilot/` with the training venv still active. The converter uses its own venv because llama.cpp pins a different PyTorch version.

```sh
git clone https://github.com/ggml-org/llama.cpp.git llama.cpp
git -C llama.cpp checkout --detach 3b4d6ab3f79651935fba1dd93732f29022a7f5f5
cmake -S llama.cpp -B llama.cpp/build -DGGML_CUDA=OFF -DGGML_NATIVE=OFF
cmake --build llama.cpp/build --target llama-quantize --config Release --parallel 2
python3.12 -m venv llama.cpp/.venv
llama.cpp/.venv/bin/python -m pip install -r llama.cpp/requirements/requirements-convert_hf_to_gguf.txt
python export.py --adapter-dir runs/representative --llama-cpp llama.cpp \
  --converter-python llama.cpp/.venv/bin/python --output-dir runs/export
```

The exporter loads the same unquantized BF16 decoder, applies the adapter, converts the merged weights to BF16 GGUF, then quantizes once to Q4_K_M. The export manifest records the base revision, adapter checksum, llama.cpp revision, and candidate checksum.

## Serve and compare

From `tool/gemma-pilot/`, launch a disposable inference container on the test GPU. The image, alias, context, slot count, and default headroom match [the inference Compose file](../../compose.inference.yaml). Set `INFERENCE_VRAM_HEADROOM_MIB` to the deployment value if it differs from the default. Run one model at a time on the same GPU with the same background workloads for the paired comparison.

```sh
candidate="$(realpath runs/export/strength-guru-gemma-4-E4B-it-Q4_K_M.gguf)"
docker run --detach --rm --name strength-guru-pilot --gpus device=0 \
  --publish 127.0.0.1:18080:8080 \
  --mount "type=bind,src=${candidate},dst=/models/candidate.gguf,readonly" \
  ghcr.io/ggml-org/llama.cpp:server-cuda@sha256:a361e47e28e8801e290f3c855292e0f25047e5d8e998b0d101431f54db68e008 \
  --model /models/candidate.gguf --alias strength-guru --host 0.0.0.0 --port 8080 \
  --ctx-size 8192 --parallel 1 --fit on --fit-target "${INFERENCE_VRAM_HEADROOM_MIB:-2048}"
docker logs strength-guru-pilot
curl --fail --retry 30 --retry-connrefused --retry-delay 2 http://127.0.0.1:18080/health
```

Run the [held-out benchmark and scoring procedure](../../docs/self-hosting.md#ai-and-gpu-checks) against stock and candidate endpoints before considering promotion.

Stop the pilot with `docker stop strength-guru-pilot`. To restore stock inference after a test, remove any candidate Compose override and run the stock configuration from the repository root.

```sh
docker compose -f compose.yaml -f compose.inference.yaml up -d --force-recreate model-download inference
docker compose -f compose.yaml -f compose.inference.yaml logs inference
```

The stock downloader checks the pinned Q4_K_M checksum before inference starts. The isolated candidate container reads its own GGUF by bind mount.

## Local verification

Tokenization preflight ran with the pinned tokenizer. This workspace has no NVIDIA driver library exposed to Linux. The GPU smoke and representative training, BF16 merge, and runtime comparison are pending.
