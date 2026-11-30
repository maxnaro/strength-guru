"""Train a completion-only E4B adapter on the pilot dataset."""

import argparse
import hashlib
import json
import math
from pathlib import Path

from model import MODEL_ID, MODEL_REVISION, load_tokenizer

SEED = 3407
TARGETS = ["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"]
SPLITS = ("train", "validation")


def encode(tokenizer, messages):
    roles = [message["role"] for message in messages]
    if roles not in (["user", "assistant"], ["system", "user", "assistant"]):
        raise ValueError("Expected an optional system message, one user message and one final assistant message")
    if any(not isinstance(message["content"], str) or not message["content"].strip() for message in messages):
        raise ValueError("Expected nonempty text for every message")

    prompt = tokenizer.apply_chat_template(
        messages[:-1], tokenize=False, add_generation_prompt=True, enable_thinking=False
    )
    full = tokenizer.apply_chat_template(messages, tokenize=False, enable_thinking=False)
    reply = messages[-1]["content"].strip()
    if full != prompt + reply + "<turn|>\n":
        raise ValueError("The chat template changed the assistant completion or its turn boundary")

    prompt_ids = tokenizer(prompt, add_special_tokens=False).input_ids
    ids = tokenizer(full, add_special_tokens=False).input_ids
    if ids[:len(prompt_ids)] != prompt_ids or len(ids) <= len(prompt_ids):
        raise ValueError("Chat prompt and completion do not meet at a token boundary")
    return {"input_ids": ids, "labels": [-100] * len(prompt_ids) + ids[len(prompt_ids):]}


def read_split(path, tokenizer, max_length):
    fitting = []
    oversized = []
    data = path.read_bytes()
    for line_number, line in enumerate(data.splitlines(), 1):
        try:
            row = encode(tokenizer, json.loads(line)["messages"])
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError(f"{path}:{line_number}: {error}") from error
        length = len(row["input_ids"])
        if length <= max_length:
            fitting.append(row)
        else:
            oversized.append((line_number, length))

    if not fitting:
        raise ValueError(f"{path}: no complete examples fit in {max_length} tokens")
    return fitting, {
        "sha256": hashlib.sha256(data).hexdigest(),
        "fitting": len(fitting),
        "over_limit": oversized,
        "max_fitting_tokens": max(len(row["input_ids"]) for row in fitting),
    }


