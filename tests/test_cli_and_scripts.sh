#!/usr/bin/env bash
set -euo pipefail

# Host-side test suite for ./drone CLI, maintainer scripts, and bridge rendering.
# Uses only bash and python3 stdlib (no Docker daemon or bats required).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

PASS_COUNT=0
FAIL_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '[FAIL] %s\n' "$1" >&2
}

MOCK_DOCKER="${TMP_DIR}/mock-docker"
DOCKER_LOG="${TMP_DIR}/docker.log"

cat > "${MOCK_DOCKER}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

log_file="${MOCK_DOCKER_LOG:?}"
{
  printf '%s\n' '---CALL---'
  for arg in "$@"; do
    printf 'ARG:%s\n' "${arg}"
  done
} >> "${log_file}"

cmd="${1:-}"
shift || true

case "${cmd}" in
  --version)
    echo "Docker version 27.0.0-mock"
    exit 0
    ;;
  info)
    if [[ " $* " == *" --format "* ]]; then
      echo '{"nvidia":{"path":"nvidia-container-runtime"}}'
    fi
    exit 0
    ;;
  compose)
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --project-directory|-f)
          shift 2
          ;;
        *)
          break
          ;;
      esac
    done
    sub="${1:-}"
    shift || true
    case "${sub}" in
      version)
        echo "v2.32.0-mock"
        exit 0
        ;;
      ps)
        if [[ " $* " == *" --status running "* ]]; then
          if [ "${MOCK_RUNNING:-0}" = "1" ]; then
            echo "drone"
          fi
        fi
        exit 0
        ;;
      exec)
        if [[ " $* " == *" pgrep -x sleep "* ]] && [ "${MOCK_RUNNING:-0}" != "1" ]; then
          exit 1
        fi
        exit 0
        ;;
      *)
        exit 0
        ;;
    esac
    ;;
  *)
    exit 0
    ;;
esac
EOF
chmod +x "${MOCK_DOCKER}"

reset_log() {
  : > "${DOCKER_LOG}"
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  if printf '%s' "${haystack}" | grep -Fq -- "${needle}"; then
    return 0
  fi
  fail "${label} (expected substring: ${needle})"
  return 1
}

# -----------------------------------------------------------------------------
# 1. ./drone help & ./drone version
# -----------------------------------------------------------------------------
help_out="$("${REPO_ROOT}/drone" help)"
ver_out="$("${REPO_ROOT}/drone" version)"
expected_ver="$(tr -d '[:space:]' < "${REPO_ROOT}/VERSION")"

if assert_contains "${help_out}" "pull [args...]" "help lists pull" \
  && assert_contains "${help_out}" "px4 [args...]" "help lists px4" \
  && assert_contains "${help_out}" "xrce [args...]" "help lists xrce" \
  && assert_contains "${help_out}" "bridge [args...]" "help lists bridge" \
  && assert_contains "${help_out}" "qgc [args...]" "help lists qgc" \
  && assert_contains "${help_out}" "sim [args...]" "help lists sim" \
  && assert_contains "${help_out}" "reset [flags]" "help lists reset" \
  && assert_contains "${ver_out}" "v${expected_ver}" "version prints VERSION" \
  && assert_contains "${ver_out}" "PX4 v1.18.0" "version prints PX4 v1.18.0"; then
  pass "drone help and version output expected metadata"
fi

# -----------------------------------------------------------------------------
# 2. ./drone unknown command exits non-zero
# -----------------------------------------------------------------------------
if "${REPO_ROOT}/drone" unknown_subcommand >/dev/null 2>&1; then
  fail "unknown subcommand should exit non-zero"
else
  pass "drone unknown subcommand exits non-zero"
fi

# -----------------------------------------------------------------------------
# 3. ./drone shell single-string command preserves bash -lc argument
# -----------------------------------------------------------------------------
reset_log
MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" shell "echo a && echo b" >/dev/null

if python3 - "${DOCKER_LOG}" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
calls = []
cur = None
for line in lines:
    if line == "---CALL---":
        if cur is not None:
            calls.append(cur)
        cur = []
    elif line.startswith("ARG:") and cur is not None:
        cur.append(line[4:])
if cur is not None:
    calls.append(cur)
