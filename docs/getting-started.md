# Getting Started

This guide walks through first-time host setup, starting the container, running
diagnostics, launching the PX4 + Gazebo Harmonic simulation, and building your
first ROS 2 computer-vision package.

## 1. Prerequisites

- **Host OS:** Ubuntu 24.04 LTS or newer (tested on Ubuntu 26.04 LTS with Wayland).
- **GPU & Driver:** NVIDIA GPU with working host driver (`nvidia-smi`).
  - Default `CUDA 13.0` image requires NVIDIA driver branch **R580+** (or 620+).
  - Hosts on driver **570.x** should build or pull a `CUDA 12.8` variant (see [Stack & Versions](stack-and-versions.md)).
- **Docker + NVIDIA Container Toolkit:** Installed once via `./scripts/setup-host.sh`.

## 2. One-Time Host Setup

```bash
git clone https://github.com/yosh-enki/yosh-drone-workspace.git
cd yosh-drone-workspace
./scripts/setup-host.sh
```

Verify host readiness without modifying anything:

```bash
./scripts/setup-host.sh --check
```

If `./scripts/setup-host.sh` added your user to the `docker` group, log out and
back in (or run `newgrp docker` in your terminal) before running `./drone`.

## 3. Pull, Start, and Verify

Pull the pre-built image (optional; `./drone up` also pulls automatically if
missing) and start the workspace container:

```bash
./drone pull
./drone up
./drone doctor
```

No `.env` file is required for default operation. To override `ROS_DOMAIN_ID`,
`PX4_VEHICLE`, `PX4_WORLD`, or `IMAGE_REGISTRY`, copy `.env.example` to `.env`:

```bash
cp .env.example .env
```

## 4. Launch Simulation & QGroundControl

For easier diagnostics, isolated logs, and direct access to PX4's interactive `pxh>` shell, launch each component in its own terminal:

```bash
# Terminal 1: PX4 SITL + Gazebo Harmonic (interactive pxh> shell)
./drone px4 --world cv_arena

# Terminal 2: Micro-XRCE-DDS-Agent (UDP 8888)
./drone xrce

# Terminal 3: Gazebo <-> ROS 2 bridge (auto-detects active PX4 world/vehicle)
./drone bridge

# Terminal 4: QGroundControl (auto-connects on UDP 14550)
./drone qgc
```

Inside Terminal 1's `pxh>` prompt you can inspect PX4 state directly:

```text
pxh> commander status
pxh> uorb top
pxh> listener vehicle_local_position
pxh> shutdown
```

Optional all-in-one shortcut (launches `MicroXRCEAgent`, PX4 SITL in daemon mode, and `ros_gz_bridge` in one terminal):

```bash
./drone sim
./drone sim --world cv_arena        # bundled offline CV arena (sim/worlds/cv_arena.sdf)
./drone sim --world cv_arena --qgc  # also launch QGroundControl together
./drone sim --headless              # run Gazebo without GUI window
```

## 5. Build, Test, and Run the Starter ROS 2 Package

```bash
./drone build
./drone test
./drone shell
ros2 launch drone_cv_starter monitor.launch.py
# Optional OpenCV preview window:
ros2 launch drone_cv_starter monitor.launch.py show_preview:=true
```

Because `./drone build` uses `colcon build --symlink-install`, edits to Python
nodes under `ros2_ws/src/` on your host take effect immediately without
rebuilding.

## 6. Create Your Own ROS 2 CV/AI Package

```bash
./drone shell
cd /workspace/ros2_ws/src
ros2 pkg create --build-type ament_python my_drone_vision \
  --dependencies rclpy sensor_msgs cv_bridge px4_msgs
exit
./drone build --packages-select my_drone_vision
```

Place model weights in `ai/weights/` and datasets in `ai/datasets/`, then load
them via `$DRONE_AI_DIR` (defaults to `/workspace/ai`, see [`ai/README.md`](../ai/README.md)).

## 7. VS Code Dev Containers

1. Install the `ms-vscode-remote.remote-containers` extension.
2. Open the repository root in VS Code.
3. Run **Dev Containers: Reopen in Container**.

`.devcontainer/devcontainer.json` shares `compose.yaml`, connects as `drone` in
`/workspace`, runs `xhost +local:docker`, and pre-selects `/opt/ai_venv/bin/python`.

## 8. Daily CLI Reference

| Command | Purpose |
|---|---|
| `./drone pull` | Pre-pull the configured container image |
| `./drone up` | Check runtime, grant X11 access, start `yosh-drone-dev` |
| `./drone status` | Print workspace config and `docker compose ps -a` |
| `./drone logs [args]` | View container logs (`--tail=100` by default) |
| `./drone doctor` | Run host & container GPU/GUI/ROS 2/PX4/QGC checks |
| `./drone px4 [opts]` | Run PX4 SITL + Gazebo Harmonic with interactive `pxh>` shell |
| `./drone xrce [opts]` | Run MicroXRCEAgent (UDP 8888) in its own terminal |
| `./drone bridge [opts]` | Run `ros_gz_bridge` (auto-detects active PX4 world/vehicle) |
| `./drone qgc` | Launch QGroundControl |
| `./drone sim [opts]` | All-in-one shortcut: run MicroXRCEAgent + PX4 SITL + Gazebo + `ros_gz_bridge` |
| `./drone build [args]` | Run `colcon build --symlink-install` in `ros2_ws` |
| `./drone test [--host]` | Run `colcon test` in container or host-side checks (`--host`) |
| `./drone shell [cmd]` | Open bash or run a command inside `/workspace` |
| `./drone reset [flags]` | Clean `ros2_ws/{build,install,log}` (`--build`) or PX4 state (`--sim`, `--all`) |
| `./drone down` | Stop and remove the container |
| `./drone version` | Show workspace version and pinned stack summary |
