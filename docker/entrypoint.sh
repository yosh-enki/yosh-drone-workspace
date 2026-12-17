#!/usr/bin/env bash
set -eo pipefail

DRONE_USER="${DRONE_USER:-drone}"
HOST_UID="${HOST_UID:-1000}"
HOST_GID="${HOST_GID:-1000}"

# Ensure a clean per-user XDG_RUNTIME_DIR exists for Qt / Gazebo / QGC
ensure_runtime_dir() {
    local runtime_dir="${XDG_RUNTIME_DIR:-/tmp/runtime-${DRONE_USER}}"
    export XDG_RUNTIME_DIR="${runtime_dir}"
    if [[ ! -d "${runtime_dir}" ]]; then
        mkdir -p "${runtime_dir}"
        chmod 0700 "${runtime_dir}"
    fi
}

# If already running as non-root (e.g. `docker exec -u drone` or VS Code remoteUser),
# skip UID/GID remapping and execute directly.
if [[ "$(id -u)" -ne 0 ]]; then
    ensure_runtime_dir
    exec "$@"
fi

# Validate numeric UID/GID before modifying system accounts
if [[ ! "${HOST_UID}" =~ ^[0-9]+$ || ! "${HOST_GID}" =~ ^[0-9]+$ ]]; then
    echo "[entrypoint] Warning: invalid HOST_UID='${HOST_UID}' or HOST_GID='${HOST_GID}', using defaults (1000:1000)." >&2
    HOST_UID=1000
    HOST_GID=1000
fi

current_uid="$(id -u "${DRONE_USER}")"
current_gid="$(id -g "${DRONE_USER}")"
uid_gid_changed=0

if [[ "${HOST_GID}" -ne 0 && "${HOST_GID}" -ne "${current_gid}" ]]; then
    groupmod -o -g "${HOST_GID}" "${DRONE_USER}"
    uid_gid_changed=1
fi

if [[ "${HOST_UID}" -ne 0 && "${HOST_UID}" -ne "${current_uid}" ]]; then
    usermod -o -u "${HOST_UID}" "${DRONE_USER}"
    uid_gid_changed=1
fi

# Ensure container user `drone` belongs to the groups owning `/dev/dri/renderD*`
# and `/dev/dri/card*` (e.g. host `render` GID 990) so hardware OpenGL/DRI3 works.
sync_dri_groups() {
    local dev dev_gid grp_name
    for dev in /dev/dri/renderD* /dev/dri/card*; do
        [ -e "${dev}" ] || continue
        dev_gid="$(stat -c '%g' "${dev}" 2>/dev/null || true)"
        if [[ -z "${dev_gid}" || ! "${dev_gid}" =~ ^[0-9]+$ || "${dev_gid}" -eq 0 ]]; then
            continue
        fi
        grp_name="$(getent group "${dev_gid}" | cut -d: -f1 || true)"
        if [[ -z "${grp_name}" ]]; then
            if [[ "${dev}" == /dev/dri/renderD* ]] && ! getent group render >/dev/null 2>&1; then
                grp_name="render"
            else
                grp_name="dri_${dev_gid}"
            fi
            groupadd --gid "${dev_gid}" "${grp_name}"
        fi
        if ! id -nG "${DRONE_USER}" 2>/dev/null | tr ' ' '\n' | grep -qx "${grp_name}"; then
            usermod -aG "${grp_name}" "${DRONE_USER}"
        fi
    done
}

# Only update container-local home and runtime dirs; NEVER recursively chown
# mounted workspace paths (/workspace, /workspace/ros2_ws, /workspace/ai/datasets).
if [[ "${uid_gid_changed}" -eq 1 ]]; then
    chown -R "${DRONE_USER}:${DRONE_USER}" "/home/${DRONE_USER}"
fi

sync_dri_groups

runtime_dir="${XDG_RUNTIME_DIR:-/tmp/runtime-${DRONE_USER}}"
export XDG_RUNTIME_DIR="${runtime_dir}"
mkdir -p "${runtime_dir}"
chown "${DRONE_USER}:${DRONE_USER}" "${runtime_dir}"
chmod 0700 "${runtime_dir}"

export HOME="/home/${DRONE_USER}"
export USER="${DRONE_USER}"

exec gosu "${DRONE_USER}" "$@"