exec_calls = [c for c in calls if "exec" in c]
assert len(exec_calls) == 1, exec_calls
c = exec_calls[0]
idx = c.index("bash")
assert c[idx:] == ["bash", "-lc", "echo a && echo b"], c[idx:]
PY
then
  pass "drone shell passes single string command cleanly to bash -lc"
else
  fail "drone shell single-string invocation mismatch"
fi

# -----------------------------------------------------------------------------
# 4. ./drone shell multi-arg command preserves exact quoting & spaces
# -----------------------------------------------------------------------------
reset_log
MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" shell python3 -c "print('hello world')" >/dev/null

if python3 - "${DOCKER_LOG}" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
calls = []
cur = None
for line in lines:
    if line == "---CALL---":
        if cur is not None:
            calls.append(cur)
        cur = []
    elif line.startswith("ARG:") and cur is not None:
        cur.append(line[4:])
if cur is not None:
    calls.append(cur)
exec_calls = [c for c in calls if "exec" in c]
assert len(exec_calls) == 1, exec_calls
c = exec_calls[0]
idx = c.index("bash")
assert c[idx:] == ["bash", "-lc", 'exec "$@"', "--", "python3", "-c", "print('hello world')"], c[idx:]
PY
then
  pass "drone shell preserves multi-arg quoting and spaces"
else
  fail "drone shell multi-arg quoting mismatch"
fi

# -----------------------------------------------------------------------------
# 5. ./drone pull, status, logs delegate to docker compose
# -----------------------------------------------------------------------------
reset_log
MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" pull >/dev/null
status_out="$(MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" status)"
MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" logs --tail=25 >/dev/null

if assert_contains "${status_out}" "ROS_DOMAIN_ID" "status prints ROS_DOMAIN_ID" \
  && grep -Fxq "ARG:pull" "${DOCKER_LOG}" \
  && grep -Fxq "ARG:ps" "${DOCKER_LOG}" \
  && grep -Fxq "ARG:logs" "${DOCKER_LOG}" \
  && grep -Fxq "ARG:--tail=25" "${DOCKER_LOG}"; then
  pass "drone pull, status, and logs delegate cleanly to docker compose"
else
  fail "drone pull/status/logs delegation mismatch"
fi

# -----------------------------------------------------------------------------
# 6. ./drone reset --build in isolated fake workspace & invalid flag rejection
# -----------------------------------------------------------------------------
FAKE_REPO="${TMP_DIR}/fake-repo"
mkdir -p "${FAKE_REPO}/ros2_ws/build/pkg" "${FAKE_REPO}/ros2_ws/install/pkg" "${FAKE_REPO}/ros2_ws/log/run" "${FAKE_REPO}/ros2_ws/src/keep_me"
cp "${REPO_ROOT}/drone" "${FAKE_REPO}/drone"
cp "${REPO_ROOT}/VERSION" "${FAKE_REPO}/VERSION"
cp "${REPO_ROOT}/compose.yaml" "${FAKE_REPO}/compose.yaml"
chmod +x "${FAKE_REPO}/drone"

"${FAKE_REPO}/drone" reset --build >/dev/null
if [ ! -d "${FAKE_REPO}/ros2_ws/build" ] \
  && [ ! -d "${FAKE_REPO}/ros2_ws/install" ] \
  && [ ! -d "${FAKE_REPO}/ros2_ws/log" ] \
  && [ -d "${FAKE_REPO}/ros2_ws/src/keep_me" ]; then
  if "${FAKE_REPO}/drone" reset --bogus >/dev/null 2>&1; then
    fail "drone reset --bogus should exit non-zero"
  else
    pass "drone reset --build clears build/install/log safely and rejects invalid flags"
  fi
else
  fail "drone reset --build did not clean expected directories"
fi

# -----------------------------------------------------------------------------
# 7. scripts/build-images.sh --dry-run precedence & CUDA 13.0.3 / cu130 defaults
# -----------------------------------------------------------------------------
build_default="$("${REPO_ROOT}/scripts/build-images.sh" --dry-run)"
build_override="$(IMAGE_TAG=env-tag CUDA_IMAGE=nvidia/cuda:12.8.1-cudnn-devel-ubuntu24.04 \
  "${REPO_ROOT}/scripts/build-images.sh" --dry-run --tag cli-tag --extra-tag latest-test)"

