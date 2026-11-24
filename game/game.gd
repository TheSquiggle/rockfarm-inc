extends Node3D
## Rockfarm Inc. game manager (world, rules, progression). The world is an
## 8 km Terrain3D map of planet Kepler-Rho IV (game/world, made offline by
## game/world/make_heightmap.py and tools/import_world.gd).
## Loads its assets from files; nothing is generated at runtime.
##
## You are an unpaid intern at Field Site 7 on Kepler-Rho IV, where Rockfarm Inc. found
## Rockfarmite. Mine rocks, ship them in the outbound cargo crate (which must
## pass Rockfarm Air Cargo safety rules), and spend credits on supplies and
## equipment that arrive by drop pod. Mining and shipping earn XP. Each level
## unlocks more of the operation, from better pickaxes to Auto-Miners,
## conveyors and an Auto-Shipper. Reaching Level 7 gets you promoted (the win).
## The best ore is at remote sites across the world, marked by beacons. Played in first person.

const HudScript := preload("res://game/hud.gd")
const FactoryScript := preload("res://game/factory.gd")
const ROCK_SCENE := preload("res://game/rocks/rock.tscn")
const BEACON_SCENE := preload("res://game/world/beacon.tscn")
const SPIRE_SCENE := preload("res://game/world/props/rock_spire.tscn")
const DRIFTER_SCENE := preload("res://game/world/props/drifter.tscn")
const WRECK_SCENE := preload("res://game/world/props/wreck.tscn")
const LOG_SCENE := preload("res://game/world/props/survey_log.tscn")
const PLACEMENTS_FILE := "res://game/world/placements.json"
const WIND_FILE := "res://game/audio/wind.wav"
const LOG_XP := 25

## Survey logs left by the last intern. pos = (x, z) from camp; wreck = a crashed wreck sits beside it.
const LOGS := [
	{"title": "Day one", "pos": Vector2(85, -60), "wreck": true,
		"text": "Intern 0006 here. HR says the drop pod \"mostly\" lands on the pad. Mine landed over here, upside down. Note to whoever comes next: don't stand near the pad, and don't stand near here either."},
	{"title": "The long canyon", "pos": Vector2(-1290, 60), "wreck": false,
		"text": "I followed the canyon for an hour to find where it ends. It does not end. It just keeps being canyon. I did find a lot of Sulfur, which I'm not allowed to ship, so that was nice."},
	{"title": "Blue Bowl", "pos": Vector2(-1420, 1320), "wreck": false,
		"text": "Found the blue stuff! There's a whole crater of Rockfarmite here. It glows a little at dusk. Or my eyes do. HR says eye strain is not covered."},
	{"title": "Drifters", "pos": Vector2(560, -1430), "wreck": false,
		"text": "The floating jelly things are called Drifters. They're harmless. If you hum, they drift a little closer. I have tested this many, many times. For science."},
	{"title": "One bar", "pos": Vector2(-2510, -210), "wreck": false,
		"text": "Climbed the mesas to get a signal. Got one bar. Used it to order a snack. Totally worth the climb."},
	{"title": "Probe SP-2", "pos": Vector2(1190, 590), "wreck": true,
		"text": "This is survey probe SP-2, the probe that discovered Rockfarmite. It discovered this spot by crashing into it. Rockfarm Inc. lists it as \"a successful landing\"."},
	{"title": "The humming crater", "pos": Vector2(1530, 1480), "wreck": false,
		"text": "The giant crater hums at night. The Heartstones are down in the middle. My pickaxe just bounces off them. If you're reading this, I hope yours doesn't."},
	{"title": "Top of the world", "pos": Vector2(-320, -2850), "wreck": true,
		"text": "Highest place I could get to. You can see the whole site from up here, all the way to the walls. Tell HR I'd like a raise. Signed, Intern 0006 (still unpaid)."},
]
const POD_SCENE := preload("res://game/pod.tscn")
const CHIPS_SCENE := preload("res://game/chips.tscn")
const ROCK_MATERIAL := "res://game/materials/rock_%s.tres"
const SFX_FILE := "res://game/audio/%s.wav"

## Rock catalogue. "tier" = pickaxe level needed. "contraband" = cargo-rule reason (empty = allowed).
const ROCKS := {
	"stone": {"name": "Stone", "value": 1, "weight": 2.0, "hits": 2, "tier": 1,
		"color": Color(0.55, 0.53, 0.5), "size": 0.9, "contraband": ""},
	"iron": {"name": "Iron Ore", "value": 4, "weight": 3.0, "hits": 4, "tier": 1,
		"color": Color(0.62, 0.36, 0.24), "size": 1.0, "contraband": ""},
	"quartz": {"name": "Quartz", "value": 9, "weight": 1.0, "hits": 5, "tier": 1,
		"color": Color(0.96, 0.86, 0.92), "size": 0.7, "contraband": ""},
	"rockfarmite": {"name": "Rockfarmite", "value": 35, "weight": 2.0, "hits": 8, "tier": 2,
		"color": Color(0.2, 0.95, 1.0), "size": 0.85, "contraband": ""},
	"sulfur": {"name": "Sulfur Geode", "value": 12, "weight": 2.0, "hits": 3, "tier": 1,
		"color": Color(0.95, 0.85, 0.12), "size": 0.8,
		"contraband": "it burns, so it can't go in the hold"},
	"enhydro": {"name": "Enhydro Geode", "value": 8, "weight": 2.0, "hits": 3, "tier": 1,
		"color": Color(0.3, 0.5, 0.95), "size": 0.75,
		"contraband": "it has water sealed inside and can burst"},
	"heartstone": {"name": "Heartstone", "value": 60, "weight": 15.0, "hits": 18, "tier": 3,
		"color": Color(1.0, 0.3, 0.55), "size": 1.7, "contraband": ""},
}

