#!/usr/bin/env bash
set -euo pipefail

# Safe host installer & verifier for Ubuntu 26.04 (and 24.04) with NVIDIA GPU:
#   - Docker Engine + Docker Compose v2 plugin + Buildx
#   - NVIDIA Container Toolkit (configured for Docker)
#   - x11-xserver-utils (for `xhost` Wayland/XWayland GUI forwarding)
#   - Adds the current user to the `docker` group

CHECK_ONLY=0
TARGET_USER="${SUDO_USER:-${USER:-$(id -un)}}"

info()  { printf '[setup-host] %s\n' "$*"; }
warn()  { printf '[setup-host] WARNING: %s\n' "$*" >&2; }
error() { printf '[setup-host] ERROR: %s\n' "$*" >&2; }

usage() {
  cat <<'EOF'
Usage: ./scripts/setup-host.sh [--check] [--help]

Installs and configures host prerequisites for yosh-drone-workspace on Ubuntu 26.04/24.04:
  1. Docker Engine + Compose v2 plugin + Buildx (with automatic noble fallback if resolute apt suite is unavailable)
  2. NVIDIA Container Toolkit + Docker runtime configuration
  3. x11-xserver-utils (`xhost` for X11/Wayland GUI forwarding)
  4. Adds your user to the `docker` group

Options:
  --check   Verify current host status without installing or modifying anything
  --help    Show this help message
EOF
}

run_sudo() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

check_status() {
  local all_ok=1
  printf '=== Host Prerequisite Check ===\n'

  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    printf '[INFO] OS: %s (%s)\n' "${PRETTY_NAME:-unknown}" "${VERSION_CODENAME:-unknown}"
  fi

  if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
    printf '[OK]   NVIDIA driver: %s\n' "$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null | head -n 1)"
  else
    printf '[FAIL] NVIDIA driver not responding via nvidia-smi\n'
    all_ok=0
  fi

  if command -v docker >/dev/null 2>&1; then
    printf '[OK]   Docker Engine: %s\n' "$(docker --version 2>/dev/null)"
  else
    printf '[FAIL] Docker Engine not installed\n'
    all_ok=0
  fi

  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    printf '[OK]   Docker Compose: %s\n' "$(docker compose version --short 2>/dev/null)"
  else
    printf '[FAIL] Docker Compose v2 plugin not installed\n'
    all_ok=0
  fi

  if command -v nvidia-ctk >/dev/null 2>&1; then
    printf '[OK]   NVIDIA Container Toolkit: %s\n' "$(nvidia-ctk --version 2>/dev/null | head -n 1)"
  else
    printf '[FAIL] NVIDIA Container Toolkit (nvidia-ctk) not installed\n'
    all_ok=0
  fi

  if [ -r /etc/docker/daemon.json ] && grep -qi '"nvidia"' /etc/docker/daemon.json 2>/dev/null; then
    printf '[OK]   Docker daemon configured with NVIDIA runtime (/etc/docker/daemon.json)\n'
  else
    printf '[FAIL] Docker daemon not yet configured for NVIDIA runtime\n'
    all_ok=0
  fi

  if command -v xhost >/dev/null 2>&1; then
    printf '[OK]   xhost (x11-xserver-utils) installed\n'
  else
    printf '[FAIL] xhost not installed (x11-xserver-utils)\n'
    all_ok=0
  fi

  if id -nG "${TARGET_USER}" 2>/dev/null | grep -qw docker; then
    printf '[OK]   User '\''%s'\'' is in the docker group\n' "${TARGET_USER}"
  else
    printf '[FAIL] User '\''%s'\'' is NOT in the docker group\n' "${TARGET_USER}"
    all_ok=0
  fi

  if [ "${all_ok}" -eq 1 ]; then
    printf '\nAll host prerequisites look ready!\n'
    return 0
  fi

  printf '\nSome prerequisites are missing. Run ./scripts/setup-host.sh to install them.\n'
  return 1
}

resolve_docker_ubuntu_codename() {
  local detected="${1:-noble}"
  local fallback="noble"
  local url="https://download.docker.com/linux/ubuntu/dists/${detected}/Release"

  if curl -fsSI --max-time 15 "${url}" >/dev/null 2>&1; then
    printf '%s' "${detected}"
  else
    warn "Docker apt repository for Ubuntu '${detected}' is not published yet; falling back to '${fallback}' (Ubuntu 24.04 LTS)."
    printf '%s' "${fallback}"
  fi
}

