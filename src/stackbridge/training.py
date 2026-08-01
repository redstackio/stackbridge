from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

# Unsloth patches transformers / TRL integration at import time.
from unsloth import FastLanguageModel
from unsloth.chat_templates import get_chat_template, standardize_data_formats, train_on_responses_only
import torch
from datasets import load_dataset
from trl import SFTConfig, SFTTrainer

from .config import load_json, resolve_path


def ensure_cuda_home() -> None:
    if os.environ.get("CUDA_HOME"):
        return
    try:
        import nvidia.cuda_runtime as cuda_runtime
    except ImportError:
        return

    cuda_home = os.path.dirname(cuda_runtime.__file__)
    os.environ["CUDA_HOME"] = cuda_home
    os.environ["CPATH"] = os.path.join(cuda_home, "include") + ":" + os.environ.get("CPATH", "")


def _message_list_from_examples(examples: dict[str, Any]) -> list[list[dict[str, str]]]:
    if "conversations" in examples:
        return examples["conversations"]
    if "messages" in examples:
        return examples["messages"]
    raise KeyError("Dataset rows must contain either 'conversations' or 'messages'")


def _format_dataset(dataset_path: Path, tokenizer):
    raw = load_dataset("json", data_files=str(dataset_path), split="train")
    print(f"Loaded {len(raw)} rows from {dataset_path}")

    dataset = standardize_data_formats(raw)

    def formatting_prompts_func(examples):
        message_sets = _message_list_from_examples(examples)
        texts = [
            tokenizer.apply_chat_template(messages, tokenize=False, add_generation_prompt=False)
            for messages in message_sets
        ]
        return {"text": texts}

    dataset = dataset.map(formatting_prompts_func, batched=True)
    print("Sample formatted row (first 300 chars):")
    print(dataset[0]["text"][:300])
    print("...")
    return dataset


def _save_resolved_config(config: dict[str, Any], output_dir: Path) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    resolved_path = output_dir / "resolved_training_config.json"
    resolved_path.write_text(json.dumps(config, indent=2), encoding="utf-8")


def _find_latest_checkpoint(output_dir: Path) -> Path | None:
    checkpoints: list[tuple[int, Path]] = []
    for candidate in output_dir.glob("checkpoint-*"):
        if not candidate.is_dir():
            continue
        suffix = candidate.name.rsplit("-", 1)[-1]
        if suffix.isdigit():
            checkpoints.append((int(suffix), candidate))
    if not checkpoints:
        return None
    checkpoints.sort(key=lambda item: item[0])
    return checkpoints[-1][1]


def _resolve_resume_from_checkpoint(config_dir: Path, output_dir: Path, raw_value: Any) -> str | None:
    if raw_value in (None, False, ""):
        return None
    if raw_value is True or raw_value == "latest":
        latest = _find_latest_checkpoint(output_dir)
        return str(latest) if latest is not None else None
    resolved = resolve_path(config_dir, str(raw_value))
    return str(resolved) if resolved is not None else None