## Loose rocks on the map: spawn weights, plus a few placed close to camp so the game starts fast.
const SPAWN_WEIGHTS := {"stone": 32, "iron": 22, "quartz": 14, "rockfarmite": 10, "heartstone": 4, "sulfur": 9, "enhydro": 9}
const FORCED_ROCKS := ["stone", "stone", "iron", "quartz", "enhydro", "sulfur", "rockfarmite"]

## Total XP needed to reach each level (index = level - 1). Level 7 is the top.
const LEVEL_XP := [0, 30, 100, 250, 500, 900, 1500]
const MAX_LEVEL := 7
## What each level unlocks, as shown to the player.
const UNLOCKS := {
	2: "Pickaxe Mk II (breaks Rockfarmite) and Work Boots",
	3: "Auto-Miner kits. Build one on an ore deposit with E",
	4: "Conveyor kits. At a miner, press Q to run a belt to the crate",
	5: "Auto-Shipper. The crate ships itself when it's full or every 20 seconds",
	6: "Pickaxe Mk III (breaks Heartstones) and Miner Mk II (miners work twice as fast)",
	7: "Promotion to Paid Intern",
}

## Kepler-Rho IV: teal-violet sky, salmon haze, a warm low sun.
const LOOK := {
	"ground": Color(0.55, 0.36, 0.3), "sky_top": Color(0.16, 0.32, 0.42),
	"sky_horizon": Color(0.95, 0.62, 0.5), "fog": Color(0.86, 0.6, 0.52), "sun": 1.15,
}

## Remote sites across the 8 km world, each marked by a beacon. pos = (x, z) in meters
## from camp (north is -z). Deposits are [type, x offset, z offset]; rocks spawn around the site.
const SITES := [
	{"name": "Blue Bowl", "pos": Vector2(-1500, 1400), "radius": 250.0, "rock_count": 35,
		"deposits": [["rockfarmite", 0, 0], ["rockfarmite", 60, -40]],
		"rocks": {"rockfarmite": 30, "quartz": 20, "stone": 20, "enhydro": 12}},
	{"name": "Heartstone Crater", "pos": Vector2(2050, 1900), "radius": 300.0, "rock_count": 35,
		"deposits": [["heartstone", 0, 0], ["heartstone", 50, 60], ["rockfarmite", -70, 30]],
		"rocks": {"heartstone": 25, "rockfarmite": 15, "stone": 25, "sulfur": 15}},
	{"name": "Mesa Quarry", "pos": Vector2(-2600, -150), "radius": 220.0, "rock_count": 30,
		"deposits": [["quartz", 0, 0], ["quartz", -50, 45]],
		"rocks": {"quartz": 35, "stone": 25, "iron": 10, "enhydro": 10}},
	{"name": "Iron Ridge", "pos": Vector2(500, -1500), "radius": 220.0, "rock_count": 30,
		"deposits": [["iron", 0, 0], ["iron", 55, 30], ["quartz", -40, -50]],
		"rocks": {"iron": 35, "stone": 25, "sulfur": 15}},
	{"name": "Canyon Floor", "pos": Vector2(-1440, 140), "radius": 160.0, "rock_count": 25,
		"deposits": [["rockfarmite", 0, 0]],
		"rocks": {"sulfur": 20, "enhydro": 20, "rockfarmite": 15, "stone": 20}},
]

const BACKPACK_BASE := 30.0
## Rockfarm Air Cargo weight limit per crate. Deliberately not upgradable.
const CRATE_LIMIT := 50.0
const CARGO_FINE := 15
const POD_DELAY := 6.0
const MINE_COOLDOWN := 0.3
## How far you can reach (first person: you use whatever the crosshair is on).
const REACH := 4.0

@export var player_path: NodePath
@export var rock_count := 75
@export var spawn_radius_min := 9.0
@export var spawn_radius_max := 46.0

var player: CharacterBody3D
var hud
var factory

var food := 100.0
var water := 100.0
var health := 100.0
var credits := 10
var pick_level := 1
var pack_upgrades := 0
var has_boots := false
var rations := 2
var waters := 2
var medkits := 0
var miner_kits := 0
var belt_kits := 0
var pack := {}   # rock id -> count (carried)
var crate := {}  # rock id -> count (loaded for shipping)
var shipped_rockfarmite := 0
var level := 1
var xp := 0
var game_won := false
var total_earned := 0
var orders: Array = []      # ordered, not yet delivered
var pod: StaticBody3D
var pod_contents: Array = []
var camp_skip: Array[RID] = []  # camp bodies, ignored by ground raycasts

var ui_open := false
var _rng := RandomNumberGenerator.new()
var _focus: Node3D
var _mine_timer := 0.0
var _pod_timer := -1.0
var _spawn_point := Vector3(0, 1.6, 5)
var _pad_pos := Vector3(0, 0.5, -8)
var _pad_basis := Basis.IDENTITY  # the drop pad's tilt, so the pod lands flush on it
var _rock_mats := {}  # rock id -> Material loaded from res://game/materials
var _world: Node3D     # the Terrain3D node
var logs_read: Array[int] = []
var reading_log := -1   # index of the log open on screen
var _spire_spots: Array[Vector3] = []


