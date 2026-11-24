extends CanvasLayer
## Rockfarm Inc. HUD and screens. Everything is drawn in code with no external assets (no fonts, images or sounds).
##
## Look: field gear and company paperwork. The status panel is a charcoal ID
## badge with a hazard stripe, the goal is a paper work order, emails are memo
## slips, prompts are label-maker tape, story screens are typed memos with
## rubber stamps, the crate is a cardboard shipping manifest and the shop is an
## old green-screen terminal.

var game

# Palette.
const PAPER := Color("efe6d2")
const PAPER_DARK := Color("e2d5b8")
const INK := Color("2b2622")
const INK_SOFT := Color("6b5f53")
const STAMP_RED := Color("b8322a")
const STAMP_GREEN := Color("2f6b3a")
const HIVIS := Color("f2b705")
const CHARCOAL := Color("262421")
const TAPE := Color("1b1a18")
const KRAFT := Color("c9a46a")
const KRAFT_DARK := Color("a8834b")
const CRT_BG := Color("0c1710")
const CRT_GREEN := Color("7cf29a")
const CRT_DIM := Color("3f8a55")
const BADGE_TEXT := Color("ece3cf")

var _f_wide: FontVariation   # bold, letter-spaced: headings, tape, buttons
var _f_bold: FontVariation

# HUD widgets.
var _food: SegBar
var _water: SegBar
var _health: SegBar
var _credits_l: Label
var _pack_l: Label
var _pick_l: Label
var _key_counts: Array[Label] = []
var _wo_title: Label
var _wo_site: Label
var _wo_goal: Label
var _wo_status: Label
var _prompt_tape: PanelContainer
var _prompt: Label
var _toast_tape: PanelContainer
var _toast: Label
var _log: VBoxContainer
var _toast_tween: Tween

# Screens.
var _modal: ColorRect
var _sheet: PanelContainer
var _overlay: Overlay
var _stamp: Label
var _stamp_anchor: Control
var _box: VBoxContainer
var _scroll: ScrollContainer
var _actions: HBoxContainer
var _mode := ""
var _themes := {}


# ------------------------------------------------------------------ drawn widgets

## Chunky segmented meter. Blinks when low.
class SegBar extends Control:
	var color := Color.WHITE
	var segments := 12
	var value := 100.0:
		set(v):
			value = v
			queue_redraw()

	func _draw() -> void:
		var gap := 2.0
		var w := (size.x - gap * (segments - 1)) / segments
		var lit := int(ceil(value / 100.0 * segments - 0.01))
		var blink := value < 25.0 and (Time.get_ticks_msec() / 250) % 2 == 0
		for i in segments:
			var r := Rect2(i * (w + gap), 0, w, size.y)
			var c := Color(1, 1, 1, 0.08)
			if i < lit:
				c = color.lightened(0.35) if blink else color
			draw_rect(r, c)


## Yellow and black hazard stripe.
class Stripes extends Control:
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("f2b705"))
		var x := -size.y
		while x < size.x:
			draw_colored_polygon(PackedVector2Array([
				Vector2(x, size.y), Vector2(x + size.y, 0),
				Vector2(x + size.y + 7, 0), Vector2(x + 7, size.y)]), Color("1b1a18"))
			x += 14.0


## Sits on top of a screen: draws CRT scanlines and holds the rubber stamp.
class Overlay extends Control:
	var scanlines := false

	func _draw() -> void:
		if not scanlines:
			return
		var y := 0.0
		while y < size.y:
			draw_line(Vector2(0, y), Vector2(size.x, y), Color(0, 0, 0, 0.28))
			y += 3.0


# ------------------------------------------------------------------ setup

