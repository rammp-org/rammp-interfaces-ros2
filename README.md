# rammp-interfaces-ros2

The ROS 2 contracts for talking to RAMMP robots. One repo, one version, several
packages — a consumer depends on the surface it uses, not on all of them.

| package | what it covers |
| --- | --- |
| `rammp_common_interfaces` | what no single subsystem owns: emergency stop, and the arbitration protocol for taking control of a resource |
| `rammp_peripheral_interfaces` | optional add-on devices broadcasting their input for any consumer: the joystick |
| `rammp_arm_interfaces` | commanding and observing an arm: trajectories, planned moves and the planner's collision world, setpoint streaming, the gripper |
| `rammp_base_interfaces` | observing and commanding the mobile base: the MIB's status, seat state, velocity and pose setpoints |
| `rammp_orchestrator_interfaces` | the contract between the Orchestrator and any capability engine: manifest registration (object-bound or system-level, e.g. error recovery), object selection, action execution with progress/result, intent delegation between engines, and World State read/write |
| `rammp_perception_interfaces` | what perception sees: detected objects with masks (`ObjectDetections`, the one detection message every perception node publishes), one-shot detection, tracking sessions |
| `rammp_ui_bridge_interfaces` | the contract an active capability engine uses to ask the UI bridge directly for user input -- a button choice, an object tap on the engine's own overlay camera stream, or both -- bypassing the Orchestrator entirely |

### Where the line between them is

A type belongs in `rammp_common_interfaces` when its contract is complete
**without knowing what is being controlled**. E-stop qualifies: it is a broadcast
about the whole robot. Arbitration qualifies: a token, an owner and a generation
mean the same thing whether the resource is an arm or a base, so the arm and the
base run separate arbitration servers speaking one protocol — and an operator
override tool needs one client, not one per subsystem.

Most of the arm's types would *also* survive that test read literally — a service
of strings and a token has nothing arm-shaped in its fields. That is why the test
is about the contract and not the field list. `OpenStream` is the case worth
naming: it looks generic, but it hands back `channels` that you must then publish
arm-shaped setpoints onto, so it is only meaningful alongside a setpoint
vocabulary. Trajectory following is the same — it is tuned to arm control modes.
Both stay in `rammp_arm_interfaces` until a second subsystem exists to show what,
if anything, they genuinely share. Guessing at that shape before there is a
consumer is how you ship a contract you cannot honour.

`rammp_orchestrator_interfaces` also passes the test, by a different route: its
types (`CapabilityManifest`, `ActionSpec`, `Intent`, `Progress`, `Result`, ...)
describe how the Orchestrator and an engine talk to each other, and that
conversation is identical whether the engine behind it drives an arm, a base, or
a microwave. The contract is complete without knowing what is being controlled —
it is, in fact, specifically the layer that lets the Orchestrator not know.

`rammp_ui_bridge_interfaces` is the same test applied to a different pair: its
actions/services (`RequestUserInput`, `UpdateUserInputPanel`,
`SetEngineOverlayVisible`) describe how an active engine and the UI bridge talk
to each other while soliciting mid-task user input or toggling the engine's
own camera overlay, and the Orchestrator is deliberately not a
party to that conversation at all — the UI bridge serves both, any engine
may call them, and nothing about the contract depends on which engine or
which capability is running. Keeping it out of `rammp_orchestrator_interfaces`
keeps that package's own contract honest: the Orchestrator genuinely has no
field, service, or type involved in this exchange to point to. Both
`EngineOverlayImage` and `RequestUserInput`/`UpdateUserInputPanel`/
`SetEngineOverlayVisible` reuse
`rammp_common_interfaces`'s token field directly (not by depending on that
package's types — the field is just `uint8[16] token`, same convention as
the arm/base setpoints) because they share the identical problem a hardware
resource does: more than one engine *could* call in, and only whoever
currently holds the bridge's own arbitration grant (`~/ui_control/*`, one
shared grant covering both the overlay topic and these three calls, since
both represent the one currently-active engine's exclusive right to talk to
the UI) should actually be heard. `RequestUserInput`'s goal intentionally
does *not* complete when the user taps a candidate object -- only a button
press or the engine's own cancel ends the goal -- because a tap is reported
as feedback instead, letting the engine react (e.g. call
`UpdateUserInputPanel` to reflect the new selection) without losing its
place in a possibly-repeated tap/re-tap sequence.

