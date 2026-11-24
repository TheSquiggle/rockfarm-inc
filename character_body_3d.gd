class_name PlayerController
extends CharacterBody3D
## Attach to a CharacterBody3D.
##
## Features: camera-relative movement, acceleration/deceleration curves, snappy
## turnarounds, sprint, crouch (with ceiling check), height/time-based jump
## tuning, separate rise/fall gravity, apex hang, variable jump height
## (jump cut), coyote time, jump buffering, optional air jumps, momentum-
## preserving air control, slope handling, smooth model rotation, strafe mode.
##
## Input actions are created automatically if missing:
##   move_forward / move_back / move_left / move_right  (WASD, arrows, left stick)
##   jump (Space, A)   sprint (Shift, L3)   crouch (Ctrl / C, B)

signal jumped
signal landed(impact_speed: float)

@export_group("Ground Movement")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.5
@export var crouch_speed: float = 2.5
## How fast you reach top speed (m/s²).
@export var ground_acceleration: float = 50.0
## How fast you stop when there's no input (m/s²).
@export var ground_deceleration: float = 60.0
## Used when input points against your current velocity, so turnarounds feel snappy.
@export var reverse_acceleration: float = 95.0

@export_group("Air Movement")
@export var air_acceleration: float = 22.0
## Low value = momentum is kept when you let go of the stick mid-air.
@export var air_deceleration: float = 3.0

@export_group("Jumping")
## Peak height of a full jump in meters.
@export var jump_height: float = 1.5
## Seconds to reach the peak.
@export var jump_time_to_peak: float = 0.40
## Seconds to fall back down from the peak (shorter = snappier, less floaty).
@export var jump_time_to_fall: float = 0.32
@export var max_fall_speed: float = 45.0
## Grace period after walking off a ledge where you can still jump.
@export var coyote_time: float = 0.12
## Jump pressed slightly before landing still counts.
@export var jump_buffer_time: float = 0.13
## Upward velocity multiplier when jump is released early (short hops).
@export_range(0.0, 1.0) var jump_cut: float = 0.45
## Extra jumps in the air (1 = double jump).
@export var air_jumps: int = 0
## Near the top of a jump (|vertical speed| below this), gravity is reduced while holding jump.
@export var apex_threshold: float = 1.5
@export_range(0.0, 1.0) var apex_gravity_multiplier: float = 0.55

@export_group("Rotation")
## The visual mesh/model to rotate. Leave empty to rotate the whole body.
@export var visual_model: Node3D
@export var rotation_speed: float = 12.0
## Always face where the camera looks (shooter style) instead of the move direction.
@export var strafe_mode: bool = false

@export_group("Crouch")
## Auto-detected if empty. Must use a CapsuleShape3D for crouching to resize it.
@export var collision_shape: CollisionShape3D
@export_range(0.3, 1.0) var crouch_height_ratio: float = 0.55
@export var crouch_transition_speed: float = 14.0
## Hold to crouch (true) or press to toggle (false).
@export var hold_to_crouch: bool = true

@export_group("Floor")
@export var snap_length: float = 0.4
@export var max_slope_degrees: float = 46.0

@export_group("Input")
@export var auto_create_input_actions: bool = true

# Public state (handy for animation trees and the camera).
var move_direction: Vector3 = Vector3.ZERO
var is_sprinting: bool = false
var is_crouching: bool = false
var horizontal_speed: float = 0.0

var _jump_velocity: float
var _jump_gravity: float
var _fall_gravity: float
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _air_jumps_left: int = 0
var _is_jumping: bool = false
var _was_on_floor: bool = true
var _peak_fall_speed: float = 0.0
var _crouch_toggled: bool = false

var _capsule: CapsuleShape3D
var _stand_height: float = 0.0
var _shape_base_y: float = 0.0
var _height_ratio: float = 1.0


func _ready() -> void:
	if auto_create_input_actions:
		_ensure_input_actions()
	recalculate_jump()

	floor_snap_length = snap_length
	floor_max_angle = deg_to_rad(max_slope_degrees)
	floor_constant_speed = true  # same speed walking up or down slopes
	floor_stop_on_slope = true

	if collision_shape == null:
		for child in get_children():
			if child is CollisionShape3D:
				collision_shape = child
				break
	if collision_shape and collision_shape.shape is CapsuleShape3D:
		# Duplicate so we don't resize a shared resource.
		_capsule = collision_shape.shape.duplicate()
		collision_shape.shape = _capsule
		_stand_height = _capsule.height
		_shape_base_y = collision_shape.position.y


## Call this if you change jump_height / jump times at runtime.
func recalculate_jump() -> void:
	_jump_velocity = 2.0 * jump_height / jump_time_to_peak
	_jump_gravity = 2.0 * jump_height / (jump_time_to_peak * jump_time_to_peak)
	_fall_gravity = 2.0 * jump_height / (jump_time_to_fall * jump_time_to_fall)


func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()

	_update_timers(delta, on_floor)
	_update_crouch(delta)
	_apply_gravity(delta, on_floor)
	_try_jump()
	_apply_horizontal(delta, on_floor)

	if not on_floor:
		_peak_fall_speed = maxf(_peak_fall_speed, -velocity.y)

	move_and_slide()

	var now_on_floor := is_on_floor()
	if now_on_floor and not _was_on_floor:
		landed.emit(_peak_fall_speed)
		_peak_fall_speed = 0.0
	_was_on_floor = now_on_floor

	horizontal_speed = Vector2(velocity.x, velocity.z).length()
	_update_rotation(delta)


