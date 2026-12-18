from glob import glob
import os

from setuptools import find_packages, setup

package_name = 'drone_cv_starter'

setup(
    name=package_name,
    version='0.1.1',
    packages=find_packages(exclude=['test']),
    data_files=[
        ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
        ('share/' + package_name, ['package.xml']),
        (os.path.join('share', package_name, 'launch'), glob('launch/*.launch.py')),
    ],
    install_requires=['setuptools'],
    zip_safe=True,
    maintainer='YOTSAWORN SONGKHOT',
    maintainer_email='307042040+yosh-enki@users.noreply.github.com',
    description='Beginner-friendly ROS 2 Jazzy CV/AI and PX4 telemetry starter package.',
    license='MIT',
    tests_require=['pytest'],
    entry_points={
        'console_scripts': [
            'camera_monitor = drone_cv_starter.camera_monitor:main',
        ],
    },
)