func _ready() -> void:
	layer = 10
	_f_bold = FontVariation.new()
	_f_bold.base_font = ThemeDB.fallback_font
	_f_bold.variation_embolden = 0.7
	_f_wide = FontVariation.new()
	_f_wide.base_font = ThemeDB.fallback_font
	_f_wide.variation_embolden = 0.7
	_f_wide.set_spacing(TextServer.SPACING_GLYPH, 2)
	for skin in ["paper", "kraft", "crt"]:
		_themes[skin] = _make_theme(skin)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_build_badge(root)
	_build_work_order(root)

	# Prompt: label-maker tape, bottom center.
	_prompt_tape = _tape(root, TAPE, BADGE_TEXT)
	_prompt = _prompt_tape.get_child(0)
	_prompt_tape.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_tape.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt_tape.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 70)
	_prompt_tape.visible = false

	# Toast: yellow tape, top center.
	_toast_tape = _tape(root, HIVIS, INK)
	_toast = _toast_tape.get_child(0)
	_toast_tape.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_tape.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 22)
	_toast_tape.rotation_degrees = -0.6
	_toast_tape.modulate.a = 0.0

	# Crosshair.
	var cross := _label("+", 18, Color(1, 1, 1, 0.7))
	root.add_child(cross)
	cross.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cross.grow_vertical = Control.GROW_DIRECTION_BOTH
	cross.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

	# Memo slips, bottom left.
	_log = VBoxContainer.new()
	_log.custom_minimum_size = Vector2(400, 0)
	_log.alignment = BoxContainer.ALIGNMENT_END
	_log.add_theme_constant_override("separation", 6)
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_log)
	_log.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_log.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)

	_build_screen(root)


func _build_badge(root: Control) -> void:
	var badge := PanelContainer.new()
	var sb := _sb(CHARCOAL, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 12))
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(4, 4)
	badge.add_theme_stylebox_override("panel", sb)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.position = Vector2(16, 16)
	badge.custom_minimum_size = Vector2(286, 0)
	root.add_child(badge)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	badge.add_child(v)
	var stripes := Stripes.new()
	stripes.custom_minimum_size = Vector2(0, 9)
	stripes.clip_contents = true
	v.add_child(stripes)

	var pad := MarginContainer.new()
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	v.add_child(pad)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 5)
	pad.add_child(inner)

	var head := HBoxContainer.new()
	inner.add_child(head)
	head.add_child(_wide("ROCKFARM INC.", 12, HIVIS))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(_wide("INTERN 0007", 11, Color(BADGE_TEXT, 0.55)))

	_food = _meter(inner, "FOOD", Color("e8892b"))
	_water = _meter(inner, "WATER", Color("3f8fd8"))
	_health = _meter(inner, "HEALTH", Color("d8443a"))

	var line := ColorRect.new()
	line.color = Color(BADGE_TEXT, 0.12)
	line.custom_minimum_size = Vector2(0, 1)
	inner.add_child(line)

	var stats := GridContainer.new()
	stats.columns = 2
	stats.add_theme_constant_override("h_separation", 12)
	stats.add_theme_constant_override("v_separation", 0)
	inner.add_child(stats)
	for pair in [["CREDITS", "_credits_l"], ["BACKPACK", "_pack_l"], ["PICKAXE", "_pick_l"]]:
		var k := _wide(pair[0], 11, Color(BADGE_TEXT, 0.5))
		k.custom_minimum_size.x = 72
		stats.add_child(k)
		var val := _label("", 15, BADGE_TEXT)
		val.add_theme_font_override("font", _f_bold)
		stats.add_child(val)
		set(pair[1], val)
	_credits_l.add_theme_color_override("font_color", HIVIS)

	var keys := GridContainer.new()
	keys.columns = 4
	keys.add_theme_constant_override("h_separation", 6)
	keys.add_theme_constant_override("v_separation", 4)
	inner.add_child(keys)
	for k in [["1", "ration"], ["2", "water"], ["3", "enhydro"], ["4", "first aid"]]:
		keys.add_child(_keycap(k[0]))
		var cnt := _label("", 12, Color(BADGE_TEXT, 0.8))
		cnt.custom_minimum_size.x = 92
		keys.add_child(cnt)
		cnt.set_meta("what", k[1])
		_key_counts.append(cnt)


func _build_work_order(root: Control) -> void:
	var wo := PanelContainer.new()
	var sb := _sb(PAPER, Color(0, 0, 0, 0), 0, Vector4(16, 12, 16, 12))
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(3, 4)
	wo.add_theme_stylebox_override("panel", sb)
	wo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wo)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	wo.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_wide("WORK ORDER", 11, STAMP_RED))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(_wide("H = HELP", 10, INK_SOFT))
	_wo_title = _label("", 17, INK)
	_wo_title.add_theme_font_override("font", _f_bold)
	v.add_child(_wo_title)
	_wo_site = _label("", 12, INK_SOFT)
	v.add_child(_wo_site)
	var rule := ColorRect.new()
	rule.color = Color(INK, 0.25)
	rule.custom_minimum_size = Vector2(0, 1)
	v.add_child(rule)
	_wo_goal = _label("", 14, INK)
	_wo_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_wo_goal.custom_minimum_size = Vector2(250, 0)
	v.add_child(_wo_goal)
	_wo_status = _label("", 12, Color("2c4a7a"))
	v.add_child(_wo_status)
	wo.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	wo.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
	wo.rotation_degrees = 0.8


