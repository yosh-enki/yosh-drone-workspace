# shellcheck shell=bash
# Shared helpers for yosh-drone-workspace maintainer scripts.

DEFAULT_IMAGE_REGISTRY="ghcr.io/yosh-enki"
DEFAULT_IMAGE_TAG="jazzy-cuda"
DEFAULT_CUDA_IMAGE="nvidia/cuda:13.0.3-cudnn-devel-ubuntu24.04"
DEFAULT_PYTORCH_INDEX_URL="https://download.pytorch.org/whl/cu130"
DEFAULT_WORKSPACE_VERSION="0.1.1"

log_info() {
  printf '[%s] %s\n' "${LOG_PREFIX:-scripts}" "$*"
}

log_warn() {
  printf '[%s] WARNING: %s\n' "${LOG_PREFIX:-scripts}" "$*" >&2
}

log_error() {
  printf '[%s] ERROR: %s\n' "${LOG_PREFIX:-scripts}" "$*" >&2
}

read_workspace_version() {
  local repo_root="$1"
  local version_file="${repo_root}/VERSION"
  local version="${DEFAULT_WORKSPACE_VERSION}"

  if [ -r "${version_file}" ]; then
    version="$(tr -d '[:space:]' < "${version_file}")"
    if [ -z "${version}" ]; then
      version="${DEFAULT_WORKSPACE_VERSION}"
    fi
  fi

  printf '%s\n' "${version}"
}

check_docker() {
  local docker_bin="${DRONE_DOCKER_BIN:-docker}"

  if ! command -v "${docker_bin}" >/dev/null 2>&1; then
    log_error "Docker CLI ('${docker_bin}') not found. Run './scripts/setup-host.sh' first."
    exit 1
  fi
  if ! "${docker_bin}" info >/dev/null 2>&1; then
    log_error "Cannot reach Docker daemon. Check Docker service and 'docker' group membership."
    exit 1
  fi
}

# Resolve IMAGE_REGISTRY, IMAGE_TAG, CUDA_IMAGE, PYTORCH_INDEX_URL, BASE_IMAGE,
# DRONE_IMAGE, and IMAGE_VERSION using precedence:
#   CLI flags (CLI_*) > caller env vars > .env > built-in defaults
resolve_image_config() {
  local repo_root="$1"
  local env_file="${repo_root}/.env"

  local env_registry="${IMAGE_REGISTRY:-}"
  local env_tag="${IMAGE_TAG:-}"
  local env_base_image="${BASE_IMAGE:-}"
  local env_drone_image="${DRONE_IMAGE:-}"
  local env_cuda_image="${CUDA_IMAGE:-}"
  local env_pytorch_index="${PYTORCH_INDEX_URL:-}"
  local env_image_version="${IMAGE_VERSION:-}"
  local env_torch_version="${TORCH_VERSION:-}"
  local env_torchvision_version="${TORCHVISION_VERSION:-}"
  local env_onnxruntime_gpu_version="${ONNXRUNTIME_GPU_VERSION:-}"

  if [ -f "${env_file}" ]; then
    log_info "Loading defaults from ${env_file}"
    set -a
    # shellcheck disable=SC1090
    . "${env_file}"
    set +a
  fi

  [ -n "${env_registry}" ]                && IMAGE_REGISTRY="${env_registry}"
  [ -n "${env_tag}" ]                     && IMAGE_TAG="${env_tag}"
  [ -n "${env_cuda_image}" ]              && CUDA_IMAGE="${env_cuda_image}"
  [ -n "${env_pytorch_index}" ]           && PYTORCH_INDEX_URL="${env_pytorch_index}"
  [ -n "${env_base_image}" ]              && BASE_IMAGE="${env_base_image}"
  [ -n "${env_drone_image}" ]             && DRONE_IMAGE="${env_drone_image}"
  [ -n "${env_image_version}" ]           && IMAGE_VERSION="${env_image_version}"
  [ -n "${env_torch_version}" ]           && TORCH_VERSION="${env_torch_version}"
  [ -n "${env_torchvision_version}" ]     && TORCHVISION_VERSION="${env_torchvision_version}"
  [ -n "${env_onnxruntime_gpu_version}" ] && ONNXRUNTIME_GPU_VERSION="${env_onnxruntime_gpu_version}"

  TORCH_VERSION="${TORCH_VERSION:-}"
  TORCHVISION_VERSION="${TORCHVISION_VERSION:-}"
  ONNXRUNTIME_GPU_VERSION="${ONNXRUNTIME_GPU_VERSION:-}"

  IMAGE_REGISTRY="${CLI_REGISTRY:-${IMAGE_REGISTRY:-${DEFAULT_IMAGE_REGISTRY}}}"
  IMAGE_TAG="${CLI_TAG:-${IMAGE_TAG:-${DEFAULT_IMAGE_TAG}}}"
  CUDA_IMAGE="${CLI_CUDA_IMAGE:-${CUDA_IMAGE:-${DEFAULT_CUDA_IMAGE}}}"
  PYTORCH_INDEX_URL="${CLI_PYTORCH_INDEX_URL:-${PYTORCH_INDEX_URL:-${DEFAULT_PYTORCH_INDEX_URL}}}"

  if [ -z "${IMAGE_VERSION:-}" ]; then
    IMAGE_VERSION="$(read_workspace_version "${repo_root}")"
  fi

  if [ -n "${CLI_REGISTRY:-}" ] || [ -n "${CLI_TAG:-}" ]; then
    BASE_IMAGE="${IMAGE_REGISTRY}/yosh-drone-base:${IMAGE_TAG}"
    DRONE_IMAGE="${IMAGE_REGISTRY}/yosh-drone-cv:${IMAGE_TAG}"
  elif [ -n "${env_registry}" ] || [ -n "${env_tag}" ]; then
    [ -z "${env_base_image}" ]  && BASE_IMAGE="${IMAGE_REGISTRY}/yosh-drone-base:${IMAGE_TAG}"
    [ -z "${env_drone_image}" ] && DRONE_IMAGE="${IMAGE_REGISTRY}/yosh-drone-cv:${IMAGE_TAG}"
  else
    BASE_IMAGE="${BASE_IMAGE:-${IMAGE_REGISTRY}/yosh-drone-base:${IMAGE_TAG}}"
    DRONE_IMAGE="${DRONE_IMAGE:-${IMAGE_REGISTRY}/yosh-drone-cv:${IMAGE_TAG}}"
  fi
}
