"""Starter ROS 2 Jazzy node for drone camera monitoring + PX4 telemetry.

Subscribes to:
  - RGB camera (`sensor_msgs/msg/Image`, default `/drone/camera/image_raw`)
  - PX4 local position (`px4_msgs/msg/VehicleLocalPosition`, default `/fmu/out/vehicle_local_position`)

Publishes (optional, enabled by default):
  - Annotated debug image (`sensor_msgs/msg/Image`, default `/drone/camera/debug_image`)

Example usage inside the container:
  ros2 run drone_cv_starter camera_monitor
  ros2 run drone_cv_starter camera_monitor --ros-args -p show_preview:=true
  ros2 launch drone_cv_starter monitor.launch.py show_preview:=false
"""

from __future__ import annotations

import os
import time
from typing import Sequence

import cv2
from cv_bridge import CvBridge, CvBridgeError
from px4_msgs.msg import VehicleLocalPosition
import rclpy
from rclpy.node import Node
from rclpy.qos import (
    DurabilityPolicy,
    HistoryPolicy,
    QoSProfile,
    ReliabilityPolicy,
    qos_profile_sensor_data,
)
from sensor_msgs.msg import Image

from drone_cv_starter.helpers import (
    FpsTracker,
    detect_compute_device,
    draw_debug_overlay,
    format_px4_position,
    format_status_line,
    summarize_frame_shape,
)


def build_px4_qos_profile() -> QoSProfile:
    """Return the QoS profile expected by PX4 uXRCE-DDS topics."""
    return QoSProfile(
        reliability=ReliabilityPolicy.BEST_EFFORT,
        durability=DurabilityPolicy.TRANSIENT_LOCAL,
        history=HistoryPolicy.KEEP_LAST,
        depth=1,
    )