if assert_contains "${build_default}" "CUDA_IMAGE=nvidia/cuda:13.0.3-cudnn-devel-ubuntu24.04" "default CUDA image" \
  && assert_contains "${build_default}" "PYTORCH_INDEX_URL=https://download.pytorch.org/whl/cu130" "default PyTorch index" \
  && assert_contains "${build_default}" "IMAGE_VERSION=${expected_ver}" "build passes IMAGE_VERSION" \
  && assert_contains "${build_override}" "yosh-drone-cv:cli-tag" "CLI --tag overrides env IMAGE_TAG" \
  && assert_contains "${build_override}" "yosh-drone-cv:latest-test" "build applies --extra-tag" \
  && assert_contains "${build_override}" "CUDA_IMAGE=nvidia/cuda:12.8.1-cudnn-devel-ubuntu24.04" "caller env CUDA_IMAGE respected"; then
  pass "build-images.sh --dry-run resolves defaults and flag/env precedence"
fi

# -----------------------------------------------------------------------------
# 8. scripts/push-images.sh --dry-run supports --tag and --extra-tag
# -----------------------------------------------------------------------------
push_out="$("${REPO_ROOT}/scripts/push-images.sh" --dry-run --tag "v${expected_ver}" --extra-tag jazzy-cuda)"

if assert_contains "${push_out}" "ghcr.io/yosh-enki/yosh-drone-base:v${expected_ver}" "push base primary tag" \
  && assert_contains "${push_out}" "ghcr.io/yosh-enki/yosh-drone-base:jazzy-cuda" "push base extra tag" \
  && assert_contains "${push_out}" "ghcr.io/yosh-enki/yosh-drone-cv:v${expected_ver}" "push cv primary tag" \
  && assert_contains "${push_out}" "ghcr.io/yosh-enki/yosh-drone-cv:jazzy-cuda" "push cv extra tag"; then
  pass "push-images.sh --dry-run pushes primary and --extra-tag targets"
fi

# -----------------------------------------------------------------------------
# 9. start_sim.sh --render-bridge-only for cv_arena + gz_x500_depth
# -----------------------------------------------------------------------------
BRIDGE_CV_ARENA="${TMP_DIR}/bridge_cv_arena.yaml"
"${REPO_ROOT}/docker/container_scripts/start_sim.sh" \
  --world cv_arena \
  --vehicle gz_x500_depth \
  --render-bridge-only "${BRIDGE_CV_ARENA}"

if python3 - "${BRIDGE_CV_ARENA}" <<'PY'
import sys, yaml
data = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
by_ros = {entry["ros_topic_name"]: entry["gz_topic_name"] for entry in data}
assert by_ros["/clock"] == "/clock", by_ros
assert by_ros["/drone/camera/image_raw"] == "/world/cv_arena/model/x500_depth_0/link/camera_link/sensor/IMX214/image", by_ros
assert by_ros["/drone/camera/camera_info"] == "/world/cv_arena/model/x500_depth_0/link/camera_link/sensor/IMX214/camera_info", by_ros
assert by_ros["/drone/camera/depth"] == "/depth_camera", by_ros
assert by_ros["/drone/camera/points"] == "/depth_camera/points", by_ros
PY
then
  pass "start_sim.sh renders PX4 v1.18 bridge YAML for cv_arena + gz_x500_depth"
else
  fail "start_sim.sh bridge YAML mismatch for cv_arena"
fi

# -----------------------------------------------------------------------------
# 10. start_sim.sh --render-bridge-only for default + gz_x500_mono_cam
# -----------------------------------------------------------------------------
BRIDGE_MONO="${TMP_DIR}/bridge_mono.yaml"
"${REPO_ROOT}/docker/container_scripts/start_sim.sh" \
  --world default \
  --vehicle gz_x500_mono_cam \
  --render-bridge-only "${BRIDGE_MONO}"

if python3 - "${BRIDGE_MONO}" <<'PY'
import sys, yaml
data = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
by_ros = {entry["ros_topic_name"]: entry["gz_topic_name"] for entry in data}
assert by_ros["/drone/camera/image_raw"] == "/world/default/model/x500_mono_cam_0/link/camera_link/sensor/IMX214/image", by_ros
PY
then
  pass "start_sim.sh renders bridge YAML for custom vehicle gz_x500_mono_cam"
