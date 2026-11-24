extends SceneTree
## Offline tool: turns game/world/heightmap.r16 (made by game/world/make_heightmap.py)
## into Terrain3D region files in game/world/data. The game only loads those files.
##
## Run from the project folder:
##   Godot --headless --path . --script res://tools/import_world.gd

const HEIGHTMAP := "res://game/world/heightmap.r16"
const RANGE_FILE := "res://game/world/heightmap_range.txt"
const OUT_DIR := "res://game/world/data"
const SIZE := 2048          # heightmap pixels per side
const SPACING := 4.0        # meters per pixel (vertex spacing)
const REGION_SIZE := 1024


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var t := Terrain3D.new()
	t.set("region_size", REGION_SIZE)
	t.vertex_spacing = SPACING
	root.add_child(t)
	await process_frame
	if t.get_region_size() != REGION_SIZE:
		t.data.change_region_size(REGION_SIZE)
	var parts := FileAccess.get_file_as_string(RANGE_FILE).strip_edges().split(" ")
	var height_range := Vector2(float(parts[0]), float(parts[1]))
	var img := Terrain3DUtil.load_image(HEIGHTMAP, ResourceLoader.CACHE_MODE_IGNORE, height_range, Vector2i(SIZE, SIZE))
	if img == null:
		push_error("Could not load " + HEIGHTMAP)
		quit(1)
		return
	var images: Array[Image] = []
	images.resize(Terrain3DRegion.TYPE_MAX)
	images[Terrain3DRegion.TYPE_HEIGHT] = img
	# Top-left corner so the map is centered on the world origin.
	var half := SIZE * SPACING * 0.5
	t.data.import_images(images, Vector3(-half, 0, -half), 0.0, 1.0)
	# Texture control maps (painted by slope in make_heightmap.py), one per region.
	for region: Terrain3DRegion in t.data.get_regions_active():
		var loc := region.get_location()
		var bytes := FileAccess.get_file_as_bytes("res://game/world/control_%d_%d.bin" % [loc.x, loc.y])
		var rs := region.get_region_size()
		if bytes.size() != rs * rs * 4:
			push_error("Control map for region %s has the wrong size" % loc)
			continue
		region.set_control_map(Image.create_from_data(rs, rs, false, Image.FORMAT_RF, bytes))
		region.set_modified(true)
	_bake_flora(t)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	t.data.save_directory(OUT_DIR)
	print("Imported %d regions, region size %d, spacing %.1f m, height range %s" % [
		t.data.get_region_count(), t.get_region_size(), t.vertex_spacing, t.data.get_height_range()])
	print("Height at origin: %.2f m" % t.data.get_height(Vector3.ZERO))
	quit(0)


## Plants and crystals from placements.json (made by game/world/make_props.py),
## baked into the regions with Terrain3D's instancer. Mesh ids match the order of
## mesh_list in game/world/terrain_assets.tres (slot 0 is a disabled Terrain3D default).
const FLORA := {
	# name: [mesh id, half height of the mesh, how far it sinks into the ground, max tilt]
	"spikegrass": [1, 0.4, 0.05, 0.25],
	"bulb": [2, 0.225, 0.08, 0.0],
	"goblet": [3, 1.6, 0.1, 0.06],
	"crystal": [4, 1.2, 0.25, 0.35],
}


func _bake_flora(t: Terrain3D) -> void:
	t.assets = load("res://game/world/terrain_assets.tres")
	var placements: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://game/world/placements.json"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4401
	for name in FLORA:
		var spec: Array = FLORA[name]
		var xforms: Array[Transform3D] = []
		for p in placements.flora[name]:
			var pos := Vector3(p[0], 0, p[1])
			var s: float = p[3]
			pos.y = t.data.get_height(pos) + (spec[1] - spec[2]) * s
			if is_nan(pos.y):
				continue
			var tilt: float = spec[3]
			var b := Basis.from_euler(Vector3(rng.randf_range(-tilt, tilt), p[2], rng.randf_range(-tilt, tilt)))
			xforms.append(Transform3D(b.scaled(Vector3.ONE * s), pos))
		t.instancer.add_transforms(spec[0], xforms, PackedColorArray(), false)
		print("Baked %d %s" % [xforms.size(), name])
	t.instancer.update_mmis(-1, Vector2i.MAX, true)
	for region: Terrain3DRegion in t.data.get_regions_active():
		region.set_modified(true)
