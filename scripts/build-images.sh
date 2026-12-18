#!/usr/bin/env bash
set -euo pipefail

# Builds yosh-drone-base (docker/Dockerfile.base) and yosh-drone-cv (docker/Dockerfile.cv)
# locally using Docker BuildKit.
#
# Configuration priority (highest to lowest):
#   1. CLI flags (--tag, --registry, --cuda-image, --pytorch-index)
#   2. Caller environment variables (e.g. CUDA_IMAGE=... ./scripts/build-images.sh)
#   3. .env file in repository root (if present)
#   4. Built-in defaults (ghcr.io/yosh-enki, jazzy-cuda, CUDA 13.0.3 / cu130)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKER_CONTEXT="${REPO_ROOT}/docker"
LOG_PREFIX="build-images"

# shellcheck source=scripts/lib/common.sh
. "${SCRIPT_DIR}/lib/common.sh"

BUILD_BASE=1
BUILD_CV=1
NO_CACHE=0
DRY_RUN=0
CLI_TAG=""
CLI_EXTRA_TAG=""
CLI_REGISTRY=""
CLI_CUDA_IMAGE=""
CLI_PYTORCH_INDEX_URL=""

usage() {
  cat <<'EOF'
Usage: ./scripts/build-images.sh [options]

Builds docker/Dockerfile.base followed by docker/Dockerfile.cv using BuildKit.

Options:
  --base-only                Build only yosh-drone-base
  --cv-only                  Build only yosh-drone-cv (uses existing BASE_IMAGE)
  --tag <tag>                Override IMAGE_TAG (default: jazzy-cuda)
  --extra-tag <tag>          Apply an additional tag to built image(s) (e.g. v0.1.0)
  --registry <registry>      Override IMAGE_REGISTRY (default: ghcr.io/yosh-enki)
  --cuda-image <image>       Override CUDA_IMAGE build arg (default: nvidia/cuda:13.0.3-cudnn-devel-ubuntu24.04)
  --pytorch-index <url>      Override PYTORCH_INDEX_URL build arg (default: https://download.pytorch.org/whl/cu130)
  --no-cache                 Pass --no-cache to docker build
  --dry-run                  Print resolved build commands without invoking docker build
  -h, --help                 Show this help message

Examples:
  ./scripts/build-images.sh
  ./scripts/build-images.sh --cv-only
  ./scripts/build-images.sh --tag v0.1.0 --extra-tag jazzy-cuda
  # Driver 570.x fallback (CUDA 12.8 + cu128):
  CUDA_IMAGE=nvidia/cuda:12.8.1-cudnn-devel-ubuntu24.04 \
    PYTORCH_INDEX_URL=https://download.pytorch.org/whl/cu128 \
    TORCH_VERSION=2.11.0 \
    TORCHVISION_VERSION=0.26.0 \
    ONNXRUNTIME_GPU_VERSION=1.26.0 \
    ./scripts/build-images.sh --tag jazzy-cu128
EOF
}

run_or_print() {
  if [ "${DRY_RUN}" -eq 1 ]; then
    printf '[dry-run]'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

main() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --base-only)
        BUILD_BASE=1
        BUILD_CV=0
        ;;
      --cv-only)
        BUILD_BASE=0
        BUILD_CV=1
        ;;
      --tag)
        shift
        [ "$#" -gt 0 ] || { log_error "--tag requires a value"; exit 1; }
        CLI_TAG="$1"
        ;;
      --extra-tag)
        shift
        [ "$#" -gt 0 ] || { log_error "--extra-tag requires a value"; exit 1; }
        CLI_EXTRA_TAG="$1"
        ;;
      --registry)
        shift
        [ "$#" -gt 0 ] || { log_error "--registry requires a value"; exit 1; }
        CLI_REGISTRY="$1"
        ;;
      --cuda-image)
        shift
        [ "$#" -gt 0 ] || { log_error "--cuda-image requires a value"; exit 1; }
        CLI_CUDA_IMAGE="$1"
        ;;
      --pytorch-index)
        shift
        [ "$#" -gt 0 ] || { log_error "--pytorch-index requires a value"; exit 1; }
        CLI_PYTORCH_INDEX_URL="$1"
        ;;
      --no-cache)
        NO_CACHE=1
        ;;
      --dry-run)
        DRY_RUN=1
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        log_error "Unknown option: $1"
        usage >&2
        exit 1
        ;;
    esac
    shift
  done

  resolve_image_config "${REPO_ROOT}"

  if [ "${DRY_RUN}" -ne 1 ]; then
    check_docker
  fi

  export DOCKER_BUILDKIT=1
  local docker_bin="${DRONE_DOCKER_BIN:-docker}"
  local common_args=()
  if [ "${NO_CACHE}" -eq 1 ]; then
    common_args+=(--no-cache)
  fi

  log_info "Build configuration:"
  log_info "  Context:           ${DOCKER_CONTEXT}"
  log_info "  IMAGE_VERSION:     ${IMAGE_VERSION}"
  log_info "  CUDA_IMAGE:        ${CUDA_IMAGE}"
  log_info "  PYTORCH_INDEX_URL: ${PYTORCH_INDEX_URL}"
  log_info "  BASE_IMAGE:        ${BASE_IMAGE}"
  log_info "  DRONE_IMAGE:       ${DRONE_IMAGE}"
  if [ -n "${CLI_EXTRA_TAG}" ]; then
    log_info "  EXTRA_TAG:         ${CLI_EXTRA_TAG}"
  fi
  if [ -n "${TORCH_VERSION:-}" ]; then
    log_info "  TORCH_VERSION:     ${TORCH_VERSION}"
  fi
  if [ -n "${TORCHVISION_VERSION:-}" ]; then
    log_info "  TORCHVISION_VERSION: ${TORCHVISION_VERSION}"
  fi
  if [ -n "${ONNXRUNTIME_GPU_VERSION:-}" ]; then
    log_info "  ONNXRUNTIME_GPU_VERSION: ${ONNXRUNTIME_GPU_VERSION}"
  fi

  if [ "${BUILD_BASE}" -eq 1 ]; then
    local base_tags=(-t "${BASE_IMAGE}")
    if [ -n "${CLI_EXTRA_TAG}" ]; then
      base_tags+=(-t "${IMAGE_REGISTRY}/yosh-drone-base:${CLI_EXTRA_TAG}")
    fi

    log_info "Building base image (${BASE_IMAGE})..."
    run_or_print "${docker_bin}" build \
      "${common_args[@]}" \
      -f "${DOCKER_CONTEXT}/Dockerfile.base" \
      --build-arg "CUDA_IMAGE=${CUDA_IMAGE}" \
      --build-arg "IMAGE_VERSION=${IMAGE_VERSION}" \
      "${base_tags[@]}" \
      "${DOCKER_CONTEXT}"
  fi

  if [ "${BUILD_CV}" -eq 1 ]; then
    local cv_tags=(-t "${DRONE_IMAGE}")
    if [ -n "${CLI_EXTRA_TAG}" ]; then
      cv_tags+=(-t "${IMAGE_REGISTRY}/yosh-drone-cv:${CLI_EXTRA_TAG}")
    fi

    local cv_build_args=(
      --build-arg "BASE_IMAGE=${BASE_IMAGE}"
      --build-arg "PYTORCH_INDEX_URL=${PYTORCH_INDEX_URL}"
      --build-arg "IMAGE_VERSION=${IMAGE_VERSION}"
    )
    if [ -n "${TORCH_VERSION:-}" ]; then
      cv_build_args+=(--build-arg "TORCH_VERSION=${TORCH_VERSION}")
    fi
    if [ -n "${TORCHVISION_VERSION:-}" ]; then
      cv_build_args+=(--build-arg "TORCHVISION_VERSION=${TORCHVISION_VERSION}")
    fi
    if [ -n "${ONNXRUNTIME_GPU_VERSION:-}" ]; then
      cv_build_args+=(--build-arg "ONNXRUNTIME_GPU_VERSION=${ONNXRUNTIME_GPU_VERSION}")
    fi

    log_info "Building CV/AI image (${DRONE_IMAGE}) from ${BASE_IMAGE}..."
    run_or_print "${docker_bin}" build \
      "${common_args[@]}" \
      -f "${DOCKER_CONTEXT}/Dockerfile.cv" \
      "${cv_build_args[@]}" \
      "${cv_tags[@]}" \
      "${DOCKER_CONTEXT}"
  fi

  log_info "Build complete!"
  if [ "${BUILD_BASE}" -eq 1 ]; then
    log_info "  Base image: ${BASE_IMAGE}"
  fi
  if [ "${BUILD_CV}" -eq 1 ]; then
    log_info "  CV image:   ${DRONE_IMAGE}"
  fi
}

main "$@"
