"""ROS 2 Jazzy launch file for the drone_cv_starter camera_monitor node."""

from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument
from launch.substitutions import LaunchConfiguration
from launch_ros.actions import Node
from launch_ros.parameter_descriptions import ParameterValue


def generate_launch_description() -> LaunchDescription:
    image_topic_arg = DeclareLaunchArgument(
        'image_topic',
        default_value='/drone/camera/image_raw',
        description='ROS 2 RGB camera image topic to monitor.',
    )
    px4_pos_topic_arg = DeclareLaunchArgument(
        'px4_pos_topic',
        default_value='/fmu/out/vehicle_local_position',
        description='PX4 VehicleLocalPosition telemetry topic.',
    )
    debug_image_topic_arg = DeclareLaunchArgument(
        'debug_image_topic',
        default_value='/drone/camera/debug_image',
        description='Output topic for annotated debug images.',
    )
    show_preview_arg = DeclareLaunchArgument(
        'show_preview',
        default_value='false',
        description='Open an OpenCV GUI preview window (keep false for headless runs).',
    )
    publish_debug_image_arg = DeclareLaunchArgument(
        'publish_debug_image',
        default_value='true',
        description='Publish annotated debug images to debug_image_topic.',
    )
    log_interval_sec_arg = DeclareLaunchArgument(
        'log_interval_sec',
        default_value='2.0',
        description='Interval in seconds between periodic status log messages.',
    )

    camera_monitor_node = Node(
        package='drone_cv_starter',
        executable='camera_monitor',
        name='camera_monitor',
        output='screen',
        parameters=[
            {
                'image_topic': LaunchConfiguration('image_topic'),
                'px4_pos_topic': LaunchConfiguration('px4_pos_topic'),
                'debug_image_topic': LaunchConfiguration('debug_image_topic'),
                'show_preview': ParameterValue(
                    LaunchConfiguration('show_preview'), value_type=bool
                ),
                'publish_debug_image': ParameterValue(
                    LaunchConfiguration('publish_debug_image'), value_type=bool
                ),
                'log_interval_sec': ParameterValue(
                    LaunchConfiguration('log_interval_sec'), value_type=float
                ),
            }
        ],
    )

    return LaunchDescription(
        [
            image_topic_arg,
            px4_pos_topic_arg,
            debug_image_topic_arg,
            show_preview_arg,
            publish_debug_image_arg,
            log_interval_sec_arg,
            camera_monitor_node,
        ]
    )
