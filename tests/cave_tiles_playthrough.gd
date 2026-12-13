extends "res://tests/touch_playthrough.gd"
## The cavern tiles must be ART, and every cavern level must read as its own place.
##
## WHAT THIS EXISTS TO CATCH, found 2026-12-13 by enlarging the files and looking:
## `tile_cave_dirt.png`, `tile_cave_surface.png` and `tile_cave_bedrock.png` were DEBUG
## PLACEHOLDERS with the words "CAVE DIRT", "CAVE SURFACE" and "CAVE BEDROCK" painted
## across them on a bright green bar. They shipped on every level from 2 to 10 — nine
## of the ten levels were wallpapered in their own filenames. Nobody noticed for
## months, and in that time several sessions wrote long comments in LevelLayout.gd
## analysing those tiles' mean colour and building per-level tint multipliers to
## correct for the green, which was the label.
##
## A test cannot read the word "DIRT" off a texture. What it CAN do is pin the two
## properties the placeholder violated and real rock never will:
##
##   1. No cave tile contains a saturated green pixel. The label bar measured around
##      (120, 240, 60). Rock, frost, ash and ember are all low-saturation or warm, so
##      a strong pure green in these three files means a placeholder came back.
##   2. Each cavern level's terrain actually differs from its neighbours' on screen.
##      Six of the eight cavern levels used to override surface_tile to the dirt tile
##      purely to escape a baked grass strip, so their top row was indistinguishable
##      from the rock below it and the levels blurred together.
##
## It also writes a contact sheet of every cavern level, because the assertions above
## are necessary and nowhere near sufficient: the only way anyone was ever going to
## find the original bug was to look at the screen.
const LevelLayout = preload("res://scripts/world/LevelLayout.gd")

const CAVE_TILES: Array[String] = [
	"tile_cave_surface", "tile_cave_dirt", "tile_cave_bedrock",
]
## Levels built by the cavern builder. 1 is the surface and 3 is the street.
const CAVERN_LEVELS: Array[int] = [2, 4, 5, 6, 7, 8, 9, 10]


func _shots_dir() -> String:
	var shots: String = OS.get_environment("FRANCISOPIA_SHOTS")
	return "/tmp" if shots.is_empty() else shots


## Strong, clearly-green pixel: green leads both other channels by a wide margin and
## is itself bright. Deliberately loose enough that mossy or olive ROCK passes, and
## tight enough that a flat UI-green label bar cannot.
func _is_label_green(c: Color) -> bool:
	return c.g > 0.62 and c.g - c.r > 0.22 and c.g - c.b > 0.22


func _run() -> void:
	_gm = root.get_node("GameManager")
	_gm.world_seed = 42

	for tile: String in CAVE_TILES:
		var path: String = "res://assets/sprites/world/%s.png" % tile
		var tex: Texture2D = load(path) as Texture2D
		if tex == null:
			check(false, "%s loads" % tile)
			continue
		var img: Image = tex.get_image()
		var greens: int = 0
		for y in img.get_height():
			for x in img.get_width():
				if _is_label_green(img.get_pixel(x, y)):
					greens += 1
		check(greens == 0,
			"%s carries no placeholder-green pixels (found %d)" % [tile, greens])

	## Every cavern level must still name a surface tile that exists, and the surface
	## tile must not be the body tile — that override was the workaround for the baked
	## grass strip and it cost six levels their top edge.
	var configs: Array = LevelLayout.default_configs()
	for level: int in CAVERN_LEVELS:
		var cfg: Dictionary = configs[level]
		var surface: String = String(cfg.get("surface_tile", "tile_cave_surface"))
		check(surface != "tile_cave_dirt",
			"Level %d (%s) has a distinct surface tile, not the body rock" % [
				level, LevelLayout.display_name(level, configs)])

	## Render each cavern level and keep the frame.
	var signatures: Dictionary = {}
	for level: int in CAVERN_LEVELS:
		_main = load("res://scenes/main/Main.tscn").instantiate()
		var layout: Array = LevelLayout.build(
			_main.GROUND_Y, _main.BEDROCK_Y, configs)
		var ground: float = float(layout[level].ground_y)
		_gm.current_level = level
		_gm.deepest_level_reached = maxi(_gm.deepest_level_reached, level)
		_gm.player_pos_x = 400
		_gm.player_pos_y = ground - 24
		root.add_child(_main)
		current_scene = _main
		await settle(1.2)
		await RenderingServer.frame_post_draw
		var frame: Image = root.get_texture().get_image()
		frame.save_png("%s/cave-level-%02d.png" % [_shots_dir(), level])

		## Sample the band just under the player's feet, which is terrain rather than
		## sky, and average it. Two levels whose rock averages to the same colour are
		## two levels a six-year-old will not tell apart.
		var sum := Vector3.ZERO
		var n: int = 0
		var y0: int = int(frame.get_height() * 0.62)
		var y1: int = mini(int(frame.get_height() * 0.95), frame.get_height())
		for y in range(y0, y1, 3):
			for x in range(0, frame.get_width(), 7):
				var c: Color = frame.get_pixel(x, y)
				sum += Vector3(c.r, c.g, c.b)
				n += 1
		signatures[level] = sum / maxf(float(n), 1.0)
		_main.queue_free()
		await settle(0.3)

	for level: int in CAVERN_LEVELS:
		var sig: Vector3 = signatures[level]
		check(not _is_label_green(Color(sig.x, sig.y, sig.z)),
			"Level %d's terrain does not render green (%.2f, %.2f, %.2f)" % [
				level, sig.x, sig.y, sig.z])

	## Adjacent cavern levels must look different. 0.035 is small — it is about 9 of
	## 255 per channel — but it is far more than two identically-tinted levels show.
	for i in range(CAVERN_LEVELS.size() - 1):
		var a: int = CAVERN_LEVELS[i]
		var b: int = CAVERN_LEVELS[i + 1]
		var delta: float = (signatures[a] - signatures[b]).length()
		check(delta > 0.035,
			"Level %d and level %d render as different places (delta %.3f)" % [a, b, delta])

	print("Contact sheet: %s/cave-level-*.png" % _shots_dir())
	print("CAVE TILES PLAYTHROUGH: %d failures" % _failures)
	quit(1 if _failures else 0)
