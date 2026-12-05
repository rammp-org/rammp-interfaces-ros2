# The seat's pose, as the MIB (the base board) last measured it. Nested in MibStatus,
# which is how it reaches ROS 2; there is no topic of its own.
#
# Mirrors rammp::SeatState in rammp-org/rammp-rtps (messages/mib_message.hpp), field for
# field and in wire order; not the source of truth. Whole units: degrees and millimetres.
#
# The seat rides on the chassis, so this is the chassis's pose over the ground, measured
# from the leg encoders. "The chassis" is the base URDF's root link (the rammp base frame:
# x forward, y left, z up); "the ground" is the flat plane under the main wheels and the
# rear caster. The arm is mounted on the chassis, so this places it as well.
float32 front_back_tilt   # deg, the chassis's pitch over the ground; positive: front up (tilted back)
float32 lateral_tilt      # deg, the chassis's roll over the ground; positive: left side up
float32 elevation         # mm, height of the base URDF's root-link origin above the ground (not the seat cushion)
float32 translation       # mm, fore/aft carriage travel from the URDF's zero, both sides
