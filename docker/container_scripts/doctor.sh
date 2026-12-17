#!/usr/bin/env bash
set -eo pipefail

# Source ROS 2, px4_msgs underlay, user overlay, and AI venv
if [[ -f /etc/drone/bashrc.drone ]]; then
    # shellcheck source=/dev/null
    source /etc/drone/bashrc.drone
fi

if [[ -t 1 ]]; then
    C_GREEN=$'\033[0;32m'
    C_YELLOW=$'\033[0;33m'
    C_RED=$'\033[0;31m'
    C_BOLD=$'\033[1m'
    C_RESET=$'\033[0m'
else
    C_GREEN=""
    C_YELLOW=""
    C_RED=""
    C_BOLD=""
    C_RESET=""
fi

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    printf '%s[PASS]%s %s\n' "${C_GREEN}" "${C_RESET}" "$1"
}

warn() {
    WARN_COUNT=$((WARN_COUNT + 1))
    printf '%s[WARN]%s %s\n' "${C_YELLOW}" "${C_RESET}" "$1"
}

fail() {
    FAIL_COUNT=$((FAIL_COUNT + 1))
    printf '%s[FAIL]%s %s\n' "${C_RED}" "${C_RESET}" "$1"
}

printf '%s=== yosh-drone-workspace Container Doctor ===%s\n' "${C_BOLD}" "${C_RESET}"
printf 'Stack: PX4=%s | px4_msgs=%s | XRCE=%s | QGC=%s | ROS_DOMAIN_ID=%s\n' \
    "${PX4_VERSION:-unknown}" \
    "${PX4_MSGS_BRANCH:-unknown}" \
    "${XRCE_AGENT_VERSION:-unknown}" \
    "${QGC_VERSION:-unknown}" \
    "${ROS_DOMAIN_ID:-0}"

# 1. User & Workspace
uid_gid="$(id -u):$(id -g)"
if [[ "$(id -u)" -ne 0 && -w /workspace ]]; then
    pass "User '$(whoami)' (${uid_gid}) can write to /workspace"
elif [[ "$(id -u)" -eq 0 ]]; then
    warn "Running as root (${uid_gid}); normal usage should run as non-root user 'drone'"
else
    fail "User '$(whoami)' (${uid_gid}) cannot write to /workspace"
fi

# 2. NVIDIA GPU (nvidia-smi)
if command -v nvidia-smi >/dev/null 2>&1; then
    gpu_info="$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null | head -n 1 || true)"
    if [[ -n "${gpu_info}" ]]; then
        pass "nvidia-smi detected GPU: ${gpu_info}"
    else
        fail "nvidia-smi found but failed to query GPU (check NVIDIA Container Toolkit on host)"
    fi
else
    fail "nvidia-smi not found (GPU runtime may not be enabled)"
fi

# 3. PyTorch + CUDA (/opt/ai_venv)
PYTHON_BIN="python3"
if [[ -x /opt/ai_venv/bin/python ]]; then
    PYTHON_BIN="/opt/ai_venv/bin/python"
fi

torch_cuda_ready=0
if [[ -d /opt/ai_venv ]]; then
    torch_out="$("${PYTHON_BIN}" -c '
import torch
avail = torch.cuda.is_available()
dev = torch.cuda.get_device_name(0) if avail else "none"
print(f"{torch.__version__}|{torch.version.cuda}|{avail}|{dev}")
' 2>&1 || true)"
    if [[ "${torch_out}" == *"|True|"* ]]; then
        IFS='|' read -r t_ver t_cuda _ t_dev <<< "${torch_out}"
        pass "PyTorch ${t_ver} (CUDA ${t_cuda}) sees GPU: ${t_dev}"
        torch_cuda_ready=1
    else
        fail "torch.cuda.is_available() is False or failed (${torch_out})"
    fi
else
    warn "/opt/ai_venv not present (expected in drone-cv image; optional in drone-base)"
fi

# 4. cv_bridge + numpy<2 + cv2 ABI check
cv_out="$("${PYTHON_BIN}" -c '
import numpy, cv2
from cv_bridge import CvBridge
major = int(numpy.__version__.split(".")[0])
assert major < 2, f"numpy>=2 breaks ROS 2 Jazzy cv_bridge (found {numpy.__version__})"
bridge = CvBridge()
print(f"numpy={numpy.__version__}, cv2={cv2.__version__}, cv_bridge=ok")
' 2>&1 || true)"
if [[ "${cv_out}" == *"cv_bridge=ok"* ]]; then
    pass "Python CV/ROS ABI check: ${cv_out}"
else
    fail "cv_bridge / numpy<2 / cv2 check failed: ${cv_out}"
fi

# Optional AI libraries check in drone-cv
if [[ -d /opt/ai_venv ]]; then
    ai_out="$("${PYTHON_BIN}" -c '