func _build_screen(root: Control) -> void:
	_modal = ColorRect.new()
	_modal.color = Color(0.05, 0.04, 0.03, 0.62)
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.visible = false
	root.add_child(_modal)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(center)

	_sheet = PanelContainer.new()
	center.add_child(_sheet)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	_sheet.add_child(outer)
	# Scrolls when a screen is taller than the window (small screens / browser).
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	_scroll.add_child(_box)
	# Action buttons sit below the scroll area so they are always visible.
	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override("separation", 10)
	outer.add_child(_actions)

	# Overlay covers the whole sheet (PanelContainer stretches every child).
	_overlay = Overlay.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(_overlay)
	_stamp = Label.new()
	_stamp.add_theme_font_override("font", _f_wide)
	_stamp.add_theme_font_size_override("font_size", 26)
	_stamp.rotation_degrees = -11.0
	_stamp.visible = false
	_overlay.add_child(_stamp)


func _input(event: InputEvent) -> void:
	if _modal.visible and event.is_action_pressed("ui_cancel") and _mode in ["ship", "shop", "help"]:
		close_modal()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ HUD updates

func refresh() -> void:
	if _modal.visible:
		_fit_modal(false)
	_food.value = game.food
	_water.value = game.water
	_health.value = game.health
	_credits_l.text = "%d cr" % game.credits
	_pack_l.text = "%.0f / %.0f lb" % [game.pack_weight(), game.pack_capacity()]
	_pick_l.text = "Mk %s%s" % [["I", "II", "III"][game.pick_level - 1], "  + boots" if game.has_boots else ""]
	var counts := {"ration": game.rations, "water": game.waters,
		"enhydro": int(game.pack.get("enhydro", 0)), "first aid": game.medkits}
	for l in _key_counts:
		var what: String = l.get_meta("what")
		l.text = "%s x%d" % [what, counts[what]]
		l.modulate.a = 1.0 if counts[what] > 0 else 0.45
	var L: Dictionary = game.LEVELS[game.level]
	_wo_title.text = L.title
	_wo_site.text = L.site
	_wo_goal.text = game.level_goal_text()
	if not game.orders.is_empty():
		_wo_status.text = "Drop pod on the way"
	elif not game.pod_contents.is_empty():
		_wo_status.text = "Drop pod waiting at the pad"
	else:
		_wo_status.text = ""
	_wo_status.visible = _wo_status.text != ""


func set_prompt(t: String) -> void:
	_prompt.text = t.to_upper()
	_prompt_tape.visible = t != ""


func toast(t: String) -> void:
	_toast.text = t.to_upper()
	_toast_tape.modulate.a = 1.0
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.4)
	_toast_tween.tween_property(_toast_tape, "modulate:a", 0.0, 0.5)


func add_email(from: String, body: String) -> void:
	var edge := INK_SOFT
	var paper := PAPER
	if from.begins_with("Cargo"):
		edge = STAMP_RED
		paper = Color("f3d9d2")
	elif from.contains("Logistics"):
		edge = Color("2c4a7a")
	elif from.contains("Receiving"):
		edge = STAMP_GREEN
	var slip := PanelContainer.new()
	var sb := _sb(paper, edge, 0, Vector4(12, 7, 12, 8))
	sb.border_width_left = 5
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(2, 3)
	slip.add_theme_stylebox_override("panel", sb)
	slip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slip.rotation_degrees = [-0.7, 0.5, -0.3, 0.8][_log.get_child_count() % 4]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	slip.add_child(v)
	v.add_child(_wide(from.to_upper(), 10, edge))
	var l := _label(body, 13, INK)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(370, 0)
	v.add_child(l)
	_log.add_child(slip)
	while _log.get_child_count() > 3:
		var old := _log.get_child(0)
		_log.remove_child(old)
		old.queue_free()
	var tw := create_tween()
	tw.tween_interval(14.0)
	tw.tween_property(slip, "modulate:a", 0.0, 0.8)
	tw.tween_callback(slip.queue_free)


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
	_stamp.visible = false
	var skin := "paper"
	if _mode == "ship":
		skin = "kraft"
	elif _mode == "shop":
		skin = "crt"
	_apply_skin(skin)
	match _mode:
		"welcome": _build_welcome()
		"help": _build_help()
		"level_intro": _build_level_intro()
		"level_done": _build_level_done()
		"win": _build_win()
		"ship": _build_ship()
		"shop": _build_shop()
	# Move each screen's main buttons (direct Button children, or rows of only
	# Buttons) out of the scroll area into the pinned action bar.
	for c in _box.get_children():
		var is_row: bool = c is HBoxContainer and c.get_child_count() > 0 \
			and c.get_children().all(func(x): return x is Button)
		if c is Button or is_row:
			c.reparent(_actions)
	_fit_modal.call_deferred()


