# Export And Serving

After training, the main artifact is a LoRA adapter directory:

```text
artifacts/models/RUN_NAME
```

It contains files such as:

- `adapter_model.safetensors`
- `adapter_config.json`
- tokenizer files

Use the adapter directly with Transformers, PEFT, Unsloth, or vLLM. Export GGUF when you need Ollama, LM Studio, or llama.cpp-style runtimes.

## Local GGUF Export

```bash
.venv/bin/python bin/stackbridge-export-gguf \
  artifacts/models/RUN_NAME \
  --quant q4_k_m \
  --max-seq-length 1024 \
  --system-prompt-file prompts/system-prompt.example.txt \
  --no-ollama
```

Output path:

```text
artifacts/models/RUN_NAME_q4_k_m_gguf/
```

## Register In Ollama

```bash
.venv/bin/python bin/stackbridge-export-gguf \
  artifacts/models/RUN_NAME \
  --quant q4_k_m \
  --ollama-name zerostack-gemma4-e2b
```

Manual Modelfile shape:

```text
FROM /full/path/to/model.gguf
SYSTEM "You are ZeroStack, a web application security assistant for authorized security testing, bug bounty research, and lab environments."
PARAMETER temperature 0.7
PARAMETER top_p 0.8
PARAMETER top_k 20
PARAMETER repeat_penalty 1.15
PARAMETER repeat_last_n 64
PARAMETER num_predict 1024
```

```bash
ollama create zerostack-gemma4-e2b -f Modelfile
ollama run zerostack-gemma4-e2b
```

## Import Into LM Studio

```bash
lms import /full/path/to/model.gguf --copy
```

## llama.cpp Sanity Test

```bash
bin/ssh/test-llamacpp-gemma4-gguf.sh \
  --model artifacts/models/RUN_NAME_f16_gguf \
  --ref b8641 \
  --build-type cpu \
  --prompt "hey"
```

For CUDA-enabled llama.cpp builds:

```bash
bin/ssh/test-llamacpp-gemma4-gguf.sh \
  --model artifacts/models/RUN_NAME_f16_gguf \
  --ref b8641 \
  --build-type cuda \
  --gpu-layers 999
```

## Serve With vLLM

```bash
vllm serve google/gemma-4-E2B-it \
  --enable-lora \
  --max-lora-rank 16 \
  --lora-modules zerostack=artifacts/models/RUN_NAME
```

Then query with the adapter name:

```bash
curl http://localhost:8000/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "zerostack",
    "messages": [
      {"role": "user", "content": "Summarize a reflected XSS test plan."}
    ]
  }'
```

## Quant Defaults

- `q4_k_m`: default quality/size balance.
- `q8_0`: larger, usually closer to full precision.
- `f16`: baseline export when size is acceptable.
