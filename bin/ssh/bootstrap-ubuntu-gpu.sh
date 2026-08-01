#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Bootstrap an Ubuntu-based remote NVIDIA VM for StackBridge training.

Optional environment variables:
  ROOT_DIR                Default: current repo root
  VENV_DIR                Default: $ROOT_DIR/.venv
  PYTHON_BIN              Default: python3
  SYSTEM_SITE_PACKAGES    Default: 0
  REFRESH_VENV            Default: 0
  SKIP_INSTALL            Default: 0
  SKIP_APT                Default: 0
  INSTALL_GUEST_AGENT     Default: 0
  EXTRA_APT_PACKAGES      Space-separated apt packages to install
  EXTRA_PIP_PACKAGES      Space-separated pip packages to install after requirements
  INSTALL_FLASH_ATTN      Default: 0
  FLASH_ATTN_PACKAGE      Default: flash-attn
  FLASH_ATTN_MAX_JOBS     Optional MAX_JOBS value for flash-attn builds
EOF
}

if [[ "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

ROOT_DIR="${ROOT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
VENV_DIR="${VENV_DIR:-$ROOT_DIR/.venv}"
PYTHON_BIN="${PYTHON_BIN:-python3}"
SYSTEM_SITE_PACKAGES="${SYSTEM_SITE_PACKAGES:-0}"
REFRESH_VENV="${REFRESH_VENV:-0}"
SKIP_INSTALL="${SKIP_INSTALL:-0}"
SKIP_APT="${SKIP_APT:-0}"
INSTALL_GUEST_AGENT="${INSTALL_GUEST_AGENT:-0}"
EXTRA_APT_PACKAGES="${EXTRA_APT_PACKAGES:-}"
EXTRA_PIP_PACKAGES="${EXTRA_PIP_PACKAGES:-}"
INSTALL_FLASH_ATTN="${INSTALL_FLASH_ATTN:-0}"
FLASH_ATTN_PACKAGE="${FLASH_ATTN_PACKAGE:-flash-attn}"
FLASH_ATTN_MAX_JOBS="${FLASH_ATTN_MAX_JOBS:-}"
MARKER_FILE="$VENV_DIR/.stackbridge_requirements_installed"
EXTRA_MARKER_FILE="$VENV_DIR/.stackbridge_extra_packages_installed"
NVIDIA_SMI_BIN=""

ensure_user_pip() {
  if "$PYTHON_BIN" -m pip --version >/dev/null 2>&1; then
    return 0
  fi

  get_pip_script="${TMPDIR:-/tmp}/stackbridge_get_pip.py"
  "$PYTHON_BIN" - <<'PY' "$get_pip_script"
import sys
import urllib.request

target = sys.argv[1]
urllib.request.urlretrieve("https://bootstrap.pypa.io/get-pip.py", target)
PY
  "$PYTHON_BIN" "$get_pip_script" --user --break-system-packages
}

create_virtualenv_fallback() {
  ensure_user_pip
  "$PYTHON_BIN" -m pip install --user --break-system-packages virtualenv
  "$PYTHON_BIN" -m virtualenv "$VENV_DIR"
}

apt_packages=(
  build-essential
  ca-certificates
  curl
  git
  jq
  python3-pip
  python3-venv
  rsync
  tmux
)

if [[ "$INSTALL_FLASH_ATTN" == "1" ]]; then
  apt_packages+=(
    cmake
    ninja-build
    pkg-config
    python3-dev
  )
fi

if [[ -n "$EXTRA_APT_PACKAGES" ]]; then
  # Intentional word splitting for package names.
  read -r -a extra_apt_packages <<< "$EXTRA_APT_PACKAGES"
  apt_packages+=("${extra_apt_packages[@]}")
fi

if [[ "$SKIP_APT" != "1" ]]; then
  sudo apt-get update
  sudo apt-get install -y "${apt_packages[@]}"
fi

if command -v nvidia-smi >/dev/null 2>&1; then
  NVIDIA_SMI_BIN="$(command -v nvidia-smi)"
elif [[ -x /usr/lib/wsl/lib/nvidia-smi ]]; then
  NVIDIA_SMI_BIN="/usr/lib/wsl/lib/nvidia-smi"
  export PATH="/usr/lib/wsl/lib:${PATH}"
fi

if [[ -z "$NVIDIA_SMI_BIN" ]]; then
  echo "nvidia-smi not found. Use a CUDA-ready provider image before training." >&2
  exit 1
fi

"$NVIDIA_SMI_BIN"

if [[ "$REFRESH_VENV" == "1" && -d "$VENV_DIR" ]]; then
  rm -rf "$VENV_DIR"
fi

if [[ ! -d "$VENV_DIR" ]]; then
  venv_args=()
  if [[ "$SYSTEM_SITE_PACKAGES" == "1" ]]; then
    venv_args+=(--system-site-packages)
  fi
  if ! "$PYTHON_BIN" -m venv "${venv_args[@]}" "$VENV_DIR"; then
    if [[ "$SYSTEM_SITE_PACKAGES" == "1" ]]; then
      echo "virtualenv fallback does not support system site packages in this bootstrap path." >&2
      exit 1
    fi
    create_virtualenv_fallback
  fi
fi

if [[ "$SKIP_INSTALL" != "1" ]]; then
  if [[ ! -f "$MARKER_FILE" || "$REFRESH_VENV" == "1" ]]; then
    "$VENV_DIR/bin/pip" install --upgrade pip setuptools wheel
    "$VENV_DIR/bin/pip" install -r "$ROOT_DIR/requirements.txt"
    touch "$MARKER_FILE"
  fi

  extra_pip_packages=()
  if [[ "$INSTALL_FLASH_ATTN" == "1" ]]; then
    extra_pip_packages+=(ninja packaging)
  fi
  if [[ -n "$EXTRA_PIP_PACKAGES" ]]; then
    # Intentional word splitting for pip package specs.
    read -r -a extra_env_pip_packages <<< "$EXTRA_PIP_PACKAGES"
    extra_pip_packages+=("${extra_env_pip_packages[@]}")
  fi

  if [[ "${#extra_pip_packages[@]}" -gt 0 ]]; then
    requested_extra_packages="$(printf '%s\n' "${extra_pip_packages[@]}")"
    installed_extra_packages=""
    if [[ -f "$EXTRA_MARKER_FILE" ]]; then
      installed_extra_packages="$(cat "$EXTRA_MARKER_FILE")"
    fi
    if [[ "$requested_extra_packages" != "$installed_extra_packages" || "$REFRESH_VENV" == "1" ]]; then
      "$VENV_DIR/bin/pip" install "${extra_pip_packages[@]}"
      printf '%s' "$requested_extra_packages" >"$EXTRA_MARKER_FILE"
    fi
  fi

  if [[ "$INSTALL_FLASH_ATTN" == "1" ]]; then
    flash_attn_marker="$VENV_DIR/.stackbridge_flash_attn_installed"
    requested_flash_attn="$FLASH_ATTN_PACKAGE|${FLASH_ATTN_MAX_JOBS:-}"
    installed_flash_attn=""
    if [[ -f "$flash_attn_marker" ]]; then
      installed_flash_attn="$(cat "$flash_attn_marker")"
    fi
    if [[ "$requested_flash_attn" != "$installed_flash_attn" || "$REFRESH_VENV" == "1" ]]; then
      read -r -a flash_attn_cmd <<< "$FLASH_ATTN_PACKAGE"
      flash_attn_install_args=(install --no-build-isolation)
      flash_attn_install_args+=("${flash_attn_cmd[@]}")
      if [[ -n "$FLASH_ATTN_MAX_JOBS" ]]; then
        MAX_JOBS="$FLASH_ATTN_MAX_JOBS" "$VENV_DIR/bin/pip" "${flash_attn_install_args[@]}"
      else
        "$VENV_DIR/bin/pip" "${flash_attn_install_args[@]}"
      fi
      printf '%s' "$requested_flash_attn" >"$flash_attn_marker"
    fi
  fi
fi

if [[ "$INSTALL_GUEST_AGENT" == "1" ]]; then
  curl -fsSL https://lambdalabs-guest-agent.s3.us-west-2.amazonaws.com/scripts/install.sh | sudo bash || true
fi

echo
echo "Bootstrap complete."
echo "Root dir      : $ROOT_DIR"
echo "Virtual env   : $VENV_DIR"
echo "Python        : $VENV_DIR/bin/python"
