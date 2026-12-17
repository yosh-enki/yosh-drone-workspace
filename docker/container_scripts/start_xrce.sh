#!/usr/bin/env bash
set -eo pipefail

# Source ROS 2, px4_msgs underlay, user overlay, and AI venv if present
if [[ -f /etc/drone/bashrc.drone ]]; then
    # shellcheck source=/dev/null
    source /etc/drone/bashrc.drone
fi

XRCE_PORT="${XRCE_AGENT_PORT:-8888}"
VERBOSE_LEVEL=""
EXTRA_ARGS=()

usage() {
    cat <<'EOF'
Usage: start_xrce.sh [OPTIONS] [-- EXTRA_ARGS...]

Launch Micro-XRCE-DDS-Agent in the foreground for PX4 <-> ROS 2 DDS bridging.

Options:
  --port <port>       UDP port to listen on (default: $XRCE_AGENT_PORT or 8888)
  -v, --verbose <lvl> MicroXRCEAgent verbosity level (0-6)
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --port)
            [[ $# -ge 2 ]] || { echo "[xrce] Error: --port requires a value." >&2; exit 2; }
            XRCE_PORT="$2"
            shift 2
            ;;
        --port=*)
            XRCE_PORT="${1#*=}"
            shift
            ;;
        -v|--verbose)
            [[ $# -ge 2 ]] || { echo "[xrce] Error: $1 requires a value." >&2; exit 2; }
            VERBOSE_LEVEL="$2"
            shift 2
            ;;
        --verbose=*)
            VERBOSE_LEVEL="${1#*=}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            EXTRA_ARGS+=("$@")
            break
            ;;
        *)
            echo "[xrce] Error: unknown option '$1'" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if ! command -v MicroXRCEAgent >/dev/null 2>&1; then
    echo "[xrce] Error: MicroXRCEAgent binary not found in PATH." >&2
    exit 1
fi

CMD=(MicroXRCEAgent udp4 -p "${XRCE_PORT}")
if [[ -n "${VERBOSE_LEVEL}" ]]; then
    CMD+=(-v "${VERBOSE_LEVEL}")
fi
if [[ "${#EXTRA_ARGS[@]}" -gt 0 ]]; then
    CMD+=("${EXTRA_ARGS[@]}")
fi

echo "[xrce] Starting MicroXRCEAgent on UDP port ${XRCE_PORT}..."
echo "[xrce] Command: ${CMD[*]}"
echo "[xrce] Press Ctrl+C to stop."

exec "${CMD[@]}"
