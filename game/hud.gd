extends CanvasLayer
## Rockfarm Inc. HUD and screens. Prototype UI: plain Godot default controls, no custom styling.

var game

var _stats: Label
var _goal: Label
var _prompt: Label
var _toast: Label
var _log: Label
var _emails: Array[String] = []
var _toast_tween: Tween

var _modal: ColorRect
var _box: VBoxContainer
var _scroll: ScrollContainer
var _actions: HBoxContainer
var _mode := ""


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_stats = _hud_label(root)
	_stats.position = Vector2(12, 10)

	_goal = _hud_label(root)
	_goal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_goal.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_goal.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)

	_prompt = _hud_label(root)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 60)

	_toast = _hud_label(root)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 12)

	var cross := _hud_label(root)
	cross.text = "+"
	cross.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cross.grow_vertical = Control.GROW_DIRECTION_BOTH
	cross.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

	_log = _hud_label(root)
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.custom_minimum_size = Vector2(420, 0)
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_log.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_log.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 12)

	# Screens: a dimmed backdrop with a default Panel in the middle.
	_modal = ColorRect.new()
	_modal.color = Color(0, 0, 0, 0.5)
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.visible = false
	root.add_child(_modal)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	margin.add_child(outer)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)
	_box = VBoxContainer.new()
	_scroll.add_child(_box)
	# Buttons stay below the scroll area so they are always visible.
	_actions = HBoxContainer.new()
	outer.add_child(_actions)


func _input(event: InputEvent) -> void:
	if _modal.visible and event.is_action_pressed("ui_cancel") and _mode in ["ship", "shop", "help"]:
		close_modal()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ HUD

func refresh() -> void:
	if _modal.visible:
		_fit_modal(false)
	_stats.text = "Food %d   Water %d   Health %d\nCredits: %d   Backpack: %.0f/%.0f lb   Pickaxe: Mk %s%s\n[1] Rations %d  [2] Water %d  [3] Enhydro %d  [4] First aid %d" % [
		game.food, game.water, game.health,
		game.credits, game.pack_weight(), game.pack_capacity(),
		["I", "II", "III"][game.pick_level - 1], "  (boots)" if game.has_boots else "",
		game.rations, game.waters, int(game.pack.get("enhydro", 0)), game.medkits]
	var L: Dictionary = game.LEVELS[game.level]
	var g := "%s\nGoal: %s\n[H] Help" % [L.title, game.level_goal_text()]
	if not game.orders.is_empty():
		g += "\nDrop pod on the way"
	elif not game.pod_contents.is_empty():
		g += "\nDrop pod waiting at the pad"
	_goal.text = g


func set_prompt(t: String) -> void:
	_prompt.text = t


func toast(t: String) -> void:
	_toast.text = t
	_toast.modulate.a = 1.0
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.4)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)


func add_email(from: String, body: String) -> void:
	_emails.append("%s: %s" % [from, body])
	if _emails.size() > 3:
		_emails.pop_front()
	_log.text = "\n".join(_emails)
	_log.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(14.0)
	tw.tween_property(_log, "modulate:a", 0.0, 0.8)


# ------------------------------------------------------------------ screens

func open_modal(mode: String) -> void:
	_mode = mode
	_modal.visible = true
	game.set_ui_open(true)
	_rebuild()


func close_modal() -> void:
	_modal.visible = false
	_mode = ""
	game.set_ui_open(false)


func show_welcome() -> void:
	open_modal("welcome")


func open_ship() -> void:
	open_modal("ship")


func open_shop() -> void:
	open_modal("shop")


func _rebuild() -> void:
	for holder in [_box, _actions]:
		for c in holder.get_children():
			holder.remove_child(c)
			c.queue_free()
	match _mode:
		"welcome": _build_welcome()
		"help": _build_help()
		"level_intro": _build_level_intro()
		"level_done": _build_level_done()
		"win": _build_win()
		"ship": _build_ship()
		"shop": _build_shop()
	_fit_modal()


## Caps the scroll area so the whole panel, buttons included, fits on screen.
## Also runs every frame while open, since the browser build's screen size
## isn't final on the first frame.
func _fit_modal(reset_scroll := true) -> void:
	var want := _box.get_combined_minimum_size()
	var screen_h := _modal.size.y if _modal.size.y > 0.0 else get_viewport().get_visible_rect().size.y
	var max_h := maxf(screen_h - _actions.get_combined_minimum_size().y - 90.0, 120.0)
	var target := Vector2(want.x, minf(want.y, max_h))
	if not _scroll.custom_minimum_size.is_equal_approx(target):
		_scroll.custom_minimum_size = target
	if reset_scroll:
		_scroll.scroll_vertical = 0


const CONTROLS := "WASD: walk   Mouse: look (scroll to zoom)   Space: jump   Shift: run\nLeft click or F: swing pickaxe   E: use crate, terminal or drop pod\n1: eat   2: drink   3: crack and drink an Enhydro Geode   4: first aid\nH: help   Esc: free the mouse"


func _build_welcome() -> void:
	_title("Rockfarm Inc.")
	_text("From HR: Our survey team found Rockfarmite, a glowing blue stone that's worth a lot of money. You're going to dig it up. Send us rocks and we'll send you food, water and better tools.")
	_text("How it works:\n" +
		"1. Hit rocks with your pickaxe until they break. They go in your backpack.\n" +
		"2. Load rocks into the OUTBOUND crate and ship them for credits. A crate holds 50 lb. No yellow Sulfur (it burns) and no blue Enhydro Geodes (they leak). Crack Enhydros open with 3 and drink them instead.\n" +
		"3. Buy things at the SUPPLY TERMINAL. They come down in a drop pod a few seconds later.\n" +
		"4. Eat and drink. If you run out of either you lose health, and if you pass out you lose your backpack.\n" +
		"5. Finish the goal (top right) to move on. There are 3 sites.")
	_text("Controls:\n" + CONTROLS)
	_button("Clock in", _start_game)


