extends Node3D
## Rockfarm Inc. game manager (world, rules, levels).
##
## You are an unpaid intern sent to remote dig sites where Rockfarm Inc. found
## valuable stones. Mine rocks, pack them into the outbound cargo crate (which
## must pass Rockfarm Air Cargo safety rules), and spend the credits on supplies
## and upgrades that arrive by drop pod. Three levels, each with one objective.

const HudScript := preload("res://game/hud.gd")

## Rock catalogue. "tier" = pickaxe level needed. "contraband" = cargo-rule reason (empty = allowed).
const ROCKS := {
	"stone": {"name": "Stone", "value": 1, "weight": 2.0, "hits": 2, "tier": 1,
		"color": Color(0.55, 0.53, 0.5), "size": 0.9, "spawn": 40, "contraband": ""},
	"iron": {"name": "Iron Ore", "value": 4, "weight": 3.0, "hits": 4, "tier": 1,
		"color": Color(0.62, 0.36, 0.24), "size": 1.0, "spawn": 24, "contraband": ""},
	"quartz": {"name": "Quartz", "value": 9, "weight": 1.0, "hits": 5, "tier": 1,
		"color": Color(0.96, 0.86, 0.92), "size": 0.7, "spawn": 13, "contraband": ""},
	"rockfarmite": {"name": "Rockfarmite", "value": 35, "weight": 2.0, "hits": 8, "tier": 2,
		"color": Color(0.2, 0.95, 1.0), "size": 0.85, "spawn": 7, "contraband": "", "glow": true},
	"sulfur": {"name": "Sulfur Geode", "value": 12, "weight": 2.0, "hits": 3, "tier": 1,
		"color": Color(0.95, 0.85, 0.12), "size": 0.8, "spawn": 9,
		"contraband": "it burns, so it can't go in the hold"},
	"enhydro": {"name": "Enhydro Geode", "value": 8, "weight": 2.0, "hits": 3, "tier": 1,
		"color": Color(0.3, 0.5, 0.95), "size": 0.75, "spawn": 8,
		"contraband": "it has water sealed inside and can burst"},
	"heartstone": {"name": "Heartstone", "value": 60, "weight": 15.0, "hits": 18, "tier": 3,
		"color": Color(1.0, 0.3, 0.55), "size": 1.7, "spawn": 0, "contraband": "", "glow": true},
}

## Level definitions. goal: "pick2" (own Pickaxe Mk II), "rockfarmite"/"heartstone" (ship N this level).
const LEVELS := [
	{"title": "Level 1: Orientation", "site": "Field Site 7, Dusty Flats",
		"goal": "pick2", "target": 1,
		"objective": "Ship rocks until you have 40 credits. Order a Pickaxe Mk II and open the drop pod.",
		"story": "You can't dig Rockfarmite with the pickaxe we gave you. Ship us some regular rocks first, save up 40 credits and order a Pickaxe Mk II from the supply terminal.",
		"ground": Color(0.61, 0.48, 0.34), "sky_top": Color(0.36, 0.56, 0.84), "sky_horizon": Color(0.91, 0.79, 0.63),
		"fog": Color(0.85, 0.76, 0.63), "sun": 1.0,
		"spawn": {"stone": 40, "iron": 25, "quartz": 12, "sulfur": 10, "enhydro": 10, "rockfarmite": 4},
		"forced": ["stone", "stone", "iron", "quartz", "enhydro", "sulfur", "rockfarmite"]},
	{"title": "Level 2: The Blue Vein", "site": "Site 12, Red Canyon",
		"goal": "rockfarmite", "target": 5,
		"objective": "Mine 5 Rockfarmite (the glowing blue ones) and ship them to HQ.",
		"story": "Survey found a big vein of Rockfarmite out at Red Canyon, so that's where you live now. Your new pickaxe can break the blue rocks. Send us 5 and the board might learn your name.",
		"ground": Color(0.66, 0.36, 0.24), "sky_top": Color(0.42, 0.52, 0.78), "sky_horizon": Color(0.95, 0.66, 0.45),
		"fog": Color(0.9, 0.62, 0.45), "sun": 1.1,
		"spawn": {"stone": 25, "iron": 20, "quartz": 15, "rockfarmite": 18, "sulfur": 12, "enhydro": 10},
		"forced": ["rockfarmite", "rockfarmite", "stone", "iron", "quartz", "sulfur"]},
	{"title": "Level 3: Heart of the Mountain", "site": "Site 0, Twilight Ridge",
		"goal": "heartstone", "target": 3,
		"objective": "Order a Pickaxe Mk III. Mine 3 Heartstones (big, pink, 15 lb each) and ship them.",
		"story": "Deep scans at Twilight Ridge picked up Heartstones. We think that's where Rockfarmite comes from. They're big and tough, so you'll need a Pickaxe Mk III. Ship us 3 and your internship is over.",
		"ground": Color(0.34, 0.33, 0.42), "sky_top": Color(0.12, 0.1, 0.3), "sky_horizon": Color(0.75, 0.42, 0.55),
		"fog": Color(0.45, 0.35, 0.5), "sun": 0.55,
		"spawn": {"stone": 15, "iron": 15, "quartz": 15, "rockfarmite": 14, "heartstone": 9, "sulfur": 15, "enhydro": 12},
		"forced": ["heartstone", "heartstone", "rockfarmite", "quartz", "stone", "enhydro"]},
]