func _ready() -> void:
	_rng.randomize()
	_setup_input()
	player = get_node_or_null(player_path) as CharacterBody3D
	if player == null:
		player = _find_player(get_tree().root)
	if player:
		player.global_position = _spawn_point + Vector3(0, 60, 0)
		player.collision_mask |= 2  # also collide with rocks and machines (layer 2)
	hud = HudScript.new()
	hud.game = self
	add_child(hud)
	factory = FactoryScript.new()
	factory.name = "Factory"
	factory.game = self
	add_child(factory)
	_world = get_parent().get_node_or_null("World")
	_sfx_setup()
	for id in ROCKS:
		_rock_mats[id] = load(ROCK_MATERIAL % id)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_seat_camp()
	_apply_look()
	factory.spawn_deposits(_deposit_list())
	_place_world_props()
	_spawn_rocks()
	_place_beacons()
	_place_logs()
	_start_wind()
	player.global_position = _spawn_point
	player.velocity = Vector3.ZERO
	hud.show_welcome()


func _find_player(n: Node) -> CharacterBody3D:
	if n is CharacterBody3D:
		return n
	for c in n.get_children():
		var p := _find_player(c)
		if p:
			return p
	return null


# ------------------------------------------------------------------ loop

func _process(delta: float) -> void:
	if player == null:
		return
	_mine_timer -= delta
	if _pod_timer > 0.0:
		_pod_timer -= delta
		if _pod_timer <= 0.0:
			_deliver_pod()
	if not ui_open:
		_update_needs(delta)
		_update_focus()
	if player.global_position.y < -400.0:
		player.global_position = _spawn_point
		player.velocity = Vector3.ZERO
	hud.refresh()


func _update_needs(delta: float) -> void:
	food = maxf(food - 0.3 * delta, 0.0)
	water = maxf(water - 0.4 * delta, 0.0)
	if food <= 0.0 or water <= 0.0:
		health -= 3.0 * delta
	elif food > 50.0 and water > 50.0:
		health = minf(health + 1.0 * delta, 100.0)
	if health <= 0.0:
		_faint()


