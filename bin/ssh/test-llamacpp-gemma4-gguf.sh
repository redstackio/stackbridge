#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  test_llamacpp_gemma4_gguf.sh --model <path-to-gguf-or-dir> [options]

This installs/builds llama.cpp locally and runs a Gemma 4 prompt sanity test
through llama-cli. The default ref is b8641 because users in
ggml-org/llama.cpp#21365 reported llama-cli behaving better there than newer
server/completion paths.

Options:
  --model <path>         GGUF file or directory containing GGUF files. Required.
  --repo-dir <path>      llama.cpp checkout directory.
                         Default: $HOME/tools/llama.cpp-gemma4-test
  --ref <git-ref>        llama.cpp git ref to checkout. Default: b8641
  --build-type <type>    auto | cpu | cuda. Default: auto
  --gpu-layers <n>       GPU layers for llama-cli. Default: 0
  --ctx-size <n>         Context size. Default: 4096
  --n-predict <n>        Max generated tokens. Default: 128
  --threads <n>          CPU threads for llama-cli. Default: nproc
  --prompt <text>        User prompt. Default: hey
  --system <text>        System prompt. Default: You are a helpful assistant.
  --force-rebuild        Delete build dir before configuring/building.
  -h, --help             Show this help.
EOF
}

MODEL_INPUT=""
REPO_DIR="${HOME}/tools/llama.cpp-gemma4-test"
LLAMA_REF="b8641"
BUILD_TYPE="auto"
GPU_LAYERS="0"
CTX_SIZE="4096"
N_PREDICT="128"
THREADS="$(nproc)"
USER_PROMPT="hey"
SYSTEM_PROMPT="You are a helpful assistant."
FORCE_REBUILD="0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --model)
      MODEL_INPUT="${2:-}"
      shift 2
      ;;
    --repo-dir)
      REPO_DIR="${2:-}"
      shift 2
      ;;
    --ref)
      LLAMA_REF="${2:-}"
      shift 2
      ;;
    --build-type)
      BUILD_TYPE="${2:-}"
      shift 2
      ;;
    --gpu-layers)
      GPU_LAYERS="${2:-}"
      shift 2
      ;;
    --ctx-size)
      CTX_SIZE="${2:-}"
      shift 2
      ;;
    --n-predict)
      N_PREDICT="${2:-}"
      shift 2
      ;;
    --threads)
      THREADS="${2:-}"
      shift 2
      ;;
    --prompt)
      USER_PROMPT="${2:-}"
      shift 2
      ;;
    --system)
      SYSTEM_PROMPT="${2:-}"
      shift 2
      ;;
    --force-rebuild)
      FORCE_REBUILD="1"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -z "$MODEL_INPUT" ]]; then
  echo "--model is required." >&2
  usage >&2
  exit 1
fi

if [[ "$BUILD_TYPE" != "auto" && "$BUILD_TYPE" != "cpu" && "$BUILD_TYPE" != "cuda" ]]; then
  echo "--build-type must be one of: auto, cpu, cuda" >&2
  exit 1
fi

