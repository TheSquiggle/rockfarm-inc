extends Node3D
## Automation: ore deposits, Auto-Miners, conveyor belts to the crate, and the
## Auto-Shipper. All visuals come from scene and material files (res://game/factory).

const DEPOSIT_SCENE := preload("res://game/factory/deposit.tscn")
const MINER_SCENE := preload("res://game/factory/miner.tscn")
const BELT_SCENE := preload("res://game/factory/belt_segment.tscn")
const ITEM_SCENE := preload("res://game/factory/belt_item.tscn")

## Seconds per ore for an Auto-Miner Mk I on each deposit type.
const MINE_TIME := {"iron": 6.0, "quartz": 8.0, "rockfarmite": 14.0, "heartstone": 30.0}
const MINER_STORAGE := 10
const BELT_SPEED := 2.5        # m/s
const BELT_SPACING := 1.0      # seconds between items leaving a miner
const BELT_STEP := 0.5         # m between belt sample points
const BELT_MAX_LENGTH := 120.0  # m
const AUTO_SHIP_INTERVAL := 20.0

var game
var deposits: Array[Node3D] = []
var miners: Array[Dictionary] = []   # {node, deposit, type, stored, timer, send, belt: PackedVector3Array, waiting}
var items: Array[Dictionary] = []    # {node, type, miner, dist}
var miner_speed := 1.0
var auto_ship := false
var _ship_timer := 0.0


# ------------------------------------------------------------------ setup

## `list` = [[type, position], ...] from game.gd (around camp and at each site).
func spawn_deposits(list: Array) -> void:
	for d in list:
		var p: Vector3 = d[1]
		var dep: Node3D = DEPOSIT_SCENE.instantiate()
		add_child(dep)
		dep.global_transform = _flattest_fit(p)
		var type: String = d[0]
		dep.set_meta("type", type)
		for c in ["Crystal1", "Crystal2", "Crystal3"]:
			(dep.get_node(c) as MeshInstance3D).material_override = game.rock_material(type)
		(dep.get_node("Label") as Label3D).text = "%s DEPOSIT" % String(game.ROCKS[type].name).to_upper()
		deposits.append(dep)


## Searches a few meters around `target` for the spot where a deposit's base
## sits flattest on the terrain (needs the least lift to clear the slope).
func _flattest_fit(target: Vector3) -> Transform3D:
	var best := Transform3D()
	var best_lift := INF
	for dx in [-6.0, -3.0, 0.0, 3.0, 6.0]:
		for dz in [-6.0, -3.0, 0.0, 3.0, 6.0]:
			var p := target + Vector3(dx, 0, dz)
			var t: Transform3D = game._ground_fit(p, 0.0, Vector2(1.2, 1.2), game.camp_skip, 30.0)
			var ground: float = game._ground_y(p.x, p.z, game.camp_skip)
			var lift := t.origin.y - ground
			if lift < best_lift:
				best_lift = lift
				best = t
	return best


## Positions taken by deposits, so loose rocks don't spawn on top of them.
func deposit_spots() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for d in deposits:
		out.append(d.global_position)
	return out


# ------------------------------------------------------------------ player actions

func prompt_for(n: Node3D) -> String:
	match n.get_meta("kind"):
		"deposit":
			var name: String = game.ROCKS[n.get_meta("type")].name
			if game.miner_kits > 0:
				return "[E] Build an Auto-Miner on this %s deposit (kits: %d)" % [name, game.miner_kits]
			if game.level < 3:
				return "%s deposit. Auto-Miners unlock at Level 3." % name
			return "%s deposit. Order an Auto-Miner kit at the terminal." % name
		"miner":
			var m := _miner_of(n)
			var name: String = game.ROCKS[m.type].name
			var t := "[E] Take %d %s" % [m.stored, name]
			if m.belt.is_empty():
				if game.belt_kits > 0:
					t += "   [Q] Run a conveyor to the crate (kits: %d)" % game.belt_kits
				elif game.level >= 4:
					t += "   (order a Conveyor kit to automate)"
			else:
				t += "   (conveyor running)"
			return t
	return ""


