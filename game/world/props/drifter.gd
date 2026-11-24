extends Node3D
## A Drifter: a harmless floating creature native to Kepler-Rho IV. It wanders
## slowly around its home spot, bobbing and turning. No collision and no combat.

var home := Vector3.ZERO
var _target := Vector3.ZERO
var _t := 0.0
var _speed := 1.2
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	if home == Vector3.ZERO:
		home = global_position
	_t = _rng.randf() * TAU
	_speed = _rng.randf_range(0.8, 1.6)
	_pick_target()


func _pick_target() -> void:
	_target = home + Vector3(_rng.randf_range(-25, 25), _rng.randf_range(-2, 3), _rng.randf_range(-25, 25))


func _process(delta: float) -> void:
	_t += delta
	var to := _target - global_position
	if to.length() < 1.0:
		_pick_target()
	else:
		global_position += to.normalized() * _speed * delta
		var yaw := atan2(-to.x, -to.z)
		rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-1.5 * delta))
	var body := get_node_or_null("Body") as Node3D
	if body:
		body.position.y = sin(_t * 1.3) * 0.35
		body.scale = Vector3.ONE * (1.0 + sin(_t * 2.6) * 0.06)
