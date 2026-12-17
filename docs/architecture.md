# Architecture

`yosh-drone-workspace` isolates an Ubuntu 24.04 LTS robotics + CUDA AI/CV stack
inside two layered Docker images while keeping all source code, Gazebo assets,
and AI artifacts directly editable on the host via a 1-to-1 `/workspace` mount.

## System Overview

```mermaid
flowchart LR
  subgraph Host["Ubuntu 24.04 / 26.04 Host (NVIDIA + Wayland/XWayland)"]
    REPO["Repo Root (./ros2_ws, ./sim, ./ai)"]
    X11["/tmp/.X11-unix + /dev/dri/renderD*"]
    CLI["./drone CLI / compose.yaml / .devcontainer"]
  end

  subgraph Container["yosh-drone-dev (Ubuntu 24.04, non-root user: drone)"]
    PX4["PX4 SITL v1.18.0 (/opt/PX4-Autopilot)"]
    GZ["Gazebo Harmonic (gz-sim8)"]
    XRCE["MicroXRCEAgent v2.4.3 (UDP 8888)"]
    BRIDGE["ros_gz_bridge (dynamic YAML)"]
    ROS["ROS 2 Jazzy + px4_msgs (/opt/drone_ws) + /workspace/ros2_ws"]
    VENV["/opt/ai_venv (PyTorch, Ultralytics, ORT GPU, numpy<2)"]
    QGC["QGroundControl v5.1.5 (/opt/qgc, UDP 14550)"]
  end

  REPO <-->|"1:1 bind mount /workspace"| ROS
  X11 <-->|"OpenGL / Qt XCB"| GZ
  X11 <-->|"Qt6 XCB"| QGC
  PX4 <-->|"gz_bridge"| GZ
  PX4 <-->|"MAVLink UDP 14550"| QGC
  PX4 <-->|"uXRCE-DDS v2"| XRCE
  XRCE <-->|"/fmu/* topics"| ROS
  GZ -->|"IMX214 / StereoOV7251 / clock"| BRIDGE
  BRIDGE -->|"/drone/camera/* & /clock"| ROS
  VENV <-->|"--system-site-packages"| ROS
```

## Two-Layer Docker Image Design

1. **`yosh-drone-base` (`docker/Dockerfile.base`)**
   - Base: `nvidia/cuda:13.0.3-cudnn-devel-ubuntu24.04` (Ubuntu 24.04 Noble + CUDA 13.0 + cuDNN 9).
   - System GUI/OpenGL/Vulkan/GStreamer dependencies for Gazebo Harmonic, RViz2, and QGroundControl.
   - ROS 2 Jazzy (`desktop`, `ros-gz`, `cv-bridge`, `image-transport`, `vision-msgs`).
   - `Micro-XRCE-DDS-Agent` `v2.4.3` built from source with `-DUAGENT_P2P_PROFILE=OFF`.
   - `PX4-Autopilot` `v1.18.0` pre-built once (`make px4_sitl_default`) in `/opt/PX4-Autopilot` so runtime simulation launches immediately.
   - Underlay ROS 2 workspace `/opt/drone_ws` pre-built with `px4_msgs` (`release/1.18`).
   - QGroundControl `v5.1.5` extracted via `--appimage-extract` into `/opt/qgc` so it runs without FUSE or `--privileged`.
2. **`yosh-drone-cv` (`docker/Dockerfile.cv`)**
   - Builds `FROM yosh-drone-base`.
   - Creates `/opt/ai_venv` with `--system-site-packages` so ROS 2 Jazzy `rclpy`, `cv_bridge`, and `px4_msgs` are importable alongside AI frameworks.
   - Pins `numpy>=1.26.4,<2` and uses `opencv-python-headless` to prevent NumPy 2.x ABI crashes in `cv_bridge` and Qt plugin conflicts with Gazebo/RViz2/QGC.

## Runtime UID/GID & DRI Group Sync

`docker/entrypoint.sh` executes on container start:

- Remaps the `drone` user/group UID and GID to `HOST_UID` and `HOST_GID` (without recursively `chown`-ing mounted `/workspace` datasets).
- Inspects `/dev/dri/renderD*` and `/dev/dri/card*` device GIDs and adds `drone` to matching container groups so hardware-accelerated OpenGL/DRI3 rendering works on Wayland/XWayland hosts.
- Creates a per-user `XDG_RUNTIME_DIR` and drops privileges via `exec gosu drone "$@"`.

## Dynamic Gazebo-to-ROS Camera Bridge

In PX4 `v1.18.0`, `OakD-Lite/model.sdf` publishes the `IMX214` RGB camera on
world- and model-scoped Gazebo topics:

```text
/world/<world>/model/<model>/link/camera_link/sensor/IMX214/image
/world/<world>/model/<model>/link/camera_link/sensor/IMX214/camera_info
```

`docker/container_scripts/start_bridge.sh` (also invoked by `start_sim.sh`) renders `docker/container_scripts/ros_gz_bridge.yaml`
into `/tmp/px4_sitl_run/ros_gz_bridge.yaml` at launch time by substituting
`__PX4_WORLD__` and `__PX4_MODEL__` (e.g. `cv_arena` and `x500_depth_0`), keeping
ROS 2 subscriber topics stable across worlds and vehicles:

- `/drone/camera/image_raw` (`sensor_msgs/msg/Image`)
- `/drone/camera/camera_info` (`sensor_msgs/msg/CameraInfo`)
- `/drone/camera/depth` (`sensor_msgs/msg/Image`)
- `/drone/camera/points` (`sensor_msgs/msg/PointCloud2`)
- `/clock` (`rosgraph_msgs/msg/Clock`)