## First person: the focus is whatever the crosshair points at within reach.
func _update_focus() -> void:
	var best: Node3D = null
	var cam := get_viewport().get_camera_3d()
	if cam:
		var from := cam.global_position
		var to := from - cam.global_transform.basis.z * REACH
		var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 2)
		q.exclude = [player.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit:
			var n: Node = hit.collider
			while n != null and n != self and not (n.has_meta("kind") and n.is_in_group("interactable")):
				n = n.get_parent()
			if n != null and n != self and n is Node3D:
				best = n
	_focus = best
	hud.set_prompt(_prompt_for(best))


## Called by the factory when the focused node stops being interactable.
func focus_cleared() -> void:
	_focus = null


func _prompt_for(n: Node3D) -> String:
	if n == null:
		return ""
	match n.get_meta("kind"):
		"rock":
			var def: Dictionary = ROCKS[n.get_meta("type")]
			if pick_level < def.tier:
				return "%s (needs Pickaxe Mk %s)" % [def.name, "II" if def.tier == 2 else "III"]
			return "[LMB / E] Mine %s  (%d hp)" % [def.name, n.get_meta("hp")]
		"ship":
			return "[E] Open the outbound crate"
		"shop":
			return "[E] Use the supply terminal"
		"pod":
			return "[E] Open drop pod"
		"deposit", "miner":
			return factory.prompt_for(n)
		"log":
			var i: int = n.get_meta("log_index")
			return "[E] Read survey log: %s%s" % [LOGS[i].title, "  (read)" if logs_read.has(i) else ""]
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if ui_open:
		return
	if event.is_action_pressed("interact"):
		_interact(false)
	elif event.is_action_pressed("mine"):
		_interact(true)
	elif event.is_action_pressed("conveyor"):
		if _focus and is_instance_valid(_focus):
			factory.connect_belt(_focus)
	elif event.is_action_pressed("eat"):
		eat()
	elif event.is_action_pressed("drink"):
		drink()
	elif event.is_action_pressed("crack"):
		crack_enhydro()
	elif event.is_action_pressed("medkit"):
		use_medkit()
	elif event.is_action_pressed("help"):
		hud.open_modal("help")


func _interact(mine_only: bool) -> void:
	if _focus == null or not is_instance_valid(_focus):
		return
	var kind: String = _focus.get_meta("kind")
	if mine_only and kind != "rock":
		return
	match kind:
		"rock":
			_hit_rock(_focus)
		"ship":
			hud.open_ship()
		"shop":
			hud.open_shop()
		"pod":
			_open_pod()
		"deposit", "miner":
			factory.interact(_focus)
		"log":
			read_log(int(_focus.get_meta("log_index")))


func set_ui_open(open: bool) -> void:
	ui_open = open
	if player:
		player.set_physics_process(not open)
		player.velocity = Vector3.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	hud.set_prompt("")


# ------------------------------------------------------------------ helpers for the factory

func rock_material(id: String) -> Material:
	return _rock_mats[id]


func crate_position() -> Vector3:
	var c := get_parent().get_node_or_null("Camp/Crate") as Node3D
	return c.global_position if c else Vector3(3.5, 1, -3)


# ------------------------------------------------------------------ mining

func pack_capacity() -> float:
	return BACKPACK_BASE + 20.0 * pack_upgrades


func pack_weight() -> float:
	return _weight_of(pack)


func _weight_of(d: Dictionary) -> float:
	var w := 0.0
	for id in d:
		w += ROCKS[id].weight * d[id]
	return w


func _hit_rock(rock: StaticBody3D) -> void:
	if _mine_timer > 0.0 or not rock.is_in_group("interactable"):
		return
	var id: String = rock.get_meta("type")
	var def: Dictionary = ROCKS[id]
	if pick_level < def.tier:
		hud.toast("Your pickaxe just bounces off. You need a Pickaxe Mk %s." % ("II" if def.tier == 2 else "III"))
		sfx("error")
		return
	if pack_weight() + def.weight > pack_capacity():
		hud.toast("Backpack full (%.0f lb). Ship some rocks first." % pack_capacity())
		sfx("error")
		return
	_mine_timer = MINE_COOLDOWN
	_swing_pickaxe()
	var hp: int = int(rock.get_meta("hp")) - pick_level
	_punch(rock.get_node("Mesh"))
	_chips(rock.global_position + Vector3.UP * 0.5, def.color)
	if hp > 0:
		rock.set_meta("hp", hp)
		sfx("hit")
		return
	sfx("break")
	pack[id] = int(pack.get(id, 0)) + 1
	if def.contraband != "":
		hud.toast("+1 %s. This one can't be shipped." % def.name)
	else:
		hud.toast("+1 %s (%.0f lb)" % [def.name, def.weight])
	add_xp(int(def.hits))
	_deplete(rock)


func _swing_pickaxe() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam and cam.has_method("swing"):
		cam.swing()


func _deplete(rock: StaticBody3D) -> void:
	rock.remove_from_group("interactable")
	_focus = null
	rock.visible = false
	rock.get_node("Shape").set_deferred("disabled", true)
	get_tree().create_timer(_rng.randf_range(45.0, 75.0)).timeout.connect(_respawn.bind(rock))


func _respawn(rock) -> void:  # untyped: the rock may have been freed (restart)
	if not is_instance_valid(rock) or rock.is_queued_for_deletion():
		return
	var id := _pick_rock_type(rock.get_meta("weights", SPAWN_WEIGHTS))
	_dress_rock(rock, id)
	_settle_rock(rock)
	rock.visible = true
	rock.get_node("Shape").set_deferred("disabled", false)
	rock.add_to_group("interactable")


func _punch(n: Node3D) -> void:
	var base: Vector3 = n.get_meta("base_scale", n.scale)
	n.set_meta("base_scale", base)
	var tw := create_tween()
	tw.tween_property(n, "scale", base * 0.85, 0.05)
	tw.tween_property(n, "scale", base, 0.12).set_trans(Tween.TRANS_BACK)


func _chips(pos: Vector3, color: Color) -> void:
	var p: CPUParticles3D = CHIPS_SCENE.instantiate()
	p.color = color
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


# ------------------------------------------------------------------ shipping

func crate_weight() -> float:
	return _weight_of(crate)


func crate_value() -> int:
	var v := 0
	for id in crate:
		v += int(ROCKS[id].value) * int(crate[id])
	return v


## Returns cargo-rule problems with the current crate (empty array = cleared).
func cargo_scan() -> Array:
	var issues := []
	for id in crate:
		if crate[id] > 0 and ROCKS[id].contraband != "":
			issues.append("%s: %s" % [ROCKS[id].name, ROCKS[id].contraband])
	if crate_weight() > CRATE_LIMIT:
		issues.append("over the %d lb weight limit" % CRATE_LIMIT)
	return issues


func load_one(id: String) -> bool:
	if int(pack.get(id, 0)) <= 0:
		return false
	if crate_weight() + ROCKS[id].weight > CRATE_LIMIT:
		hud.toast("Crate would exceed the %d lb limit." % CRATE_LIMIT)
		sfx("error")
		return false
	pack[id] -= 1
	crate[id] = int(crate.get(id, 0)) + 1
	_clean()
	return true


func unload_one(id: String) -> void:
	if int(crate.get(id, 0)) <= 0:
		return
	crate[id] -= 1
	pack[id] = int(pack.get(id, 0)) + 1
	_clean()


func drop_one(id: String) -> void:
	if int(pack.get(id, 0)) > 0:
		pack[id] -= 1
		_clean()


## Loads the most valuable cargo-legal rocks per pound until the crate is full.
func auto_pack() -> void:
	var ids := pack.keys().filter(func(i): return ROCKS[i].contraband == "")
	ids.sort_custom(func(a, b): return ROCKS[a].value / ROCKS[a].weight > ROCKS[b].value / ROCKS[b].weight)
	for id in ids:
		while int(pack.get(id, 0)) > 0 and crate_weight() + ROCKS[id].weight <= CRATE_LIMIT:
			pack[id] -= 1
			crate[id] = int(crate.get(id, 0)) + 1
	_clean()


## Ships the crate. `auto` = sent by the Auto-Shipper (quieter: a toast, not an email).
func ship(auto := false) -> void:
	if crate.is_empty():
		hud.toast("The crate is empty.")
		return
	var issues := cargo_scan()
	if not issues.is_empty():
		crate.clear()
		credits = maxi(credits - CARGO_FINE, 0)
		email("Cargo Safety Notice",
			"Inspection stopped your crate (%s). We kept the rocks and took a %d cr fine out of your stipend."
			% [", ".join(issues), CARGO_FINE])
		sfx("error")
		return
	var value := crate_value()
	var rf := int(crate.get("rockfarmite", 0))
	var hs := int(crate.get("heartstone", 0))
	credits += value
	total_earned += value
	shipped_rockfarmite += rf
	crate.clear()
	sfx("ship")
	if auto:
		hud.toast("Auto-Shipper sent a crate: +%d cr" % value)
	else:
		var line := "Got your crate. %d cr added to your account." % value
		if hs > 0:
			line += " A Heartstone. Half the office came over to look."
		elif rf > 0:
			line += " The board is very happy about the Rockfarmite."
		email("Rockfarm Inc. Receiving", line)
	add_xp(value)


func _clean() -> void:
	for d in [pack, crate]:
		for id in d.keys():
			if d[id] <= 0:
				d.erase(id)


# ------------------------------------------------------------------ progression

func add_xp(amount: int) -> void:
	if game_won or amount <= 0:
		return
	xp += amount
	while level < MAX_LEVEL and xp >= LEVEL_XP[level]:
		level += 1
		_on_level_up()


func _on_level_up() -> void:
	sfx("win")
	hud.toast("LEVEL %d! Unlocked: %s" % [level, UNLOCKS[level]])
	if level >= MAX_LEVEL:
		game_won = true
		hud.open_modal("win")
		return
	email("Rockfarm Inc. HR", "You reached Level %d. New at the supply terminal: %s." % [level, UNLOCKS[level]])


## XP still needed for the next level, as "120 / 250" (or "" at the top level).
func xp_text() -> String:
	if level >= MAX_LEVEL:
		return "%d XP" % xp
	return "%d / %d XP" % [xp, LEVEL_XP[level]]


## Top-right goal: what the next level unlocks.
func level_goal_text() -> String:
	if level >= MAX_LEVEL:
		return "You're a Paid Intern. Keep the operation running."
	return "Next, Level %d: %s" % [level + 1, UNLOCKS[level + 1]]


func restart() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_tree().reload_current_scene()


# ------------------------------------------------------------------ shop & delivery

const ITEM_NAMES := {
	"ration": "Ration Pack", "water": "Water Jug", "medkit": "First Aid Kit",
	"pick2": "Pickaxe Mk II", "pick3": "Pickaxe Mk III", "pack": "Bigger Backpack",
	"boots": "Work Boots", "miner": "Auto-Miner kit", "belt": "Conveyor kit",
	"autoship": "Auto-Shipper", "miner2": "Miner Mk II upgrade",
}


## Player-facing name for a shop item id.
func item_name(id: String) -> String:
	return ITEM_NAMES.get(id, id)


func _owned_or_coming(id: String) -> bool:
	return orders.has(id) or pod_contents.has(id)


## Everything the terminal lists. "level" = level needed; items above the
## player's level are shown as locked so they know what's coming.
func shop_items() -> Array:
	var items := [
		{"id": "ration", "name": "Ration Pack", "desc": "+50 food.", "cost": 6, "level": 1},
		{"id": "water", "name": "Water Jug", "desc": "+50 water.", "cost": 5, "level": 1},
		{"id": "medkit", "name": "First Aid Kit", "desc": "+50 health.", "cost": 10, "level": 1},
	]
	var pending_packs := orders.count("pack") + pod_contents.count("pack")
	if pack_upgrades + pending_packs < 3:
		items.append({"id": "pack", "name": "Bigger Backpack", "desc": "+20 lb carry capacity.",
			"cost": 30 * (pack_upgrades + pending_packs + 1), "level": 1})
	if pick_level < 2 and not _owned_or_coming("pick2"):
		items.append({"id": "pick2", "name": "Pickaxe Mk II", "desc": "2x damage. Breaks Rockfarmite.", "cost": 40, "level": 2})
	if not has_boots and not _owned_or_coming("boots"):
		items.append({"id": "boots", "name": "Work Boots", "desc": "+35% move speed.", "cost": 45, "level": 2})
	items.append({"id": "miner", "name": "Auto-Miner kit", "desc": "Build on an ore deposit. Mines on its own.", "cost": 60, "level": 3})
	items.append({"id": "belt", "name": "Conveyor kit", "desc": "Belt from one miner to the crate.", "cost": 35, "level": 4})
	if not factory.auto_ship and not _owned_or_coming("autoship"):
		items.append({"id": "autoship", "name": "Auto-Shipper", "desc": "The crate ships itself.", "cost": 120, "level": 5})
	if pick_level < 3 and not _owned_or_coming("pick3"):
		items.append({"id": "pick3", "name": "Pickaxe Mk III", "desc": "3x damage. Breaks Heartstones.", "cost": 110, "level": 6})
	if factory.miner_speed < 2.0 and not _owned_or_coming("miner2"):
		items.append({"id": "miner2", "name": "Miner Mk II upgrade", "desc": "All miners work twice as fast.", "cost": 150, "level": 6})
	return items


func buy(item: Dictionary) -> void:
	if level < int(item.get("level", 1)):
		hud.toast("Unlocks at Level %d." % item.level)
		return
	if credits < int(item.cost):
		hud.toast("Not enough credits.")
		return
	credits -= int(item.cost)
	orders.append(item.id)
	if _pod_timer <= 0.0:
		_pod_timer = POD_DELAY
	hud.toast("Ordered %s. Watch the drop zone." % item.name)


func _deliver_pod() -> void:
	if orders.is_empty():
		return
	pod_contents.append_array(orders)
	orders.clear()
	if pod and is_instance_valid(pod):
		email("Rockfarm Logistics", "We added your new order to the pod at the drop zone.")
		return
	pod = POD_SCENE.instantiate()
	add_child(pod)
	var rest := _pad_pos + _pad_basis.y * (0.06 + 0.6)  # pad is 6 cm thick, pod 1.2 m tall
	pod.global_transform = Transform3D(_pad_basis, rest + Vector3(0, 40, 0))
	var tw := create_tween()
	tw.tween_property(pod, "global_position", rest, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func(): _chips(_pad_pos + Vector3.UP * 0.3, Color(0.6, 0.55, 0.45)))
	email("Rockfarm Logistics", "Your drop pod landed at the drop zone.")


func _open_pod() -> void:
	var got := []
	for id in pod_contents:
		match id:
			"ration": rations += 1
			"water": waters += 1
			"medkit": medkits += 1
			"pick2": pick_level = maxi(pick_level, 2)
			"pick3": pick_level = 3
			"pack": pack_upgrades += 1
			"miner": miner_kits += 1
			"belt": belt_kits += 1
			"autoship": factory.auto_ship = true
			"miner2": factory.miner_speed = 2.0
			"boots":
				has_boots = true
				player.set("walk_speed", float(player.get("walk_speed")) * 1.35)
				player.set("sprint_speed", float(player.get("sprint_speed")) * 1.35)
		got.append(id)
	pod_contents.clear()
	pod.queue_free()
	pod = null
	_focus = null
	hud.toast("Unpacked: %s" % ", ".join(got.map(item_name)))
	sfx("ship")


# ------------------------------------------------------------------ needs

func eat() -> void:
	if rations <= 0:
		hud.toast("No rations. Order some at the supply terminal.")
	elif food >= 99.0:
		hud.toast("You're not hungry.")
	else:
		rations -= 1
		food = minf(food + 50.0, 100.0)


func drink() -> void:
	if waters <= 0:
		hud.toast("No water. Order some at the supply terminal.")
	elif water >= 99.0:
		hud.toast("You're not thirsty.")
	else:
		waters -= 1
		water = minf(water + 50.0, 100.0)


func crack_enhydro() -> void:
	if int(pack.get("enhydro", 0)) <= 0:
		hud.toast("No Enhydro Geodes in your backpack.")
		return
	pack["enhydro"] -= 1
	_clean()
	water = minf(water + 30.0, 100.0)
	hud.toast("You crack the geode and drink the water inside. It tastes like rock.")


func use_medkit() -> void:
	if medkits <= 0:
		hud.toast("No first aid kits.")
	else:
		medkits -= 1
		health = minf(health + 50.0, 100.0)


func _faint() -> void:
	pack.clear()
	food = 40.0
	water = 40.0
	health = 60.0
	player.global_position = _spawn_point
	player.velocity = Vector3.ZERO
	email("Rockfarm Inc. HR",
		"Someone found you passed out and dragged you back to camp. Your backpack didn't make it. Please remember to eat. Food is not a company benefit.")


func email(from: String, body: String) -> void:
	hud.add_email(from, body)


# ------------------------------------------------------------------ site look

func _apply_look() -> void:
	var scene := get_parent()
	var env_node := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env_node and env_node.environment:
		var env := env_node.environment
		env.fog_light_color = LOOK.fog
		env.fog_density = 0.0009  # thin haze so the 8 km vistas stay visible
		env.fog_sky_affect = 0.35
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 0.9
		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sky := env.sky.sky_material as ProceduralSkyMaterial
			sky.sky_top_color = LOOK.sky_top
			sky.sky_horizon_color = LOOK.sky_horizon
			sky.ground_horizon_color = LOOK.ground.lightened(0.2)
			sky.ground_bottom_color = LOOK.ground.darkened(0.4)
	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		sun.light_energy = LOOK.sun


# ------------------------------------------------------------------ sites & navigation

## Deposits near camp (angle in degrees, distance in m) plus every site's deposits.
const CAMP_DEPOSITS := [
	["iron", 35.0, 15.0], ["quartz", 145.0, 17.0], ["iron", 215.0, 19.0],
	["rockfarmite", 300.0, 23.0],
]


func _deposit_list() -> Array:
	var out := []
	for d in CAMP_DEPOSITS:
		var a := deg_to_rad(d[1])
		out.append([d[0], Vector3(cos(a) * d[2], 0, sin(a) * d[2])])
	for site in SITES:
		for d in site.deposits:
			out.append([d[0], Vector3(site.pos.x + d[1], 0, site.pos.y + d[2])])
	return out


func _place_beacons() -> void:
	for site in SITES:
		var b: Node3D = BEACON_SCENE.instantiate()
		add_child(b)
		var p := Vector3(site.pos.x + 8.0, 0, site.pos.y + 8.0)
		b.global_transform = _ground_fit(p, 0.0, Vector2(0.5, 0.5), [], 10.0)
		(b.get_node("Label") as Label3D).text = String(site.name).to_upper()


## Compass word for a direction on the map (north is -z).
func compass(v: Vector2) -> String:
	var names := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var ang := fposmod(rad_to_deg(atan2(v.x, -v.y)), 360.0)
	return names[int(round(ang / 45.0)) % 8]


func _dist_text(m: float) -> String:
	return "%.1f km" % (m / 1000.0) if m >= 1000.0 else "%d m" % int(m)


## One HUD line: where camp is and the nearest site you're not standing at.
func nav_text() -> String:
	var p := Vector2(player.global_position.x, player.global_position.z)
	var to_camp := -p
	var t := "Camp: %s %s" % [_dist_text(to_camp.length()), compass(to_camp)] if to_camp.length() > 60.0 else "At camp"
	var best := ""
	var best_d := INF
	for site in SITES:
		var d: Vector2 = site.pos - p
		if d.length() < best_d and d.length() > 150.0:
			best_d = d.length()
			best = "%s: %s %s" % [site.name, _dist_text(d.length()), compass(d)]
	return t + "   " + best


## Site list for the help screen, measured from camp.
func sites_text() -> String:
	var lines: Array[String] = []
	for site in SITES:
		var kinds := {}
		for d in site.deposits:
			kinds[ROCKS[d[0]].name] = true
		lines.append("%s: %s %s of camp (deposits: %s)" % [site.name, _dist_text(site.pos.length()),
			compass(site.pos), ", ".join(kinds.keys())])
	return "\n".join(lines)


# ------------------------------------------------------------------ world props, logs, ambience

## Rock spires and Drifters, placed where game/world/make_props.py decided.
## (Plants and crystals are baked into the terrain data itself.)
func _place_world_props() -> void:
	var placements: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLACEMENTS_FILE))
	var holder := Node3D.new()
	holder.name = "Props"
	add_child(holder)
	for sp in placements.spires:
		var spire: Node3D = SPIRE_SCENE.instantiate()
		holder.add_child(spire)
		var s: float = sp[3]
		var t := _ground_fit(Vector3(sp[0], 0, sp[1]), sp[2], Vector2(1.4, 1.4) * s, [], 8.0)
		spire.global_transform = Transform3D(t.basis.scaled(Vector3.ONE * s), t.origin - t.basis.y * 0.3 * s)
		_spire_spots.append(spire.global_position)
	for d in placements.drifters:
		var drifter: Node3D = DRIFTER_SCENE.instantiate()
		var pos := Vector3(d[0], 0, d[1])
		pos.y = _ground_y(pos.x, pos.z) + float(d[2])
		drifter.set("home", pos)
		holder.add_child(drifter)
		drifter.global_position = pos


