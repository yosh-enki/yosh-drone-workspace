"""Pure Python helper utilities for drone_cv_starter.

Kept free of ROS 2 (`rclpy`, `cv_bridge`, `px4_msgs`) imports so these helpers
can be unit-tested directly on a host machine without ROS 2 installed.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass
import math
import time
from typing import Any, Callable, Sequence


@dataclass(frozen=True)
class FrameStats:
    """Basic dimensions and encoding summary of a single image frame."""

    width: int
    height: int
    channels: int
    encoding: str = 'bgr8'

    @property
    def resolution_str(self) -> str:
        return f'{self.width}x{self.height}'


@dataclass(frozen=True)
class ComputeDeviceInfo:
    """Summary of PyTorch CUDA availability on the current machine."""

    cuda_available: bool
    device_name: str
    cuda_version: str | None
    summary: str


class FpsTracker:
    """Tracks smoothed frame rate over a sliding window of frame timestamps."""

    def __init__(
        self,
        window_size: int = 30,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        if window_size < 2:
            raise ValueError('window_size must be at least 2')
        self._window_size = window_size
        self._clock = clock
        self._timestamps: deque[float] = deque(maxlen=window_size)
        self._frame_count = 0

    @property
    def frame_count(self) -> int:
        return self._frame_count

    def tick(self, timestamp: float | None = None) -> float:
        """Record a new frame arrival and return the current smoothed FPS."""
        now = self._clock() if timestamp is None else float(timestamp)
        if self._timestamps and now < self._timestamps[-1]:
            # Clock moved backwards or out-of-order timestamp: reset sliding window.
            self._timestamps.clear()
        self._timestamps.append(now)
        self._frame_count += 1
        return self.fps

    @property
    def fps(self) -> float:
        """Return frames per second over the current sliding window."""
        if len(self._timestamps) < 2:
            return 0.0
        elapsed = self._timestamps[-1] - self._timestamps[0]
        if elapsed <= 0.0:
            return 0.0
        return (len(self._timestamps) - 1) / elapsed

    def reset(self) -> None:
        """Clear recorded timestamps and frame count."""
        self._timestamps.clear()
        self._frame_count = 0


def summarize_frame_shape(
    shape: Sequence[int],
    encoding: str = 'bgr8',
) -> FrameStats:
    """Extract width, height, and channels from a NumPy/OpenCV image shape."""
    if len(shape) == 2:
        height, width = int(shape[0]), int(shape[1])
        channels = 1
    elif len(shape) == 3:
        height, width, channels = int(shape[0]), int(shape[1]), int(shape[2])
    else:
        raise ValueError(
            f'Expected a 2D or 3D image shape (H, W[, C]), got {tuple(shape)!r}'
        )

    if height <= 0 or width <= 0 or channels <= 0:
        raise ValueError(
            f'Image dimensions must be positive, got {tuple(shape)!r}'
        )

    return FrameStats(
        width=width,
        height=height,
        channels=channels,
        encoding=encoding,
    )


def format_px4_position(
    x: float,
    y: float,
    z: float,
    xy_valid: bool = True,
    z_valid: bool = True,
) -> str:
    """Format a PX4 VehicleLocalPosition NED tuple cleanly for logs/overlays."""
    if not (math.isfinite(x) and math.isfinite(y) and math.isfinite(z)):
        return 'PX4 NED=(nan)'

    validity_notes: list[str] = []
    if not xy_valid:
        validity_notes.append('xy_invalid')
    if not z_valid:
        validity_notes.append('z_invalid')

    suffix = f' [{", ".join(validity_notes)}]' if validity_notes else ''
    return f'PX4 NED=({x:.2f}, {y:.2f}, {z:.2f})m{suffix}'


def format_status_line(
    stats: FrameStats,
    fps: float,
    position_text: str | None = None,
    device_label: str | None = None,
) -> str:
    """Build a concise single-line summary for console logging."""
    parts = [
        f'{stats.resolution_str} ({stats.channels}ch, {stats.encoding})',
        f'{fps:.1f} FPS',
    ]
    if position_text:
        parts.append(position_text)
    if device_label:
        parts.append(device_label)
    return ' | '.join(parts)


def detect_compute_device(torch_module: Any | None = None) -> ComputeDeviceInfo:
    """Inspect PyTorch CUDA availability without crashing if torch is absent."""
    torch_mod = torch_module
    if torch_mod is None:
        try:
            import torch as torch_mod  # type: ignore[no-redef]
        except ImportError:
            return ComputeDeviceInfo(
                cuda_available=False,
                device_name='N/A',
                cuda_version=None,
                summary='PyTorch not installed (CPU/OpenCV only)',
            )

    cuda_version = getattr(getattr(torch_mod, 'version', None), 'cuda', None)
    if torch_mod.cuda.is_available():
        device_name = str(torch_mod.cuda.get_device_name(0))
        version_suffix = f' (CUDA {cuda_version})' if cuda_version else ''
        return ComputeDeviceInfo(
            cuda_available=True,
            device_name=device_name,
            cuda_version=cuda_version,
            summary=f'CUDA ready: {device_name}{version_suffix}',
        )

    return ComputeDeviceInfo(
        cuda_available=False,
        device_name='CPU',
        cuda_version=cuda_version,
        summary='PyTorch running on CPU (CUDA not available)',
    )


def draw_debug_overlay(
    frame: Any,
    lines: Sequence[str],
    cv2_module: Any | None = None,
) -> Any:
    """Return a copy of `frame` with a readable top-left HUD banner drawn on it.

    If OpenCV (`cv2`) is unavailable or `lines` is empty, returns a copy (if
    supported) or the original frame unchanged.
    """
    output = frame.copy() if hasattr(frame, 'copy') else frame
    if not lines:
        return output

    cv2_mod = cv2_module
    if cv2_mod is None:
        try:
            import cv2 as cv2_mod  # type: ignore[no-redef]
        except ImportError:
            return output

    font = cv2_mod.FONT_HERSHEY_SIMPLEX
    font_scale = 0.55
    thickness = 1
    line_height = 24
    padding = 10

    banner_height = padding * 2 + line_height * len(lines)
    frame_width = int(output.shape[1]) if hasattr(output, 'shape') and len(output.shape) >= 2 else 640

    # Solid dark banner across the top of the debug image for crisp readability.
    cv2_mod.rectangle(
        output,
        (0, 0),
        (frame_width, banner_height),
        (20, 20, 20),
        -1,
    )

    for idx, text in enumerate(lines):
        y_pos = padding + (idx + 1) * line_height - 6
        cv2_mod.putText(
            output,
            text,
            (padding, y_pos),
            font,
            font_scale,
            (0, 255, 180),
            thickness,
            cv2_mod.LINE_AA,
        )

    return output