func _update_timers(delta: float, on_floor: bool) -> void:
	if on_floor:
		_coyote_timer = coyote_time
		_air_jumps_left = air_jumps
		if velocity.y <= 0.0:
			_is_jumping = false
	else:
		_coyote_timer -= delta

	if Input.is_action_just_pressed("jump"):
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer -= delta


func _apply_gravity(delta: float, on_floor: bool) -> void:
	# Variable jump height: releasing jump early cuts upward speed.
	if _is_jumping and velocity.y > 0.0 and Input.is_action_just_released("jump"):
		velocity.y *= jump_cut

	if on_floor:
		return

	var g := _jump_gravity if velocity.y > 0.0 else _fall_gravity
	if absf(velocity.y) < apex_threshold and Input.is_action_pressed("jump"):
		g *= apex_gravity_multiplier
	velocity.y = maxf(velocity.y - g * delta, -max_fall_speed)


func _try_jump() -> void:
	if _jump_buffer_timer <= 0.0:
		return
	if _coyote_timer > 0.0:
		_do_jump()
	elif _air_jumps_left > 0:
		_air_jumps_left -= 1
		_do_jump()


func _do_jump() -> void:
	velocity.y = _jump_velocity
	_jump_buffer_timer = 0.0
	_coyote_timer = 0.0
	_is_jumping = true
	jumped.emit()


func _apply_horizontal(delta: float, on_floor: bool) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	move_direction = _camera_relative(input)
	var has_input := move_direction.length_squared() > 0.0001

	is_sprinting = Input.is_action_pressed("sprint") and has_input and not is_crouching

	var top_speed := walk_speed
	if is_crouching:
		top_speed = crouch_speed
	elif is_sprinting:
		top_speed = sprint_speed

	var target := move_direction * top_speed  # analog sticks give partial speed
	var horiz := Vector3(velocity.x, 0.0, velocity.z)

	var rate: float
	if on_floor:
		if has_input:
			rate = reverse_acceleration if horiz.dot(target) < 0.0 else ground_acceleration
		else:
			rate = ground_deceleration
	else:
		rate = air_acceleration if has_input else air_deceleration

	horiz = horiz.move_toward(target, rate * delta)
	velocity.x = horiz.x
	velocity.z = horiz.z


func _camera_relative(input: Vector2) -> Vector3:
	var basis := _view_basis()
	var forward := -basis.z
	var right := basis.x
	forward.y = 0.0
	right.y = 0.0
	forward = forward.normalized()
	right = right.normalized()
	return (right * input.x - forward * input.y).limit_length(1.0)


func _view_basis() -> Basis:
	var cam := get_viewport().get_camera_3d()
	return cam.global_transform.basis if cam else global_transform.basis


func _update_rotation(delta: float) -> void:
	var node: Node3D = visual_model if visual_model != null else self
	var face_dir := move_direction
	if strafe_mode:
		face_dir = -_view_basis().z
		face_dir.y = 0.0
	if face_dir.length_squared() < 0.001:
		return
	var target_yaw := atan2(-face_dir.x, -face_dir.z)  # models face -Z in Godot
	node.rotation.y = lerp_angle(node.rotation.y, target_yaw, 1.0 - exp(-rotation_speed * delta))


func _update_crouch(delta: float) -> void:
	var wants_crouch: bool
	if hold_to_crouch:
		wants_crouch = Input.is_action_pressed("crouch")
	else:
		if Input.is_action_just_pressed("crouch"):
			_crouch_toggled = not _crouch_toggled
		wants_crouch = _crouch_toggled

	if wants_crouch:
		is_crouching = true
	elif is_crouching and _can_stand():
		is_crouching = false
		_crouch_toggled = false

	if _capsule == null:
		return
	var target_ratio := crouch_height_ratio if is_crouching else 1.0
	_height_ratio = lerpf(_height_ratio, target_ratio, 1.0 - exp(-crouch_transition_speed * delta))
	_capsule.height = maxf(_stand_height * _height_ratio, _capsule.radius * 2.0)
	# Keep feet planted: shift the shape down by half the lost height.
	collision_shape.position.y = _shape_base_y - (_stand_height - _capsule.height) * 0.5


func _can_stand() -> bool:
	if _capsule == null:
		return true
	var missing := _stand_height - _capsule.height
	if missing <= 0.01:
		return true
	return not test_move(global_transform, Vector3.UP * missing)


# ---------------------------------------------------------------- input setup

func _ensure_input_actions() -> void:
	var map := {
		"move_forward": [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)],
		"move_back": [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)],
		"move_left": [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"move_right": [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"jump": [_key(KEY_SPACE), _button(JOY_BUTTON_A)],
		"sprint": [_key(KEY_SHIFT), _button(JOY_BUTTON_LEFT_STICK)],
		"crouch": [_key(KEY_CTRL), _key(KEY_C), _button(JOY_BUTTON_B)],
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.2)
		for ev in map[action]:
			InputMap.action_add_event(action, ev)


static func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


static func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e


static func _button(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	return e