def train(args, tokenizer, splits, manifest):
    import torch
    from unsloth import FastModel
    from datasets import Dataset
    from transformers import TrainerCallback
    from trl import SFTConfig, SFTTrainer

    class CheckFiniteLoss(TrainerCallback):
        def on_log(self, args, state, control, logs=None, **kwargs):
            for field in ("loss", "eval_loss", "grad_norm", "train_loss"):
                if field in logs and not math.isfinite(logs[field]):
                    raise RuntimeError(f"Non-finite {field} at step {state.global_step}: {logs[field]}")

    dtype = torch.float16 if args.precision == "fp16" else torch.bfloat16
    model, _ = FastModel.from_pretrained(
        model_name=MODEL_ID,
        revision=MODEL_REVISION,
        use_exact_model_name=True,
        text_only=True,
        load_in_4bit=True,
        max_seq_length=args.max_length,
        dtype=dtype,
        device_map={"": 0},
    )
    if model.config.model_type != "gemma4_text" or not getattr(model, "is_loaded_in_4bit", False):
        raise RuntimeError("Expected a text-only Gemma 4 decoder loaded in 4 bit")

    model = FastModel.get_peft_model(
        model,
        r=16,
        lora_alpha=16,
        lora_dropout=0,
        bias="none",
        target_modules=TARGETS,
        use_gradient_checkpointing="unsloth",
        random_state=SEED,
    )
    trainable = [name for name, param in model.named_parameters() if param.requires_grad]
    if not trainable or any(
        not any(f".{target}.lora_" in name for target in TARGETS) for name in trainable
    ):
        raise RuntimeError("Expected only attention and MLP LoRA weights to be trainable")
    if not model.is_gradient_checkpointing:
        raise RuntimeError("Expected gradient checkpointing to be enabled")

    model.config.use_cache = False
    trainer = SFTTrainer(
        model=model,
        processing_class=tokenizer,
        train_dataset=Dataset.from_list(splits["train"]),
        eval_dataset=Dataset.from_list(splits["validation"]),
        args=SFTConfig(
            output_dir=str(args.output_dir),
            per_device_train_batch_size=1,
            per_device_eval_batch_size=1,
            gradient_accumulation_steps=1 if args.stage == "smoke" else 4,
            gradient_checkpointing=True,
            gradient_checkpointing_kwargs={"use_reentrant": False},
            max_length=None,
            packing=False,
            completion_only_loss=True,
            dataset_kwargs={"skip_prepare_dataset": True},
            max_steps=10 if args.stage == "smoke" else args.steps,
            learning_rate=2e-4,
            optim="adamw_8bit",
            lr_scheduler_type="linear",
            fp16=args.precision == "fp16",
            bf16=args.precision == "bf16",
            eval_strategy="no",
            save_strategy="no",
            logging_steps=1,
            logging_nan_inf_filter=False,
            report_to="none",
            seed=SEED,
        ),
        callbacks=[CheckFiniteLoss()],
    )
    for split, dataset in (("train", trainer.train_dataset), ("validation", trainer.eval_dataset)):
        if len(dataset) != len(splits[split]):
            raise RuntimeError(f"Trainer changed the size of the {split} split")
        for example, prepared in zip(splits[split], dataset):
            if any(prepared[key] != example[key] for key in ("input_ids", "labels")):
                raise RuntimeError(f"Trainer changed the token IDs or completion mask in {split}")
        if trainer.data_collator([dataset[0]])["labels"][0].tolist() != splits[split][0]["labels"]:
            raise RuntimeError(f"Collator changed the completion mask in {split}")

    torch.cuda.reset_peak_memory_stats()
    result = trainer.train()
    metrics = trainer.evaluate()
    if trainer.state.global_step != trainer.args.max_steps:
        raise RuntimeError(f"Training ended at unexpected step {trainer.state.global_step}")
    model.config.use_cache = True
    model.save_pretrained(args.output_dir, save_embedding_layers=False)
    tokenizer.save_pretrained(args.output_dir)
    manifest.update({
        "optimizer_steps": trainer.state.global_step,
        "train": result.metrics,
        "eval": metrics,
        "gpu": torch.cuda.get_device_name(),
        "peak_cuda_reserved_bytes": torch.cuda.max_memory_reserved(),
    })
    (args.output_dir / "pilot_run.json").write_text(json.dumps(manifest, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", type=Path, default=Path(__file__).with_name("data"))
    parser.add_argument("--stage", choices=["smoke", "representative"], default="smoke")
    parser.add_argument("--precision", choices=["fp16", "bf16"], default="fp16")
    parser.add_argument("--max-length", type=int, default=1024)
    parser.add_argument("--steps", type=int, default=50, help="Representative optimizer steps")
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--check-data", action="store_true", help="Check token lengths and masks without CUDA")
    args = parser.parse_args()
    if args.max_length < 1 or args.steps < 1:
        parser.error("Token limit and optimizer steps must be positive")
    if args.stage == "smoke" and args.max_length != 1024:
        parser.error("Smoke uses a fixed 1024-token limit")
    if not args.check_data and (args.output_dir is None or args.output_dir.exists()):
        parser.error("Training requires a new --output-dir")

    if not args.check_data:
        import torch

        if not torch.cuda.is_available():
            raise SystemExit("CUDA unavailable. Training requires a local NVIDIA GPU.")
        if args.precision == "bf16" and not torch.cuda.is_bf16_supported(including_emulation=False):
            raise SystemExit("BF16 requires hardware support on the selected CUDA GPU.")

        # Import Unsloth before Transformers, TRL or PEFT to apply its patches.
        import unsloth

    tokenizer = load_tokenizer()
    splits = {}
    manifest = {
        "base_model": MODEL_ID,
        "base_revision": MODEL_REVISION,
        "stage": args.stage,
        "precision": args.precision,
        "max_length": args.max_length,
        "seed": SEED,
        "data": {},
    }
    for split in SPLITS:
        splits[split], manifest["data"][split] = read_split(
            args.data_dir / f"{split}.jsonl", tokenizer, args.max_length
        )
    print(json.dumps(manifest, indent=2), flush=True)
    if args.stage == "representative" and any(item["over_limit"] for item in manifest["data"].values()):
        raise SystemExit("Representative run requires every example to fit. Increase --max-length.")
    if not args.check_data:
        train(args, tokenizer, splits, manifest)


if __name__ == "__main__":
    main()
