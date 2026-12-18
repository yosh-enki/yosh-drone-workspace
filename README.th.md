# yosh-drone-workspace

[![CI](https://github.com/yosh-enki/yosh-drone-workspace/actions/workflows/ci.yml/badge.svg)](https://github.com/yosh-enki/yosh-drone-workspace/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![ROS 2 Jazzy](https://img.shields.io/badge/ROS%202-Jazzy-22314E)
![PX4 v1.18.0](https://img.shields.io/badge/PX4-v1.18.0-2A7AE2)
![CUDA 13.0](https://img.shields.io/badge/CUDA-13.0.3-76B900)

[English](README.md) | **ภาษาไทย**

สภาพแวดล้อมพัฒนาโดรนแบบ Open-Source บน Docker ที่รวม **ROS 2 Jazzy**, **Gazebo Harmonic**, **PX4 SITL**, **QGroundControl** และ **CUDA PyTorch/CV** บน **Ubuntu 24.04** สำหรับเครื่องโฮสต์ Ubuntu 24.04/26.04 ที่ใช้ NVIDIA GPU และ Wayland

ตัวอิมเมจแบ่งเป็น 2 ชั้น (`yosh-drone-base` และ `yosh-drone-cv`) โดยแยกแพ็กเกจ AI ของ Python ไว้ใน `/opt/ai_venv` (`--system-site-packages`, `numpy<2`, `opencv-python-headless`) เพื่อให้ PyTorch, Ultralytics และ ONNX Runtime GPU ทำงานร่วมกับ `cv_bridge` ของ ROS 2 และ Qt GUI ได้อย่างปลอดภัย ส่วน QGroundControl แตกไฟล์ไว้ที่ `/opt/qgc` (ไม่ต้องใช้ FUSE หรือ `--privileged`) พร้อมซิงก์ UID/GID ของโฮสต์, สิทธิ์ `/dev/dri/renderD*` และ mount โปรเจกต์แบบ 1-to-1 ไปที่ `/workspace` อัตโนมัติ

## ความต้องการของระบบ

- Ubuntu 24.04 ขึ้นไป (ทดสอบบน Ubuntu 26.04 LTS + Wayland)
- การ์ดจอ NVIDIA พร้อมไดรเวอร์ที่ใช้งานได้บนเครื่องโฮสต์ (`nvidia-smi`; ไดรเวอร์ **R580+** สำหรับอิมเมจ CUDA 13.0 เริ่มต้น หรือดูวิธีใช้ CUDA 12.8 สำหรับไดรเวอร์ 570.x ใน [Stack & Versions](docs/stack-and-versions.md))
- Docker Engine, Docker Compose v2 และ NVIDIA Container Toolkit (ติดตั้งครั้งเดียวผ่าน `./scripts/setup-host.sh`)

## เริ่มต้นใช้งาน

Clone โปรเจกต์และติดตั้งเครื่องมือบนเครื่องโฮสต์ (ทำครั้งเดียว):

```bash
git clone https://github.com/yosh-enki/yosh-drone-workspace.git
cd yosh-drone-workspace
./scripts/setup-host.sh
```

หาก `./scripts/setup-host.sh` เพิ่งเพิ่มผู้ใช้ของคุณเข้ากลุ่ม `docker` ให้ log out แล้ว log in ใหม่ (หรือรัน `newgrp docker`) ก่อนทำขั้นถัดไป

เปิดคอนเทนเนอร์และตรวจเช็กความพร้อม (ไม่จำเป็นต้องสร้าง `.env` ก่อน):

```bash
./drone up
./drone doctor
```

รันแต่ละส่วนของตัวจำลองแยกเทอร์มินัล (แนะนำสำหรับตรวจสอบ log แยกหน้าต่างและพิมพ์คำสั่งใน `pxh>` ได้สะดวก):

```bash
./drone px4 --world cv_arena        # เทอร์มินัล 1: PX4 SITL (มี prompt pxh> ให้พิมพ์คำสั่ง) + Gazebo Harmonic
./drone xrce                        # เทอร์มินัล 2: MicroXRCEAgent (UDP 8888)
./drone bridge                      # เทอร์มินัล 3: ros_gz_bridge (ตรวจจับ world/vehicle จาก PX4 อัตโนมัติ)
./drone qgc                         # เทอร์มินัล 4: QGroundControl (UDP 14550)
```

หรือจะใช้ `./drone sim --world cv_arena` เป็นทางลัดแบบรันรวมทั้งหมดในหน้าต่างเดียวก็ได้ (ไม่เปิด `pxh>`)

Build, ทดสอบ และรันแพ็กเกจตัวอย่างของ ROS 2:

```bash
./drone build
./drone test
./drone shell
ros2 launch drone_cv_starter monitor.launch.py
```

## คำสั่ง `./drone`

| คำสั่ง | การทำงาน |
|---|---|
| `./drone pull [args...]` | ดึงอิมเมจล่าสุดตามที่ตั้งค่าไว้ (`docker compose pull`) |
| `./drone up [args...]` | ตรวจสอบ Docker + NVIDIA runtime, เปิดสิทธิ์ X11 และสตาร์ต `yosh-drone-dev` |
| `./drone status` | แสดงค่าคอนฟิกปัจจุบันและสถานะ `docker compose ps -a` |
| `./drone logs [args...]` | ดู log ของคอนเทนเนอร์ (ค่าเริ่มต้น `--tail=100`) |
| `./drone px4 [options]` | รัน PX4 SITL + Gazebo Harmonic พร้อม prompt `pxh>` สำหรับพิมพ์คำสั่ง (`--vehicle <v>`, `--world <w>`, `--headless`, `--daemon`) |
| `./drone xrce [options]` | รัน `MicroXRCEAgent` แยกหน้าต่าง (`--port <p>`, `-v <level>`) |
| `./drone bridge [options]` | รัน `ros_gz_bridge` แยกหน้าต่าง (ดึง world/vehicle จาก PX4 อัตโนมัติ หรือระบุ `--world <w>`, `--vehicle <v>`) |
| `./drone qgc` | เปิด QGroundControl |
| `./drone sim [options]` | ทางลัดรันรวม `MicroXRCEAgent`, PX4 SITL และ `ros_gz_bridge` ในหน้าต่างเดียว (`--vehicle <v>`, `--world <w>`, `--headless`, `--qgc`) |
| `./drone build [args...]` | รัน `colcon build --symlink-install` ใน `/workspace/ros2_ws` |
| `./drone test [--host \| args...]` | รัน `colcon test` ในคอนเทนเนอร์ หรือรันชุดทดสอบฝั่งโฮสต์ (`--host`) |
| `./drone shell [cmd...]` | เปิด bash (หรือรันคำสั่ง) ใน `/workspace` พร้อม source ROS 2, `/opt/drone_ws`, `ros2_ws` และ `/opt/ai_venv` |
| `./drone doctor` | ตรวจสอบเครื่องโฮสต์และคอนเทนเนอร์ (GPU, CUDA, ORT, GUI, ROS 2, PX4, QGC) |
| `./drone reset [--build\|--sim\|--all]` | ล้างไฟล์ build (`ros2_ws/{build,install,log}`) และ/หรือสถานะ PX4 (`/tmp/px4_sitl_run`) |
| `./drone down [args...]` | หยุดและลบคอนเทนเนอร์ (`docker compose down`) |
| `./drone version` | แสดงเวอร์ชัน workspace และสรุปเวอร์ชันซอฟต์แวร์หลัก |
| `./drone help` | แสดงวิธีใช้งานคำสั่ง |

`./drone` จะพิมพ์คำสั่งจริงและส่งต่อไปยัง `docker compose` (service `drone`, container `${CONTAINER_NAME:-yosh-drone-dev}`) จึงใช้งาน `docker compose` และ `.devcontainer/` ได้โดยตรง

## เวอร์ชันซอฟต์แวร์หลัก (`v0.1.1`)

| ส่วนประกอบ | เวอร์ชัน / รายละเอียด |
|---|---|
| ระบบปฏิบัติการในคอนเทนเนอร์ | Ubuntu 24.04 LTS (Noble) |
| CUDA / PyTorch | `nvidia/cuda:13.0.3-cudnn-devel-ubuntu24.04` + `torch==2.14.1+cu130`, `torchvision==0.29.1+cu130` |
| ROS 2 | Jazzy (`desktop`, `ros-gz`, `cv-bridge`, `image-transport`, `vision-msgs`) |
| ตัวจำลอง | Gazebo Harmonic (`gz-sim8`) |
| PX4 Autopilot | `v1.18.0` (คอมไพล์ `px4_sitl_default` ไว้ที่ `/opt/PX4-Autopilot`) |
| `px4_msgs` | `release/1.18` (คอมไพล์ไว้ที่ `/opt/drone_ws`) |
| Micro-XRCE-DDS-Agent | `v2.4.3` (เข้ากันได้กับ v2 client ค่าเริ่มต้นของ PX4 `v1.18.0`) |
| QGroundControl | `v5.1.5` (แตกไฟล์ Qt6 AppImage ไว้ที่ `/opt/qgc`) |
| Python AI/CV (`/opt/ai_venv`) | `ultralytics==8.4.244`, `onnxruntime-gpu==1.32.0`, `opencv-python-headless==4.11.0.86`, `scipy==1.17.1`, `matplotlib==3.11.2`, `numpy>=1.26.4,<2` |
| อิมเมจบน Registry | `ghcr.io/yosh-enki/yosh-drone-cv:jazzy-cuda` / `ghcr.io/yosh-enki/yosh-drone-base:jazzy-cuda` |

## โครงสร้างโปรเจกต์และ Topics ที่เชื่อมต่อไว้

| โฟลเดอร์ | หน้าที่ |
|---|---|
| `ros2_ws/` | ROS 2 overlay workspace ของผู้ใช้ (`/workspace/ros2_ws`) มี [`drone_cv_starter`](ros2_ws/src/drone_cv_starter/README.md) |
| `sim/` | ไฟล์ world (`cv_arena.sdf`) และโมเดล Gazebo ใน `GZ_SIM_RESOURCE_PATH` ([`sim/README.md`](sim/README.md)) |
| `ai/` | โฟลเดอร์ `weights/` และ `datasets/` (ถูก gitignore ไว้) เข้าถึงผ่าน `$DRONE_AI_DIR` ([`ai/README.md`](ai/README.md)) |
| `.devcontainer/` | ตั้งค่า VS Code Dev Containers โดยใช้ [`compose.yaml`](compose.yaml) |
| `docker/` | `Dockerfile.base`, `Dockerfile.cv`, entrypoint, สคริปต์รันในคอนเทนเนอร์ และ `ros_gz_bridge.yaml` |
| `scripts/` | สคริปต์ติดตั้งเครื่องโฮสต์ (`setup-host.sh`), ไลบรารีร่วม (`lib/common.sh`), build (`build-images.sh`) และ push (`push-images.sh`) |
| `tests/` | ชุดทดสอบฝั่งโฮสต์สำหรับ CLI และสคริปต์ (`test_cli_and_scripts.sh`) |
| `docs/` | คู่มือเจาะลึกเรื่องการติดตั้ง, สถาปัตยกรรม, เวอร์ชัน, การแก้ปัญหา และการออก release |

| ROS 2 Topic | ชนิดข้อความ | คำอธิบาย |
|---|---|---|
| `/drone/camera/image_raw` | `sensor_msgs/msg/Image` | ภาพกล้อง RGB จากโดรนจำลอง (IMX214) |
| `/drone/camera/depth` | `sensor_msgs/msg/Image` | ภาพความลึกจากกล้อง Depth (StereoOV7251) |
| `/drone/camera/points` | `sensor_msgs/msg/PointCloud2` | ข้อมูล Point Cloud จากกล้อง Depth |
| `/drone/camera/camera_info` | `sensor_msgs/msg/CameraInfo` | ข้อมูล calibration ของกล้อง |
| `/clock` | `rosgraph_msgs/msg/Clock` | นาฬิกาของ Gazebo |
| `/fmu/out/vehicle_local_position` | `px4_msgs/msg/VehicleLocalPosition` | ตำแหน่งโดรนแบบ local จาก PX4 ผ่าน Micro-XRCE-DDS |
| `/drone/camera/debug_image` | `sensor_msgs/msg/Image` | ภาพ debug overlay จาก `drone_cv_starter` |

## เอกสารและมาตรฐาน Open-Source

| เอกสาร | รายละเอียด |
|---|---|
| [Getting Started](docs/getting-started.md) | ขั้นตอนติดตั้ง, Dev Containers, การสร้างแพ็กเกจ ROS 2 และคำสั่ง `./drone` |
| [Architecture](docs/architecture.md) | โครงสร้างอิมเมจ 2 ชั้น, การซิงก์ UID/GID + DRI, `/opt/ai_venv` และ `ros_gz_bridge` |
| [Stack & Versions](docs/stack-and-versions.md) | เหตุผลการตรึงเวอร์ชัน และสูตร build สำหรับ CUDA 12.8 / การ์ดจอ Pascal |
| [Troubleshooting](docs/troubleshooting.md) | แก้ปัญหา Wayland/X11 GUI, สิทธิ์ DRI, ไดรเวอร์ CUDA, `ROS_DOMAIN_ID` และต่อฮาร์ดแวร์จริง |
| [Releasing](docs/releasing.md) | ขั้นตอน build, tag, smoke-test และ push อิมเมจสำหรับผู้ดูแลโปรเจกต์ |
| [Contributing](CONTRIBUTING.md) | ชุดทดสอบที่ต้องรันก่อน PR, มาตรฐานโค้ด และข้อกำหนดการอัปเกรด stack |
| [Changelog](CHANGELOG.md) | ประวัติการเปลี่ยนแปลง (`0.1.1`) |
| [Security Policy](SECURITY.md) · [Code of Conduct](CODE_OF_CONDUCT.md) · [License](LICENSE) | นโยบายความปลอดภัย, แนวปฏิบัติชุมชน และ MIT License |
