# `drone_cv_starter`

Starter ROS 2 Jazzy (`ament_python`) package for verifying end-to-end camera
bridging, CUDA PyTorch availability, and PX4 uXRCE-DDS telemetry, meant to be
copied and extended for your own drone CV/AI nodes.

## Subscribed & Published Topics

| Direction | Topic | Type | Description |
|---|---|---|---|
| Sub | `/drone/camera/image_raw` | `sensor_msgs/msg/Image` | Simulated RGB camera stream |
| Sub | `/fmu/out/vehicle_local_position` | `px4_msgs/msg/VehicleLocalPosition` | PX4 NED local position over Micro-XRCE-DDS |
| Pub | `/drone/camera/debug_image` | `sensor_msgs/msg/Image` | Annotated camera frame with FPS, resolution, CUDA device, and NED pose |

## Parameters

| Parameter | Default | Description |
|---|---|---|
| `image_topic` | `/drone/camera/image_raw` | Input RGB camera topic |
| `px4_pos_topic` | `/fmu/out/vehicle_local_position` | Input PX4 local position topic |
| `debug_image_topic` | `/drone/camera/debug_image` | Output debug overlay topic |
| `show_preview` | `false` | Open an OpenCV GUI preview window (keep `false` when headless) |
| `publish_debug_image` | `true` | Publish annotated frames on `debug_image_topic` |
| `log_interval_sec` | `2.0` | Periodic status log interval in seconds |

## Build, Test, and Run

From the repository root on the host:

```bash
./drone build --packages-select drone_cv_starter
./drone test --packages-select drone_cv_starter
./drone shell
ros2 launch drone_cv_starter monitor.launch.py
# With OpenCV preview window:
ros2 launch drone_cv_starter monitor.launch.py show_preview:=true
```

To run the pure-Python helper unit tests directly on the host without ROS 2:

```bash
python3 -m unittest discover -s ros2_ws/src/drone_cv_starter/test -v
```