else
  fail "start_sim.sh bridge YAML mismatch for gz_x500_mono_cam"
fi

# -----------------------------------------------------------------------------
# 11. Static validation of SDF, devcontainer JSON, and bridge YAML template
# -----------------------------------------------------------------------------
if python3 - "${REPO_ROOT}" <<'PY'
import json
import pathlib
import sys
import xml.etree.ElementTree as ET
import yaml

root = pathlib.Path(sys.argv[1])
json.loads((root / ".devcontainer" / "devcontainer.json").read_text(encoding="utf-8"))
bridge = yaml.safe_load((root / "docker" / "container_scripts" / "ros_gz_bridge.yaml").read_text(encoding="utf-8"))
assert isinstance(bridge, list) and len(bridge) == 5, bridge
sdf_root = ET.parse(root / "sim" / "worlds" / "cv_arena.sdf").getroot()
world = sdf_root.find("world")
assert world is not None and world.attrib.get("name") == "cv_arena"
PY
then
  pass "Static validation passed for devcontainer.json, ros_gz_bridge.yaml, and cv_arena.sdf"
else
  fail "Static validation failed for repo config/world files"
fi

# -----------------------------------------------------------------------------
# 12. start_sim.sh and bashrc.drone export Gazebo server.config & gz_plugins
# -----------------------------------------------------------------------------
FAKE_PX4="${TMP_DIR}/fake-px4"
FAKE_BIN="${TMP_DIR}/fake-bin"
FAKE_WORKDIR="${TMP_DIR}/px4-run"
ENV_CAPTURE="${TMP_DIR}/px4-env.txt"
mkdir -p \
  "${FAKE_PX4}/build/px4_sitl_default/bin" \
  "${FAKE_PX4}/build/px4_sitl_default/etc/init.d-posix/airframes" \
  "${FAKE_PX4}/build/px4_sitl_default/src/modules/simulation/gz_plugins" \
  "${FAKE_PX4}/src/modules/simulation/gz_bridge" \
  "${FAKE_PX4}/Tools/simulation/gz/worlds" \
  "${FAKE_BIN}" \
  "${FAKE_WORKDIR}"

touch "${FAKE_PX4}/src/modules/simulation/gz_bridge/server.config"
touch "${FAKE_PX4}/Tools/simulation/gz/worlds/default.sdf"
touch "${FAKE_PX4}/build/px4_sitl_default/etc/init.d-posix/airframes/4002_gz_x500_depth"

cat > "${FAKE_PX4}/build/px4_sitl_default/bin/px4" <<'EOF'
#!/usr/bin/env bash
printf 'GZ_SIM_SERVER_CONFIG_PATH=%s\n' "${GZ_SIM_SERVER_CONFIG_PATH:-}" > "${PX4_TEST_ENV_CAPTURE:?}"
printf 'GZ_SIM_SYSTEM_PLUGIN_PATH=%s\n' "${GZ_SIM_SYSTEM_PLUGIN_PATH:-}" >> "${PX4_TEST_ENV_CAPTURE:?}"
printf 'PX4_GZ_WORLDS=%s\n' "${PX4_GZ_WORLDS:-}" >> "${PX4_TEST_ENV_CAPTURE:?}"
EOF
chmod +x "${FAKE_PX4}/build/px4_sitl_default/bin/px4"

for stub in MicroXRCEAgent ros2 pkill; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "${FAKE_BIN}/${stub}"
  chmod +x "${FAKE_BIN}/${stub}"
done

env \
  PATH="${FAKE_BIN}:${PATH}" \
  PX4_DIR="${FAKE_PX4}" \
  PX4_WORKDIR="${FAKE_WORKDIR}" \
  DRONE_SCRIPTS_DIR="${REPO_ROOT}/docker/container_scripts" \
  PX4_TEST_ENV_CAPTURE="${ENV_CAPTURE}" \
  GZ_SIM_SERVER_CONFIG_PATH="" \
  GZ_SIM_SYSTEM_PLUGIN_PATH="" \
  "${REPO_ROOT}/docker/container_scripts/start_sim.sh" \
  --headless --world default >/dev/null

