"""Merge a representative adapter into the pinned BF16 base and quantize it."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from model import LLAMA_CPP_REVISION, MODEL_ID, MODEL_REVISION, load_tokenizer


def sha256(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def merge(adapter_dir, merged_dir):
    import torch
    from peft import PeftConfig, get_peft_model, set_peft_model_state_dict
    from safetensors.torch import load_file
    from transformers import AutoConfig, GenerationConfig, Gemma4ForCausalLM

    config = AutoConfig.from_pretrained(MODEL_ID, revision=MODEL_REVISION).get_text_config()
    model, info = Gemma4ForCausalLM.from_pretrained(
        MODEL_ID,
        revision=MODEL_REVISION,
        config=config,
        dtype=torch.bfloat16,
        device_map={"": "cpu"},
        key_mapping={r"^model\.language_model\.": "model."},
        output_loading_info=True,
    )
    # The original checkpoint also contains audio and vision weights.
    if any(info.get(key) for key in ("missing_keys", "mismatched_keys", "conversion_errors", "error_msgs")):
        raise RuntimeError(f"Incomplete BF16 decoder load: {info}")

    adapter_config = PeftConfig.from_pretrained(adapter_dir)
    model = get_peft_model(model, adapter_config)
    weights = load_file(adapter_dir / "adapter_model.safetensors")
    missing, unexpected = set_peft_model_state_dict(model, weights)
    if unexpected or any(".lora_" in name for name in missing):
        raise RuntimeError(f"Adapter weights are incompatible with the BF16 decoder: {missing=}, {unexpected=}")
    merged = model.merge_and_unload(safe_merge=True)
    merged.generation_config = GenerationConfig.from_pretrained(MODEL_ID, revision=MODEL_REVISION)
    merged.save_pretrained(merged_dir, save_original_format=False)
    load_tokenizer().save_pretrained(merged_dir)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adapter-dir", type=Path, required=True)
    parser.add_argument("--llama-cpp", type=Path, required=True, help="Built, pinned llama.cpp source checkout")
    parser.add_argument("--converter-python", required=True, help="Python from the llama.cpp converter environment")
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    if args.output_dir.exists():
        parser.error("Export requires a new --output-dir")

    run = json.loads((args.adapter_dir / "pilot_run.json").read_text())
    if (run["base_model"], run["base_revision"], run["stage"]) != (MODEL_ID, MODEL_REVISION, "representative"):
        parser.error("Export requires a representative adapter trained on the pinned base revision")

    llama_cpp = args.llama_cpp.resolve()
    revision = subprocess.check_output(["git", "-C", str(llama_cpp), "rev-parse", "HEAD"], text=True).strip()
    if revision != LLAMA_CPP_REVISION:
        parser.error(f"llama.cpp checkout must be at {LLAMA_CPP_REVISION}")
    quantize = llama_cpp / "build" / "bin" / "llama-quantize"
    if not quantize.is_file():
        parser.error(f"Build {quantize} before export")

    args.output_dir.mkdir(parents=True)
    merged_dir = args.output_dir / "merged"
    high_precision = args.output_dir / "strength-guru-gemma-4-E4B-it-BF16.gguf"
    candidate = args.output_dir / "strength-guru-gemma-4-E4B-it-Q4_K_M.gguf"
    merge(args.adapter_dir, merged_dir)
    subprocess.run([
        args.converter_python, str(llama_cpp / "convert_hf_to_gguf.py"), str(merged_dir),
        "--outtype", "bf16", "--outfile", str(high_precision),
    ], check=True)
    subprocess.run([str(quantize), str(high_precision), str(candidate), "Q4_K_M"], check=True)

    export = {
        "run": run,
        "llama_cpp_revision": revision,
        "adapter_sha256": sha256(args.adapter_dir / "adapter_model.safetensors"),
        "quantization": "Q4_K_M",
        "gguf": candidate.name,
        "gguf_sha256": sha256(candidate),
    }
    (args.output_dir / "pilot_export.json").write_text(json.dumps(export, indent=2) + "\n")


if __name__ == "__main__":
    main()
