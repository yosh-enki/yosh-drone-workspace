"""Unit tests for pure Python helpers in drone_cv_starter.

Runs cleanly on the host machine with standard library `unittest` (and with
`pytest` inside the ROS 2 container) without requiring `rclpy` or `cv_bridge`.
"""

from __future__ import annotations

import math
from pathlib import Path
import sys
import types
import unittest

# Ensure the package is importable when running `python3 -m unittest` directly
# from the repository root or package directory without `colcon build`.
PACKAGE_ROOT = Path(__file__).resolve().parents[1]
if str(PACKAGE_ROOT) not in sys.path:
    sys.path.insert(0, str(PACKAGE_ROOT))

from drone_cv_starter.helpers import (  # noqa: E402
    FpsTracker,
    FrameStats,
    detect_compute_device,
    draw_debug_overlay,
    format_px4_position,
    format_status_line,
    summarize_frame_shape,
)


class TestFpsTracker(unittest.TestCase):
    def test_initial_state_and_single_frame(self) -> None:
        tracker = FpsTracker(window_size=5)
        self.assertEqual(tracker.frame_count, 0)
        self.assertEqual(tracker.fps, 0.0)

        fps = tracker.tick(10.0)
        self.assertEqual(tracker.frame_count, 1)
        self.assertEqual(fps, 0.0)

    def test_steady_30_fps_and_sliding_window(self) -> None:
        tracker = FpsTracker(window_size=4)
        timestamps = [0.0, 1 / 30, 2 / 30, 3 / 30, 4 / 30, 5 / 30]
        fps = 0.0
        for ts in timestamps:
            fps = tracker.tick(ts)

        self.assertEqual(tracker.frame_count, 6)
        self.assertAlmostEqual(fps, 30.0, places=4)

        # Slow down to 10 FPS — once the 4-frame window rolls over, FPS updates.
        last = timestamps[-1]
        for step in range(1, 5):
            fps = tracker.tick(last + step * 0.1)
        self.assertAlmostEqual(fps, 10.0, places=4)

    def test_non_monotonic_and_zero_delta_safety(self) -> None:
        tracker = FpsTracker(window_size=5)
        tracker.tick(5.0)
        self.assertEqual(tracker.tick(5.0), 0.0)
        # Backward timestamp resets the window cleanly instead of returning negative FPS.
        self.assertEqual(tracker.tick(4.0), 0.0)
        self.assertAlmostEqual(tracker.tick(4.5), 2.0, places=4)

    def test_invalid_window_size_and_reset(self) -> None:
        with self.assertRaises(ValueError):
            FpsTracker(window_size=1)

        tracker = FpsTracker(window_size=3)
        tracker.tick(1.0)
        tracker.tick(2.0)
        tracker.reset()
        self.assertEqual(tracker.frame_count, 0)
        self.assertEqual(tracker.fps, 0.0)


class TestFrameStatsAndFormatting(unittest.TestCase):
    def test_summarize_frame_shape_3d_and_2d(self) -> None:
        bgr = summarize_frame_shape((480, 640, 3), encoding='bgr8')
        self.assertEqual(bgr, FrameStats(width=640, height=480, channels=3, encoding='bgr8'))
        self.assertEqual(bgr.resolution_str, '640x480')

        gray = summarize_frame_shape((720, 1280), encoding='mono8')
        self.assertEqual(gray, FrameStats(width=1280, height=720, channels=1, encoding='mono8'))

    def test_summarize_frame_shape_rejects_invalid_inputs(self) -> None:
        with self.assertRaises(ValueError):
            summarize_frame_shape((640,))
        with self.assertRaises(ValueError):
            summarize_frame_shape((0, 640, 3))

    def test_format_px4_position(self) -> None:
        self.assertEqual(
            format_px4_position(1.234, -2.5, -5.0),
            'PX4 NED=(1.23, -2.50, -5.00)m',
        )
        self.assertEqual(
            format_px4_position(0.0, 0.0, 0.0, xy_valid=False, z_valid=True),
            'PX4 NED=(0.00, 0.00, 0.00)m [xy_invalid]',
        )
        self.assertEqual(
            format_px4_position(math.nan, 0.0, 0.0),
            'PX4 NED=(nan)',
        )

    def test_format_status_line(self) -> None:
        stats = FrameStats(width=640, height=480, channels=3, encoding='bgr8')
        line = format_status_line(
            stats=stats,
            fps=29.96,
            position_text='PX4 NED=(1.00, 2.00, -3.00)m',
            device_label='CUDA:RTX 4050',
        )
        self.assertEqual(
            line,
            '640x480 (3ch, bgr8) | 30.0 FPS | PX4 NED=(1.00, 2.00, -3.00)m | CUDA:RTX 4050',
        )


class TestComputeDeviceAndOverlay(unittest.TestCase):
    def test_detect_compute_device_cuda_available(self) -> None:
        fake_torch = types.SimpleNamespace(
            version=types.SimpleNamespace(cuda='12.8'),
            cuda=types.SimpleNamespace(
                is_available=lambda: True,
                get_device_name=lambda idx: 'NVIDIA GeForce RTX 4050 Laptop GPU',
            ),
        )
        info = detect_compute_device(torch_module=fake_torch)
        self.assertTrue(info.cuda_available)
        self.assertEqual(info.device_name, 'NVIDIA GeForce RTX 4050 Laptop GPU')
        self.assertEqual(info.cuda_version, '12.8')
        self.assertIn('CUDA 12.8', info.summary)

    def test_detect_compute_device_cpu_only(self) -> None:
        fake_torch = types.SimpleNamespace(
            version=types.SimpleNamespace(cuda=None),
            cuda=types.SimpleNamespace(
                is_available=lambda: False,
                get_device_name=lambda idx: '',
            ),
        )
        info = detect_compute_device(torch_module=fake_torch)
        self.assertFalse(info.cuda_available)
        self.assertEqual(info.device_name, 'CPU')
        self.assertIn('CPU', info.summary)

    def test_draw_debug_overlay_calls_cv2_without_mutating_source(self) -> None:
        calls: list[tuple[str, tuple]] = []

        class FakeFrame:
            shape = (480, 640, 3)

            def __init__(self, tag: str = 'orig') -> None:
                self.tag = tag

            def copy(self) -> 'FakeFrame':
                return FakeFrame(tag='copy')

        fake_cv2 = types.SimpleNamespace(
            FONT_HERSHEY_SIMPLEX=0,
            LINE_AA=16,
            rectangle=lambda img, pt1, pt2, color, thickness: calls.append(
                ('rectangle', (img.tag, pt1, pt2, color, thickness))
            ),
            putText=lambda img, text, org, font, scale, color, thickness, line_type: calls.append(
                ('putText', (img.tag, text, org))
            ),
        )

        src = FakeFrame()
        out = draw_debug_overlay(src, ['line 1', 'line 2'], cv2_module=fake_cv2)

        self.assertIsNot(out, src)
        self.assertEqual(out.tag, 'copy')
        self.assertEqual(len(calls), 3)
        self.assertEqual(calls[0][0], 'rectangle')
        self.assertEqual(calls[1][1][1], 'line 1')
        self.assertEqual(calls[2][1][1], 'line 2')


if __name__ == '__main__':
    unittest.main()