func _place_logs() -> void:
	for i in LOGS.size():
		var entry: Dictionary = LOGS[i]
		var post: Node3D = LOG_SCENE.instantiate()
		add_child(post)
		var p := Vector3(entry.pos.x, 0, entry.pos.y)
		post.global_transform = _ground_fit(p, 0.0, Vector2(0.3, 0.2), [], 10.0)
		post.set_meta("log_index", i)
		if entry.wreck:
			var wreck: Node3D = WRECK_SCENE.instantiate()
			add_child(wreck)
			var w := p + Vector3(4.5, 0, 2.0)
			wreck.global_transform = _ground_fit(w, 0.6, Vector2(2.2, 1.3), [], 20.0)
			wreck.global_position -= wreck.global_transform.basis.y * 0.35  # half-buried from the crash


func read_log(i: int) -> void:
	reading_log = i
	if not logs_read.has(i):
		logs_read.append(i)
		add_xp(LOG_XP)
		hud.toast("Survey log found (%d/%d). +%d XP" % [logs_read.size(), LOGS.size(), LOG_XP])
	sfx("click")
	hud.open_modal("log")


func _start_wind() -> void:
	var wind := AudioStreamPlayer.new()
	wind.name = "Wind"
	wind.stream = load(WIND_FILE)
	wind.volume_db = -16.0
	add_child(wind)
	wind.play()


