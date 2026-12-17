# AI / CV Assets (`ai/`)

Store your model weights and sample datasets here. This directory is mounted inside the container at `/workspace/ai` and exposed via the environment variable:

```text
DRONE_AI_DIR=/workspace/ai
```

## Directory Layout

- `ai/weights/` — Pre-trained or fine-tuned model weights (`.pt`, `.onnx`, `.engine`, etc.).
- `ai/datasets/` — Sample images, videos, calibration files, or recorded ROS 2 bags.

> **Git hygiene:** Files placed inside `ai/weights/` and `ai/datasets/` are `.gitignore`d (except `.gitkeep`) so large binary artifacts are not accidentally committed to Git.

## Loading Weights in Python / ROS 2 Nodes

Use `DRONE_AI_DIR` so your code works identically from any working directory inside the container:

```python
import os
from pathlib import Path

ai_dir = Path(os.environ.get("DRONE_AI_DIR", "/workspace/ai"))
weights_path = ai_dir / "weights" / "yolov8n.pt"
```

### PyTorch / Ultralytics Example

```python
from ultralytics import YOLO

model = YOLO(str(weights_path))
results = model(frame, device=0)  # GPU 0 via CUDA
```

### ONNX Runtime GPU Example

```python
import onnxruntime as ort

session = ort.InferenceSession(
    str(ai_dir / "weights" / "detector.onnx"),
    providers=["CUDAExecutionProvider", "CPUExecutionProvider"],
)
```