captured_env="$(cat "${ENV_CAPTURE}")"
bashrc_env="$(
  env -i PATH="${PATH}" HOME="${TMP_DIR}" USER="test" XDG_RUNTIME_DIR="${TMP_DIR}/xdg" \
    PX4_DIR="${FAKE_PX4}" \
    bash -s "${REPO_ROOT}/docker/bashrc.drone" <<'EOF'
source "$1"
printf 'GZ_SIM_SERVER_CONFIG_PATH=%s\n' "${GZ_SIM_SERVER_CONFIG_PATH:-}"
printf 'GZ_SIM_SYSTEM_PLUGIN_PATH=%s\n' "${GZ_SIM_SYSTEM_PLUGIN_PATH:-}"
EOF
)"

if assert_contains "${captured_env}" "GZ_SIM_SERVER_CONFIG_PATH=${FAKE_PX4}/src/modules/simulation/gz_bridge/server.config" "start_sim exports GZ_SIM_SERVER_CONFIG_PATH" \
  && assert_contains "${captured_env}" "GZ_SIM_SYSTEM_PLUGIN_PATH=${FAKE_PX4}/build/px4_sitl_default/src/modules/simulation/gz_plugins" "start_sim exports GZ_SIM_SYSTEM_PLUGIN_PATH" \
  && assert_contains "${captured_env}" "PX4_GZ_WORLDS=${FAKE_PX4}/Tools/simulation/gz/worlds" "start_sim resolves PX4_GZ_WORLDS" \
  && assert_contains "${bashrc_env}" "GZ_SIM_SERVER_CONFIG_PATH=${FAKE_PX4}/src/modules/simulation/gz_bridge/server.config" "bashrc.drone exports GZ_SIM_SERVER_CONFIG_PATH" \
  && assert_contains "${bashrc_env}" "GZ_SIM_SYSTEM_PLUGIN_PATH=${FAKE_PX4}/build/px4_sitl_default/src/modules/simulation/gz_plugins" "bashrc.drone exports GZ_SIM_SYSTEM_PLUGIN_PATH"; then
  pass "start_sim.sh and bashrc.drone export Gazebo server.config and gz_plugins"
else
  fail "start_sim.sh or bashrc.drone failed to export Gazebo plugin environment variables"
fi

# -----------------------------------------------------------------------------
# 13. ./drone px4, xrce, bridge delegate to split container scripts
# -----------------------------------------------------------------------------
reset_log
MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" px4 --world cv_arena >/dev/null
MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" xrce --port 8888 >/dev/null
MOCK_DOCKER_LOG="${DOCKER_LOG}" MOCK_RUNNING=1 DRONE_DOCKER_BIN="${MOCK_DOCKER}" \
  "${REPO_ROOT}/drone" bridge --world cv_arena >/dev/null

if python3 - "${DOCKER_LOG}" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
calls = []
cur = None
for line in lines:
    if line == "---CALL---":
        if cur is not None:
            calls.append(cur)
        cur = []
    elif line.startswith("ARG:") and cur is not None:
        cur.append(line[4:])
if cur is not None:
    calls.append(cur)
exec_calls = [c for c in calls if "exec" in c]
assert len(exec_calls) == 3, exec_calls
assert exec_calls[0][-3:] == ["/opt/drone_scripts/start_px4.sh", "--world", "cv_arena"], exec_calls[0]
assert exec_calls[1][-3:] == ["/opt/drone_scripts/start_xrce.sh", "--port", "8888"], exec_calls[1]
assert exec_calls[2][-3:] == ["/opt/drone_scripts/start_bridge.sh", "--world", "cv_arena"], exec_calls[2]
PY
then
  pass "drone px4, xrce, and bridge delegate to split container scripts"
else
  fail "drone px4/xrce/bridge delegation mismatch"
fi

# -----------------------------------------------------------------------------
# 14. start_bridge.sh rendering, active session.env auto-detect, and stale PID guard
# -----------------------------------------------------------------------------
BRIDGE_DIRECT="${TMP_DIR}/bridge_direct.yaml"
"${REPO_ROOT}/docker/container_scripts/start_bridge.sh" \
  --world cv_arena \
  --vehicle gz_x500_depth \
  --render-bridge-only "${BRIDGE_DIRECT}"

BRIDGE_RUN_DIR="${TMP_DIR}/bridge-run"
BRIDGE_BIN="${TMP_DIR}/bridge-bin"
BRIDGE_CFG_CAPTURE="${TMP_DIR}/bridge-cfg.txt"
mkdir -p "${BRIDGE_RUN_DIR}" "${BRIDGE_BIN}"