Setpoints are kept per subsystem. The arm's and the base's `TwistSetpoint` and
`PoseSetpoint` share a shape (a `geometry_msgs` payload plus a token) but are
separate types: the payload's frame and meaningful components are specific to each
subsystem and expected to diverge, and a shared type would make every base-only
change a major bump for the arm. The part they do share, the token protocol,
lives here. Locomanipulation follows the same rule: a whole-body controller is its
own contract (an end-effector target in a world frame), not a merge of the two
setpoints, and the shared piece it needs is atomic arbitration over the arm and
the base together.

## Everything shared lives here

Every interface shared between RAMMP modules belongs here, whichever subsystem
it describes. Install this one repo and you have every message needed to talk to
anything else on the robot — no hunting for which repo owns which type, and no
second pin to keep in step.

Carrying messages you never publish costs next to nothing. These packages depend
on nothing but `builtin_interfaces` and the standard message packages, so there
is no transitive dependency to inherit and nothing to conflict with; the price of
the messages you do not use is some generated headers and a library you never
link.

An interface is also a contract between two parties, so it should not live
inside either one. A package that ships the messages it implements forces every
consumer to depend on that implementation in order to speak to it, and makes the
contract's version whatever the implementation's happens to be.

## Versioning

Semantic versioning. Which bump a field change earns depends on **where the
field goes**, not just that one was added.

| change | bump |
| --- | --- |
| new message, service or action | **minor** |
| new field **appended at the end** with a default value | **minor** |
| comments, docs, whitespace | **patch** |
| a field added **anywhere but the end**, or appended without a default | **MAJOR** |
| a field removed, renamed or retyped | **MAJOR** |

**These rules hold only under Cyclone DDS**, which is what the RAMMP base image
runs. On another RMW the appended-field minor bump is not safe.

### Appending is safe, inserting is not

On Humble a subscriber matches a publisher on the **type name** and nothing
else. Type hashes (`RIHS01_…`) arrived in Iron; Humble has no `type_hash.h` and
no `RIHS` symbols in `librmw`. Two builds of the same type name connect even
when their fields differ.

Appending is safe because the deserialiser stops at the end of the payload and
leaves the trailing field as constructed — the declared default when there is
one, zero when there is not. That is why the default is what makes an appended
field a minor bump: without one the field silently reads `0`, which a consumer
cannot tell apart from a zero the publisher meant to send.

Inserting is not safe, and a default does not change that. Every field after the
insertion point reads the previous field's bytes, and the last one falls off the
end of the payload. No error, no refused connection, just wrong numbers reaching
the robot.

### Cyclone matches on type name; Fast-DDS does not

The table above describes Cyclone DDS, which is what the RAMMP base image runs.
Under Fast-DDS a subscriber whose definition differs from the publisher's does
not match at all, so the topic carries nothing rather than carrying wrong
values.

The appended-field minor bump therefore holds only while every module on the
robot runs Cyclone. Point one module at a different RMW and a change this policy
calls minor becomes a topic that silently never delivers. A mid-struct insertion
is a major bump under either.

Revisit all of this the moment RAMMP moves past Humble — on Iron and later the
runtime can tell, and these rules can relax.

### Version history

Every package carries the repo's one version.

