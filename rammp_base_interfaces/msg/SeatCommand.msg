# Ask the MIB (the base board) to move the seat on one axis to an absolute target. Any node
# may send it: the joystick and the Jetson both do. The target is the same quantity, in the
# same unit and sign, as the matching SeatState field, so a sender can command the pose it
# reads back in MibStatus.seat_state.
#
# The MIB decides. It takes a seat request only in IDLE with the e-stop clear and no firmware
# update running: a Jetson in AUTONOMOUS or SHARED sends DriveCommand DISABLE first. Today
# only AXIS_ELEVATION moves the chair: the MIB solves a level seat at that height and moves
# the main and rear legs together. It refuses a height outside its calibrated range, one a
# level seat cannot reach, and any request while the legs are busy; nothing is queued. The
# other axes are accepted but not driven yet. MibStatus.seat_state is the answer: the move
# is done when it shows the target. A refused or lost request leaves the seat where it is.
# The link is best-effort and the MIB drops what arrives before it has matched a new
# publisher (a few seconds after it starts), so repeat the request, about 1 Hz, until
# MibStatus shows the target or the request is plainly refused; a repeat while the legs
# move is refused and harmless. Publish best_effort.
#
# Mirrors rammp::SeatCommand in rammp-org/rammp-rtps (messages/joystick_message.hpp), field
# for field and in wire order; not the source of truth. Do not reorder, insert or retype
# fields.

# axis values (rammp::SeatAxis), each with the unit and meaning of its SeatState field
uint8 AXIS_FRONT_BACK_TILT = 0  # deg, positive: front up (tilted back)
uint8 AXIS_LATERAL_TILT = 1     # deg, positive: left side up
uint8 AXIS_ELEVATION = 2        # mm, base URDF root-link origin above the ground
uint8 AXIS_TRANSLATION = 3      # mm, fore/aft carriage travel from the URDF's zero

uint8   axis    # one of AXIS_*
float32 target  # absolute, in the axis' unit