cat > "${BRIDGE_BIN}/ros2" <<'EOF'
#!/usr/bin/env bash
for arg in "$@"; do
  if [[ "${arg}" == config_file:=* ]]; then
    cp "${arg#config_file:=}" "${BRIDGE_TEST_CFG_CAPTURE:?}"
  fi
done
EOF
chmod +x "${BRIDGE_BIN}/ros2"

# Live PID in session.env -> start_bridge.sh auto-detects world=cv_arena, vehicle=gz_x500_mono_cam
sleep 30 &
LIVE_PID=$!
cat > "${BRIDGE_RUN_DIR}/session.env" <<EOF
PX4_SESSION_PID=${LIVE_PID}
PX4_SESSION_WORLD=cv_arena
PX4_SESSION_VEHICLE=gz_x500_mono_cam
EOF

env \
  PATH="${BRIDGE_BIN}:${PATH}" \
  PX4_WORKDIR="${BRIDGE_RUN_DIR}" \
  DRONE_SCRIPTS_DIR="${REPO_ROOT}/docker/container_scripts" \
  BRIDGE_TEST_CFG_CAPTURE="${BRIDGE_CFG_CAPTURE}" \
  "${REPO_ROOT}/docker/container_scripts/start_bridge.sh" >/dev/null

live_detected="$(cat "${BRIDGE_CFG_CAPTURE}")"

# Explicit --world overrides live session.env
env \
  PATH="${BRIDGE_BIN}:${PATH}" \
  PX4_WORKDIR="${BRIDGE_RUN_DIR}" \
  DRONE_SCRIPTS_DIR="${REPO_ROOT}/docker/container_scripts" \
  BRIDGE_TEST_CFG_CAPTURE="${BRIDGE_CFG_CAPTURE}" \
  "${REPO_ROOT}/docker/container_scripts/start_bridge.sh" --world custom_world >/dev/null

explicit_override="$(cat "${BRIDGE_CFG_CAPTURE}")"

kill "${LIVE_PID}" 2>/dev/null || true
wait "${LIVE_PID}" 2>/dev/null || true

# Dead PID in session.env -> ignored, falls back to default/env
cat > "${BRIDGE_RUN_DIR}/session.env" <<EOF
PX4_SESSION_PID=999999
PX4_SESSION_WORLD=stale_world
PX4_SESSION_VEHICLE=gz_x500_mono_cam
EOF

env \
  PATH="${BRIDGE_BIN}:${PATH}" \
  PX4_WORKDIR="${BRIDGE_RUN_DIR}" \
  DRONE_SCRIPTS_DIR="${REPO_ROOT}/docker/container_scripts" \
  BRIDGE_TEST_CFG_CAPTURE="${BRIDGE_CFG_CAPTURE}" \
  "${REPO_ROOT}/docker/container_scripts/start_bridge.sh" >/dev/null

stale_ignored="$(cat "${BRIDGE_CFG_CAPTURE}")"

if python3 - "${BRIDGE_DIRECT}" <<'PY' \
  && assert_contains "${live_detected}" "/world/cv_arena/model/x500_mono_cam_0/" "live session.env auto-detected" \
  && assert_contains "${explicit_override}" "/world/custom_world/model/x500_mono_cam_0/" "explicit --world overrides session.env" \
  && assert_contains "${stale_ignored}" "/world/default/model/x500_depth_0/" "stale session.env PID ignored"; then
import sys, yaml
data = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
by_ros = {entry["ros_topic_name"]: entry["gz_topic_name"] for entry in data}
assert by_ros["/drone/camera/image_raw"] == "/world/cv_arena/model/x500_depth_0/link/camera_link/sensor/IMX214/image", by_ros
PY
  pass "start_bridge.sh renders YAML, auto-detects live session.env, and ignores stale PIDs"
else
  fail "start_bridge.sh rendering or session.env handling failed"
fi

# -----------------------------------------------------------------------------
# 15. start_px4.sh env exports, non-TTY -d flag, and session.env lifecycle
# -----------------------------------------------------------------------------
PX4_SPLIT_WORKDIR="${TMP_DIR}/px4-split-run"
PX4_SPLIT_CAPTURE="${TMP_DIR}/px4-split-capture.txt"
mkdir -p "${PX4_SPLIT_WORKDIR}"

