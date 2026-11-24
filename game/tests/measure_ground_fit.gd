extends RefCounted
## Debug check: how far each prop's base corners are from the terrain surface.
## Positive = floating above the ground, negative = buried in it.
## Run from a game_eval: preload(this).new().run(game_node)

const FOOTPRINTS := {
	"Crate": Vector3(0.8, -0.5, 0.55),     # half x, base y (local), half z
	"Terminal": Vector3(0.45, -0.8, 0.3),
	"Tent": Vector3(1.2, -0.8, 1.3),
	"DropPad": Vector3(1.4, -0.03, 1.4),
}


func run(game) -> Dictionary:
	var out := {}
	var camp: Node3D = game.get_parent().get_node("Camp")
	var skip: Array[RID] = []
	for c in camp.get_children():
		if c is CollisionObject3D:
			skip.append(c.get_rid())
	for name in FOOTPRINTS:
		var n: Node3D = camp.get_node(name)
		var f: Vector3 = FOOTPRINTS[name]
		out[name] = _gaps(game, n.global_transform, f, skip)
	var worst_rock := 0.0
	for r in game.get_node("Rocks").get_children():
		var rad: float = r.get_meta("radius") * 0.8
		var g := _gaps(game, r.global_transform.orthonormalized(), Vector3(rad, 0.0, rad), skip)
		worst_rock = maxf(worst_rock, maxf(absf(g.min), absf(g.max)))
	out["rocks_worst_corner_gap"] = snappedf(worst_rock, 0.01)
	return out


func _gaps(game, t: Transform3D, f: Vector3, skip: Array[RID]) -> Dictionary:
	var lo := INF
	var hi := -INF
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p := t * Vector3(f.x * sx, f.y, f.z * sz)
			var gap: float = p.y - game._ground_y(p.x, p.z, skip)
			lo = minf(lo, gap)
			hi = maxf(hi, gap)
	return {"min": snappedf(lo, 0.01), "max": snappedf(hi, 0.01)}
