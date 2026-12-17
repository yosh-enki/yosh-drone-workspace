# Contributing to yosh-drone-workspace

Thank you for helping improve `yosh-drone-workspace`! This guide covers local
development, automated checks, coding standards, and stack alignment rules.

## Local Development Workflow

Start and inspect the container environment:

```bash
./drone up
./drone doctor
./drone build
./drone test
```

If you are working on CLI scripts, docs, or host-testable Python helpers without
Docker running, run the host-side test suite directly:

```bash
./drone test --host
```

## Verification Checks (CI Parity)

Before opening a pull request, run the same checks enforced by GitHub Actions CI:

1. **CLI & script tests:**
   ```bash
   ./tests/test_cli_and_scripts.sh
   ```
2. **Python unit tests:**
   ```bash
   python3 -m unittest discover -s ros2_ws/src/drone_cv_starter/test -v
   ```
3. **Docker Compose schema validation:**
   ```bash
   docker compose -f compose.yaml config -q
   ```
4. **Shell syntax (and `shellcheck` if installed):**
   ```bash
   bash -n drone scripts/lib/common.sh scripts/setup-host.sh scripts/build-images.sh scripts/push-images.sh docker/entrypoint.sh docker/bashrc.drone docker/container_scripts/*.sh tests/test_cli_and_scripts.sh
   ```

## Coding Conventions

- **Bash (`drone`, `scripts/`, `docker/`):**
  - Use `#!/usr/bin/env bash` and `set -euo pipefail` (or `set -eo pipefail` in scripts that source ROS `setup.bash` which may reference unset variables).
  - Keep all scripts ShellCheck-clean (`shellcheck -S warning`). Quote variable expansions (`"${var}"`) and avoid `SC2155` (`local x; x="$(...)"`).
  - Shared image/env resolution logic belongs in `scripts/lib/common.sh`.
- **Python (`ros2_ws/src/`):**
  - Follow PEP 8, use type annotations, and keep pure helpers free of `rclpy` / `cv_bridge` / `px4_msgs` imports where practical so unit tests run cleanly on the host without ROS 2 installed.
- **Gazebo Worlds (`sim/worlds/*.sdf`):**
  - Use SDF 1.9 XML and keep `<world name="...">` identical to the `.sdf` filename stem.
- **Documentation (`README.md`, `README.th.md`, `docs/`):**
  - Keep `README.md` (English) and `README.th.md` (Thai) synchronized for user-facing commands, stack versions, and links.

## Stack Upgrade Alignment Rules

Because robotics, CUDA, and ROS 2 components have strict ABI and protocol locks,
changes to `docker/Dockerfile.base`, `docker/Dockerfile.cv`, or
`docker/container_scripts/ros_gz_bridge.yaml` must keep these alignments intact:

1. **PX4 Autopilot ↔ `px4_msgs` ↔ `Micro-XRCE-DDS-Agent` ↔ `ros_gz_bridge`:**
   - `PX4_MSGS_BRANCH` must match `PX4_VERSION` (e.g., PX4 `v1.18.0` ↔ `px4_msgs` `release/1.18`).
   - `XRCE_AGENT_VERSION` must match the client major version compiled into PX4 (`v2.4.3` for PX4's default v2 client; `v3.x` is wire-incompatible unless `CONFIG_UXRCE_DDS_CLIENT_USE_DDS_V3=y`).
   - Verify camera sensor `<topic>` paths in PX4's `OakD-Lite/model.sdf` against `docker/container_scripts/ros_gz_bridge.yaml` and `start_sim.sh`.
2. **CUDA Base ↔ PyTorch ↔ `onnxruntime-gpu`:**
   - Keep `CUDA_IMAGE` major/minor CUDA + cuDNN aligned with `PYTORCH_INDEX_URL`, `TORCH_VERSION`, `TORCHVISION_VERSION`, and `ONNXRUNTIME_GPU_VERSION`.
3. **NumPy `< 2` ABI & Qt Isolation:**
   - ROS 2 Jazzy `cv_bridge` is compiled against NumPy 1.26.x. Keep `numpy>=1.26.4,<2` pinned in `/opt/ai_venv/constraints.txt` and keep `opencv-python-headless` (never full `opencv-python`) so bundled Qt plugins do not crash Gazebo, RViz2, or QGroundControl.

## Pull Request Guidelines

- Use clear, focused commits (Conventional Commits style such as `feat:`, `fix:`, `docs:`, `ci:`, `refactor:` is recommended).
- Fill out `.github/PULL_REQUEST_TEMPLATE.md` and list the exact checks you ran.
- Keep `VERSION`, `CHANGELOG.md`, `ros2_ws/src/drone_cv_starter/package.xml`, and `ros2_ws/src/drone_cv_starter/setup.py` aligned on release bumps.
