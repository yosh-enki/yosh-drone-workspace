# yosh-drone-workspace

[![CI](https://github.com/yosh-enki/yosh-drone-workspace/actions/workflows/ci.yml/badge.svg)](https://github.com/yosh-enki/yosh-drone-workspace/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![ROS 2 Jazzy](https://img.shields.io/badge/ROS%202-Jazzy-22314E)
![PX4 v1.18.0](https://img.shields.io/badge/PX4-v1.18.0-2A7AE2)
![CUDA 13.0](https://img.shields.io/badge/CUDA-13.0.3-76B900)

**English** | [ภาษาไทย](README.th.md)

Production-ready open-source Docker development workspace for **ROS 2 Jazzy**, **Gazebo Harmonic**, **PX4 SITL**, **QGroundControl**, and **CUDA PyTorch/CV** on **Ubuntu 24.04**, targeted at Ubuntu 24.04/26.04 hosts with NVIDIA GPUs and Wayland.

The setup uses two layered images (`yosh-drone-base` and `yosh-drone-cv`) and isolates Python AI packages in `/opt/ai_venv` (`--system-site-packages`, `numpy<2`, `opencv-python-headless`) so PyTorch, Ultralytics, and ONNX Runtime GPU coexist cleanly with ROS 2 `cv_bridge` and Qt GUIs. QGroundControl is pre-extracted at `/opt/qgc` (no FUSE or `--privileged` needed), and the container syncs host UID/GID and `/dev/dri/renderD*` groups automatically with a 1-to-1 mount at `/workspace`.

## Requirements

- Ubuntu 24.04+ (tested on Ubuntu 26.04 LTS with Wayland)
- NVIDIA GPU with working host driver (`nvidia-smi`; driver **R580+** for the default CUDA 13.0 image, or see [Stack & Versions](docs/stack-and-versions.md) for CUDA 12.8 on driver 570.x)
- Docker Engine, Docker Compose v2, and NVIDIA Container Toolkit (installable via `./scripts/setup-host.sh`)

## Quickstart

Clone the repository and install host prerequisites once:

```bash
git clone https://github.com/yosh-enki/yosh-drone-workspace.git
cd yosh-drone-workspace
./scripts/setup-host.sh
```

If `./scripts/setup-host.sh` adds your user to the `docker` group, log out and back in (or run `newgrp docker`) before continuing.

Pull/start the container and run diagnostics (no `.env` file is required):

```bash
./drone up
./drone doctor
```

Launch the simulation components in separate terminals for easy diagnostics and interactive `pxh>` shell access:

```bash
./drone px4 --world cv_arena        # Terminal 1: PX4 SITL (interactive pxh>) + Gazebo Harmonic
./drone xrce                        # Terminal 2: MicroXRCEAgent (UDP 8888)
./drone bridge                      # Terminal 3: ros_gz_bridge (auto-detects active world/vehicle)
./drone qgc                         # Terminal 4: QGroundControl (UDP 14550)
```

Or use `./drone sim --world cv_arena` as an optional all-in-one shortcut (runs XRCE + PX4 daemon + Gazebo + bridge together in one terminal).

Build, test, and run the starter ROS 2 package:

```bash
./drone build
./drone test
./drone shell
ros2 launch drone_cv_starter monitor.launch.py
```

## CLI (`./drone`)

| Command | Action |
|---|---|
| `./drone pull [args...]` | Pull the configured workspace image (`docker compose pull`) |
| `./drone up [args...]` | Check Docker and NVIDIA runtime, allow X11, and start `yosh-drone-dev` |
| `./drone status` | Print configured container/ROS settings and `docker compose ps -a` |
| `./drone logs [args...]` | View container logs (defaults to `--tail=100`) |
| `./drone px4 [options]` | Launch PX4 SITL + Gazebo Harmonic with interactive `pxh>` shell (`--vehicle <v>`, `--world <w>`, `--headless`, `--daemon`) |
| `./drone xrce [options]` | Launch `MicroXRCEAgent` (`--port <p>`, `-v <level>`) in its own terminal |
| `./drone bridge [options]` | Launch `ros_gz_bridge` (auto-detects active PX4 session, or `--world <w>`, `--vehicle <v>`) |
| `./drone qgc` | Launch QGroundControl |
| `./drone sim [options]` | All-in-one shortcut: start `MicroXRCEAgent`, PX4 SITL, and `ros_gz_bridge` together (`--vehicle <v>`, `--world <w>`, `--headless`, `--qgc`) |
| `./drone build [args...]` | Run `colcon build --symlink-install` in `/workspace/ros2_ws` |
| `./drone test [--host \| args...]` | Run `colcon test` inside container, or host-side checks (`--host`) |
| `./drone shell [cmd...]` | Open bash (or run a command) in `/workspace` with ROS 2, `/opt/drone_ws`, `ros2_ws`, and `/opt/ai_venv` sourced |
| `./drone doctor` | Run host and container diagnostics (GPU, CUDA, ORT, GUI, ROS 2, PX4, QGC) |
| `./drone reset [--build\|--sim\|--all]` | Clear `ros2_ws/{build,install,log}` and/or `/tmp/px4_sitl_run` state |
| `./drone down [args...]` | Stop and remove the container (`docker compose down`) |
| `./drone version` | Print workspace version and pinned stack summary |
| `./drone help` | Print CLI usage |

`./drone` prints and delegates to `docker compose` (service `drone`, container `${CONTAINER_NAME:-yosh-drone-dev}`), so standard `docker compose` commands and `.devcontainer/` work directly alongside it.

## Pinned Stack (`v0.1.1`)

| Component | Version / Detail |
|---|---|
| Container OS | Ubuntu 24.04 LTS (Noble) |
| CUDA / PyTorch | `nvidia/cuda:13.0.3-cudnn-devel-ubuntu24.04` + `torch==2.14.1+cu130`, `torchvision==0.29.1+cu130` |
| ROS 2 | Jazzy (`desktop`, `ros-gz`, `cv-bridge`, `image-transport`, `vision-msgs`) |
| Simulator | Gazebo Harmonic (`gz-sim8`) |
| PX4 Autopilot | `v1.18.0` (pre-built `px4_sitl_default` in `/opt/PX4-Autopilot`) |
| `px4_msgs` | `release/1.18` (pre-built in `/opt/drone_ws`) |
| Micro-XRCE-DDS-Agent | `v2.4.3` (wire-compatible with PX4 `v1.18.0` default v2 client) |
| QGroundControl | `v5.1.5` (extracted Qt6 AppImage at `/opt/qgc`) |
| Python AI/CV (`/opt/ai_venv`) | `ultralytics==8.4.244`, `onnxruntime-gpu==1.32.0`, `opencv-python-headless==4.11.0.86`, `scipy==1.17.1`, `matplotlib==3.11.2`, `numpy>=1.26.4,<2` |
| Registry images | `ghcr.io/yosh-enki/yosh-drone-cv:jazzy-cuda` / `ghcr.io/yosh-enki/yosh-drone-base:jazzy-cuda` |

## Workspace Layout & Bridged Topics

| Path | Purpose |
|---|---|
| `ros2_ws/` | User ROS 2 overlay (`/workspace/ros2_ws`), includes [`drone_cv_starter`](ros2_ws/src/drone_cv_starter/README.md) |
| `sim/` | Gazebo worlds (`cv_arena.sdf`) and models on `GZ_SIM_RESOURCE_PATH` ([`sim/README.md`](sim/README.md)) |
| `ai/` | Gitignored `weights/` and `datasets/`, exposed as `$DRONE_AI_DIR` ([`ai/README.md`](ai/README.md)) |
| `.devcontainer/` | VS Code Dev Containers config sharing [`compose.yaml`](compose.yaml) |
| `docker/` | `Dockerfile.base`, `Dockerfile.cv`, entrypoint, runtime scripts, and `ros_gz_bridge.yaml` |
| `scripts/` | Host setup (`setup-host.sh`), shared lib (`lib/common.sh`), builds (`build-images.sh`), pushing (`push-images.sh`) |
| `tests/` | Host-side automated test suite (`test_cli_and_scripts.sh`) |
| `docs/` | Detailed guides for setup, architecture, stack pins, troubleshooting, and releasing |

| ROS 2 Topic | Type | Description |
|---|---|---|
| `/drone/camera/image_raw` | `sensor_msgs/msg/Image` | Simulated RGB camera stream (IMX214) |
| `/drone/camera/depth` | `sensor_msgs/msg/Image` | Simulated depth image (StereoOV7251) |
| `/drone/camera/points` | `sensor_msgs/msg/PointCloud2` | Simulated depth point cloud |
| `/drone/camera/camera_info` | `sensor_msgs/msg/CameraInfo` | Camera calibration metadata |
| `/clock` | `rosgraph_msgs/msg/Clock` | Gazebo simulation clock |
| `/fmu/out/vehicle_local_position` | `px4_msgs/msg/VehicleLocalPosition` | Local position from PX4 over Micro-XRCE-DDS |
| `/drone/camera/debug_image` | `sensor_msgs/msg/Image` | Annotated overlay published by `drone_cv_starter` |

## Documentation & Community

| Document | Description |
|---|---|
| [Getting Started](docs/getting-started.md) | Full onboarding, Dev Containers, creating ROS 2 packages, and CLI reference |
| [Architecture](docs/architecture.md) | Image layers, UID/GID + DRI sync, AI venv isolation, and dynamic `ros_gz_bridge` |
| [Stack & Versions](docs/stack-and-versions.md) | Compatibility locks and CUDA 12.8 / Pascal override builds |
| [Troubleshooting](docs/troubleshooting.md) | Wayland/X11 GUI, DRI permissions, CUDA driver mismatches, `ROS_DOMAIN_ID`, hardware passthrough |
| [Releasing](docs/releasing.md) | Maintainer build, tag, smoke-test, and registry push guide |
| [Contributing](CONTRIBUTING.md) | Local verification checks, coding conventions, and PR checklist |
| [Changelog](CHANGELOG.md) | Version history (`0.1.1`) |
| [Security Policy](SECURITY.md) · [Code of Conduct](CODE_OF_CONDUCT.md) · [License](LICENSE) | Governance and MIT License |
