# Security Policy

## Supported Versions

| Version | Supported |
|---|---|
| `0.1.x` | Yes |
| `< 0.1.0` | No |

## Reporting a Vulnerability

Please report suspected security vulnerabilities privately through GitHub
Security Advisories on `yosh-enki/yosh-drone-workspace` rather than opening a
public issue.

Include as much detail as possible:

- Affected component (`Dockerfile.base`, `Dockerfile.cv`, `./drone`, `scripts/`, or ROS 2 package)
- Reproduction steps or proof of concept
- Host OS, Docker version, and workspace version (`./drone version`)

Maintainers will acknowledge reports and coordinate fixes and release notes as
quickly as possible.

## Workspace Security Posture

This repository is designed as a **local developer workstation container**
running GPU-accelerated GUI and ROS 2/PX4 simulation tools:

- **Non-root container execution:** The container drops root privileges via
  `gosu` in `docker/entrypoint.sh` and runs as the `drone` user synced to your
  host UID/GID. Passwordless `sudo` is enabled inside the container solely for
  local developer `apt` debugging.
- **X11 GUI access (`xhost +local:docker`):** `./drone up` grants local Docker
  containers access to the host X11/XWayland socket (`/tmp/.X11-unix`) so
  Gazebo, RViz2, and QGroundControl can render. Revoke access anytime with
  `xhost -local:docker`.
- **`network_mode: host` and `ipc: host`:** Required for reliable ROS 2 FastDDS
  discovery, Gazebo transport, and PX4 MAVLink/uXRCE-DDS UDP traffic on
  workstations. Avoid running untrusted code inside the container on untrusted
  shared networks.
- **Secrets and `.env`:** Never commit `.env`, API keys, or registry tokens
  (`GITHUB_TOKEN`). `.env` is listed in `.gitignore`.
