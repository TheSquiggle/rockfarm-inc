class_name ThirdPersonCamera
extends Camera3D
## Attach to a Camera3D. Easiest setup: make the camera a child of the player.
## (It switches itself to top_level, so the player's rotation won't drag it around.)
##
## Features: mouse + right-stick orbit, scroll zoom, smooth follow with softer
## vertical tracking (jumps don't jerk the view), velocity look-ahead,
## auto-recenter behind the player after you stop touching the camera,
## auto pitch-down while falling, speed-based distance + FOV kick, sphere-cast
## wall collision (instant pull-in, smooth push-out), low-angle distance
## shrink, over-the-shoulder offset, optional model hiding when too close.
##
## Input actions are created automatically if missing:
##   camera_left / camera_right / camera_up / camera_down  (right stick)
## Esc frees the mouse, left click captures it again.

@export var target: Node3D
## Point on the player the camera orbits around (roughly head height).
@export var pivot_offset: Vector3 = Vector3(0, 1.5, 0)
## Positive = over the right shoulder, negative = left.
@export var shoulder_offset: float = 0.0

@export_group("Look")
@export var mouse_sensitivity: float = 0.0025
## Radians per second at full stick.
@export var stick_sensitivity: float = 3.2
@export var invert_y: bool = false
@export var min_pitch_degrees: float = -70.0
@export var max_pitch_degrees: float = 55.0
@export var default_pitch_degrees: float = -15.0
@export var capture_mouse: bool = true

@export_group("Distance & Zoom")
@export var default_distance: float = 4.5
@export var min_zoom: float = 1.8
@export var max_zoom: float = 9.0
@export var zoom_step: float = 0.6
@export var zoom_smoothing: float = 10.0
## Distance multiplier when looking up from below the player (stops floor clipping).
@export_range(0.2, 1.0) var low_angle_distance_scale: float = 0.6

@export_group("Follow")
@export var follow_smoothing: float = 16.0
## Vertical follow while grounded (fast) vs airborne (soft, so jumps feel stable).
@export var ground_vertical_smoothing: float = 12.0
@export var air_vertical_smoothing: float = 3.5
## Vertical lag never exceeds this many meters (handles long falls).
@export var max_vertical_lag: float = 1.5
## Shift focus ahead of the player in the direction they're running.
@export var look_ahead_distance: float = 0.8
@export var look_ahead_smoothing: float = 3.0

@export_group("Auto Recenter")
@export var auto_recenter: bool = true
## Seconds after the last manual camera input before recentering kicks in.
@export var recenter_delay: float = 1.2
@export var recenter_speed: float = 2.2
@export var recenter_pitch_speed: float = 1.2
## Player must move faster than this for recentering to happen.
@export var recenter_min_speed: float = 1.0
## Tilt down to see where you'll land when falling fast.
@export var fall_pitch_degrees: float = -40.0
@export var fall_pitch_threshold: float = 8.0

@export_group("Speed Dynamics")
## Speed counted as "full speed" for the effects below (match sprint_speed).
@export var reference_speed: float = 8.5
@export var speed_distance_bonus: float = 1.2
@export var base_fov: float = 70.0
@export var speed_fov_bonus: float = 8.0
@export var dynamics_smoothing: float = 4.0

@export_group("Collision")
@export_flags_3d_physics var collision_mask: int = 1
@export var collision_radius: float = 0.25
@export var collision_margin: float = 0.1
@export var min_collision_distance: float = 0.35
## Speed the camera eases back out after an obstruction clears.
@export var push_out_speed: float = 5.0

@export_group("Close-up")
## Optional: node (e.g. the player mesh) to hide when the camera gets very close.
@export var hide_when_close: Node3D
@export var hide_distance: float = 0.8

@export_group("Input")
@export var auto_create_input_actions: bool = true

var _body: CharacterBody3D
var _yaw: float = 0.0
var _pitch: float = 0.0
var _zoom_target: float
var _zoom: float
var _distance: float
var _pivot: Vector3
var _look_ahead: Vector3 = Vector3.ZERO
var _speed_ratio: float = 0.0
var _time_since_input: float = 999.0
var _last_target_pos: Vector3