## Caps the scroll area so the whole sheet (with its buttons) fits on screen.
## Runs on open and again every frame, because the screen size isn't final on
## the first frame in the browser build.
func _fit_modal(reset_scroll := true) -> void:
	var want := _box.get_combined_minimum_size()
	var screen_h := _modal.size.y if _modal.size.y > 0.0 else get_viewport().get_visible_rect().size.y
	var chrome := _actions.get_combined_minimum_size().y + 14.0 + 60.0 + 40.0  # buttons, gap, sheet padding, outer margin
	var max_h := maxf(screen_h - chrome, 120.0)
	var bar := 14.0 if want.y > max_h else 0.0
	var target := Vector2(want.x + bar, minf(want.y, max_h))
	if not _scroll.custom_minimum_size.is_equal_approx(target):
		_scroll.custom_minimum_size = target
		_place_stamp.call_deferred()
	if reset_scroll:
		_scroll.scroll_vertical = 0
		_place_stamp.call_deferred()


func _place_stamp() -> void:
	if not _stamp.visible:
		return
	_stamp.reset_size()
	_stamp.pivot_offset = _stamp.size / 2.0
	# Line the stamp up with its anchor row, pressed onto the right side of the sheet.
	var y := 110.0
	if is_instance_valid(_stamp_anchor):
		y = _stamp_anchor.global_position.y - _overlay.global_position.y - 6.0
	_stamp.position = Vector2(_overlay.size.x - _stamp.size.x - 44, y)


func _apply_skin(skin: String) -> void:
	_sheet.theme = _themes[skin]
	var sb: StyleBoxFlat
	match skin:
		"paper":
			sb = _sb(PAPER, Color(0, 0, 0, 0), 0, Vector4(34, 28, 34, 24))
		"kraft":
			sb = _sb(KRAFT, KRAFT_DARK, 3, Vector4(28, 24, 28, 22))
		"crt":
			sb = _sb(CRT_BG, Color("2a3b30"), 10, Vector4(30, 26, 30, 24))
			sb.set_corner_radius_all(14)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(7, 8)
	_sheet.add_theme_stylebox_override("panel", sb)
	_overlay.scanlines = skin == "crt"
	_overlay.queue_redraw()


func _show_stamp(text: String, color: Color, anchor: Control = null) -> void:
	_stamp_anchor = anchor
	_stamp.text = text
	_stamp.add_theme_color_override("font_color", Color(color, 0.85))
	var sb := _sb(Color(0, 0, 0, 0), Color(color, 0.85), 4, Vector4(12, 2, 12, 2))
	_stamp.add_theme_stylebox_override("normal", sb)
	_stamp.visible = true


const CONTROLS := [
	["W A S D", "walk"], ["Mouse", "look around, scroll to zoom"],
	["Space", "jump"], ["Shift", "run"],
	["Left click / F", "swing the pickaxe"], ["E", "use the crate, terminal or drop pod"],
	["1  2", "eat a ration, drink water"], ["3", "crack open an Enhydro Geode and drink it"],
	["4", "use a first aid kit"], ["H", "help"], ["Esc", "free the mouse"],
]