install_base_deps() {
  info "Updating apt package index and installing base dependencies + x11-xserver-utils..."
  run_sudo apt-get update
  run_sudo apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    x11-xserver-utils
}

install_docker() {
  local os_codename="$1"
  local docker_codename
  local arch

  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    info "Docker Engine and Compose plugin are already installed ($(docker --version))."
    return 0
  fi

  arch="$(dpkg --print-architecture)"
  docker_codename="$(resolve_docker_ubuntu_codename "${os_codename}")"

  info "Configuring official Docker apt repository (suite: ${docker_codename}, arch: ${arch})..."
  run_sudo install -m 0755 -d /etc/apt/keyrings
  run_sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  run_sudo chmod a+r /etc/apt/keyrings/docker.asc

  printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu %s stable\n' \
    "${arch}" "${docker_codename}" | run_sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

  info "Installing Docker Engine, Buildx, and Compose v2 plugin..."
  run_sudo apt-get update
  run_sudo apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin

  run_sudo systemctl enable --now docker
}

install_nvidia_container_toolkit() {
  if ! command -v nvidia-smi >/dev/null 2>&1 || ! nvidia-smi >/dev/null 2>&1; then
    warn "nvidia-smi did not succeed. Make sure proprietary NVIDIA host drivers are installed before running GPU containers."
  fi

  if ! command -v nvidia-ctk >/dev/null 2>&1; then
    info "Configuring official NVIDIA Container Toolkit apt repository (distribution-agnostic stable/deb)..."
    run_sudo install -m 0755 -d /usr/share/keyrings
    curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
      | run_sudo gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg

    curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
      | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
      | run_sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null

    info "Installing nvidia-container-toolkit..."
    run_sudo apt-get update
    run_sudo apt-get install -y nvidia-container-toolkit
  else
    info "NVIDIA Container Toolkit is already installed ($(nvidia-ctk --version 2>/dev/null | head -n 1))."
  fi

  info "Configuring Docker runtime for NVIDIA GPUs..."
  run_sudo nvidia-ctk runtime configure --runtime=docker
  run_sudo systemctl restart docker
}

configure_docker_group() {
  if [ -z "${TARGET_USER}" ] || [ "${TARGET_USER}" = "root" ]; then
    info "Skipping docker group modification for root user."
    return 0
  fi

  if ! getent group docker >/dev/null 2>&1; then
    run_sudo groupadd docker
  fi

  if id -nG "${TARGET_USER}" | grep -qw docker; then
    info "User '${TARGET_USER}' is already in the 'docker' group."
    GROUP_CHANGED=0
  else
    info "Adding user '${TARGET_USER}' to the 'docker' group..."
    run_sudo usermod -aG docker "${TARGET_USER}"
    GROUP_CHANGED=1
  fi
}

main() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --check)
        CHECK_ONLY=1
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        error "Unknown option: $1"
        usage >&2
        exit 1
        ;;
    esac
    shift
  done

  if [ "${CHECK_ONLY}" -eq 1 ]; then
    check_status
    exit $?
  fi

  if [ ! -r /etc/os-release ]; then
    error "Cannot detect OS (/etc/os-release missing). This script targets Ubuntu 26.04/24.04."
    exit 1
  fi

  # shellcheck disable=SC1091
  . /etc/os-release
  if [ "${ID:-}" != "ubuntu" ]; then
    warn "Detected OS '${ID:-unknown}' instead of Ubuntu; proceeding cautiously."
  fi

  local os_codename="${UBUNTU_CODENAME:-${VERSION_CODENAME:-noble}}"
  info "Detected Ubuntu codename: ${os_codename} (${PRETTY_NAME:-Ubuntu})"

  GROUP_CHANGED=0
  install_base_deps
  install_docker "${os_codename}"
  install_nvidia_container_toolkit
  configure_docker_group

  printf '\n'
  check_status || true

  printf '\n=== Next Steps ===\n'
  if [ "${GROUP_CHANGED}" -eq 1 ]; then
    printf '1. Refresh your docker group membership by logging out and back in\n'
    printf '   (or run `newgrp docker` in your current shell).\n'
    printf '2. Start the workspace:  ./drone up\n'
    printf '3. Verify GPU/GUI/ROS 2: ./drone doctor\n'
  else
    printf '1. Start the workspace:  ./drone up\n'
    printf '2. Verify GPU/GUI/ROS 2: ./drone doctor\n'
  fi
}

main "$@"
