# Changelog

All notable changes to `yosh-drone-workspace` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-18

### Added
- Two-layer Docker workspace (`yosh-drone-base` and `yosh-drone-cv`) on Ubuntu 24.04 LTS with CUDA `13.0.3` + cuDNN 9 (and documented CUDA 12.8 override), PyTorch `2.14.1+cu130`, `torchvision 0.29.1+cu130`, ROS 2 Jazzy, Gazebo Harmonic, PX4 SITL `v1.18.0`, `px4_msgs` `release/1.18`, `Micro-XRCE-DDS-Agent v2.4.3`, and QGroundControl `v5.1.5`.
- Isolated Python AI/CV virtual environment at `/opt/ai_venv` (`--system-site-packages`, `ultralytics==8.4.244`, `onnxruntime-gpu==1.32.0`, `opencv-python-headless==4.11.0.86`, `scipy==1.17.1`, `matplotlib==3.11.2`, `numpy>=1.26.4,<2`) compatible with ROS 2 `cv_bridge` and Qt GUIs.
- Automatic host UID/GID and `/dev/dri/renderD*` group synchronization in `docker/entrypoint.sh` for Wayland/XWayland OpenGL rendering.
- `./drone` CLI wrapper supporting per-terminal simulation workflows (`px4` with interactive `pxh>` shell, `xrce`, `bridge` with active `session.env` auto-detection, `qgc`), all-in-one `sim` shortcut, and `pull`, `up`, `status`, `logs`, `build`, `test` (including `--host`), `shell`, `doctor`, `reset`, `down`, `version`, and `help`.
- Dynamic Gazebo-to-ROS 2 camera/depth/clock bridge (`docker/container_scripts/ros_gz_bridge.yaml`, `start_bridge.sh`, `start_sim.sh`), offline `sim/worlds/cv_arena.sdf`, starter ROS 2 package `ros2_ws/src/drone_cv_starter`, and `.devcontainer/devcontainer.json`.
- Maintainer scripts (`scripts/setup-host.sh`, `scripts/lib/common.sh`, `scripts/build-images.sh`, `scripts/push-images.sh`), GitHub Actions CI (`.github/workflows/ci.yml`), host-side test suite (`tests/test_cli_and_scripts.sh`), governance files (`LICENSE`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `.editorconfig`, `.hadolint.yaml`), and English/Thai documentation (`README.md`, `README.th.md`, `docs/`).