## Typed memo header: company name, red rule, TO / FROM / RE lines.
func _memo_head(from: String, re: String) -> Control:
	var head := HBoxContainer.new()
	_box.add_child(head)
	head.add_child(_wide("ROCKFARM INC.", 26, STAMP_RED))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var memo := _wide("INTERNAL MEMO", 11, INK_SOFT)
	memo.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(memo)
	_box.add_child(_rule(STAMP_RED, 2))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 0)
	_box.add_child(g)
	for pair in [["TO", "Intern 0007"], ["FROM", from], ["RE", re]]:
		g.add_child(_wide(pair[0], 11, INK_SOFT))
		var v := _label(pair[1], 14)
		v.add_theme_font_override("font", _f_bold)
		g.add_child(v)
	_box.add_child(_rule(Color(INK, 0.2), 1))
	return g


func _section(title: String) -> void:
	var l := _wide(title, 12, STAMP_RED)
	_box.add_child(l)


func _body(t: String, size := 15) -> Label:
	var l := _label(t, size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(600, 0)
	_box.add_child(l)
	return l


func _controls_table() -> void:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 3)
	_box.add_child(g)
	for c in CONTROLS:
		var k := _label(c[0], 13)
		k.add_theme_font_override("font", _f_bold)
		k.custom_minimum_size.x = 120
		g.add_child(k)
		g.add_child(_label(c[1], 13, INK_SOFT))


func _build_welcome() -> void:
	_show_stamp("UNPAID", STAMP_RED, _memo_head("Human Resources", "Your new assignment"))
	_body("Our survey team found Rockfarmite, a glowing blue stone that's worth a lot of money. You're going to dig it up. Send us rocks and we'll send you food, water and better tools. We think that's fair.")
	_section("HOW IT WORKS")
	_body("1. Hit rocks with your pickaxe until they break. They go in your backpack.\n" +
		"2. Load rocks into the OUTBOUND crate and ship them for credits. A crate holds 50 lb. No yellow Sulfur (it burns) and no blue Enhydro Geodes (they leak). Crack Enhydros open with 3 and drink them instead.\n" +
		"3. Buy things at the SUPPLY TERMINAL. They come down in a drop pod a few seconds later.\n" +
		"4. Eat and drink. If you run out of either you start losing health, and if you pass out you lose your backpack.\n" +
		"5. Finish the job on your work order (top right) to move on. There are 3 sites.", 14)
	_section("CONTROLS")
	_controls_table()
	_button(_box, "Clock in", _start_game)


func _start_game() -> void:
	game.sfx("click")
	open_modal("level_intro")


func _build_help() -> void:
	var L: Dictionary = game.LEVELS[game.level]
	var _head := _memo_head("The intern handbook", L.title)
	_section("YOUR JOB RIGHT NOW")
	_body(L.objective, 15)
	_section("ROCKS")
	_body("Stone 1 cr. Iron Ore 4 cr. Quartz 9 cr.\nRockfarmite 35 cr, needs a Pickaxe Mk II.\nHeartstone 60 cr, needs a Pickaxe Mk III and weighs 15 lb.\nSulfur and Enhydro Geodes can't be shipped. Dump the Sulfur and drink the Enhydros.", 14)
	_section("CONTROLS")
	_controls_table()
	_button(_box, "Back to work", close_modal)


func _build_level_intro() -> void:
	var L: Dictionary = game.LEVELS[game.level]
	_show_stamp("ASSIGNED", INK, _memo_head("Site Operations", "%s, %s" % [L.title, L.site]))
	_body(L.story)
	var task := PanelContainer.new()
	var sb := _sb(Color(HIVIS, 0.35), Color(0, 0, 0, 0), 0, Vector4(12, 8, 12, 8))
	sb.border_width_left = 5
	sb.border_color = HIVIS
	task.add_theme_stylebox_override("panel", sb)
	var tl := _label("Your job: " + L.objective, 15)
	tl.add_theme_font_override("font", _f_bold)
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.custom_minimum_size = Vector2(570, 0)
	task.add_child(tl)
	_box.add_child(task)
	_button(_box, "Start digging", close_modal)


func _build_level_done() -> void:
	var L: Dictionary = game.LEVELS[game.level]
	_show_stamp("COMPLETE", STAMP_GREEN, _memo_head("Site Operations", "%s is finished" % L.title))
	_body("Nice work. Pack up your things, a helicopter is taking you to the next site. Your tools, supplies and backpack come with you.")
	_body("Credits on hand: %d cr\nEarned so far: %d cr" % [game.credits, game.total_earned], 14)
	_button(_box, "Get on the helicopter", _go_next)


func _go_next() -> void:
	game.sfx("click")
	game.next_level()