# ------------------------------------------------------------------ sound (files in res://game/audio)

var _sfx: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []


func _sfx_setup() -> void:
	for sound in ["hit", "break", "ship", "error", "win", "click"]:
		_sfx[sound] = load(SFX_FILE % sound)
	for i in 4:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx_players.append(p)


func sfx(sound: String) -> void:
	if not _sfx.has(sound):
		return
	for p in _sfx_players:
		if not p.playing:
			p.stream = _sfx[sound]
			p.play()
			return


# ------------------------------------------------------------------ world (camp is in main.tscn)

func _pick_rock_type(weights: Dictionary = SPAWN_WEIGHTS) -> String:
	var total := 0
	for id in weights:
		total += int(weights[id])
	var r := _rng.randi_range(1, total)
	for id in weights:
		r -= int(weights[id])
		if r <= 0:
			return id
	return "stone"


func _spawn_rocks() -> void:
	var holder := Node3D.new()
	holder.name = "Rocks"
	add_child(holder)
	var keep_clear: Array[Vector3] = factory.deposit_spots()
	keep_clear.append_array(_spire_spots)
	_spawn_field(holder, Vector3.ZERO, spawn_radius_min, spawn_radius_max, rock_count, SPAWN_WEIGHTS, FORCED_ROCKS, keep_clear)
	for site in SITES:
		var c := Vector3(site.pos.x, 0, site.pos.y)
		_spawn_field(holder, c, 6.0, site.radius, site.rock_count, site.rocks, [], keep_clear)