def train_from_config(config_path: Path) -> None:
    ensure_cuda_home()

    config_path = config_path.resolve()
    config_dir = config_path.parent
    config = load_json(config_path)

    dataset_path = resolve_path(config_dir, config["dataset_path"])
    output_dir = resolve_path(config_dir, config["output_dir"])
    assert dataset_path is not None
    assert output_dir is not None

    if not torch.cuda.is_available():
        raise RuntimeError("CUDA is not available. This training script expects an NVIDIA CUDA environment.")

    model_kwargs = {
        "model_name": config["model_name"],
        "max_seq_length": config["max_seq_length"],
        "load_in_4bit": config.get("load_in_4bit", True),
        "load_in_8bit": config.get("load_in_8bit", False),
        "full_finetuning": config.get("full_finetuning", False),
    }
    for key in (
        "dtype",
        "token",
        "revision",
        "trust_remote_code",
        "use_exact_model_name",
        "fix_tokenizer",
        "fast_inference",
        "gpu_memory_utilization",
    ):
        if key in config:
            model_kwargs[key] = config[key]
    model_kwargs.update(config.get("model_kwargs", {}))

    model, tokenizer = FastLanguageModel.from_pretrained(**model_kwargs)

    lora_kwargs = {
        "r": config["lora"]["r"],
        "target_modules": config["lora"]["target_modules"],
        "lora_alpha": config["lora"]["alpha"],
        "lora_dropout": config["lora"].get("dropout", 0.0),
        "bias": config["lora"].get("bias", "none"),
        "use_gradient_checkpointing": config["lora"].get("use_gradient_checkpointing", "unsloth"),
        "random_state": config.get("seed", 3407),
        "use_rslora": config["lora"].get("use_rslora", False),
        "loftq_config": config["lora"].get("loftq_config"),
    }
    lora_kwargs.update(config["lora"].get("extra_kwargs", {}))

    model = FastLanguageModel.get_peft_model(model, **lora_kwargs)

    chat_template = config.get("chat_template")
    if chat_template:
        tokenizer = get_chat_template(tokenizer, chat_template=chat_template)

    dataset = _format_dataset(dataset_path=dataset_path, tokenizer=tokenizer)

    trainer_args = dict(config["trainer"])
    trainer_args.update(
        {
            "dataset_text_field": "text",
            "seed": config.get("seed", 3407),
            "output_dir": str(output_dir),
            "max_seq_length": config["max_seq_length"],
        }
    )

    trainer = SFTTrainer(
        model=model,
        tokenizer=tokenizer,
        train_dataset=dataset,
        eval_dataset=None,
        args=SFTConfig(**trainer_args),
    )

    response_only = config.get("response_only_training", {})
    if response_only.get("enabled"):
        trainer = train_on_responses_only(
            trainer,
            instruction_part=response_only["instruction_part"],
            response_part=response_only["response_part"],
        )

    gpu_stats = torch.cuda.get_device_properties(0)
    start_mem = round(torch.cuda.max_memory_reserved() / 1024**3, 3)
    max_mem = round(gpu_stats.total_memory / 1024**3, 3)
    print(f"\nGPU: {gpu_stats.name} | Total VRAM: {max_mem} GB | Reserved: {start_mem} GB")

    resume_from_checkpoint = _resolve_resume_from_checkpoint(
        config_dir=config_dir,
        output_dir=output_dir,
        raw_value=config.get("resume_from_checkpoint"),
    )
    if resume_from_checkpoint:
        print(f"Resuming from checkpoint: {resume_from_checkpoint}")

    trainer_stats = trainer.train(resume_from_checkpoint=resume_from_checkpoint)

    used_mem = round(torch.cuda.max_memory_reserved() / 1024**3, 3)
    lora_mem = round(used_mem - start_mem, 3)
    used_pct = round(used_mem / max_mem * 100, 1)
    lora_pct = round(lora_mem / max_mem * 100, 1)
    runtime_min = round(trainer_stats.metrics["train_runtime"] / 60, 2)
    print(f"\nTraining time : {runtime_min} min")
    print(f"Peak VRAM     : {used_mem} GB ({used_pct}% of {max_mem} GB)")
    print(f"LoRA overhead : {lora_mem} GB ({lora_pct}%)")

    model.save_pretrained(str(output_dir))
    tokenizer.save_pretrained(str(output_dir))
    _save_resolved_config(config=config, output_dir=output_dir)
    print(f"\nLoRA adapters saved to: {output_dir}")

    smoke_test = config.get("smoke_test", {})
    if smoke_test.get("enabled"):
        from transformers import TextStreamer

        text = tokenizer.apply_chat_template(
            smoke_test["messages"],
            tokenize=False,
            add_generation_prompt=True,
        )
        print("\nSmoke test output:")
        model_inputs = tokenizer(text=text, return_tensors="pt").to("cuda")
        _ = model.generate(
            **model_inputs,
            max_new_tokens=smoke_test["generation"].get("max_new_tokens", 128),
            temperature=smoke_test["generation"].get("temperature", 0.7),
            top_p=smoke_test["generation"].get("top_p", 0.9),
            top_k=smoke_test["generation"].get("top_k", 20),
            streamer=TextStreamer(tokenizer, skip_prompt=True),
        )