func _build_win() -> void:
	_show_stamp("PROMOTED", STAMP_GREEN, _memo_head("Board of Directors", "Your internship"))
	_body("You found the Heartstones, which is where all the Rockfarmite comes from. Starting today you are a Paid Intern. The pay is still mostly exposure, but you get a name tag now.")
	_body("Total earned: %d cr\nRockfarmite shipped: %d" % [game.total_earned, game.shipped_rockfarmite], 14)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_box.add_child(row)
	_button(row, "Keep mining", close_modal)
	_button(row, "Play again", game.restart)


func _build_ship() -> void:
	var head := HBoxContainer.new()
	_box.add_child(head)
	head.add_child(_wide("SHIPPING MANIFEST", 22, INK))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var form := _wide("FORM RC-50", 11, Color(INK, 0.6))
	form.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(form)
	_box.add_child(_rule(INK, 2))
	_box.add_child(_label("Rockfarm Air Cargo, to HQ. Max %d lb. No Sulfur, no Enhydro Geodes." % game.CRATE_LIMIT, 13, Color(INK, 0.75)))

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 0)
	_box.add_child(rows)
	var widths := [215, 60, 60, 48, 52]
	var hdr := HBoxContainer.new()
	rows.add_child(hdr)
	var i := 0
	for h in ["ROCK", "VALUE", "WEIGHT", "PACK", "CRATE"]:
		var hl := _wide(h, 10, Color(INK, 0.6))
		hl.custom_minimum_size.x = widths[i]
		hdr.add_child(hl)
		i += 1
	var n := 0
	for id in game.ROCKS:
		var inp := int(game.pack.get(id, 0))
		var inc := int(game.crate.get(id, 0))
		if inp + inc == 0:
			continue
		var def: Dictionary = game.ROCKS[id]
		var line := PanelContainer.new()
		line.add_theme_stylebox_override("panel", _sb(Color(INK, 0.08 if n % 2 == 0 else 0.0), Color(0, 0, 0, 0), 0, Vector4(0, 3, 0, 3)))
		rows.add_child(line)
		var h := HBoxContainer.new()
		line.add_child(h)
		var cells := [def.name + (" (can't ship)" if def.contraband != "" else ""), "%d cr" % def.value, "%.0f lb" % def.weight, str(inp), str(inc)]
		for c in cells.size():
			var cl := _label(cells[c], 14, STAMP_RED if (c == 0 and def.contraband != "") else INK)
			if c == 0:
				cl.add_theme_font_override("font", _f_bold)
			cl.custom_minimum_size.x = widths[c]
			h.add_child(cl)
		_button(h, "Load", _act.bind("load", id)).disabled = inp == 0
		_button(h, "Unload", _act.bind("unload", id)).disabled = inc == 0
		_button(h, "Dump", _act.bind("drop", id)).disabled = inp == 0
		n += 1
	if n == 0:
		_box.add_child(_label("Your backpack is empty. Go hit some rocks.", 15))

	_box.add_child(_rule(Color(INK, 0.35), 1))
	var tot := _label("In the crate: %.0f / %d lb      Worth: %d cr" % [game.crate_weight(), game.CRATE_LIMIT, game.crate_value()], 15)
	tot.add_theme_font_override("font", _f_bold)
	_box.add_child(tot)
	var issues: Array = game.cargo_scan()
	if not game.crate.is_empty():
		if issues.is_empty():
			_show_stamp("CLEARED", STAMP_GREEN, tot)
		else:
			_show_stamp("HOLD", STAMP_RED, tot)
			var warn := _label("Inspection will stop this crate: " + "; ".join(issues) + ". If you ship it anyway you lose the rocks and pay a %d cr fine." % game.CARGO_FINE, 14, STAMP_RED)
			warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			warn.custom_minimum_size = Vector2(600, 0)
			_box.add_child(warn)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	_box.add_child(buttons)
	_button(buttons, "Ship it", _act.bind("ship", "")).disabled = game.crate.is_empty()
	_button(buttons, "Pack what's allowed", _act.bind("auto", ""))
	_button(buttons, "Close", close_modal)