func interact(n: Node3D) -> void:
	match n.get_meta("kind"):
		"deposit":
			if game.miner_kits <= 0:
				game.hud.toast("You need an Auto-Miner kit." if game.level >= 3 else "Auto-Miners unlock at Level 3.")
				game.sfx("error")
				return
			_build_miner(n)
		"miner":
			_collect(_miner_of(n))


func connect_belt(n: Node3D) -> void:
	if n == null or n.get_meta("kind", "") != "miner":
		return
	var m := _miner_of(n)
	if not m.belt.is_empty():
		game.hud.toast("This miner already has a conveyor.")
		return
	if game.belt_kits <= 0:
		game.hud.toast("You need a Conveyor kit." if game.level >= 4 else "Conveyors unlock at Level 4.")
		game.sfx("error")
		return
	var path := _belt_path(m)
	if path.is_empty():
		game.hud.toast("Too far from the crate for one conveyor (max %d m)." % BELT_MAX_LENGTH)
		game.sfx("error")
		return
	game.belt_kits -= 1
	m.belt = path
	_lay_belt(path)
	_clear_rocks_along(path)
	game.sfx("ship")
	game.hud.toast("Conveyor running to the crate.")


func _build_miner(dep: Node3D) -> void:
	game.miner_kits -= 1
	var type: String = dep.get_meta("type")
	var miner: StaticBody3D = MINER_SCENE.instantiate()
	add_child(miner)
	# Sit on top of the deposit base (0.15 m) with the output chute facing camp.
	var up := dep.global_transform.basis.y.normalized()
	var crate_pos: Vector3 = game.crate_position()
	var to_camp := (crate_pos - dep.global_position).slide(up).normalized()
	var x := up.cross(-to_camp).normalized()  # chute is on the miner's -Z side
	var b := Basis(x, up, x.cross(up))
	miner.global_transform = Transform3D(b, dep.global_position + up * 0.15)
	dep.remove_from_group("interactable")
	dep.get_node("Label").visible = false
	miners.append({"node": miner, "deposit": dep, "type": type, "stored": 0, "timer": 0.0,
		"send": 0.0, "belt": PackedVector3Array(), "waiting": false})
	miner.set_meta("miner_index", miners.size() - 1)
	game.sfx("ship")
	game.hud.toast("Auto-Miner running on the %s deposit." % game.ROCKS[type].name)
	game.focus_cleared()


func _collect(m: Dictionary) -> void:
	if m.stored <= 0:
		game.hud.toast("Nothing to take yet.")
		return
	var w: float = game.ROCKS[m.type].weight
	var took := 0
	while m.stored > 0 and game.pack_weight() + w <= game.pack_capacity():
		m.stored -= 1
		game.pack[m.type] = int(game.pack.get(m.type, 0)) + 1
		took += 1
	if took == 0:
		game.hud.toast("Backpack full.")
		game.sfx("error")
	else:
		game.hud.toast("Took %d %s." % [took, game.ROCKS[m.type].name])
		game.sfx("click")


func _miner_of(n: Node3D) -> Dictionary:
	return miners[int(n.get_meta("miner_index"))]


# ------------------------------------------------------------------ belts

## Ground-hugging points from the miner's chute to the side of the crate.
func _belt_path(m: Dictionary) -> PackedVector3Array:
	var miner: Node3D = m.node
	var start: Vector3 = miner.global_transform * Vector3(0, 0, -1.2)
	var crate: Vector3 = game.crate_position()
	var flat := Vector3(crate.x - start.x, 0, crate.z - start.z)
	var end := crate - flat.normalized() * 1.0
	var length := Vector2(end.x - start.x, end.z - start.z).length()
	if length > BELT_MAX_LENGTH:
		return PackedVector3Array()
	var steps := maxi(int(ceil(length / BELT_STEP)), 1)
	var pts := PackedVector3Array()
	for i in steps + 1:
		var p := start.lerp(end, float(i) / steps)
		p.y = game._ground_y(p.x, p.z, game.camp_skip) + 0.05
		pts.append(p)
	return pts


