#!/usr/bin/env bash
set -eo pipefail

# Source ROS 2, px4_msgs underlay, user overlay, and AI venv if present
if [[ -f /etc/drone/bashrc.drone ]]; then
    # shellcheck source=/dev/null
    source /etc/drone/bashrc.drone
fi

VEHICLE="${PX4_VEHICLE:-gz_x500_depth}"
WORLD="${PX4_WORLD:-default}"
PX4_WORKDIR="${PX4_WORKDIR:-/tmp/px4_sitl_run}"
WORLD_EXPLICIT=0
VEHICLE_EXPLICIT=0
CONFIG_OUTPUT=""
RENDER_BRIDGE_ONLY=""

usage() {
    cat <<'EOF'
Usage: start_bridge.sh [OPTIONS]

Render the Gazebo-to-ROS 2 camera/clock bridge YAML and launch ros_gz_bridge.
If an active PX4 session (session.env) is running, --world and --vehicle are
auto-detected unless explicitly passed on the command line.

Options:
  --vehicle <name>              PX4 Gazebo vehicle target (default: active session or $PX4_VEHICLE or gz_x500_depth)
  --world <name>                Gazebo world name without .sdf (default: active session or $PX4_WORLD or default)
  --config <path>               Output path for rendered bridge YAML (default: $PX4_WORKDIR/ros_gz_bridge.yaml)
  --render-bridge-only <path>   Render ros_gz_bridge YAML to <path> and exit without launching ros_gz_bridge
  -h, --help                    Show this help message
EOF
}

escape_sed_replacement() {
    printf '%s' "$1" | sed -e 's/[&|\\]/\\&/g'
}

render_bridge_config() {
    local template_path="$1"
    local output_path="$2"
    local world_name="$3"
    local model_instance="$4"
    local escaped_world escaped_model

    escaped_world="$(escape_sed_replacement "${world_name}")"
    escaped_model="$(escape_sed_replacement "${model_instance}")"

    mkdir -p "$(dirname "${output_path}")"
    sed \
        -e "s|__PX4_WORLD__|${escaped_world}|g" \
        -e "s|__PX4_MODEL__|${escaped_model}|g" \
        "${template_path}" > "${output_path}"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --vehicle)
            [[ $# -ge 2 ]] || { echo "[bridge] Error: --vehicle requires a value." >&2; exit 2; }
            VEHICLE="$2"
            VEHICLE_EXPLICIT=1
            shift 2
            ;;
        --vehicle=*)
            VEHICLE="${1#*=}"
            VEHICLE_EXPLICIT=1
            shift
            ;;
        --world)
            [[ $# -ge 2 ]] || { echo "[bridge] Error: --world requires a value." >&2; exit 2; }
            WORLD="$2"
            WORLD_EXPLICIT=1
            shift 2
            ;;
        --world=*)
            WORLD="${1#*=}"
            WORLD_EXPLICIT=1
            shift
            ;;
        --config)
            [[ $# -ge 2 ]] || { echo "[bridge] Error: --config requires a file path." >&2; exit 2; }
            CONFIG_OUTPUT="$2"
            shift 2
            ;;
        --config=*)
            CONFIG_OUTPUT="${1#*=}"
            shift
            ;;
        --render-bridge-only)
            [[ $# -ge 2 ]] || { echo "[bridge] Error: --render-bridge-only requires a file path." >&2; exit 2; }
            RENDER_BRIDGE_ONLY="$2"
            shift 2
            ;;
        --render-bridge-only=*)
            RENDER_BRIDGE_ONLY="${1#*=}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "[bridge] Error: unknown option '$1'" >&2
            usage >&2
            exit 2
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_BRIDGE_CONFIG="${DRONE_SCRIPTS_DIR:-/opt/drone_scripts}/ros_gz_bridge.yaml"
if [[ -f "${DEFAULT_BRIDGE_CONFIG}" ]]; then
    BRIDGE_CONFIG="${DEFAULT_BRIDGE_CONFIG}"
else
    BRIDGE_CONFIG="${SCRIPT_DIR}/ros_gz_bridge.yaml"
fi

if [[ ! -f "${BRIDGE_CONFIG}" ]]; then
    echo "[bridge] Error: ros_gz_bridge config template not found at ${BRIDGE_CONFIG}" >&2
    exit 1
fi

SESSION_ENV="${PX4_WORKDIR}/session.env"
if [[ -z "${RENDER_BRIDGE_ONLY}" && -f "${SESSION_ENV}" ]]; then
    PX4_SESSION_PID=""
    PX4_SESSION_WORLD=""
    PX4_SESSION_VEHICLE=""
    # shellcheck disable=SC1090
    source "${SESSION_ENV}"
    if [[ -n "${PX4_SESSION_PID}" ]] && kill -0 "${PX4_SESSION_PID}" 2>/dev/null; then
        if [[ "${WORLD_EXPLICIT}" -eq 0 && -n "${PX4_SESSION_WORLD}" ]]; then
            WORLD="${PX4_SESSION_WORLD}"
        fi
        if [[ "${VEHICLE_EXPLICIT}" -eq 0 && -n "${PX4_SESSION_VEHICLE}" ]]; then
            VEHICLE="${PX4_SESSION_VEHICLE}"
        fi
        echo "[bridge] Detected active PX4 session (PID ${PX4_SESSION_PID}): world=${WORLD}, vehicle=${VEHICLE}"
    fi
fi

MODEL_NAME="${VEHICLE#gz_}"
PX4_INSTANCE="${PX4_INSTANCE:-0}"
MODEL_INSTANCE="${PX4_GZ_MODEL_NAME:-${MODEL_NAME}_${PX4_INSTANCE}}"

if [[ -n "${RENDER_BRIDGE_ONLY}" ]]; then
    render_bridge_config "${BRIDGE_CONFIG}" "${RENDER_BRIDGE_ONLY}" "${WORLD}" "${MODEL_INSTANCE}"
    exit 0
fi

if ! command -v ros2 >/dev/null 2>&1; then
    echo "[bridge] Error: 'ros2' CLI not found in PATH." >&2
    exit 1
fi

RENDERED_BRIDGE_CONFIG="${CONFIG_OUTPUT:-${PX4_WORKDIR}/ros_gz_bridge.yaml}"
render_bridge_config "${BRIDGE_CONFIG}" "${RENDERED_BRIDGE_CONFIG}" "${WORLD}" "${MODEL_INSTANCE}"

echo "[bridge] Configuration:"
echo "         World   : ${WORLD}"
echo "         Vehicle : ${VEHICLE} (model: ${MODEL_INSTANCE})"
echo "         Config  : ${RENDERED_BRIDGE_CONFIG}"
echo "         Topics  : /drone/camera/image_raw, /drone/camera/depth, /drone/camera/points, /drone/camera/camera_info, /clock"
echo "[bridge] Starting ros_gz_bridge (Ctrl+C to stop)..."

exec ros2 run ros_gz_bridge parameter_bridge \
    --ros-args -p "config_file:=${RENDERED_BRIDGE_CONFIG}"
