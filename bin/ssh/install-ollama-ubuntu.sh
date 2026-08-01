#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  install_ollama_ubuntu.sh [options]

Installs Ollama on Ubuntu/WSL2 using the official Linux installer.
If systemd is available, it configures/restarts the ollama service.
Otherwise it can launch `ollama serve` in the background for the current user.

Options:
  --version <ver>       Install a specific Ollama version.
  --models-dir <path>   Set OLLAMA_MODELS to a custom directory.
  --host <addr>         Set OLLAMA_HOST (for example 0.0.0.0:11434).
  --no-start            Install only. Do not start or restart Ollama.
  --manual-serve        Force manual background `ollama serve` even if systemd exists.
  -h, --help            Show this help.
EOF
}

OLLAMA_VERSION_VALUE=""
MODELS_DIR=""
OLLAMA_HOST_VALUE=""
NO_START="0"
FORCE_MANUAL_SERVE="0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      OLLAMA_VERSION_VALUE="${2:-}"
      shift 2
      ;;
    --models-dir)
      MODELS_DIR="${2:-}"
      shift 2
      ;;
    --host)
      OLLAMA_HOST_VALUE="${2:-}"
      shift 2
      ;;
    --no-start)
      NO_START="1"
      shift
      ;;
    --manual-serve)
      FORCE_MANUAL_SERVE="1"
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

need_cmd() {
  command -v "$1" >/dev/null 2>&1
}

ensure_packages() {
  local missing=()
  for cmd in curl zstd awk grep sed xargs; do
    if ! need_cmd "$cmd"; then
      missing+=("$cmd")
    fi
  done

  if [[ ${#missing[@]} -eq 0 ]]; then
    return
  fi

  echo "Installing missing packages: ${missing[*]}"
  sudo apt-get update
  sudo apt-get install -y curl zstd gawk grep sed findutils
}

run_official_install() {
  local env_prefix=()
  if [[ -n "$OLLAMA_VERSION_VALUE" ]]; then
    env_prefix+=(env "OLLAMA_VERSION=$OLLAMA_VERSION_VALUE")
  fi
  if [[ "$NO_START" == "1" || "$FORCE_MANUAL_SERVE" == "1" ]]; then
    env_prefix+=(env "OLLAMA_NO_START=1")
  fi

  echo "Installing Ollama using the official Linux installer..."
  if [[ ${#env_prefix[@]} -gt 0 ]]; then
    curl -fsSL https://ollama.com/install.sh | "${env_prefix[@]}" sh
  else
    curl -fsSL https://ollama.com/install.sh | sh
  fi
}

has_systemd() {
  command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files >/dev/null 2>&1
}

models_dir_requires_home_traversal() {
  [[ -n "$MODELS_DIR" ]] && [[ "$MODELS_DIR" == "$HOME/"* || "$MODELS_DIR" == "$HOME" ]]
}

write_systemd_override() {
  local override_dir="/etc/systemd/system/ollama.service.d"
  local override_file="$override_dir/override.conf"
  local tmpfile
  tmpfile="$(mktemp)"

  {
    echo "[Service]"
    if [[ -n "$MODELS_DIR" ]]; then
      echo "Environment=\"OLLAMA_MODELS=$MODELS_DIR\""
    fi
    if [[ -n "$OLLAMA_HOST_VALUE" ]]; then
      echo "Environment=\"OLLAMA_HOST=$OLLAMA_HOST_VALUE\""
    fi
  } > "$tmpfile"

  sudo mkdir -p "$override_dir"
  sudo cp "$tmpfile" "$override_file"
  rm -f "$tmpfile"
}

prepare_models_dir_for_service() {
  [[ -z "$MODELS_DIR" ]] && return
  sudo mkdir -p "$MODELS_DIR"
  if id ollama >/dev/null 2>&1; then
    sudo chown -R ollama:ollama "$MODELS_DIR"
  fi
}

prepare_user_dirs_for_manual_serve() {
  local user_name group_name
  user_name="$(id -un)"
  group_name="$(id -gn)"

  local user_state_dir="${HOME}/.ollama"
  if [[ -e "$user_state_dir" ]]; then
    sudo chown -R "$user_name:$group_name" "$user_state_dir"
  else
    mkdir -p "$user_state_dir"
  fi

  if [[ -n "$MODELS_DIR" ]]; then
    mkdir -p "$MODELS_DIR"
    sudo chown -R "$user_name:$group_name" "$MODELS_DIR"
  fi
}

stop_manual_serve_if_running() {
  pkill -f "^ollama serve" 2>/dev/null || true
}

start_manual_serve() {
  local log_dir="${HOME}/.ollama"
  local log_file="${log_dir}/serve.log"
  prepare_user_dirs_for_manual_serve
  mkdir -p "$log_dir"

  stop_manual_serve_if_running

  local env_cmd=()
  if [[ -n "$MODELS_DIR" ]]; then
    mkdir -p "$MODELS_DIR"
    env_cmd+=(env "OLLAMA_MODELS=$MODELS_DIR")
  fi
  if [[ -n "$OLLAMA_HOST_VALUE" ]]; then
    env_cmd+=(env "OLLAMA_HOST=$OLLAMA_HOST_VALUE")
  fi

  echo "Starting Ollama in the background (manual serve mode)..."
  if [[ ${#env_cmd[@]} -gt 0 ]]; then
    nohup "${env_cmd[@]}" ollama serve >"$log_file" 2>&1 &
  else
    nohup ollama serve >"$log_file" 2>&1 &
  fi

  sleep 3
  echo "Ollama log: $log_file"
}

show_status() {
  echo
  echo "ollama binary: $(command -v ollama)"
  ollama -v || true
  echo
  if need_cmd nvidia-smi; then
    nvidia-smi || true
  elif [[ -x /usr/lib/wsl/lib/nvidia-smi ]]; then
    /usr/lib/wsl/lib/nvidia-smi || true
  fi
}

ensure_packages
run_official_install

if has_systemd && [[ "$FORCE_MANUAL_SERVE" == "1" ]]; then
  sudo systemctl stop ollama 2>/dev/null || true
fi

if [[ "$NO_START" == "1" ]]; then
  show_status
  exit 0
fi

if has_systemd && [[ "$FORCE_MANUAL_SERVE" != "1" ]] && models_dir_requires_home_traversal; then
  echo "Models dir is inside the current user's home directory: $MODELS_DIR"
  echo "The systemd service runs as the dedicated 'ollama' user and may not be able to traverse private home permissions."
  echo "Falling back to manual serve mode. Use a service-owned path like /usr/share/ollama/.ollama/models if you want systemd mode."
  FORCE_MANUAL_SERVE="1"
fi

if has_systemd && [[ "$FORCE_MANUAL_SERVE" != "1" ]]; then
  prepare_models_dir_for_service
  if [[ -n "$MODELS_DIR" || -n "$OLLAMA_HOST_VALUE" ]]; then
    write_systemd_override
  fi
  sudo systemctl daemon-reload
  sudo systemctl enable ollama >/dev/null 2>&1 || true
  sudo systemctl restart ollama
  sudo systemctl --no-pager --full status ollama || true
else
  start_manual_serve
fi

show_status