const BACKPACK_BASE := 30.0
## Rockfarm Air Cargo weight limit per crate. Deliberately not upgradable.
const CRATE_LIMIT := 50.0
const CARGO_FINE := 15
const POD_DELAY := 6.0
const MINE_COOLDOWN := 0.3
const INTERACT_RANGE := 2.6

@export var player_path: NodePath
@export var rock_count := 75
@export var spawn_radius_min := 9.0
@export var spawn_radius_max := 46.0

var player: CharacterBody3D
var hud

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
var pack := {}   # rock id -> count (carried)
var crate := {}  # rock id -> count (loaded for shipping)
var shipped_rockfarmite := 0
var level := 0
var level_progress := 0
var game_won := false
var total_earned := 0
var orders: Array = []      # ordered, not yet delivered
var pod: StaticBody3D
var pod_contents: Array = []

var ui_open := false
var _rng := RandomNumberGenerator.new()
var _focus: Node3D
var _mine_timer := 0.0
var _pod_timer := -1.0
var _spawn_point := Vector3(0, 1.6, 5)
var _pad_pos := Vector3(0, 0.5, -8)


func _ready() -> void:
	_rng.randomize()
	_setup_input()
	player = get_node_or_null(player_path) as CharacterBody3D
	if player == null:
		player = _find_player(get_tree().root)
	if player:
		player.global_position = _spawn_point
		player.collision_mask |= 2  # also collide with rocks (layer 2)
	hud = HudScript.new()
	hud.game = self
	add_child(hud)
	_sfx_setup()
	_build_camp()
	await get_tree().physics_frame
	await get_tree().physics_frame
	_load_level(0)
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
	if player.global_position.y < -20.0:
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


func _update_focus() -> void:
	var best: Node3D = null
	var best_d := INTERACT_RANGE
	var ppos := player.global_position
	for n in get_tree().get_nodes_in_group("interactable"):
		var node := n as Node3D
		var d := Vector2(node.global_position.x - ppos.x, node.global_position.z - ppos.z).length()
		d -= float(node.get_meta("radius", 0.0))
		if d < best_d:
			best_d = d
			best = node
	_focus = best
	hud.set_prompt(_prompt_for(best))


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
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if ui_open:
		return
	if event.is_action_pressed("interact"):
		_interact(false)
	elif event.is_action_pressed("mine"):
		_interact(true)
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


func set_ui_open(open: bool) -> void:
	ui_open = open
	if player:
		player.set_physics_process(not open)
		player.velocity = Vector3.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	hud.set_prompt("")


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
		hud.toast("Your pickaxe just bounces off. Order a Pickaxe Mk %s." % ("II" if def.tier == 2 else "III"))
		sfx("error")
		return
	if pack_weight() + def.weight > pack_capacity():
		hud.toast("Backpack full (%.0f lb). Ship some rocks first." % pack_capacity())
		sfx("error")
		return
	_mine_timer = MINE_COOLDOWN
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
	_deplete(rock)


func _deplete(rock: StaticBody3D) -> void:
	rock.remove_from_group("interactable")
	_focus = null
	rock.visible = false
	rock.get_node("Shape").set_deferred("disabled", true)
	get_tree().create_timer(_rng.randf_range(45.0, 75.0)).timeout.connect(_respawn.bind(rock))


func _respawn(rock) -> void:  # untyped: the rock may have been freed by a level change
	if not is_instance_valid(rock) or rock.is_queued_for_deletion():
		return
	var id := _pick_rock_type()
	_dress_rock(rock, id)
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
	var p := CPUParticles3D.new()
	var m := BoxMesh.new()
	m.size = Vector3.ONE * 0.12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	m.material = mat
	p.mesh = m
	p.one_shot = true
	p.amount = 10
	p.lifetime = 0.6
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -14, 0)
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