ensure_packages() {
  local missing=()
  for cmd in git cmake ninja pkg-config; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing+=("$cmd")
    fi
  done

  if [[ ${#missing[@]} -eq 0 ]]; then
    return
  fi

  echo "Installing missing packages: ${missing[*]}"
  sudo apt-get update
  sudo apt-get install -y build-essential cmake ninja-build pkg-config git
}

resolve_build_type() {
  if [[ "$BUILD_TYPE" != "auto" ]]; then
    echo "$BUILD_TYPE"
    return
  fi

  if command -v nvcc >/dev/null 2>&1; then
    echo "cuda"
  else
    echo "cpu"
  fi
}

select_primary_gguf() {
  local input_path="$1"
  if [[ -f "$input_path" ]]; then
    printf '%s\n' "$input_path"
    return
  fi

  if [[ ! -d "$input_path" ]]; then
    echo "Model path is neither a file nor a directory: $input_path" >&2
    exit 1
  fi

  local selected
  selected="$(
    find "$input_path" -maxdepth 1 -type f -name '*.gguf' \
      ! -iname '*mmproj*' \
      ! -iname '*projector*' \
      ! -iname '*vision*' \
      ! -iname '*audio*' \
      -printf '%s\t%p\n' \
      | sort -nr \
      | head -n 1 \
      | cut -f2-
  )"

  if [[ -z "$selected" ]]; then
    echo "No primary GGUF file found in: $input_path" >&2
    exit 1
  fi

  printf '%s\n' "$selected"
}

ensure_repo() {
  mkdir -p "$(dirname "$REPO_DIR")"
  if [[ ! -d "$REPO_DIR/.git" ]]; then
    git clone https://github.com/ggml-org/llama.cpp.git "$REPO_DIR"
  fi

  git -C "$REPO_DIR" fetch --tags origin
  git -C "$REPO_DIR" checkout "$LLAMA_REF"
  git -C "$REPO_DIR" submodule update --init --recursive
}

build_llamacpp() {
  local resolved_build_type="$1"
  local build_dir="$REPO_DIR/build"
  if [[ "$FORCE_REBUILD" == "1" ]]; then
    rm -rf "$build_dir"
  fi

  local cmake_args=(
    -S "$REPO_DIR"
    -B "$build_dir"
    -G Ninja
    -DCMAKE_BUILD_TYPE=Release
    -DLLAMA_BUILD_TESTS=OFF
    -DLLAMA_BUILD_SERVER=ON
    -DLLAMA_CURL=OFF
  )

  if [[ "$resolved_build_type" == "cuda" ]]; then
    cmake_args+=(-DGGML_CUDA=ON)
  fi

  cmake "${cmake_args[@]}"
  if ! cmake --build "$build_dir" --target llama-cli llama-completion -j; then
    echo "Requested one-shot binaries not available directly on this ref; building full default target set."
    cmake --build "$build_dir" -j
  fi
}

run_test() {
  local llama_completion_bin="$REPO_DIR/build/bin/llama-completion"
  local llama_cli_bin="$REPO_DIR/build/bin/llama-cli"
  local model_path="$1"
  local prompt_text
  prompt_text=$(
    cat <<EOF
<|turn>system
$SYSTEM_PROMPT<turn|>
<|turn>user
$USER_PROMPT<turn|>
<|turn>model
EOF
  )

  echo "llama.cpp ref : $LLAMA_REF"
  echo "build type    : $RESOLVED_BUILD_TYPE"
  echo "model         : $model_path"
  echo "gpu layers    : $GPU_LAYERS"
  echo "ctx size      : $CTX_SIZE"
  echo "n predict     : $N_PREDICT"
  echo

  if [[ -x "$llama_completion_bin" ]]; then
    "$llama_completion_bin" \
      -no-cnv \
      -rea off \
      -m "$model_path" \
      --prompt "$prompt_text" \
      -n "$N_PREDICT" \
      -c "$CTX_SIZE" \
      -t "$THREADS" \
      --temp 0 \
      --top-k 1 \
      --gpu-layers "$GPU_LAYERS"
    return
  fi

  if [[ -x "$llama_cli_bin" ]]; then
    "$llama_cli_bin" \
      -no-cnv \
      -rea off \
      -m "$model_path" \
      -p "$prompt_text" \
      -n "$N_PREDICT" \
      -c "$CTX_SIZE" \
      -t "$THREADS" \
      --temp 0 \
      --top-k 1 \
      --gpu-layers "$GPU_LAYERS"
    return
  fi

  echo "No llama.cpp completion binary found under $REPO_DIR/build/bin" >&2
  exit 1
}

ensure_packages
MODEL_PATH="$(select_primary_gguf "$MODEL_INPUT")"
RESOLVED_BUILD_TYPE="$(resolve_build_type)"

if [[ "$RESOLVED_BUILD_TYPE" == "cuda" ]] && ! command -v nvcc >/dev/null 2>&1; then
  echo "Requested CUDA build, but nvcc is not installed." >&2
  exit 1
fi

ensure_repo
build_llamacpp "$RESOLVED_BUILD_TYPE"
run_test "$MODEL_PATH"