cat > "${FAKE_PX4}/build/px4_sitl_default/bin/px4" <<'EOF'
#!/usr/bin/env bash
{
  printf 'ARGS=%s\n' "$*"
  printf 'GZ_SIM_SERVER_CONFIG_PATH=%s\n' "${GZ_SIM_SERVER_CONFIG_PATH:-}"
  printf 'GZ_SIM_SYSTEM_PLUGIN_PATH=%s\n' "${GZ_SIM_SYSTEM_PLUGIN_PATH:-}"
  printf 'PX4_GZ_WORLDS=%s\n' "${PX4_GZ_WORLDS:-}"
  printf 'PX4_SYS_AUTOSTART=%s\n' "${PX4_SYS_AUTOSTART:-}"
  if [[ -f "${PX4_WORKDIR}/session.env" ]]; then
    printf 'SESSION_EXISTS=1\n'
    cat "${PX4_WORKDIR}/session.env"
  fi
} > "${PX4_TEST_ENV_CAPTURE:?}"
EOF
chmod +x "${FAKE_PX4}/build/px4_sitl_default/bin/px4"

env \
  PATH="${FAKE_BIN}:${PATH}" \
  PX4_DIR="${FAKE_PX4}" \
  PX4_WORKDIR="${PX4_SPLIT_WORKDIR}" \
  DRONE_SCRIPTS_DIR="${REPO_ROOT}/docker/container_scripts" \
  PX4_TEST_ENV_CAPTURE="${PX4_SPLIT_CAPTURE}" \
  GZ_SIM_SERVER_CONFIG_PATH="" \
  GZ_SIM_SYSTEM_PLUGIN_PATH="" \
  "${REPO_ROOT}/docker/container_scripts/start_px4.sh" \
  --headless --world default </dev/null >/dev/null

px4_split_out="$(cat "${PX4_SPLIT_CAPTURE}")"

if assert_contains "${px4_split_out}" " -d" "non-TTY start_px4.sh passes -d" \
  && assert_contains "${px4_split_out}" "GZ_SIM_SERVER_CONFIG_PATH=${FAKE_PX4}/src/modules/simulation/gz_bridge/server.config" "start_px4 exports GZ_SIM_SERVER_CONFIG_PATH" \
  && assert_contains "${px4_split_out}" "GZ_SIM_SYSTEM_PLUGIN_PATH=${FAKE_PX4}/build/px4_sitl_default/src/modules/simulation/gz_plugins" "start_px4 exports GZ_SIM_SYSTEM_PLUGIN_PATH" \
  && assert_contains "${px4_split_out}" "PX4_GZ_WORLDS=${FAKE_PX4}/Tools/simulation/gz/worlds" "start_px4 resolves PX4_GZ_WORLDS" \
  && assert_contains "${px4_split_out}" "PX4_SYS_AUTOSTART=4002" "start_px4 resolves PX4_SYS_AUTOSTART" \
  && assert_contains "${px4_split_out}" "SESSION_EXISTS=1" "start_px4 creates session.env while running" \
  && assert_contains "${px4_split_out}" "PX4_SESSION_WORLD=default" "session.env records world" \
  && [ ! -f "${PX4_SPLIT_WORKDIR}/session.env" ]; then
  pass "start_px4.sh exports env, passes -d on non-TTY, and cleans up session.env"
else
  fail "start_px4.sh behavior mismatch"
fi

# -----------------------------------------------------------------------------
# 16. start_xrce.sh defaults, flags, and invalid option rejection
# -----------------------------------------------------------------------------
XRCE_BIN="${TMP_DIR}/xrce-bin"
XRCE_LOG="${TMP_DIR}/xrce.log"
mkdir -p "${XRCE_BIN}"

cat > "${XRCE_BIN}/MicroXRCEAgent" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${XRCE_TEST_LOG:?}"
EOF
chmod +x "${XRCE_BIN}/MicroXRCEAgent"

env PATH="${XRCE_BIN}:${PATH}" XRCE_TEST_LOG="${XRCE_LOG}" \
  "${REPO_ROOT}/docker/container_scripts/start_xrce.sh" >/dev/null
