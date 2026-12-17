#!/usr/bin/env bash
set -euo pipefail

# Pushes built yosh-drone-base and yosh-drone-cv images to the configured registry
# (default: ghcr.io/yosh-enki, overridable via .env or CLI flags).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
LOG_PREFIX="push-images"

# shellcheck source=scripts/lib/common.sh
. "${SCRIPT_DIR}/lib/common.sh"

PUSH_BASE=1
PUSH_CV=1
DRY_RUN=0
CLI_TAG=""
CLI_EXTRA_TAG=""
CLI_REGISTRY=""

usage() {
  cat <<'EOF'
Usage: ./scripts/push-images.sh [options]

Pushes locally built yosh-drone-base and yosh-drone-cv images to the configured
container registry (defaults to ghcr.io/yosh-enki, tag jazzy-cuda).

Options:
  --base-only             Push only yosh-drone-base
  --cv-only               Push only yosh-drone-cv
  --tag <tag>             Override IMAGE_TAG (default: jazzy-cuda)
  --extra-tag <tag>       Also push an additional tag (e.g. jazzy-cuda alongside v0.1.0)
  --registry <registry>   Override IMAGE_REGISTRY (default: ghcr.io/yosh-enki)
  --dry-run               Print resolved push commands without invoking docker push
  -h, --help              Show this help message

Examples:
  ./scripts/push-images.sh
  ./scripts/push-images.sh --tag v0.1.0 --extra-tag jazzy-cuda
  ./scripts/push-images.sh --registry docker.io/myuser --tag jazzy-cuda
EOF
}

print_auth_hint() {
  local registry="$1"
  case "${registry}" in
    ghcr.io/*|ghcr.io)
      cat >&2 <<'EOF'
[push-images] Authentication hint for GitHub Container Registry (ghcr.io):
  1. Ensure your token has the `write:packages` scope.
  2. Log in with either:
       echo "$GITHUB_TOKEN" | docker login ghcr.io -u <github-username> --password-stdin
     or (if GitHub CLI has write:packages):
       gh auth token | docker login ghcr.io -u <github-username> --password-stdin
EOF
      ;;
    *)
      cat >&2 <<'EOF'
[push-images] Authentication hint for Docker Hub / custom registry:
  Run `docker login` (or `docker login <registry-host>`) before pushing.
EOF
      ;;
  esac
}

check_registry_login_hint() {
  local registry="$1"
  local reg_host=""
  case "${registry}" in
    ghcr.io/*|ghcr.io)
      reg_host="ghcr.io"
      ;;
    docker.io/*|docker.io)
      reg_host="https://index.docker.io/v1/"
      ;;
    *.*/*)
      reg_host="${registry%%/*}"
      ;;
    *)
      reg_host="https://index.docker.io/v1/"
      ;;
  esac

  local docker_cfg="${DOCKER_CONFIG:-${HOME}/.docker}/config.json"
  if [ -r "${docker_cfg}" ] && grep -q "${reg_host}" "${docker_cfg}" 2>/dev/null; then
    log_info "Detected credentials entry for '${reg_host}' in ${docker_cfg}."
  else
    log_warn "No explicit auth entry for '${reg_host}' found in ${docker_cfg} (credential helper or login may be required)."
    print_auth_hint "${registry}"
  fi
}

push_one() {
  local image="$1"
  local docker_bin="${DRONE_DOCKER_BIN:-docker}"

  if [ "${DRY_RUN}" -eq 1 ]; then
    printf '[dry-run] %q push %q\n' "${docker_bin}" "${image}"
    return 0
  fi

  if ! "${docker_bin}" image inspect "${image}" >/dev/null 2>&1; then
    log_error "Local image '${image}' not found."
    log_error "Build it first with: ./scripts/build-images.sh"
    exit 1
  fi

  log_info "Pushing ${image} ..."
  if ! "${docker_bin}" push "${image}"; then
    log_error "Failed to push '${image}'."
    print_auth_hint "${IMAGE_REGISTRY}"
    exit 1
  fi
}

main() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --base-only)
        PUSH_BASE=1
        PUSH_CV=0
        ;;
      --cv-only)
        PUSH_BASE=0
        PUSH_CV=1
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
    check_registry_login_hint "${IMAGE_REGISTRY}"
  fi

  if [ "${PUSH_BASE}" -eq 1 ]; then
    push_one "${BASE_IMAGE}"
    if [ -n "${CLI_EXTRA_TAG}" ] && [ "${CLI_EXTRA_TAG}" != "${IMAGE_TAG}" ]; then
      push_one "${IMAGE_REGISTRY}/yosh-drone-base:${CLI_EXTRA_TAG}"
    fi
  fi
  if [ "${PUSH_CV}" -eq 1 ]; then
    push_one "${DRONE_IMAGE}"
    if [ -n "${CLI_EXTRA_TAG}" ] && [ "${CLI_EXTRA_TAG}" != "${IMAGE_TAG}" ]; then
      push_one "${IMAGE_REGISTRY}/yosh-drone-cv:${CLI_EXTRA_TAG}"
    fi
  fi

  log_info "Push complete!"
  if [ "${PUSH_BASE}" -eq 1 ]; then
    log_info "  Base image: ${BASE_IMAGE}"
    if [ -n "${CLI_EXTRA_TAG}" ] && [ "${CLI_EXTRA_TAG}" != "${IMAGE_TAG}" ]; then
      log_info "  Base extra: ${IMAGE_REGISTRY}/yosh-drone-base:${CLI_EXTRA_TAG}"
    fi
  fi
  if [ "${PUSH_CV}" -eq 1 ]; then
    log_info "  CV image:   ${DRONE_IMAGE}"
    if [ -n "${CLI_EXTRA_TAG}" ] && [ "${CLI_EXTRA_TAG}" != "${IMAGE_TAG}" ]; then
      log_info "  CV extra:   ${IMAGE_REGISTRY}/yosh-drone-cv:${CLI_EXTRA_TAG}"
    fi
  fi
}

main "$@"