import ultralytics, onnxruntime
providers = onnxruntime.get_available_providers()
has_cuda = "CUDAExecutionProvider" in providers
print(f"ultralytics={ultralytics.__version__}, ort={onnxruntime.__version__}, cuda_ep={has_cuda}, providers={providers}")
' 2>&1 || true)"
    if [[ "${ai_out}" == *"cuda_ep=True"* ]]; then
        pass "AI libraries check: ${ai_out}"
    elif [[ "${ai_out}" == *"ultralytics="* ]]; then
        if [[ "${torch_cuda_ready}" -eq 1 ]]; then
            fail "AI libraries check: ONNX Runtime missing CUDAExecutionProvider (check CUDA/cuDNN alignment): ${ai_out}"
        else
            warn "AI libraries loaded without CUDAExecutionProvider: ${ai_out}"
        fi
    else
        fail "AI libraries (ultralytics / onnxruntime) check failed: ${ai_out}"
    fi
fi

# 5. Display / X11 GUI forwarding
display_reachable=0
if [[ -n "${DISPLAY:-}" ]]; then
    if [[ -d /tmp/.X11-unix ]]; then
        if command -v xdpyinfo >/dev/null 2>&1; then
            if xdpyinfo >/dev/null 2>&1; then
                pass "X11 display reachable (DISPLAY=${DISPLAY})"
                display_reachable=1
            else
                warn "DISPLAY=${DISPLAY} is set, but X11 server rejected connection (run 'xhost +local:docker' on host)"
            fi
        else
            pass "DISPLAY=${DISPLAY} and /tmp/.X11-unix present"
            display_reachable=1
        fi
    else
        warn "DISPLAY=${DISPLAY} is set, but /tmp/.X11-unix socket directory is not mounted"
    fi
else
    warn "DISPLAY is unset (GUI apps like Gazebo/RViz/QGC need DISPLAY; headless sim still works)"
fi

for dev in /dev/dri/renderD*; do
    [ -e "${dev}" ] || continue
    if [[ -r "${dev}" && -w "${dev}" ]]; then
        pass "DRI render node accessible (${dev})"
    else
        fail "DRI render node ${dev} is not accessible by '$(whoami)' (causes black OpenGL/QGC/Gazebo windows; run './drone down && ./drone up')"
    fi
done

if [[ "${display_reachable}" -eq 1 ]] && command -v glxinfo >/dev/null 2>&1; then
    glx_out="$(glxinfo -B 2>/dev/null || true)"
    if printf '%s\n' "${glx_out}" | grep -qE '^direct rendering:[[:space:]]*Yes'; then
        gl_renderer="$(printf '%s\n' "${glx_out}" | sed -n 's/^OpenGL renderer string:[[:space:]]*//p' | head -n 1)"
        pass "OpenGL direct rendering: ${gl_renderer:-enabled}"
    else
        warn "OpenGL direct rendering unavailable (glxinfo -B failed)"
    fi
fi

# 6. ROS 2 Jazzy + ROS_DOMAIN_ID + px4_msgs + ros_gz_bridge
if command -v ros2 >/dev/null 2>&1; then
    pass "ROS 2 CLI available (ROS_DISTRO=${ROS_DISTRO:-unknown})"
else
    fail "ros2 CLI not found in PATH"
fi

pass "ROS_DOMAIN_ID=${ROS_DOMAIN_ID:-0} (set a unique ID in .env on shared LANs to isolate DDS traffic)"

if ros2 pkg prefix px4_msgs >/dev/null 2>&1 && "${PYTHON_BIN}" -c "import px4_msgs.msg" >/dev/null 2>&1; then
    pass "px4_msgs package & Python messages available ($(ros2 pkg prefix px4_msgs))"
else
    fail "px4_msgs not found or not importable (check /opt/drone_ws)"
fi

if ros2 pkg prefix ros_gz_bridge >/dev/null 2>&1; then
    pass "ros_gz_bridge available ($(ros2 pkg prefix ros_gz_bridge))"
else
    fail "ros_gz_bridge package not found"
fi

# 7. MicroXRCEAgent
if command -v MicroXRCEAgent >/dev/null 2>&1; then
    pass "MicroXRCEAgent found at $(command -v MicroXRCEAgent)"
else
    fail "MicroXRCEAgent not found in PATH"
fi

# 8. Pre-built PX4 Autopilot SITL
PX4_BIN="${PX4_DIR:-/opt/PX4-Autopilot}/build/px4_sitl_default/bin/px4"
if [[ -x "${PX4_BIN}" ]]; then
    pass "PX4 SITL pre-built binary ready (${PX4_BIN})"
else
    fail "PX4 SITL binary missing at ${PX4_BIN}"
fi

# 9. QGroundControl extracted AppImage
QGC_BIN="${QGC_DIR:-/opt/qgc}/AppRun"
if [[ -x "${QGC_BIN}" ]]; then
    pass "QGroundControl extracted AppImage ready (${QGC_BIN})"
else
    fail "QGroundControl binary missing at ${QGC_BIN}"
fi

printf '%s--------------------------------------------%s\n' "${C_BOLD}" "${C_RESET}"
printf 'Summary: %s%d passed%s, %s%d warnings%s, %s%d failed%s\n' \
    "${C_GREEN}" "${PASS_COUNT}" "${C_RESET}" \
    "${C_YELLOW}" "${WARN_COUNT}" "${C_RESET}" \
    "${C_RED}" "${FAIL_COUNT}" "${C_RESET}"

if [[ "${FAIL_COUNT}" -gt 0 ]]; then
    exit 1
fi