- **Unreleased.** Minor: one new type in `rammp_orchestrator_interfaces`.
  Nothing existing changes.
  - `UnregisterEngine` (`srv`) (rammp-orchestrator#26): `string engine_id` ->
    `bool accepted`, `string message`. A capability engine or system engine
    calls it as it shuts down cleanly, so the Orchestrator stops offering it
    at once instead of after `engine_lost_timeout_s`. An engine that is
    running the current action is cancelled first and removed once nothing
    executes on it; an unknown `engine_id` is refused. Served by
    rammp-orchestrator as `/rammp_orchestrator/unregister_engine`. Optional
    for engines: one that never calls it is still removed by the
    Orchestrator's graph-liveness timeout.

- **2.3.0**, 2026-12-05. Minor: one new type in `rammp_base_interfaces`, and
  two fields appended to action goals (`GoToEEPose`, `GoToPreset`), each with
  an empty or default value meaning today's behaviour. No existing field
  changes.
  - `GoToPreset.orientation_hold` (`uint8`, `HOLD_NONE=0` / `HOLD_LEVEL=1`):
    with `HOLD_LEVEL` the arm keeps the tool's starting tilt while it moves to
    near the preset's shape (joints 1-4 within the planner's
    `max_preset_shape_deg`, 20 deg for the Gen3), and the wrist rolls, so the
    final joints are not the preset's. There is no `HOLD_FIXED`; other values are refused. Served by
    kinova-gen3-ros2, planned by RAMMP-CuRobo's `PlanToJoints.hold`. Deploy order:
    an older arm node or planner ignores the appended field, so a `HOLD_LEVEL`
    goal sent to one would move UNHELD. Update the servers (the kinova-gen3-ros2
    and RAMMP-CuRobo releases that add `GoToPreset.orientation_hold` /
    `PlanToJoints.hold`) before any caller sends `HOLD_LEVEL`.
  - `SeatCommand` (`msg`): ask the MIB to move the seat on one axis to an
    absolute target, in the unit and sign of the matching `SeatState` field
    (`AXIS_ELEVATION`: mm, base URDF root-link origin above the ground). The
    joystick and the Jetson both send it, on `rt/rammp/seat_command`
    (rammp-rtps `kSeatCommand`). It mirrors `rammp::SeatCommand`, whose wire
    layout (`uint8 axis`, `float32 target`) is unchanged; only its topic and
    type move to ROS 2 names.
  - `rammp_arm_interfaces/GoToEEPose`'s goal appends `float64[]
    preferred_joints`: the arm configuration (rad, `target_joints` order) the
    move should end near when more than one reaches the goal pose. A nudge to
    the planner, not a guarantee. Empty means no preference, and it is what an
    older client's goal reads as: an unbounded array has no declared default,
    but a payload that ends before it leaves it empty, which is the
    no-preference value, so the append is minor. Forwarded by the driver to
    RAMMP-CuRobo's `PlanToPose.preferred_joints`. `GoToEEPoses` does not get
    it: `EEPoseTarget` is an array element, where any added field is MAJOR.

- **2.2.0**, 2026-11-18. Minor: two new types in `rammp_arm_interfaces`.
  Nothing existing changes.
  - `AddObstacles` (`srv`) and `CollisionBox` (`msg`) (#38, RAMMP-CuRobo#53): a
    capability engine adds boxes to the arm's motion planner's collision world
    over ROS, with no file to share between containers. `string frame_id` (the
    planning frame, `arm_mount`) and `CollisionBox[] boxes` (`name`,
    `geometry_msgs/Pose pose`, `geometry_msgs/Vector3 dims`, full extents) ->
    `bool success`, `string message`. Boxes accumulate and are anonymous;
    `/reset` is how they leave, and any replacement of the planner's scene
    (RAMMP-CuRobo's `SetWorld`, from any caller) drops them too. Served by
    RAMMP-CuRobo as `/rammp_curobo/add_obstacles`.

- **2.1.0**, 2026-11-16. Minor: one field appended to an action goal, with a
  default that means today's behaviour, and three new types. Nothing existing
  changes.
  - `rammp_orchestrator_interfaces/ExecuteAction`'s goal appends
    `uint8[16] token` (#35): the execution's session-control token, which the
    Orchestrator sends with the goal so the engine does not have to acquire one
    itself. All zero means no token, which is what an older Orchestrator's goal
    reads as. An engine that reads `goal.token` needs 2.1.0; one built against
    2.0.0 ignores the field.
  - `rammp_orchestrator_interfaces` gains `SystemCapabilityManifest` (`msg`) and
    `RegisterSystemEngine` (`srv`) (#34), for a capability engine that is not
    bound to a perceived object, such as an arm-error recovery handler. They are
    separate from `CapabilityManifest`/`RegisterEngine`, so neither existing type
    changes. The manifest carries `engine_id`, `display_name`, `recovers_domains`
    (error domains it can recover, e.g. `"arm"`) and `required_resources`
    (arbitrated by the same `ResourceManager` as object-bound engines).
  - `rammp_ui_bridge_interfaces` gains `SetEngineOverlayVisible` (`srv`) (#34):
    `uint8[16] token`, `bool visible` -> `bool accepted`, `string message`. The
    engine holding `~/ui_control` shows or hides its overlay camera feed in UE.
    It is a UE-side toggle only: `EngineOverlayImage` frames keep flowing.

- **2.0.0**, 2026-11-03. **MAJOR**: in `rammp_arm_interfaces` one field is
  retyped in place, one message is renamed, and the Cartesian fields change
  frame; `rammp_base_interfaces` replaces one message; `rammp_common_interfaces`
  renames and retypes one field of `EStop`. Everything else is
  additive.
  (An in-tree 1.2.0 of 2026-10-09 carried `rammp_orchestrator_interfaces` but
  was never tagged; this release subsumes it.)

  **What breaks, and what a client does about it:**
  - `ExecuteJointTrajectory`'s goal **retypes `gains`** from
    `JointImpedanceGains` to `ImpedanceGains` in place (#9). An old client's
    bytes land in the wrong fields with no error, so every node that sends or
    serves this action moves to 2.0.0 together. Leave `gains` at its default
    (`PROFILE_SESSION_DEFAULT`) for the session default, name a profile
    (`PROFILE_SOFT` / `_MEDIUM` / `_STIFF`), or set `PROFILE_CUSTOM` and fill
    `custom`.
  - **`JointImpedanceGains` is renamed `JointImpedanceGainValues`** (#9). It
    now appears only as `ImpedanceGains.custom`. Code that imports the old name
    no longer compiles; switch the import.
  - **Cartesian arm fields are in `arm_mount`, not `base_link`** (#14).
    `GoToEEPose` requires `target.header.frame_id: arm_mount` and refuses
    `base_link`. `PoseSetpoint`, `TwistSetpoint` and the new `EEPoseTarget`
    are in `arm_mount` (Z against gravity when the chair is level, origin at
    `arm_base_link`), and `EeState` is expressed in `arm_mount` orientation. No field changes here, only the frame
    the numbers mean. On a level mount (dojo) the numbers are the same; on
    flatbot and gen_1_5 they change by the 30° tilt, so re-record saved poses.
  - **`rammp_base_interfaces` replaces `MibState` with `MibStatus`** (#27).
    `MibState` is gone; subscribe to `MibStatus` instead. It is a
    field-for-field mirror of the MIB's own status struct (rammp-org/rammp-rtps
    `messages/mib_message.hpp`) and carries all eight MIB states as
    `SYSTEM_STATE_*` constants, where `MibState` collapsed them to four and lost
    `ESTOP`, `ERROR` and the autonomy states. `SeatState` no longer has its own
    topic: the seat pose arrives inside `MibStatus`.
  - **`rammp_common_interfaces/EStop` mirrors rammp-rtps's `rammp::EStop`**
    (#30). `bool engaged` is renamed and retyped `uint8 state`
    (`STATE_NOT_ENGAGED = 0`, `STATE_ENGAGED = 1`, the same byte values on the
    wire), and `pub_seq`, `clear_target` and `clear_pub_seq` are appended. The
    meaning changes too: a `NOT_ENGAGED` message is a heartbeat, not a clear;
    only a clear attempt (`clear_target` set) from the clearer, the MIB, ends a
    stop. Every `/estop` publisher and subscriber moves to the new fields and
    rules (kinova-gen3-ros2 2.0.0 does).
  - `EeState` appends `geometry_msgs/Wrench wrench` (#13). Appended at the end,
    so it is safe on the wire, but a nested message cannot carry a default: an
    old driver's `EeState` reads as a zero wrench, not a missing one.

  **`rammp_arm_interfaces`, additive:**
  - **Compliance on every motion surface** (#9). New `ImpedanceGains` (a
    named profile or custom gains) and token-gated `SetGains`, which re-points
    the session default. `GoToEEPose`, `GoToJointConfig` and `GoToPreset`
    append `control_mode` (`CONTROL_MODE_POSITION` = 0, the default, or
    `CONTROL_MODE_IMPEDANCE`) and `ImpedanceGains gains`. `OpenStream`'s request
    appends `gains`, applied at open. The defaults mean today's behaviour, and
    a non-default `gains` where it cannot act is refused, not ignored.
  - **Several targets in one motion** (#21). New actions `GoToEEPoses` and
    `GoToJointConfigs`, and their target messages `EEPoseTarget` (pose, speed
    scale, orientation hold, blend radius) and `JointConfigTarget` (joints,
    speed scale, blend radius). Result and feedback are the single-target
    actions'. The legs are blended by RAMMP-CuRobo's `/rammp_curobo/blend`.
    The two target messages are array elements inside a goal, so **a field
    added to either later is a MAJOR change**, appended or not (see their
    header comments).
  - **Contact detection** (#23). New token-gated `SetContactThresholds`
    (`PROFILE_DEFAULT`, `_SENSITIVE`, `_LOOSE`, or `_CUSTOM` with 7 per-joint
    values in N·m; it answers with the profile and thresholds now active). New
    result code `CONTACT_STOP = -11`, documented on every arm action's
    `error_code` and on `OpenStream`'s: the arm stopped on unexpected contact
    and needs `/clear_faults`.
  - `EeState`'s header comment says which estimate the wrench is: the
    driver's contact observer while it runs and has settled, the quasi-static
    `g(q) − τ` otherwise (#25, kinova-gen3-driver#112). Comment only.

  **`rammp_common_interfaces`:** `AcquireControl`'s request appends an
  optional pre-generated `uint8[16] token` (#19), so an orchestrator can use
  one key across several resources. All-zero, the default, means "mint one",
  as before.

  **`rammp_base_interfaces`:**
  - New `TwistSetpoint` (body frame) and `PoseSetpoint` (odom frame), each
    carrying the arbitration token (#18). Same shape as the arm's setpoints but
    separate types; see "Where the line between them is" above.
  - New `DriveCommand` (#27): the Jetson sends it to put the MIB in
    `AUTONOMOUS` or `SHARED`, and the joystick sends it for `ENABLE`, `DISABLE`
    and push assist. The outcome is read in `MibStatus.system_state`. No token:
    nothing a `DriveCommand` does moves the chair by itself.
  - `SeatState` documents its units (degrees, millimetres) (#27).
  - The MIB publishes and reads `MibStatus` and `DriveCommand` as raw RTPS
    under the ROS 2 type names, with no bridge. These `.msg` files mirror the
    rtps structs and are not the source of truth: field order is wire order, so
    never reorder, insert or retype.

  **New package `rammp_orchestrator_interfaces`** (#10): the
  Orchestrator/engine contract. Messages `CapabilityManifest`, `ActionSpec`,
  `ActionAvailability`, `EngineActivation`, `Intent`, `ObjectRecord`,
  `Progress`, `Result`; services `Activate`, `Control`, `Deselect`,
  `GetDetectedObjects`, `GetWorldState`, `Hibernate`, `RegisterEngine`,
  `RequestIntent`, `SelectObject`, `UpdateObjectState`, `WriteWorldState`;
  action `ExecuteAction`. `ObjectRecord` carries `box` (`float32[4]`, pixel
  bounding box) and `stream_id` (#20), so the UI bridge reads boxes from
  `GetDetectedObjects` without its own Perception subscription.

  **New package `rammp_ui_bridge_interfaces`** (#20): how an active engine asks
  the UI bridge directly for user input (a button choice, an object tap on the
  engine's overlay camera stream, or both), with the Orchestrator not involved.
  Action `RequestUserInput`, service `UpdateUserInputPanel`, message
  `EngineOverlayImage` (`sensor_msgs/Image` plus a token, the type of the shared
  overlay-camera topic). Goal, result and feedback each carry one JSON-object
  string (schema: rammp-UI-bridge `docs/INTERACTION_PANEL_SCHEMA.md`). All three
  are gated by the bridge's own `~/ui_control/acquire_control` grant, the same
  protocol as `AcquireControl`. A tap is reported as feedback and never ends the
  goal; only a button press, the engine's cancel or a bridge abort does.

  **New package `rammp_perception_interfaces`** (#12, #16): `DetectedObject`
  (with `size`, the 3D box extent around `pose`), `ObjectDetections`,
  `TrackingStatus`; `Detect`, `StartTracking`, `RenewTracking`,
  `StopTracking`. `ObjectDetections` is the one detection message every
  perception node publishes, whichever model is behind it; the Orchestrator
  reads it and keeps `ObjectRecord` as its World State record. Masks travel as
  one mono16 label image per frame, pixel value = `mask_id`. A tracking session
  may hold a lease like `OpenStream`, so a crashed client cannot leave the GPU
  busy. `ObjectDetections` first landed in `rammp_orchestrator_interfaces`
  (#10) and moved here (#12) before any tag, so only builds from `dev` need to
  switch the import.
- **1.1.0**, 2026-10-02: new packages `rammp_base_interfaces` (`MibState`,
  `SeatState`) and `rammp_peripheral_interfaces` (`XYTwist`); new goal fields
  `speed_scale` (all four arm actions) and `orientation_hold` (`GoToEEPose`, a
  `uint8` with `HOLD_NONE`/`HOLD_LEVEL`/`HOLD_FIXED` constants on the goal).
  Minor because the fields are appended at the end of the goal with defaults
  that mean today's behaviour, so an older client is unaffected under Cyclone
  DDS (see the policy above). `GoToJointConfig` and `GoToPreset` get
  `speed_scale` only, deliberately: they plan in joint space, where holding a
  tool orientation has no meaning. (An in-tree 1.1.0 of 2026-09-24 carried the
  two new packages but was never tagged; this release subsumes it.)
- **1.0.0**, 2026-09-10: first tag.

### Branches

`dev` is the default branch, and every feature PR targets it. `main` takes only
the release PR from `dev`, so `dev` is always `main` plus newer work. A ruleset
on `main` enforces this (the `source-is-dev` check).

### Release order

These packages depend on nothing, so they always release first. Tag here, then
each consumer bumps its pin in an ordinary PR. There is no ordering deadlock to
manage.

### For consumers

Pin an exact tag, not a branch:

```yaml
# your-module.repos
rammp-interfaces-ros2:
  type: git
  url: https://github.com/rammp-org/rammp-interfaces-ros2.git
  version: v2.3.0
```

A colcon workspace holds exactly one version of a package, so "can these modules
run together" reduces to **do they all speak the same major?** — answerable by
reading pins, without running anything.

## RTPS compatibility

Some types are compatible with the robot's RTPS messages. The embedded boards
publish raw RTPS (XCDR1 — the same encoding ROS 2 speaks), and the
corresponding types here are kept in step with `rammp-org/rammp-rtps` so a ROS
node reads the boards' own packets with no bridge in between. `EStop` is one of
them: its field list and semantics follow `rammp::EStop` there.
