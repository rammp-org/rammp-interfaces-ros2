cmake_minimum_required(VERSION 3.8)
project(rammp_base_interfaces)
find_package(ament_cmake REQUIRED)
find_package(rosidl_default_generators REQUIRED)
find_package(geometry_msgs REQUIRED)
rosidl_generate_interfaces(${PROJECT_NAME}
  "msg/MibStatus.msg"
  "msg/SeatState.msg"
  "msg/DriveCommand.msg"
  "msg/SeatCommand.msg"
  "msg/TwistSetpoint.msg"
  "msg/PoseSetpoint.msg"
  DEPENDENCIES geometry_msgs)
ament_package()