var _shape := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func _ready() -> void:
	top_level = true
	# We update in _process; don't let physics interpolation fight us (Godot 4.4+).
	if "physics_interpolation_mode" in self:
		set("physics_interpolation_mode", 2)  # PHYSICS_INTERPOLATION_MODE_OFF

	if auto_create_input_actions:
		_ensure_input_actions()

	if target == null and get_parent() is Node3D:
		target = get_parent()
	if target == null:
		push_warning("ThirdPersonCamera: no target set.")
		return
	_body = target as CharacterBody3D

	_shape.radius = collision_radius
	_query.shape = _shape
	_query.collision_mask = collision_mask
	if target is CollisionObject3D:
		_query.exclude = [(target as CollisionObject3D).get_rid()]

	_zoom_target = default_distance
	_zoom = default_distance
	_distance = default_distance
	_pitch = deg_to_rad(default_pitch_degrees)
	_yaw = target.global_rotation.y
	_last_target_pos = _target_pos()
	_pivot = _last_target_pos + pivot_offset
	fov = base_fov

	if capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_camera(0.0)


func _unhandled_input(event: InputEvent) -> void:
	var y_sign := -1.0 if invert_y else 1.0
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_yaw -= motion.relative.x * mouse_sensitivity
		_pitch -= motion.relative.y * mouse_sensitivity * y_sign
		_time_since_input = 0.0
	elif event is InputEventMouseButton and event.pressed:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_target = clampf(_zoom_target - zoom_step, min_zoom, max_zoom)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_target = clampf(_zoom_target + zoom_step, min_zoom, max_zoom)
			MOUSE_BUTTON_LEFT:
				if capture_mouse and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	if target == null:
		return
	_update_camera(delta)


func _update_camera(delta: float) -> void:
	var snap := delta <= 0.0
	var y_sign := -1.0 if invert_y else 1.0

	# Right-stick look.
	var look := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	if look.length_squared() > 0.0:
		_yaw -= look.x * stick_sensitivity * delta
		_pitch -= look.y * stick_sensitivity * delta * y_sign
		_time_since_input = 0.0
	_time_since_input += delta

	# Target motion.
	var tpos := _target_pos()
	var vel := _target_velocity(tpos, delta)
	var hvel := Vector3(vel.x, 0.0, vel.z)
	var speed := hvel.length()
	_speed_ratio = lerpf(_speed_ratio, clampf(speed / reference_speed, 0.0, 1.0), _smooth(dynamics_smoothing, delta, snap))

	_auto_adjust(delta, hvel, speed, vel.y)
	_pitch = clampf(_pitch, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))

	# Pivot follow (horizontal tight, vertical soft while airborne).
	var desired := tpos + pivot_offset
	var h := _smooth(follow_smoothing, delta, snap)
	_pivot.x = lerpf(_pivot.x, desired.x, h)
	_pivot.z = lerpf(_pivot.z, desired.z, h)
	var grounded := _body == null or _body.is_on_floor()
	var v_rate := ground_vertical_smoothing if grounded else air_vertical_smoothing
	_pivot.y = lerpf(_pivot.y, desired.y, _smooth(v_rate, delta, snap))
	_pivot.y = clampf(_pivot.y, desired.y - max_vertical_lag, desired.y + max_vertical_lag)

	# Look-ahead.
	var ahead := Vector3.ZERO
	if speed > 0.1:
		ahead = hvel / speed * look_ahead_distance * _speed_ratio
	_look_ahead = _look_ahead.lerp(ahead, _smooth(look_ahead_smoothing, delta, snap))

	var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	var focus := _pivot + _look_ahead + basis.x * shoulder_offset

	# Wanted distance: zoom + speed bonus, shrunk when looking up from low.
	_zoom = lerpf(_zoom, _zoom_target, _smooth(zoom_smoothing, delta, snap))
	var want := _zoom + speed_distance_bonus * _speed_ratio
	if _pitch > 0.0:
		var t := _pitch / maxf(deg_to_rad(max_pitch_degrees), 0.001)
		want *= lerpf(1.0, low_angle_distance_scale, t)

	# Collision: snap in instantly (never clip), ease back out.
	var allowed := _collision_distance(tpos + pivot_offset, focus, basis.z, want)
	if allowed < _distance or snap:
		_distance = allowed
	else:
		_distance = lerpf(_distance, allowed, _smooth(push_out_speed, delta, snap))

	global_transform = Transform3D(basis, focus + basis.z * _distance)
	fov = lerpf(fov, base_fov + speed_fov_bonus * _speed_ratio, _smooth(dynamics_smoothing, delta, snap))

	if hide_when_close:
		hide_when_close.visible = _distance > hide_distance


