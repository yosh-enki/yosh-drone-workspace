# Stack & Pinned Versions

Every version in `yosh-drone-workspace` is explicitly pinned and verified for
ABI, protocol, and driver compatibility.

## Default Stack (`v0.1.0`)

| Component | Version / Pin | Notes |
|---|---|---|
| Container OS | Ubuntu 24.04 LTS (Noble) | Tier-1 platform for ROS 2 Jazzy & Gazebo Harmonic |
| CUDA / cuDNN Base | `nvidia/cuda:13.0.3-cudnn-devel-ubuntu24.04` | CUDA 13.0 + cuDNN 9 (host driver R580+/620+) |
| ROS 2 | Jazzy Jalisco (LTS) | Supported until May 2029 |
| Simulator | Gazebo Harmonic (`gz-sim8`, LTS) | Required by PX4 `v1.18.0` (`MIN_GZ_VERSION=8.0.0`) |
| PX4 Autopilot | `v1.18.0` | Pre-built `px4_sitl_default` in `/opt/PX4-Autopilot` |
| `px4_msgs` | `release/1.18` | Matched 1:1 to PX4 `v1.18.0` uORB messages |
| `Micro-XRCE-DDS-Agent` | `v2.4.3` | Wire-compatible with PX4 `v1.18.0`'s default v2 client |
| QGroundControl | `v5.1.5` | Extracted AppImage in `/opt/qgc` (`QGroundControl-<arch>.AppImage`) |
| PyTorch | `torch==2.14.1`, `torchvision==0.29.1` (`cu130`) | Installed in `/opt/ai_venv` |
| ONNX Runtime GPU | `onnxruntime-gpu==1.32.0` | Targets CUDA 13.0 + cuDNN 9 |
| Ultralytics | `ultralytics==8.4.244` | Verified with `numpy<2` and headless OpenCV |
| OpenCV | `opencv-python-headless==4.11.0.86` | Headless wheel avoids Qt plugin clashes |
| SciPy / Matplotlib | `scipy==1.17.1`, `matplotlib==3.11.2` | Last major/minor lines supporting `numpy<2` |
| NumPy Constraint | `numpy>=1.26.4,<2` | Matches ROS 2 Jazzy `cv_bridge` C-API ABI |

## Key Compatibility Locks

1. **Why `Micro-XRCE-DDS-Agent` stays on `v2.4.3`:**
   PX4 `v1.18.0` ships `CONFIG_UXRCE_DDS_CLIENT_USE_DDS_V3=n` by default in
   `px4_sitl_default`. Agent `v3.x` is wire-incompatible with PX4's v2 client.
2. **Why `numpy<2` and `opencv-python-headless` are enforced:**
   ROS 2 Jazzy's binary `ros-jazzy-cv-bridge` package is compiled against NumPy
   1.26.x. Upgrading to NumPy 2.x raises ABI errors when converting `sensor_msgs/Image`,
   and full `opencv-python` bundles Qt plugins that conflict with Gazebo/RViz2/QGC.
3. **Why `scipy==1.17.1` and `opencv-python-headless==4.11.0.86` are pinned:**
   Newer releases (`scipy>=1.18`, `opencv-python-headless>=4.12` on Python 3.12)
   require `numpy>=2`.

## Supported Override Builds

### NVIDIA Driver 570.x Hosts (CUDA 12.8 + `cu128`)

If your host NVIDIA driver is on the R570 branch (before R580), build with
CUDA 12.8 and matching `cu128` wheels:

```bash
CUDA_IMAGE=nvidia/cuda:12.8.1-cudnn-devel-ubuntu24.04 \
PYTORCH_INDEX_URL=https://download.pytorch.org/whl/cu128 \
TORCH_VERSION=2.11.0 \
TORCHVISION_VERSION=0.26.0 \
ONNXRUNTIME_GPU_VERSION=1.26.0 \
  ./scripts/build-images.sh --tag jazzy-cu128
```

When building `Dockerfile.cv` directly for CUDA 12.8, also override:

```bash
docker build \
  -f docker/Dockerfile.cv \
  --build-arg BASE_IMAGE=ghcr.io/yosh-enki/yosh-drone-base:jazzy-cu128 \
  --build-arg PYTORCH_INDEX_URL=https://download.pytorch.org/whl/cu128 \
  --build-arg TORCH_VERSION=2.11.0 \
  --build-arg TORCHVISION_VERSION=0.26.0 \
  --build-arg ONNXRUNTIME_GPU_VERSION=1.26.0 \
  -t ghcr.io/yosh-enki/yosh-drone-cv:jazzy-cu128 \
  docker
```

### Legacy GTX 10-Series (Pascal `sm_61`)

PyTorch `>= 2.8` dropped Pascal `sm_61` support. Use CUDA 12.6 + `cu126` with
`torch<2.8` (`TORCH_VERSION=2.7.1`, `TORCHVISION_VERSION=0.22.1`,
`ONNXRUNTIME_GPU_VERSION=1.22.0`).