func ship() -> void:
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
	var goal: String = LEVELS[level].goal
	if goal == "rockfarmite":
		level_progress += rf
	elif goal == "heartstone":
		level_progress += hs
	crate.clear()
	var line := "Got your crate. %d cr added to your account." % value
	if hs > 0:
		line += " A Heartstone. Half the office came over to look."
	elif rf > 0:
		line += " The board is very happy about the Rockfarmite."
	email("Rockfarm Inc. Receiving", line)
	sfx("ship")
	_check_level_goal()


func _clean() -> void:
	for d in [pack, crate]:
		for id in d.keys():
			if d[id] <= 0:
				d.erase(id)


# ------------------------------------------------------------------ shop & delivery

const ITEM_NAMES := {
	"ration": "Ration Pack", "water": "Water Jug", "medkit": "First Aid Kit",
	"pick2": "Pickaxe Mk II", "pick3": "Pickaxe Mk III", "pack": "Bigger Backpack",
	"boots": "Work Boots",
}


## Player-facing name for a shop item id.
func item_name(id: String) -> String:
	return ITEM_NAMES.get(id, id)


func shop_items() -> Array:
	var items := [
		{"id": "ration", "name": "Ration Pack", "desc": "+50 food.", "cost": 6},
		{"id": "water", "name": "Water Jug", "desc": "+50 water.", "cost": 5},
		{"id": "medkit", "name": "First Aid Kit", "desc": "+50 health.", "cost": 10},
	]
	if pick_level < 2 and not orders.has("pick2") and not pod_contents.has("pick2"):
		items.append({"id": "pick2", "name": "Pickaxe Mk II", "desc": "2x damage. Can mine Rockfarmite.", "cost": 40})
	elif pick_level == 2 and not orders.has("pick3") and not pod_contents.has("pick3"):
		items.append({"id": "pick3", "name": "Pickaxe Mk III", "desc": "3x damage. Breaks Heartstones.", "cost": 110})
	var pending_packs := orders.count("pack") + pod_contents.count("pack")
	if pack_upgrades + pending_packs < 3:
		items.append({"id": "pack", "name": "Bigger Backpack", "desc": "+20 lb carry capacity.",
			"cost": 30 * (pack_upgrades + pending_packs + 1)})
	if not has_boots and not orders.has("boots") and not pod_contents.has("boots"):
		items.append({"id": "boots", "name": "Steel-toe Work Boots", "desc": "+35% move speed.", "cost": 45})
	return items