func _spawn_field(holder: Node3D, center: Vector3, r_min: float, r_max: float, count: int,
		weights: Dictionary, forced: Array, keep_clear: Array[Vector3]) -> void:
	var placed: Array[Vector3] = []
	var tries := 0
	while placed.size() < count and tries < count * 20:
		tries += 1
		var ang := _rng.randf() * TAU
		var rad := _rng.randf_range(r_min, r_max)
		if placed.size() < forced.size():
			rad = _rng.randf_range(r_min, 16.0)
		var p := center + Vector3(cos(ang) * rad, 0, sin(ang) * rad)
		var ok := true
		for q in placed:
			if q.distance_to(p) < 2.6:
				ok = false
				break
		for q in keep_clear:
			if Vector2(q.x - p.x, q.z - p.z).length() < 3.5:
				ok = false
				break
		if not ok:
			continue
		p.y = _ground_y(p.x, p.z)
		placed.append(p)
		var id: String = forced[placed.size() - 1] if placed.size() <= forced.size() else _pick_rock_type(weights)
		# rock.tscn sits on collision layer 2 so ground raycasts never land on rocks.
		var rock: StaticBody3D = ROCK_SCENE.instantiate()
		holder.add_child(rock)
		rock.global_position = p
		rock.set_meta("weights", weights)  # respawns keep the field's mix
		_dress_rock(rock, id)
		_settle_rock(rock)


## Sets a rock instance's type: its material file, size and a random turn.
func _dress_rock(rock: StaticBody3D, id: String) -> void:
	var def: Dictionary = ROCKS[id]
	rock.set_meta("type", id)
	rock.set_meta("hp", def.hits)
	var s: float = def.size * _rng.randf_range(0.85, 1.25)
	rock.set_meta("radius", s * 0.6)
	rock.scale = Vector3.ONE * s
	var mi: MeshInstance3D = rock.get_node("Mesh")
	mi.material_override = _rock_mats[id]
	mi.scale = Vector3(_rng.randf_range(0.8, 1.3), 1.0, _rng.randf_range(0.8, 1.3))
	mi.rotation.y = _rng.randf() * TAU
	if mi.has_meta("base_scale"):
		mi.remove_meta("base_scale")