func _auto_adjust(delta: float, hvel: Vector3, speed: float, vertical_speed: float) -> void:
	if not auto_recenter or _time_since_input < recenter_delay:
		return

	# Tilt down while falling fast so you can see the landing.
	if vertical_speed < -fall_pitch_threshold:
		_pitch = lerp_angle(_pitch, deg_to_rad(fall_pitch_degrees), _smooth(2.0, delta, false))
		return

	if speed < recenter_min_speed:
		return
	var move_dir := hvel / speed
	var cam_forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var alignment := cam_forward.dot(move_dir)
	# Running toward the camera: don't whip around, let the player see their face.
	if alignment < -0.3:
		return

	var target_yaw := atan2(-move_dir.x, -move_dir.z)
	var strength := recenter_speed * clampf(speed / reference_speed, 0.3, 1.0)
	_yaw = lerp_angle(_yaw, target_yaw, _smooth(strength, delta, false))
	_pitch = lerp_angle(_pitch, deg_to_rad(default_pitch_degrees), _smooth(recenter_pitch_speed, delta, false))


func _collision_distance(from: Vector3, focus: Vector3, back: Vector3, want: float) -> float:
	var end := focus + back * want
	_query.transform = Transform3D(Basis(), from)
	_query.motion = end - from
	var result := get_world_3d().direct_space_state.cast_motion(_query)
	if result.is_empty() or result[0] >= 1.0:
		return want
	var hit := from + (end - from) * float(result[0])
	var d := (hit - focus).dot(back) - collision_margin
	return clampf(d, min_collision_distance, want)


func _target_pos() -> Vector3:
	# Use the interpolated transform when physics interpolation is on (Godot 4.4+).
	if target.has_method("get_global_transform_interpolated"):
		var t: Transform3D = target.call("get_global_transform_interpolated")
		return t.origin
	return target.global_position


func _target_velocity(tpos: Vector3, delta: float) -> Vector3:
	var v := Vector3.ZERO
	if _body:
		v = _body.velocity
	elif delta > 0.0:
		v = (tpos - _last_target_pos) / delta
	_last_target_pos = tpos
	return v


static func _smooth(rate: float, delta: float, snap: bool) -> float:
	return 1.0 if snap else 1.0 - exp(-rate * delta)


## Instantly put the camera behind the target (e.g. after a respawn).
func snap_behind_target() -> void:
	if target == null:
		return
	_yaw = target.global_rotation.y
	_pitch = deg_to_rad(default_pitch_degrees)
	_pivot = _target_pos() + pivot_offset
	_look_ahead = Vector3.ZERO
	_update_camera(0.0)


# ---------------------------------------------------------------- input setup

func _ensure_input_actions() -> void:
	var map := {
		"camera_left": [JOY_AXIS_RIGHT_X, -1.0],
		"camera_right": [JOY_AXIS_RIGHT_X, 1.0],
		"camera_up": [JOY_AXIS_RIGHT_Y, -1.0],
		"camera_down": [JOY_AXIS_RIGHT_Y, 1.0],
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.15)
		var e := InputEventJoypadMotion.new()
		e.axis = map[action][0]
		e.axis_value = map[action][1]
		InputMap.action_add_event(action, e)
