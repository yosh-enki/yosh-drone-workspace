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
DAEMON_MODE=0

usage() {
    cat <<'EOF'
Usage: start_px4.sh [OPTIONS]

Launch PX4 SITL + Gazebo Harmonic in its own terminal (with interactive pxh> shell on a TTY).

Options:
  --vehicle <name>   PX4 Gazebo vehicle target (default: $PX4_VEHICLE or gz_x500_depth)
  --world <name>     Gazebo world name without .sdf (default: $PX4_WORLD or default)
  --headless         Run Gazebo headless (no GUI window, HEADLESS=1)
  --daemon           Run PX4 in daemon mode (-d) without interactive pxh> prompt
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --vehicle)
            [[ $# -ge 2 ]] || { echo "[px4] Error: --vehicle requires a value." >&2; exit 2; }
            VEHICLE="$2"
            shift 2
            ;;
        --vehicle=*)
            VEHICLE="${1#*=}"
            shift
            ;;
        --world)
            [[ $# -ge 2 ]] || { echo "[px4] Error: --world requires a value." >&2; exit 2; }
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
        --daemon)
            DAEMON_MODE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "[px4] Error: unknown option '$1'" >&2
            usage >&2
            exit 2
            ;;
    esac
done

PX4_DIR="${PX4_DIR:-/opt/PX4-Autopilot}"
PX4_BUILD_DIR="${PX4_DIR}/build/px4_sitl_default"
PX4_BIN="${PX4_BUILD_DIR}/bin/px4"

if [[ ! -x "${PX4_BIN}" ]]; then
    echo "[px4] Error: pre-built PX4 SITL binary not found at ${PX4_BIN}" >&2
    exit 1
fi

# Resolve PX4_GZ_WORLDS so custom worlds in /workspace/sim/worlds/<world>.sdf work seamlessly
if [[ -f "/workspace/sim/worlds/${WORLD}.sdf" ]]; then
    export PX4_GZ_WORLDS="/workspace/sim/worlds"
elif [[ -f "${PX4_DIR}/Tools/simulation/gz/worlds/${WORLD}.sdf" ]]; then
    export PX4_GZ_WORLDS="${PX4_DIR}/Tools/simulation/gz/worlds"
else
    echo "[px4] Warning: '${WORLD}.sdf' not found in /workspace/sim/worlds or ${PX4_DIR}/Tools/simulation/gz/worlds; passing PX4_GZ_WORLD=${WORLD} directly." >&2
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

MODEL_NAME="${VEHICLE#gz_}"
PX4_INSTANCE="${PX4_INSTANCE:-0}"
MODEL_INSTANCE="${PX4_GZ_MODEL_NAME:-${MODEL_NAME}_${PX4_INSTANCE}}"

PX4_WORKDIR="${PX4_WORKDIR:-/tmp/px4_sitl_run}"
mkdir -p "${PX4_WORKDIR}"

SESSION_ENV="${PX4_WORKDIR}/session.env"
{
    printf 'PX4_SESSION_PID=%q\n' "$$"
    printf 'PX4_SESSION_WORLD=%q\n' "${WORLD}"
    printf 'PX4_SESSION_VEHICLE=%q\n' "${VEHICLE}"
} > "${SESSION_ENV}"

INTERACTIVE_MODE=0
if [[ "${DAEMON_MODE}" -eq 0 && -t 0 ]]; then
    INTERACTIVE_MODE=1
fi

PX4_PID=""
CLEANED_UP=0

cleanup() {
    if [[ "${CLEANED_UP}" -eq 1 ]]; then
        return
    fi
    CLEANED_UP=1
    echo ""
    echo "[px4] Shutting down PX4 SITL and Gazebo..."

    if [[ -f "${SESSION_ENV}" ]] && grep -Fxq "PX4_SESSION_PID=$$" "${SESSION_ENV}" 2>/dev/null; then
        rm -f "${SESSION_ENV}"
    fi

    if [[ -n "${PX4_PID}" ]] && kill -0 "${PX4_PID}" 2>/dev/null; then
        kill -TERM "${PX4_PID}" 2>/dev/null || true
        sleep 1
        if kill -0 "${PX4_PID}" 2>/dev/null; then
            kill -KILL "${PX4_PID}" 2>/dev/null || true
        fi
    fi

    pkill -TERM -f "gz sim" 2>/dev/null || true
    echo "[px4] Shutdown complete."
}

MODE_LABEL="daemon (-d)"
if [[ "${INTERACTIVE_MODE}" -eq 1 ]]; then
    MODE_LABEL="interactive (pxh>)"
fi

echo "[px4] Configuration:"
echo "      Vehicle : ${VEHICLE} (model: ${MODEL_INSTANCE}, autostart: ${PX4_SYS_AUTOSTART:-auto})"
echo "      World   : ${WORLD} (${PX4_GZ_WORLDS})"
echo "      Headless: ${HEADLESS_MODE}"
echo "      Mode    : ${MODE_LABEL}"
echo ""
echo "[px4] Companion terminals (run on host):"
echo "      ./drone xrce     # Micro-XRCE-DDS-Agent (UDP 8888)"
echo "      ./drone bridge   # ros_gz_bridge (auto-detects active world/vehicle)"
echo "      ./drone qgc      # QGroundControl (UDP 14550)"
if [[ "${INTERACTIVE_MODE}" -eq 1 ]]; then
    echo ""
    echo "[px4] Useful pxh> commands: commander status | uorb top | listener vehicle_local_position | shutdown"
fi
echo ""

PX4_ARGS=("${PX4_BUILD_DIR}/etc" -s etc/init.d-posix/rcS -w "${PX4_WORKDIR}")
cd "${PX4_WORKDIR}"

if [[ "${INTERACTIVE_MODE}" -eq 1 ]]; then
    trap cleanup TERM EXIT
    "${PX4_BIN}" "${PX4_ARGS[@]}"
else
    trap cleanup INT TERM EXIT
    PX4_ARGS+=(-d)
    "${PX4_BIN}" "${PX4_ARGS[@]}" &
    PX4_PID=$!
    wait "${PX4_PID}"
fi