class CameraMonitorNode(Node):
    """Minimal CV + PX4 starter node meant to be copied and extended."""

    WINDOW_TITLE = 'drone_cv_starter - Camera Monitor'

    def __init__(self) -> None:
        super().__init__('camera_monitor')

        # Declare beginner-friendly ROS 2 parameters.
        self.declare_parameter('image_topic', '/drone/camera/image_raw')
        self.declare_parameter('px4_pos_topic', '/fmu/out/vehicle_local_position')
        self.declare_parameter('debug_image_topic', '/drone/camera/debug_image')
        self.declare_parameter('show_preview', False)
        self.declare_parameter('publish_debug_image', True)
        self.declare_parameter('log_interval_sec', 2.0)

        self._image_topic = str(self.get_parameter('image_topic').value)
        self._px4_pos_topic = str(self.get_parameter('px4_pos_topic').value)
        self._debug_image_topic = str(self.get_parameter('debug_image_topic').value)
        self._show_preview = bool(self.get_parameter('show_preview').value)
        self._publish_debug_image = bool(self.get_parameter('publish_debug_image').value)
        self._log_interval_sec = max(0.1, float(self.get_parameter('log_interval_sec').value))

        self._bridge = CvBridge()
        self._fps_tracker = FpsTracker(window_size=30)
        self._last_image_log_time = 0.0
        self._last_px4_log_time = 0.0
        self._px4_connected = False
        self._latest_px4_text = 'PX4 NED=(waiting...)'
        self._preview_window_opened = False

        # Verify CUDA / PyTorch device availability on startup.
        self._device_info = detect_compute_device()
        self._ai_dir = os.environ.get('DRONE_AI_DIR', '/workspace/ai')

        self.get_logger().info(f'Compute device: {self._device_info.summary}')
        self.get_logger().info(f'AI assets dir (DRONE_AI_DIR): {self._ai_dir}')
        self.get_logger().info(
            f'Subscribing to camera={self._image_topic} | px4={self._px4_pos_topic} '
            f'| show_preview={self._show_preview} | publish_debug_image={self._publish_debug_image}'
        )

        # Subscribe to RGB camera with sensor-data QoS (best-effort, volatile).
        self._image_sub = self.create_subscription(
            Image,
            self._image_topic,
            self._on_image,
            qos_profile_sensor_data,
        )

        # Subscribe to PX4 local position with PX4-compatible QoS.
        self._px4_pos_sub = self.create_subscription(
            VehicleLocalPosition,
            self._px4_pos_topic,
            self._on_px4_position,
            build_px4_qos_profile(),
        )

        # Optional debug image publisher (works even in headless sessions via RViz2/rqt).
        self._debug_pub = None
        if self._publish_debug_image:
            self._debug_pub = self.create_publisher(
                Image,
                self._debug_image_topic,
                qos_profile_sensor_data,
            )
            self.get_logger().info(
                f'Publishing annotated debug frames on {self._debug_image_topic}'
            )

    def _on_px4_position(self, msg: VehicleLocalPosition) -> None:
        """Handle incoming PX4 VehicleLocalPosition messages (NED frame, meters)."""
        self._latest_px4_text = format_px4_position(
            x=float(msg.x),
            y=float(msg.y),
            z=float(msg.z),
            xy_valid=bool(msg.xy_valid),
            z_valid=bool(msg.z_valid),
        )

        now = time.monotonic()
        if not self._px4_connected:
            self._px4_connected = True
            self.get_logger().info(
                f'PX4 uXRCE-DDS telemetry connected on {self._px4_pos_topic}: '
                f'{self._latest_px4_text}'
            )
            self._last_px4_log_time = now
            return

        # If camera frames are not arriving yet, still log PX4 telemetry periodically.
        if (
            self._fps_tracker.frame_count == 0
            and (now - self._last_px4_log_time) >= self._log_interval_sec
        ):
            self.get_logger().info(self._latest_px4_text)
            self._last_px4_log_time = now

    def _on_image(self, msg: Image) -> None:
        """Convert incoming ROS Image to OpenCV BGR, log stats, and publish/display."""
        try:
            frame = self._bridge.imgmsg_to_cv2(msg, desired_encoding='bgr8')
        except CvBridgeError as exc:
            self.get_logger().error(f'cv_bridge conversion failed: {exc}')
            return

        fps = self._fps_tracker.tick()
        stats = summarize_frame_shape(frame.shape, encoding=msg.encoding or 'bgr8')
        device_label = (
            f'CUDA:{self._device_info.device_name}'
            if self._device_info.cuda_available
            else 'CPU'
        )

        now = time.monotonic()
        if (
            self._fps_tracker.frame_count == 1
            or (now - self._last_image_log_time) >= self._log_interval_sec
        ):
            status_line = format_status_line(
                stats=stats,
                fps=fps,
                position_text=self._latest_px4_text,
                device_label=device_label,
            )
            self.get_logger().info(f'Frame #{self._fps_tracker.frame_count}: {status_line}')
            self._last_image_log_time = now

        if not self._publish_debug_image and not self._show_preview:
            return

        overlay_lines = [
            f'CAM {stats.resolution_str} | {fps:.1f} FPS | {device_label}',
            self._latest_px4_text,
        ]
        annotated = draw_debug_overlay(frame, overlay_lines, cv2_module=cv2)

        if self._debug_pub is not None:
            debug_msg = self._bridge.cv2_to_imgmsg(annotated, encoding='bgr8')
            debug_msg.header = msg.header
            self._debug_pub.publish(debug_msg)

        if self._show_preview:
            try:
                cv2.imshow(self.WINDOW_TITLE, annotated)
                cv2.waitKey(1)
                self._preview_window_opened = True
            except cv2.error as exc:
                self._show_preview = False
                self.get_logger().warn(
                    f'OpenCV GUI preview unavailable ({exc}); disabling show_preview. '
                    f'View {self._debug_image_topic} in RViz2 or rqt_image_view instead.'
                )

    def cleanup(self) -> None:
        """Close any OpenCV preview windows cleanly on shutdown."""
        if self._preview_window_opened:
            try:
                cv2.destroyAllWindows()
            except cv2.error:
                pass
            self._preview_window_opened = False


def main(args: Sequence[str] | None = None) -> None:
    rclpy.init(args=args)
    node = CameraMonitorNode()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        node.cleanup()
        node.destroy_node()
        if rclpy.ok():
            rclpy.shutdown()


if __name__ == '__main__':
    main()
