#!/usr/bin/env bash
set -eo pipefail

QGC_APP="${QGC_DIR:-/opt/qgc}/AppRun"

if [[ "$(id -u)" -eq 0 ]]; then
    echo "[qgc] Error: QGroundControl refuses to run as root. Run as non-root user 'drone'." >&2
    exit 1
fi

if [[ ! -x "${QGC_APP}" ]]; then
    echo "[qgc] Error: QGroundControl binary not found at ${QGC_APP}" >&2
    exit 1
fi

if [[ -z "${DISPLAY:-}" ]]; then
    echo "[qgc] Warning: DISPLAY is not set. GUI window may fail to open (run 'xhost +local:docker' on host)." >&2
fi

# Wayland / XWayland-safe Qt environment.
# Unset system/ROS Qt plugin overrides so QGC uses its own bundled Qt libraries.
unset QT_PLUGIN_PATH QML2_IMPORT_PATH QML_IMPORT_PATH

export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-xcb}"
export QT_X11_NO_MITSHM=1
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/runtime-${USER:-drone}}"

if [[ ! -d "${XDG_RUNTIME_DIR}" ]]; then
    mkdir -p "${XDG_RUNTIME_DIR}"
    chmod 0700 "${XDG_RUNTIME_DIR}"
fi

echo "[qgc] Launching QGroundControl (${QGC_APP}) on DISPLAY=${DISPLAY:-<unset>} (QT_QPA_PLATFORM=${QT_QPA_PLATFORM})..."
exec "${QGC_APP}" "$@"
