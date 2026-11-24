class_name FirstPersonCamera
extends Camera3D
## First-person camera. Attach to a Camera3D that's a child of the player body.
## It goes top_level so the body's own turning doesn't drag it around, follows
## the body at eye height, and handles mouse / right-stick look. The player
## controller moves relative to this camera, so WASD follows where you look.
##
## Esc frees the mouse, and clicking captures it again.

@export var target: Node3D
## Eye height above the body's origin (the capsule's center).
@export var eye_height := 0.65
@export var crouch_drop := 0.45
@export var mouse_sensitivity := 0.0022
@export var stick_sensitivity := 3.0
@export var max_pitch_degrees := 85.0
@export var head_bob := 0.035
@export var capture_mouse := true

var _yaw := 0.0
var _pitch := 0.0
var _bob_t := 0.0
var _eye_y := 0.0
var _swing: Tween

@onready var _pickaxe: Node3D = get_node_or_null("Pickaxe")


func _ready() -> void:
	top_level = true
	if "physics_interpolation_mode" in self:
		set("physics_interpolation_mode", 2)  # off: we place the camera ourselves
	if target == null and get_parent() is Node3D:
		target = get_parent()
	_ensure_input_actions()
	_yaw = target.global_rotation.y if target else 0.0
	_eye_y = _target_eye()
	if capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var m := event as InputEventMouseMotion
		_yaw -= m.relative.x * mouse_sensitivity
		_pitch -= m.relative.y * mouse_sensitivity
	elif event is InputEventMouseButton and event.pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and capture_mouse \
				and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	if target == null:
		return
	var look := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	_yaw -= look.x * stick_sensitivity * delta
	_pitch -= look.y * stick_sensitivity * delta
	_pitch = clampf(_pitch, deg_to_rad(-max_pitch_degrees), deg_to_rad(max_pitch_degrees))

	# Follow the body; smooth only the height so slopes and steps don't jolt the view.
	var body := target as CharacterBody3D
	var pos := target.global_position
	if target.has_method("get_global_transform_interpolated"):
		pos = target.get_global_transform_interpolated().origin
	_eye_y = lerpf(_eye_y, _target_eye(), 1.0 - exp(-18.0 * delta))
	var bob := 0.0
	if body and body.is_on_floor():
		var speed := Vector2(body.velocity.x, body.velocity.z).length()
		_bob_t += delta * speed * 1.6
		bob = sin(_bob_t) * head_bob * clampf(speed / 5.0, 0.0, 1.5)
	global_transform = Transform3D(Basis.from_euler(Vector3(_pitch, _yaw, 0.0)), Vector3(pos.x, pos.y + _eye_y + bob, pos.z))


func _target_eye() -> float:
	var crouching: bool = target != null and bool(target.get("is_crouching"))
	return eye_height - (crouch_drop if crouching else 0.0)


## Plays the pickaxe swing (called by the game when you hit something).
func swing() -> void:
	if _pickaxe == null:
		return
	if _swing:
		_swing.kill()
	_pickaxe.rotation = Vector3.ZERO
	_swing = create_tween()
	_swing.tween_property(_pickaxe, "rotation:x", -1.1, 0.08).set_trans(Tween.TRANS_QUAD)
	_swing.tween_property(_pickaxe, "rotation:x", 0.0, 0.18).set_trans(Tween.TRANS_BACK)


func _ensure_input_actions() -> void:
	var map := {
		"camera_left": [JOY_AXIS_RIGHT_X, -1.0], "camera_right": [JOY_AXIS_RIGHT_X, 1.0],
		"camera_up": [JOY_AXIS_RIGHT_Y, -1.0], "camera_down": [JOY_AXIS_RIGHT_Y, 1.0],
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.15)
		var e := InputEventJoypadMotion.new()
		e.axis = map[action][0]
		e.axis_value = map[action][1]
		InputMap.action_add_event(action, e)
