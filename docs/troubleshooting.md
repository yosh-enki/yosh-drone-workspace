# Troubleshooting & Hardware Passthrough

Run diagnostics first whenever something behaves unexpectedly:

```bash
./drone doctor
```

## 1. GUI Windows (Gazebo / RViz2 / QGroundControl) Do Not Open on Wayland

- Ensure `x11-xserver-utils` is installed (`./scripts/setup-host.sh`).
- Check that `$DISPLAY` is non-empty in your host desktop terminal (plain SSH without X11 forwarding will not have a display).
- Grant local Docker X11 access and recreate the container:
  ```bash
  xhost +local:docker
  ./drone down && ./drone up
  ```

## 2. Black OpenGL Windows or DRI Render Permission Failures

If `./drone doctor` reports a `[FAIL]` on `/dev/dri/renderD*`, the container user
lacks read/write group membership for the host DRI render device. Recreating the
container re-runs `docker/entrypoint.sh`'s `sync_dri_groups`:

```bash
./drone down && ./drone up
./drone doctor
```

## 3. GPU Not Detected or `torch.cuda.is_available()` Is `False`

1. Verify the host driver responds: `nvidia-smi`.
2. Check that your host driver version meets the CUDA 13.0 floor (**R580+** for the default `cu130` image; use the CUDA 12.8 build in [Stack & Versions](stack-and-versions.md) if on driver `570.x`).
3. Reconfigure the Docker NVIDIA runtime and restart Docker:
   ```bash
   sudo nvidia-ctk runtime configure --runtime=docker
   sudo systemctl restart docker
   ./drone down && ./drone up
   ./drone doctor
   ```

## 4. Docker Daemon Socket Permission Denied

If you just ran `./scripts/setup-host.sh`, your current shell has not picked up
the `docker` group yet. Log out and back in, or run:

```bash
newgrp docker
```

## 5. ROS 2 Topic Collisions on Shared Networks

Because `compose.yaml` uses `network_mode: host`, multiple machines on the same
LAN running with `ROS_DOMAIN_ID=0` will see each other's ROS 2 topics. Set a
unique `ROS_DOMAIN_ID` (0–101) in `.env`:

```bash
cp .env.example .env
# Edit .env and set e.g. ROS_DOMAIN_ID=42
./drone down && ./drone up
```

## 6. Corrupted ROS 2 Build or Stuck PX4 SITL State

Clear `ros2_ws/{build,install,log}` and/or `/tmp/px4_sitl_run` inside the
container cleanly:

```bash
./drone reset --build   # clears ros2_ws/{build,install,log}
./drone reset --sim     # clears /tmp/px4_sitl_run inside running container
./drone reset --all     # clears both
```

## 7. Python Package Installs Break `cv_bridge` or Gazebo/Qt

If installing custom Python dependencies into `/opt/ai_venv`, always keep the
constraints file active and avoid full `opencv-python`:

```bash
pip install -c /opt/ai_venv/constraints.txt <your-package>
```

## 8. Real Hardware Device Passthrough (Pixhawk / USB Camera / RC)

1. Uncomment the `devices:` block at the bottom of [`compose.yaml`](../compose.yaml)
   (`/dev/ttyACM0`, `/dev/video0`, `/dev/input/js0`).
2. Recreate the container:
   ```bash
   ./drone down && ./drone up
   ```