func _lay_belt(path: PackedVector3Array) -> void:
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var seg: Node3D = BELT_SCENE.instantiate()
		add_child(seg)
		var t := Transform3D.IDENTITY.looking_at(b - a, Vector3.UP)
		t.basis = t.basis * Basis.from_scale(Vector3(1, 1, a.distance_to(b) + 0.02))
		t.origin = (a + b) * 0.5
		seg.global_transform = t


## Loose rocks sitting on a new belt's path are cleared away so nothing overlaps it.
func _clear_rocks_along(path: PackedVector3Array) -> void:
	var rocks: Node = game.get_node_or_null("Rocks")
	if rocks == null:
		return
	for r in rocks.get_children():
		var rock := r as Node3D
		var reach := float(rock.get_meta("radius", 0.5)) + 0.5
		for p in path:
			if Vector2(rock.global_position.x - p.x, rock.global_position.z - p.z).length() < reach:
				rock.queue_free()
				break


func _point_on(path: PackedVector3Array, dist: float) -> Vector3:
	for i in path.size() - 1:
		var seg := path[i].distance_to(path[i + 1])
		if dist <= seg:
			return path[i].lerp(path[i + 1], dist / seg)
		dist -= seg
	return path[path.size() - 1]


func _path_length(path: PackedVector3Array) -> float:
	var l := 0.0
	for i in path.size() - 1:
		l += path[i].distance_to(path[i + 1])
	return l


# ------------------------------------------------------------------ running

func _process(delta: float) -> void:
	if game == null:
		return
	for m in miners:
		_run_miner(m, delta)
	_move_items(delta)
	if auto_ship:
		_ship_timer += delta
		var full: bool = game.crate_weight() >= game.CRATE_LIMIT - 5.0
		if not game.crate.is_empty() and game.cargo_scan().is_empty() and (full or _ship_timer >= AUTO_SHIP_INTERVAL):
			_ship_timer = 0.0
			game.ship(true)


func _run_miner(m: Dictionary, delta: float) -> void:
	if m.stored < MINER_STORAGE:
		m.timer += delta * miner_speed
		if m.timer >= MINE_TIME[m.type]:
			m.timer = 0.0
			m.stored += 1
	m.send -= delta
	if not m.belt.is_empty() and m.stored > 0 and m.send <= 0.0 and not m.waiting:
		m.stored -= 1
		m.send = BELT_SPACING
		var item: MeshInstance3D = ITEM_SCENE.instantiate()
		item.material_override = game.rock_material(m.type)
		add_child(item)
		items.append({"node": item, "type": m.type, "miner": m, "dist": 0.0,
			"length": _path_length(m.belt)})
	var label: Label3D = m.node.get_node("Status")
	label.text = "%s  %d/%d%s" % [String(game.ROCKS[m.type].name).to_upper(), m.stored, MINER_STORAGE,
		"\nCRATE FULL" if m.waiting else ""]


func _move_items(delta: float) -> void:
	for it in items.duplicate():
		var m: Dictionary = it.miner
		it.dist = minf(it.dist + BELT_SPEED * delta, it.length)
		(it.node as Node3D).global_position = _point_on(m.belt, it.dist) + Vector3(0, 0.2, 0)
		if it.dist < it.length:
			continue
		var w: float = game.ROCKS[it.type].weight
		if game.crate_weight() + w <= game.CRATE_LIMIT:
			game.crate[it.type] = int(game.crate.get(it.type, 0)) + 1
			it.node.queue_free()
			items.erase(it)
			m.waiting = false
		else:
			m.waiting = true  # crate is full: hold this ore at the end of the belt