func _start_game() -> void:
	game.sfx("click")
	open_modal("level_intro")


func _build_help() -> void:
	var L: Dictionary = game.LEVELS[game.level]
	_title("Help")
	_text("%s\nGoal: %s" % [L.title, L.objective])
	_text("Rocks: Stone 1 cr, Iron Ore 4 cr, Quartz 9 cr, Rockfarmite 35 cr (needs Mk II), Heartstone 60 cr (needs Mk III, 15 lb).\nSulfur and Enhydro Geodes can't be shipped. Dump the Sulfur and drink the Enhydros.")
	_text("Controls:\n" + CONTROLS)
	_button("Back", close_modal)


func _build_level_intro() -> void:
	var L: Dictionary = game.LEVELS[game.level]
	_title("%s (%s)" % [L.title, L.site])
	_text(L.story)
	_text("Goal: " + L.objective)
	_button("Start", close_modal)


func _build_level_done() -> void:
	var L: Dictionary = game.LEVELS[game.level]
	_title("%s complete" % L.title)
	_text("A helicopter is taking you to the next site. Your tools, supplies and backpack come with you.\nCredits: %d   Earned so far: %d" % [game.credits, game.total_earned])
	_button("Next site", _go_next)


func _go_next() -> void:
	game.sfx("click")
	game.next_level()


func _build_win() -> void:
	_title("Internship complete")
	_text("You found the Heartstones, where all the Rockfarmite comes from. You're now a Paid Intern. The pay is still mostly exposure.\nTotal earned: %d cr   Rockfarmite shipped: %d" % [game.total_earned, game.shipped_rockfarmite])
	_button("Keep mining", close_modal)
	_button("Play again", game.restart)


func _build_ship() -> void:
	_title("Outbound crate")
	_text("Max %d lb. No Sulfur, no Enhydro Geodes." % game.CRATE_LIMIT)
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 12)
	for h in ["Rock", "Value", "Weight", "Pack", "Crate", "", "", ""]:
		grid.add_child(_plain(h))
	var any := false
	for id in game.ROCKS:
		var inp := int(game.pack.get(id, 0))
		var inc := int(game.crate.get(id, 0))
		if inp + inc == 0:
			continue
		any = true
		var def: Dictionary = game.ROCKS[id]
		grid.add_child(_plain(def.name + (" (can't ship)" if def.contraband != "" else "")))
		grid.add_child(_plain("%d cr" % def.value))
		grid.add_child(_plain("%.0f lb" % def.weight))
		grid.add_child(_plain(str(inp)))
		grid.add_child(_plain(str(inc)))
		_small_button(grid, "Load", _act.bind("load", id)).disabled = inp == 0
		_small_button(grid, "Unload", _act.bind("unload", id)).disabled = inc == 0
		_small_button(grid, "Dump", _act.bind("drop", id)).disabled = inp == 0
	if any:
		_box.add_child(grid)
	else:
		_text("Your backpack is empty.")
	_text("In the crate: %.0f / %d lb   Worth: %d cr" % [game.crate_weight(), game.CRATE_LIMIT, game.crate_value()])
	var issues: Array = game.cargo_scan()
	if not game.crate.is_empty() and not issues.is_empty():
		_text("Inspection will stop this crate: %s. Shipping it anyway loses the rocks and costs a %d cr fine." % ["; ".join(issues), game.CARGO_FINE])
	_button("Ship it", _act.bind("ship", "")).disabled = game.crate.is_empty()
	_button("Pack what's allowed", _act.bind("auto", ""))
	_button("Close", close_modal)


func _build_shop() -> void:
	_title("Supply terminal")
	_text("Credits: %d. Orders arrive by drop pod in about %d seconds." % [game.credits, int(game.POD_DELAY)])
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	for item in game.shop_items():
		grid.add_child(_plain(item.name))
		grid.add_child(_plain(item.desc))
		grid.add_child(_plain("%d cr" % item.cost))
		var it: Dictionary = item
		_small_button(grid, "Order", _buy.bind(it)).disabled = game.credits < int(item.cost)
	_box.add_child(grid)
	if not game.orders.is_empty():
		_text("On the way: " + ", ".join(game.orders.map(game.item_name)))
	_button("Close", close_modal)


func _act(action: String, id: String) -> void:
	game.sfx("click")
	match action:
		"load": game.load_one(id)
		"unload": game.unload_one(id)
		"drop": game.drop_one(id)
		"auto": game.auto_pack()
		"ship": game.ship()
	_rebuild.call_deferred()


func _buy(item: Dictionary) -> void:
	game.sfx("click")
	game.buy(item)
	_rebuild.call_deferred()


# ------------------------------------------------------------------ helpers

## HUD text with an outline so it reads over the 3D world.
func _hud_label(parent: Node) -> Label:
	var l := Label.new()
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _plain(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _title(t: String) -> void:
	var l := _plain(t)
	l.add_theme_font_size_override("font_size", 22)
	_box.add_child(l)


func _text(t: String) -> void:
	var l := _plain(t)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(560, 0)
	_box.add_child(l)


## Main action button, pinned under the scroll area.
func _button(text: String, cb: Callable) -> Button:
	return _small_button(_actions, text, cb)


func _small_button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