func buy(item: Dictionary) -> void:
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
	pod = _make_body(self, Vector3(1.2, 1.2, 1.2), _pad_pos + Vector3(0, 40, 0), Color(0.85, 0.85, 0.88), "pod")
	pod.set_meta("radius", 0.6)
	var stripe := _box(pod, Vector3(1.22, 0.25, 1.22), Vector3(0, 0.3, 0), Color(0.95, 0.45, 0.1))
	stripe.position = Vector3(0, 0.3, 0)
	var tw := create_tween()
	tw.tween_property(pod, "global_position", _pad_pos + Vector3(0, 0.6, 0), 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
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
	if LEVELS[level].goal == "pick2" and pick_level >= 2:
		level_progress = 1
	_check_level_goal()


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


# ------------------------------------------------------------------ levels

func level_goal_text() -> String:
	var L: Dictionary = LEVELS[level]
	match L.goal:
		"pick2":
			if pick_level >= 2:
				return "Get a Pickaxe Mk II  (done)"
			if orders.has("pick2"):
				return "Pickaxe Mk II is on the way"
			if pod_contents.has("pick2"):
				return "Open the drop pod at the DROP ZONE [E]"
			if credits >= 40:
				return "Order a Pickaxe Mk II at the SUPPLY TERMINAL"
			return "Get a Pickaxe Mk II  (credits %d / 40)" % credits
		"rockfarmite":
			return "Ship Rockfarmite: %d / %d" % [mini(level_progress, L.target), L.target]
		"heartstone":
			return "Ship Heartstones: %d / %d" % [mini(level_progress, L.target), L.target]
	return ""


func _check_level_goal() -> void:
	if game_won or level_progress < int(LEVELS[level].target):
		return
	sfx("win")
	if level >= LEVELS.size() - 1:
		game_won = true
		hud.open_modal("win")
	else:
		hud.open_modal("level_done")


## Called from the level-complete panel.
func next_level() -> void:
	_load_level(level + 1)
	hud.open_modal("level_intro")


func restart() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_tree().reload_current_scene()


func _load_level(i: int) -> void:
	level = i
	level_progress = 0
	if LEVELS[i].goal == "pick2" and pick_level >= 2:
		level_progress = 1
	var L: Dictionary = LEVELS[i]
	crate.clear()
	orders.clear()
	_pod_timer = -1.0
	if pod and is_instance_valid(pod):
		pod.queue_free()
		pod = null
	pod_contents.clear()
	food = maxf(food, 70.0)
	water = maxf(water, 70.0)
	_apply_look(L)
	_spawn_rocks()
	if player:
		player.global_position = _spawn_point
		player.velocity = Vector3.ZERO
	var site_label := get_node_or_null("Camp/SiteSign") as Label3D
	if site_label:
		site_label.text = "ROCKFARM INC.\n" + String(L.site).to_upper()


func _apply_look(L: Dictionary) -> void:
	var scene := get_parent()
	var env_node := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env_node and env_node.environment:
		var env := env_node.environment
		env.fog_light_color = L.fog
		env.fog_density = 0.0045
		env.fog_sky_affect = 0.35
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 0.9
		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sky := env.sky.sky_material as ProceduralSkyMaterial
			sky.sky_top_color = L.sky_top
			sky.sky_horizon_color = L.sky_horizon
			sky.ground_horizon_color = L.ground.lightened(0.2)
			sky.ground_bottom_color = L.ground.darkened(0.4)
	var ground := scene.get_node_or_null("map/MeshInstance3D") as MeshInstance3D
	if ground and ground.material_override is StandardMaterial3D:
		(ground.material_override as StandardMaterial3D).albedo_color = L.ground
	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		sun.light_energy = L.sun


# ------------------------------------------------------------------ sound (synthesized in code, original)

var _sfx: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []


func _sfx_setup() -> void:
	_sfx = {
		"hit": _synth([[520.0, 0.05]], 0.6, 0.35),
		"break": _synth([[300.0, 0.06], [180.0, 0.12]], 0.8, 0.5),
		"ship": _synth([[660.0, 0.08], [880.0, 0.08], [1100.0, 0.14]], 0.0, 0.3),
		"error": _synth([[150.0, 0.12], [120.0, 0.12]], 0.0, 0.3),
		"win": _synth([[523.0, 0.12], [659.0, 0.12], [784.0, 0.12], [1046.0, 0.3]], 0.0, 0.3),
		"click": _synth([[900.0, 0.03]], 0.0, 0.2),
	}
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


## Builds a short retro-style sound from [frequency, seconds] notes. noise = 0..1 mix.
func _synth(notes: Array, noise: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var data := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for n in notes:
		var freq: float = n[0]
		var count := int(rate * float(n[1]))
		for i in count:
			var t := float(i) / rate
			var env := 1.0 - float(i) / count
			var sq := 1.0 if fmod(t * freq, 1.0) < 0.5 else -1.0
			var v := lerpf(sq, rng.randf_range(-1.0, 1.0), noise) * env * volume
			var s16 := int(clampf(v, -1.0, 1.0) * 32767.0)
			data.append(s16 & 0xFF)
			data.append((s16 >> 8) & 0xFF)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w

# ------------------------------------------------------------------ world building

func _build_camp() -> void:
	var camp := Node3D.new()
	camp.name = "Camp"
	add_child(camp)

	# Outbound crate.
	var ship_body := _make_body(camp, Vector3(1.6, 1.0, 1.1), Vector3(3.5, 1.0, -3), Color(0.55, 0.38, 0.2), "ship")
	ship_body.set_meta("radius", 0.8)
	_box(ship_body, Vector3(1.64, 0.12, 1.14), Vector3(0, 0.25, 0), Color(0.35, 0.24, 0.12))
	_label(ship_body, "OUTBOUND\n50 LB MAX", Vector3(0, 1.1, 0), Color(1, 0.85, 0.5))

	# Supply terminal.
	var shop := _make_body(camp, Vector3(0.9, 1.6, 0.6), Vector3(-3.5, 1.3, -3), Color(0.3, 0.32, 0.36), "shop")
	shop.set_meta("radius", 0.5)
	var screen := _box(shop, Vector3(0.7, 0.5, 0.05), Vector3(0, 0.35, 0.31), Color(0.1, 0.9, 0.5))
	(screen.material_override as StandardMaterial3D).emission_enabled = true
	(screen.material_override as StandardMaterial3D).emission = Color(0.1, 0.9, 0.5)
	_label(shop, "SUPPLY TERMINAL", Vector3(0, 1.15, 0), Color(0.5, 1, 0.7))

	# Drop zone pad (decor only).
	var pad := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.6
	cyl.bottom_radius = 1.6
	cyl.height = 0.06
	pad.mesh = cyl
	pad.material_override = _mat(Color(0.95, 0.75, 0.1))
	camp.add_child(pad)
	pad.position = _pad_pos + Vector3(0, 0.03, 0)
	_label(camp, "DROP ZONE", _pad_pos + Vector3(0, 2.2, 0), Color(1, 0.85, 0.2))

	# Tent + sign.
	var tent := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(2.4, 1.6, 2.6)
	tent.mesh = prism
	tent.material_override = _mat(Color(0.9, 0.45, 0.15))
	camp.add_child(tent)
	tent.position = Vector3(-4, 1.3, 3)
	_label(camp, "ROCKFARM INC.\nFIELD SITE 7", Vector3(0, 3.2, -3), Color(1, 1, 1), 64).name = "SiteSign"


func _make_body(parent: Node, size: Vector3, pos: Vector3, color: Color, kind: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	parent.add_child(body)
	body.position = pos
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := _box(body, size, Vector3.ZERO, color)
	mesh.name = "Mesh"
	body.set_meta("kind", kind)
	body.add_to_group("interactable")
	return body


func _box(parent: Node, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = _mat(color)
	parent.add_child(mi)
	mi.position = pos
	return mi


func _label(parent: Node, text: String, pos: Vector3, color: Color, size := 40) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 10
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.006
	parent.add_child(l)
	l.position = pos
	return l


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.85
	return m


func _pick_rock_type() -> String:
	var weights: Dictionary = LEVELS[level].spawn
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
	var old := get_node_or_null("Rocks")
	if old:
		old.name = "OldRocks"
		old.queue_free()
	var holder := Node3D.new()
	holder.name = "Rocks"
	add_child(holder)
	var placed: Array[Vector3] = []
	var tries := 0
	# Guarantee a couple of each early rock near camp so the loop starts fast.
	var forced: Array = LEVELS[level].forced
	while placed.size() < rock_count and tries < rock_count * 20:
		tries += 1
		var ang := _rng.randf() * TAU
		var rad := _rng.randf_range(spawn_radius_min, spawn_radius_max)
		if placed.size() < forced.size():
			rad = _rng.randf_range(spawn_radius_min, 16.0)
		var p := Vector3(cos(ang) * rad, 0, sin(ang) * rad)
		var ok := true
		for q in placed:
			if q.distance_to(p) < 2.6:
				ok = false
				break
		if not ok:
			continue
		p.y = _ground_y(p.x, p.z)
		placed.append(p)
		var id: String = forced[placed.size() - 1] if placed.size() <= forced.size() else _pick_rock_type()
		var rock := StaticBody3D.new()
		rock.collision_layer = 2  # rocks live on layer 2 so ground raycasts never land on them
		holder.add_child(rock)
		rock.global_position = p
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		shape.shape = SphereShape3D.new()
		rock.add_child(shape)
		var mi := MeshInstance3D.new()
		mi.name = "Mesh"
		rock.add_child(mi)
		rock.set_meta("kind", "rock")
		rock.add_to_group("interactable")
		_dress_rock(rock, id)


func _dress_rock(rock: StaticBody3D, id: String) -> void:
	var def: Dictionary = ROCKS[id]
	rock.set_meta("type", id)
	rock.set_meta("hp", def.hits)
	var s: float = def.size * _rng.randf_range(0.85, 1.25)
	rock.set_meta("radius", s * 0.6)
	var mesh := SphereMesh.new()
	mesh.radial_segments = 7
	mesh.rings = 4
	mesh.radius = s * 0.6
	mesh.height = s * 0.9
	var mat := _mat(def.color)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if def.get("glow", false):
		mat.emission_enabled = true
		mat.emission = def.color
		mat.emission_energy_multiplier = 1.4
		mat.metallic = 0.4
		mat.roughness = 0.2
	mesh.material = mat
	var mi: MeshInstance3D = rock.get_node("Mesh")
	mi.mesh = mesh
	mi.scale = Vector3(_rng.randf_range(0.8, 1.3), 1.0, _rng.randf_range(0.8, 1.3))
	mi.rotation.y = _rng.randf() * TAU
	mi.position.y = s * 0.35
	if mi.has_meta("base_scale"):
		mi.remove_meta("base_scale")
	var shape: CollisionShape3D = rock.get_node("Shape")
	(shape.shape as SphereShape3D).radius = s * 0.55
	shape.position.y = s * 0.35


func _ground_y(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 80, z), Vector3(x, -80, z), 1)
	if player:
		q.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if hit else 0.5


func _setup_input() -> void:
	var map := {
		"interact": [KEY_E],
		"mine": [KEY_F, MOUSE_BUTTON_LEFT],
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