func _build_shop() -> void:
	_box.add_child(_label("ROCKFARM LOGISTICS  //  SUPPLY ORDER", 15, CRT_GREEN))
	_box.add_child(_label("BALANCE %d CR      DELIVERY BY DROP POD, ABOUT %d SEC" % [game.credits, int(game.POD_DELAY)], 13, CRT_DIM))
	_box.add_child(_rule(CRT_DIM, 1))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	for item in game.shop_items():
		var nm := _label(String(item.name).to_upper(), 14, CRT_GREEN)
		nm.add_theme_font_override("font", _f_bold)
		grid.add_child(nm)
		grid.add_child(_label(item.desc, 13, CRT_DIM))
		grid.add_child(_label("%d CR" % item.cost, 14, CRT_GREEN))
		var it: Dictionary = item
		_button(grid, "Order", _buy.bind(it)).disabled = game.credits < int(item.cost)
	_box.add_child(grid)
	_box.add_child(_rule(CRT_DIM, 1))
	if not game.orders.is_empty():
		_box.add_child(_label("ON THE WAY: " + ", ".join(game.orders.map(game.item_name)).to_upper(), 13, CRT_GREEN))
	else:
		_box.add_child(_label("> _", 14, CRT_GREEN))
	_button(_box, "Log off", close_modal)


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

func _make_theme(skin: String) -> Theme:
	var t := Theme.new()
	var ink := INK
	var hover_bg := HIVIS
	var hover_fg := INK
	var press_fg := PAPER
	if skin == "crt":
		ink = CRT_GREEN
		hover_bg = CRT_GREEN
		hover_fg = CRT_BG
		press_fg = CRT_BG
	t.set_color("font_color", "Label", ink)
	t.set_font_size("font_size", "Label", 15)
	var m := Vector4(12, 5, 12, 5)
	t.set_stylebox("normal", "Button", _sb(Color(ink, 0.07), ink, 2, m))
	t.set_stylebox("hover", "Button", _sb(hover_bg, ink, 2, m))
	t.set_stylebox("pressed", "Button", _sb(ink, ink, 2, m))
	t.set_stylebox("hover_pressed", "Button", _sb(ink, ink, 2, m))
	t.set_stylebox("disabled", "Button", _sb(Color(0, 0, 0, 0), Color(ink, 0.22), 2, m))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", ink)
	t.set_color("font_focus_color", "Button", ink)
	t.set_color("font_hover_color", "Button", hover_fg)
	t.set_color("font_pressed_color", "Button", press_fg)
	t.set_color("font_hover_pressed_color", "Button", press_fg)
	t.set_color("font_disabled_color", "Button", Color(ink, 0.3))
	t.set_font("font", "Button", _f_wide)
	t.set_font_size("font_size", "Button", 12)
	t.set_stylebox("scroll", "VScrollBar", _sb(Color(ink, 0.08)))
	for s in ["grabber", "grabber_highlight", "grabber_pressed"]:
		t.set_stylebox(s, "VScrollBar", _sb(Color(ink, 0.45)))
	return t


func _sb(bg: Color, border := Color(0, 0, 0, 0), bw := 0, margin := Vector4(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = margin.x
	s.content_margin_top = margin.y
	s.content_margin_right = margin.z
	s.content_margin_bottom = margin.w
	s.anti_aliasing = false
	return s


## Plain label. Leave color as null to use the screen's ink color.
func _label(t: String, size := 15, color = null) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	if color != null:
		l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Bold, letter-spaced label for headings and stamps.
func _wide(t: String, size: int, color: Color) -> Label:
	var l := _label(t, size, color)
	l.add_theme_font_override("font", _f_wide)
	return l


func _rule(color: Color, h: int) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, h)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _meter(parent: Node, label: String, color: Color) -> SegBar:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := _wide(label, 11, Color(BADGE_TEXT, 0.75))
	l.custom_minimum_size.x = 62
	row.add_child(l)
	var b := SegBar.new()
	b.color = color
	b.custom_minimum_size = Vector2(190, 13)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	return b


func _keycap(k: String) -> Label:
	var l := _wide(k, 11, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sb := _sb(PAPER_DARK, Color("8d826f"), 0, Vector4(6, 0, 6, 1))
	sb.border_width_bottom = 3
	l.add_theme_stylebox_override("normal", sb)
	l.custom_minimum_size.x = 22
	return l


func _tape(parent: Node, bg: Color, fg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _sb(bg, Color(0, 0, 0, 0), 0, Vector4(12, 5, 12, 5)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _wide("", 14, fg)
	p.add_child(l)
	parent.add_child(p)
	return p


func _button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
