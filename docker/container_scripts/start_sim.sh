#!/usr/bin/env bash
set -eo pipefail

# Source ROS 2, px4_msgs underlay, user overlay, and AI venv if present
if [[ -f /etc/drone/bashrc.drone ]]; then
    # shellcheck source=/dev/null
    source /etc/drone/bashrc.drone
fi

VEHICLE="${PX4_VEHICLE:-gz_x500_depth}"
WORLD="${PX4_WORLD:-default}"
HEADLESS_MODE=0
LAUNCH_QGC=0
RENDER_BRIDGE_ONLY=""

usage() {
    cat <<'EOF'
Usage: start_sim.sh [OPTIONS]

Launch coordinated PX4 SITL (Gazebo Harmonic) + MicroXRCEAgent + ros_gz_bridge (+ optional QGC).
For per-terminal interactive debugging (including the pxh> shell), run start_px4.sh,
start_xrce.sh, start_bridge.sh, and start_qgc.sh separately (or ./drone px4|xrce|bridge|qgc).

Options:
  --vehicle <name>              PX4 Gazebo vehicle target (default: $PX4_VEHICLE or gz_x500_depth)
  --world <name>                Gazebo world name without .sdf (default: $PX4_WORLD or default)
  --headless                    Run Gazebo headless (no GUI window, HEADLESS=1)
  --qgc                         Also launch QGroundControl alongside the simulation
  --render-bridge-only <path>   Render ros_gz_bridge YAML to <path> and exit without launching sim
  -h, --help                    Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --vehicle)
            [[ $# -ge 2 ]] || { echo "[sim] Error: --vehicle requires a value." >&2; exit 2; }
            VEHICLE="$2"
            shift 2
            ;;
        --vehicle=*)
            VEHICLE="${1#*=}"
            shift
            ;;
        --world)
            [[ $# -ge 2 ]] || { echo "[sim] Error: --world requires a value." >&2; exit 2; }
            WORLD="$2"
            shift 2
            ;;
        --world=*)
            WORLD="${1#*=}"
            shift
            ;;
        --headless)
            HEADLESS_MODE=1
            shift
            ;;
        --qgc)
            LAUNCH_QGC=1
            shift
            ;;
        --render-bridge-only)
            [[ $# -ge 2 ]] || { echo "[sim] Error: --render-bridge-only requires a file path." >&2; exit 2; }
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
            echo "[sim] Error: unknown option '$1'" >&2
            usage >&2
            exit 2
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BRIDGE_SCRIPT="${SCRIPT_DIR}/start_bridge.sh"
QGC_SCRIPT="${SCRIPT_DIR}/start_qgc.sh"

MODEL_NAME="${VEHICLE#gz_}"
PX4_INSTANCE="${PX4_INSTANCE:-0}"
MODEL_INSTANCE="${PX4_GZ_MODEL_NAME:-${MODEL_NAME}_${PX4_INSTANCE}}"

if [[ -n "${RENDER_BRIDGE_ONLY}" ]]; then
    "${BRIDGE_SCRIPT}" --world "${WORLD}" --vehicle "${VEHICLE}" --render-bridge-only "${RENDER_BRIDGE_ONLY}"
    exit 0
fi

PX4_DIR="${PX4_DIR:-/opt/PX4-Autopilot}"
PX4_BUILD_DIR="${PX4_DIR}/build/px4_sitl_default"
PX4_BIN="${PX4_BUILD_DIR}/bin/px4"
XRCE_PORT="${XRCE_AGENT_PORT:-8888}"

if [[ ! -x "${PX4_BIN}" ]]; then
    echo "[sim] Error: pre-built PX4 SITL binary not found at ${PX4_BIN}" >&2
    exit 1
fi

# Resolve PX4_GZ_WORLDS so custom worlds in /workspace/sim/worlds/<world>.sdf work seamlessly
if [[ -f "/workspace/sim/worlds/${WORLD}.sdf" ]]; then
    export PX4_GZ_WORLDS="/workspace/sim/worlds"
elif [[ -f "${PX4_DIR}/Tools/simulation/gz/worlds/${WORLD}.sdf" ]]; then
    export PX4_GZ_WORLDS="${PX4_DIR}/Tools/simulation/gz/worlds"
else
    echo "[sim] Warning: '${WORLD}.sdf' not found in /workspace/sim/worlds or ${PX4_DIR}/Tools/simulation/gz/worlds; passing PX4_GZ_WORLD=${WORLD} directly." >&2
    export PX4_GZ_WORLDS="${PX4_DIR}/Tools/simulation/gz/worlds"
fi

export PX4_GZ_MODELS="${PX4_GZ_MODELS:-${PX4_DIR}/Tools/simulation/gz/models}"
export PX4_GZ_WORLD="${WORLD}"
export PX4_SIM_MODEL="${VEHICLE}"

# Ensure Gazebo loads PX4 sensor & custom system plugins even when running PX4
# outside build/px4_sitl_default/rootfs (where px4-rc.gzsim looks for gz_env.sh).
PX4_GZ_PLUGINS="${PX4_GZ_PLUGINS:-${PX4_BUILD_DIR}/src/modules/simulation/gz_plugins}"
if [[ -d "${PX4_GZ_PLUGINS}" && ":${GZ_SIM_SYSTEM_PLUGIN_PATH:-}:" != *":${PX4_GZ_PLUGINS}:"* ]]; then
    export GZ_SIM_SYSTEM_PLUGIN_PATH="${GZ_SIM_SYSTEM_PLUGIN_PATH:+${GZ_SIM_SYSTEM_PLUGIN_PATH}:}${PX4_GZ_PLUGINS}"
fi

PX4_GZ_SERVER_CONFIG="${PX4_GZ_SERVER_CONFIG:-${PX4_DIR}/src/modules/simulation/gz_bridge/server.config}"
if [[ -z "${GZ_SIM_SERVER_CONFIG_PATH:-}" && -f "${PX4_GZ_SERVER_CONFIG}" ]]; then
    export GZ_SIM_SERVER_CONFIG_PATH="${PX4_GZ_SERVER_CONFIG}"
fi

# Resolve PX4_SYS_AUTOSTART from airframes if not explicitly provided
if [[ -z "${PX4_SYS_AUTOSTART:-}" ]]; then
    airframe_match=""
    for candidate in "${PX4_BUILD_DIR}/etc/init.d-posix/airframes/"*"_${VEHICLE}"; do
        if [[ -f "${candidate}" ]]; then
            airframe_match="$(basename "${candidate}")"
            break
        fi
    done
    if [[ -n "${airframe_match}" ]]; then
        export PX4_SYS_AUTOSTART="${airframe_match%%_*}"
    elif [[ "${VEHICLE}" == "gz_x500_depth" ]]; then
        export PX4_SYS_AUTOSTART="4002"
    fi
fi

if [[ "${HEADLESS_MODE}" -eq 1 ]]; then
    export HEADLESS=1
else
    # Force XCB/XWayland Qt backend so Gazebo Ogre rendering stays reliable on Wayland hosts
    export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-xcb}"
fi

# Writable per-run working directory for PX4 parameters/logs/eeprom and rendered bridge config
PX4_WORKDIR="${PX4_WORKDIR:-/tmp/px4_sitl_run}"
mkdir -p "${PX4_WORKDIR}"

RENDERED_BRIDGE_CONFIG="${PX4_WORKDIR}/ros_gz_bridge.yaml"
"${BRIDGE_SCRIPT}" --world "${WORLD}" --vehicle "${VEHICLE}" --render-bridge-only "${RENDERED_BRIDGE_CONFIG}"

CHILD_PIDS=()
CLEANED_UP=0

cleanup() {
    if [[ "${CLEANED_UP}" -eq 1 ]]; then
        return
    fi
    CLEANED_UP=1
    echo ""
    echo "[sim] Shutting down simulation stack..."

    for pid in "${CHILD_PIDS[@]}"; do
        if kill -0 "${pid}" 2>/dev/null; then
            kill -TERM "${pid}" 2>/dev/null || true
        fi
    done

    # Allow graceful termination before escalating
    sleep 1
    for pid in "${CHILD_PIDS[@]}"; do
        if kill -0 "${pid}" 2>/dev/null; then
            kill -KILL "${pid}" 2>/dev/null || true
        fi
    done

    # Clean up any Gazebo server/gui child processes spawned by PX4 SITL
    pkill -TERM -f "gz sim" 2>/dev/null || true
    echo "[sim] Shutdown complete."
}

trap cleanup INT TERM EXIT

echo "[sim] Configuration:"
echo "      Vehicle : ${VEHICLE} (model: ${MODEL_INSTANCE}, autostart: ${PX4_SYS_AUTOSTART:-auto})"
echo "      World   : ${WORLD} (${PX4_GZ_WORLDS})"
echo "      Headless: ${HEADLESS_MODE}"
echo "      QGC     : ${LAUNCH_QGC}"
echo "      Bridge  : ${RENDERED_BRIDGE_CONFIG}"
echo "      Topics  : /drone/camera/image_raw, /drone/camera/depth, /drone/camera/points, /drone/camera/camera_info, /clock"

# 1. Start Micro-XRCE-DDS-Agent
echo "[sim] Starting MicroXRCEAgent on UDP port ${XRCE_PORT}..."
MicroXRCEAgent udp4 -p "${XRCE_PORT}" &
CHILD_PIDS+=($!)

# 2. Start ros_gz_bridge
echo "[sim] Starting ros_gz_bridge with ${RENDERED_BRIDGE_CONFIG}..."
ros2 run ros_gz_bridge parameter_bridge \
    --ros-args -p "config_file:=${RENDERED_BRIDGE_CONFIG}" &
CHILD_PIDS+=($!)

# 3. Optional QGroundControl
if [[ "${LAUNCH_QGC}" -eq 1 ]]; then
    echo "[sim] Launching QGroundControl..."
    "${QGC_SCRIPT}" &
    CHILD_PIDS+=($!)
fi

# 4. Launch PX4 SITL in daemon mode (-d) and wait on its PID so Ctrl+C cleanly triggers trap teardown
echo "[sim] Starting PX4 SITL..."
PX4_ARGS=("${PX4_BUILD_DIR}/etc" -s etc/init.d-posix/rcS -w "${PX4_WORKDIR}" -d)

cd "${PX4_WORKDIR}"
"${PX4_BIN}" "${PX4_ARGS[@]}" &
PX4_PID=$!
CHILD_PIDS+=("${PX4_PID}")

wait "${PX4_PID}"