## Half size of each camp prop's base (x, z) and how far it may tilt with the
## slope. Props not listed (the floating labels) just keep their height above ground.
const CAMP_FOOTPRINTS := {
	"Crate": [Vector2(0.8, 0.55), 25.0],
	"Terminal": [Vector2(0.45, 0.3), 12.0],
	"Tent": [Vector2(1.2, 1.3), 20.0],
	"DropPad": [Vector2(1.6, 1.6), 30.0],
}


## Camp props are authored for flat ground at y = 0.5. Rest each one on the
## terrain under it, then put the drop pod target and spawn point on the ground.
func _seat_camp() -> void:
	var camp := get_parent().get_node_or_null("Camp")
	if camp == null:
		return
	camp_skip.clear()
	for c in camp.get_children():
		if c is CollisionObject3D:
			camp_skip.append((c as CollisionObject3D).get_rid())
	for c in camp.get_children():
		var n := c as Node3D
		var lift := n.position.y - 0.5  # authored height of the node above its base
		if CAMP_FOOTPRINTS.has(n.name):
			var fp: Array = CAMP_FOOTPRINTS[n.name]
			var t := _ground_fit(n.global_position, n.rotation.y, fp[0], camp_skip, fp[1])
			n.global_transform = Transform3D(t.basis, t.origin + t.basis.y * lift)
		else:
			n.global_position.y = _ground_y(n.global_position.x, n.global_position.z, camp_skip) + lift
	var pad := camp.get_node_or_null("DropPad") as Node3D
	if pad:
		_pad_basis = pad.global_transform.basis
		_pad_pos = pad.global_position - _pad_basis.y * 0.03
	_spawn_point.y = _ground_y(_spawn_point.x, _spawn_point.z, camp_skip) + 1.1
	var sign := camp.get_node_or_null("SiteSign") as Label3D
	if sign:
		sign.text = "ROCKFARM INC.\nFIELD SITE 7"


## Rests a rock on the slope under it (rock.tscn's mesh base sits at its origin).
func _settle_rock(rock: StaticBody3D) -> void:
	# Rocks are rounded, so mainly the middle of the underside touches the ground.
	var r: float = float(rock.get_meta("radius")) * 0.45
	var size := rock.scale.x
	# Underside is half an ellipsoid: 0.6 wide and 0.45 tall per unit of size.
	var t := _ground_fit(rock.global_position, 0.0, Vector2(r, r), [], 35.0, Vector2(0.6, 0.45) * size)
	rock.global_transform = Transform3D(t.basis.scaled(Vector3.ONE * size), t.origin)


## Returns a transform that rests a base of half size `half` on the terrain:
## tilted to the slope under it (up to max_tilt degrees) and raised just enough
## that none of its 25 sample points (a 5 x 5 grid) is buried. `yaw` keeps the facing.
## `rounded` = (radius, height) for a rounded underside (rocks): ground may rise
## under the edges by as much as the underside curves up there.
func _ground_fit(center: Vector3, yaw: float, half: Vector2, skip: Array[RID] = [], max_tilt := 30.0, rounded := Vector2.ZERO) -> Transform3D:
	var flat := Basis(Vector3.UP, yaw)
	var pts: Array[Vector3] = []
	for ix in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		for iz in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var p := center + flat * Vector3(half.x * ix, 0.0, half.y * iz)
			p.y = _ground_y(p.x, p.z, skip)
			pts.append(p)
	# Slope from the two diagonals of the footprint (corners are 0, 4, 20, 24).
	var up := (pts[24] - pts[0]).cross(pts[20] - pts[4]).normalized()
	if up.y < 0.0:
		up = -up
	var tilt := rad_to_deg(acos(clampf(up.y, -1.0, 1.0)))
	if tilt > max_tilt:
		up = Vector3.UP.slerp(up, max_tilt / tilt)
	var x := (flat.x - up * flat.x.dot(up)).normalized()
	var b := Basis(x, up, x.cross(up))
	var origin := pts[12]
	var buried := 0.0
	for p in pts:
		var curve := 0.0
		if rounded.x > 0.0:
			var d := minf((p - origin).slide(up).length() / rounded.x, 1.0)
			curve = rounded.y * (1.0 - sqrt(1.0 - d * d))
		buried = maxf(buried, (p - origin).dot(up) - curve)
	origin.y += buried / up.y
	return Transform3D(b, origin)


## Height of the ground at x, z. Reads the Terrain3D height data directly, so it
## works anywhere in the world (collision only exists near the player).
func _ground_y(x: float, z: float, skip: Array[RID] = []) -> float:
	if _world:
		var hgt: float = _world.data.get_height(Vector3(x, 0, z))
		if not is_nan(hgt):
			return hgt
	return _ray_ground_y(x, z, skip)


func _ray_ground_y(x: float, z: float, skip: Array[RID] = []) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 120, z), Vector3(x, -120, z), 1)
	var ex: Array[RID] = skip.duplicate()
	if player:
		ex.append(player.get_rid())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if hit else 0.5


func _setup_input() -> void:
	var map := {
		"interact": [KEY_E],
		"mine": [KEY_F, MOUSE_BUTTON_LEFT],
		"conveyor": [KEY_Q],
		"eat": [KEY_1],
		"drink": [KEY_2],
		"crack": [KEY_3],
		"medkit": [KEY_4],
		"help": [KEY_H],
	}
	for action in map:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for code in map[action]:
			if code == MOUSE_BUTTON_LEFT:
				var mb := InputEventMouseButton.new()
				mb.button_index = MOUSE_BUTTON_LEFT
				InputMap.action_add_event(action, mb)
			else:
				var k := InputEventKey.new()
				k.physical_keycode = code
				InputMap.action_add_event(action, k)