env PATH="${XRCE_BIN}:${PATH}" XRCE_TEST_LOG="${XRCE_LOG}" \
  "${REPO_ROOT}/docker/container_scripts/start_xrce.sh" --port 9999 -v 6 >/dev/null

xrce_calls="$(cat "${XRCE_LOG}")"
if assert_contains "${xrce_calls}" "udp4 -p 8888" "start_xrce defaults to udp4 -p 8888" \
  && assert_contains "${xrce_calls}" "udp4 -p 9999 -v 6" "start_xrce applies --port and -v"; then
  set +e
  "${REPO_ROOT}/docker/container_scripts/start_xrce.sh" --bogus >/dev/null 2>&1
  xrce_rc=$?
  set -e
  if [ "${xrce_rc}" -eq 2 ]; then
    pass "start_xrce.sh handles defaults, flags, and invalid options"
  else
    fail "start_xrce.sh --bogus expected exit 2, got ${xrce_rc}"
  fi
else
  fail "start_xrce.sh invocation mismatch"
fi

# -----------------------------------------------------------------------------
# 17. build-images.sh forwards optional CV version overrides and respects precedence
# -----------------------------------------------------------------------------
cv_override_default="$("${REPO_ROOT}/scripts/build-images.sh" --dry-run --cv-only)"
cv_override_env="$(TORCH_VERSION=2.11.0 TORCHVISION_VERSION=0.26.0 ONNXRUNTIME_GPU_VERSION=1.26.0 \
  "${REPO_ROOT}/scripts/build-images.sh" --dry-run --cv-only)"

FAKE_BUILD_REPO="${TMP_DIR}/fake-build-repo"
mkdir -p "${FAKE_BUILD_REPO}/scripts/lib" "${FAKE_BUILD_REPO}/docker"
cp "${REPO_ROOT}/scripts/build-images.sh" "${FAKE_BUILD_REPO}/scripts/build-images.sh"
cp "${REPO_ROOT}/scripts/lib/common.sh" "${FAKE_BUILD_REPO}/scripts/lib/common.sh"
cp "${REPO_ROOT}/VERSION" "${FAKE_BUILD_REPO}/VERSION"
chmod +x "${FAKE_BUILD_REPO}/scripts/build-images.sh"
cat > "${FAKE_BUILD_REPO}/.env" <<'EOF'
TORCH_VERSION=2.10.0
TORCHVISION_VERSION=0.25.0
ONNXRUNTIME_GPU_VERSION=1.25.0
EOF

cv_override_dotenv="$("${FAKE_BUILD_REPO}/scripts/build-images.sh" --dry-run --cv-only)"
cv_override_caller="$(TORCH_VERSION=2.11.0 "${FAKE_BUILD_REPO}/scripts/build-images.sh" --dry-run --cv-only)"

if [[ "${cv_override_default}" != *"TORCH_VERSION="* ]] \
  && [[ "${cv_override_default}" != *"TORCHVISION_VERSION="* ]] \
  && [[ "${cv_override_default}" != *"ONNXRUNTIME_GPU_VERSION="* ]] \
  && assert_contains "${cv_override_env}" "TORCH_VERSION=2.11.0" "build forwards TORCH_VERSION" \
  && assert_contains "${cv_override_env}" "TORCHVISION_VERSION=0.26.0" "build forwards TORCHVISION_VERSION" \
  && assert_contains "${cv_override_env}" "ONNXRUNTIME_GPU_VERSION=1.26.0" "build forwards ONNXRUNTIME_GPU_VERSION" \
  && assert_contains "${cv_override_dotenv}" "TORCH_VERSION=2.10.0" ".env TORCH_VERSION respected" \
  && assert_contains "${cv_override_caller}" "TORCH_VERSION=2.11.0" "caller env TORCH_VERSION overrides .env" \
  && assert_contains "${cv_override_caller}" "TORCHVISION_VERSION=0.25.0" ".env TORCHVISION_VERSION preserved"; then
  pass "build-images.sh forwards optional CV version overrides with env > .env precedence"
fi

printf -- '--------------------------------------------\n'
printf 'CLI & Scripts Test Summary: %d passed, %d failed\n' "${PASS_COUNT}" "${FAIL_COUNT}"

if [ "${FAIL_COUNT}" -gt 0 ]; then
  exit 1
fi
