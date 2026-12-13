## The vertical stack of the five levels. Stateless, deterministic, pure.
##
## ONE PLACE, ON PURPOSE. Level depths used to be derived by hand in three places:
## `_l3_top_y()` rebuilt Level 2's floor from its config to find Level 3's ceiling,
## `_process` decided which level the player was on from a hardcoded ladder of two
## y-thresholds, and `_generate_chunk` passed literal descent targets. Three copies of
## one number is how Level 3 ended up unreachable — the bedrock gap and the terrain
## loop disagreed about where the shaft was, and nothing could catch it because there
## was no single definition to check either against. With five levels, the arithmetic
## stops being something anybody can hold in their head.
##
## Both the generator and the depth probe read this. A level is described once.

const SURFACE_LEVEL: int = 1
const DEEPEST_LEVEL: int = 10

## Vertical gap between one level's floor and the next level's ceiling. Matches the
## `+ 20` that MainScene has always used, and is what makes each level read as a
## separate world rather than one continuous shaft.
const LEVEL_GAP: float = 20.0
const BLOCK: float = 32.0
## Car Town's road is a solid collision slab rather than diggable blocks, so its
## "floor" is the bottom of that slab. Matches `_generate_car_street`: the road body
## sits at ground + 60 with a 120-tall shape, so its underside is ground + 120.
const ROAD_THICKNESS: float = 120.0

## Mean colour of the cavern tiles the per-level modulates multiply, and the ceiling a
## tint may not cross. Recorded here because a tint is meaningless without them.
##
## REMEASURED 2026-12-13, and the whole section below used to describe different art.
## The cavern tiles were DEBUG PLACEHOLDERS with their own filenames painted across
## them on a bright green bar — "CAVE DIRT", "CAVE SURFACE" — and they shipped on every
## level from 2 to 10. Every number in the old version of this comment was a
## measurement of that label. The green it warned about was text, the 255s it warned
## about were the label's background, and the tints written to correct for them were
## correcting for a mistake rather than colouring rock.
##
## The replacements (tools/svg/) are deliberately NEUTRAL and dark, so a tint lands as
## the colour it names instead of fighting the art:
##   tile_cave_dirt     mean  78, 70, 61   brightest pixel  96, 87, 74
##   tile_cave_surface  mean  86, 77, 67   brightest pixel 124,114, 96
##
## The old rule still holds and is still the one worth keeping: a multiplier that pushes
## the brightest pixel past 255 does not colour it, it clamps it to white. A grey Moon
## was once attempted with a 2.96 blue multiplier and rendered as a near-white band.
## So the ceilings below are 255 / brightest-pixel, and they differ per tile because the
## surface tile carries a lit lip and the body rock does not. To recolour: divide the
## target by the mean, then scale EVERY channel by the same factor until the largest
## sits under the ceiling. Hue comes from the RATIO between channels, not their size.
const CAVE_DIRT_MEAN := Vector3(78.0, 70.0, 61.0)
const CAVE_SURFACE_MEAN := Vector3(86.0, 77.0, 67.0)
## 255 / 96 is 2.66; 255 / 124 is 2.05. Both pulled in a little for the quantiser.
const MAX_TINT_CHANNEL: float = 2.60
const MAX_SURFACE_TINT_CHANNEL: float = 2.05

## Two quest words per level, and the reason they live HERE rather than in the quest
## generator: a quest is the game's way of pointing a six-year-old at a word, so the
## word IS the level's content. Every one of them already exists in the word bank with
## recorded audio — a quest naming a word he cannot press Hear on is worse than no
## quest — and their reading difficulty broadly rises with depth, so digging deeper
## asks for harder reading. Pinned by test_level_layout.
const QUESTS_PER_LEVEL: int = 2


static func quest_words(level: int, configs: Array) -> Array:
	if level < 1 or level >= configs.size():
		return []
	return Array(configs[level].get("quest_words", []))


static func default_configs() -> Array:
	## Indexed BY LEVEL — `configs[2]` is Level 2. The old array in MainScene was
	## off by one (index 1 held Level 2), which is exactly the sort of thing that
	## survives fine at three levels and starts costing real time at five.
	return [
		{},  # index 0 unused so that index == level number
		{
			"level": 1,
			"name": "Level 1",
			"display_name": "The Meadow",
			"quest_words": ["cat", "dog"],
			## Francis asked for "rain and clouds and cold on different levels". The surface
			## gets showers that come and go; the Frozen Caverns get snow. Everywhere else
			## is deliberately dry, because weather on every level is not weather, it is a
			## permanent filter over the screen.
			"weather": "rain",
			"kind": "surface",
			"sky_color": Color(0.36, 0.86, 0.92, 1),
			"min_difficulty": 1,
		},
		{   # Twilight caverns — the first descent, and still gentle.
			## `name` is the SAVE KEY PREFIX for every dug cell on this level
			## ("Level 2_chunk,gx,gy"). Renaming it would orphan every hole Francis
			## has ever dug down here, so the friendly name is a separate field.
			"level": 2,
			"name": "Level 2",
			"display_name": "Twilight Caverns",
			"quest_words": ["bat", "bug"],
			"kind": "cavern",
			"sky_color": Color(0.18, 0.15, 0.28, 1),
			"surface_color": Color(0.22, 0.45, 0.3, 1),
			"dirt_color": Color(0.32, 0.3, 0.38, 1),
			"sky_height": 450.0,
			"underground_rows": 8,
			"treasure_chance": 0.10,
			"min_difficulty": 2,
			"has_mushrooms": true,
			"has_crystals": true,
			"has_glow_trees": true,
			"star_count_min": 4,
			"star_count_max": 8,
			"tree_count_min": 2,
			"tree_count_max": 4,
			"platform_count_min": 2,
			"platform_count_max": 3,
		},
		{   # Car Town — a flat driveable street. Built by _generate_car_street, not by
			# the generic cavern builder, so it carries no underground rows.
			"level": 3,
			"name": "Level 3",
			"display_name": "Car Town",
			"quest_words": ["van", "bus"],
			"kind": "street",
			"sky_color": Color(0.55, 0.78, 0.95, 1),
			"sky_height": 420.0,
			"underground_rows": 0,
			"treasure_chance": 0.0,
			"min_difficulty": 3,
		},
		{   # Frozen caverns — Terraria's ice biome, read as "deeper and colder".
			"level": 4,
			"name": "Level 4",
			"display_name": "Frozen Caverns",
			"quest_words": ["snow", "rock"],
			"weather": "snow",
			"kind": "cavern",
			"sky_color": Color(0.10, 0.26, 0.34, 1),
			"surface_color": Color(0.62, 0.82, 0.88, 1),
			"dirt_color": Color(0.38, 0.55, 0.64, 1),
			"sky_height": 460.0,
			"underground_rows": 9,
			"treasure_chance": 0.13,
			"min_difficulty": 4,
			"has_mushrooms": false,
			"has_crystals": true,
			"has_glow_trees": false,
			"has_icicles": true,
			## Target (105,125,152) on rock whose mean is (78,70,61). Values above 1.0
			## are intentional: Godot modulate MULTIPLIES, and the art is deliberately
			## dark and neutral so a tint has somewhere to go. See the header for ceilings.
			"cave_tint": Color(1.35, 1.79, 2.49),
			"cave_surface_tint": Color(1.11, 1.47, 2.04),
			## Frost, not grass.
			"tuft_color": Color(0.62, 0.80, 0.92),
			"star_count_min": 6,
			"star_count_max": 12,
			"tree_count_min": 0,
			"tree_count_max": 0,
			"platform_count_min": 2,
			"platform_count_max": 4,
		},
		{   # The underworld — Terraria's hell layer.
			"level": 5,
			"name": "Level 5",
			"display_name": "The Underworld",
			"quest_words": ["hot", "fire"],
			"kind": "cavern",
			"sky_color": Color(0.16, 0.04, 0.05, 1),
			"surface_color": Color(0.35, 0.20, 0.15, 1),
			"dirt_color": Color(0.25, 0.15, 0.10, 1),
			"sky_height": 480.0,
			"underground_rows": 10,
			"treasure_chance": 0.16,
			"min_difficulty": 5,
			"has_mushrooms": false,
			"has_crystals": true,
			"has_glow_trees": false,
			"has_lava_pools": true,
			"cave_tint": Color(1.77, 0.83, 0.66),
			"cave_surface_tint": Color(1.45, 0.68, 0.54),
			## Cinders, not grass.
			"tuft_color": Color(0.70, 0.26, 0.08),
			"has_embers": true,
			"star_count_min": 0,
			"star_count_max": 0,
			"tree_count_min": 0,
			"tree_count_max": 0,
			"platform_count_min": 2,
			"platform_count_max": 4,
		},
		{   # Dig through hell and you come out somewhere kinder. Deliberate: the
			# deepest half of this game gets stranger and friendlier, not grimmer —
			# it is a reading game for a six-year-old, and the reward for persistence
			# should be wonder rather than menace.
			"level": 6,
			"name": "Level 6",
			"display_name": "The Flower Garden",
			"quest_words": ["tree", "flower"],
			"kind": "cavern",
			"sky_color": Color(0.42, 0.62, 0.35, 1),
			"surface_color": Color(0.36, 0.62, 0.28, 1),
			"dirt_color": Color(0.30, 0.42, 0.22, 1),
			"sky_height": 470.0,
			"underground_rows": 9,
			"treasure_chance": 0.14,
			"min_difficulty": 3,
			## Francis's favourite thing about the Moon was jumping, so the descent now
			## gets FLOATIER THE DEEPER IT GOES rather than saving it all for the bottom:
			## 1.0 down to level 5, then 0.80, 0.45, 0.70, 0.60, 0.22. The pollen-heavy
			## garden is the first place he notices his jump has changed, which is also
			## the moment the world stops being ordinary. Nothing above level 6 is touched,
			## because the hut climb and the auto-step are tuned against full gravity.
			"gravity_scale": 0.80,
			"has_crystals": false,
			"has_giant_flowers": true,
			"has_butterflies": true,
			"cave_tint": Color(1.26, 1.29, 0.95),
			"cave_surface_tint": Color(1.03, 1.06, 0.78),
			"tuft_color": Color(0.30, 0.66, 0.26),
			"star_count_min": 0,
			"star_count_max": 0,
			"platform_count_min": 2,
			"platform_count_max": 4,
		},
		{   # Water. Gravity is halved and falls are gentle, which is the whole feature:
			# it is the first level where the world itself feels different to move in.
			"level": 7,
			"name": "Level 7",
			"display_name": "The Great Lake",
			"quest_words": ["fish", "wave"],
			"kind": "cavern",
			"sky_color": Color(0.08, 0.34, 0.52, 1),
			"surface_color": Color(0.30, 0.55, 0.62, 1),
			"dirt_color": Color(0.20, 0.40, 0.50, 1),
			"sky_height": 480.0,
			"underground_rows": 9,
			"treasure_chance": 0.15,
			"min_difficulty": 4,
			"gravity_scale": 0.45,
			"has_crystals": true,
			"has_bubbles": true,
			"has_fish": true,
			"cave_tint": Color(0.79, 1.26, 1.93),
			"cave_surface_tint": Color(0.65, 1.03, 1.58),
			"tuft_color": Color(0.35, 0.70, 0.62),
			"star_count_min": 0,
			"star_count_max": 0,
			"platform_count_min": 3,
			"platform_count_max": 5,
		},
		{   # Rockets on their pads, waiting. Nothing launches yet — the gantries and
			# the ships are set dressing, and saying so here is cheaper than someone
			# later discovering the "launch" they expected does not exist.
			"level": 8,
			"name": "Level 8",
			"display_name": "Rocket Base",
			"quest_words": ["jet", "ship"],
			"kind": "cavern",
			"sky_color": Color(0.28, 0.28, 0.34, 1),
			"surface_color": Color(0.45, 0.45, 0.50, 1),
			"dirt_color": Color(0.32, 0.32, 0.38, 1),
			"sky_height": 500.0,
			"underground_rows": 10,
			"treasure_chance": 0.16,
			"min_difficulty": 4,
			## A rocket base should feel like one. Lighter than the lake above it.
			"gravity_scale": 0.70,
			"has_crystals": false,
			"has_rockets": true,
			"has_launch_lights": true,
			"cave_tint": Color(1.33, 1.54, 1.90),
			"cave_surface_tint": Color(1.09, 1.26, 1.56),
			"tuft_color": Color(0.55, 0.55, 0.62),
			"star_count_min": 0,
			"star_count_max": 0,
			"platform_count_min": 3,
			"platform_count_max": 5,
		},
		{   # Rainbows underground. Pure spectacle, and the brightest place in the game.
			"level": 9,
			"name": "Level 9",
			"display_name": "Rainbow Caves",
			"quest_words": ["gem", "rainbow"],
			"kind": "cavern",
			"sky_color": Color(0.38, 0.16, 0.42, 1),
			"surface_color": Color(0.62, 0.35, 0.68, 1),
			"dirt_color": Color(0.45, 0.25, 0.52, 1),
			"sky_height": 480.0,
			"underground_rows": 10,
			"treasure_chance": 0.17,
			"min_difficulty": 5,
			## One step from the Moon, so nearly as floaty. The jump here should already
			## feel like the thing he liked at the bottom.
			"gravity_scale": 0.60,
			"has_crystals": true,
			"has_rainbows": true,
			"cave_tint": Color(1.56, 1.03, 2.00),
			"cave_surface_tint": Color(1.28, 0.84, 1.64),
			"tuft_color": Color(0.72, 0.42, 0.80),
			"star_count_min": 2,
			"star_count_max": 5,
			"platform_count_min": 3,
			"platform_count_max": 5,
		},
		{   # The Moon, and the bottom of the world. Lowest gravity in the game, so the
			# last level is the one where a six-year-old can finally jump properly.
			"level": 10,
			"name": "Level 10",
			"display_name": "The Moon",
			"quest_words": ["moon", "star"],
			"kind": "cavern",
			"sky_color": Color(0.02, 0.02, 0.08, 1),
			"surface_color": Color(0.72, 0.72, 0.70, 1),
			"dirt_color": Color(0.55, 0.55, 0.54, 1),
			"sky_height": 520.0,
			"underground_rows": 10,
			"treasure_chance": 0.20,
			"min_difficulty": 5,
			"gravity_scale": 0.22,
			"has_crystals": true,
			"has_craters": true,
			"has_earthrise": true,
			"cave_tint": Color(1.49, 1.66, 1.97),
			"cave_surface_tint": Color(1.22, 1.36, 1.62),
			"tuft_color": Color(0.62, 0.62, 0.66),
			"star_count_min": 18,
			"star_count_max": 30,
			"platform_count_min": 3,
			"platform_count_max": 5,
		},
	]


static func build(surface_ground_y: float, surface_bedrock_y: float, configs: Array) -> Array:
	## Returns one entry per level, indexed by level number. Index 0 is unused.
	var layout: Array = [{}]
	layout.append({
		"level": SURFACE_LEVEL,
		"name": String(configs[SURFACE_LEVEL].get("name", "Level 1")),
		"kind": "surface",
		## The surface has no ceiling — level_at clamps anything above it to level 1 —
		## but a finite value keeps the ordering checks meaningful.
		"top_y": surface_ground_y - 2000.0,
		"ground_y": surface_ground_y,
		"bedrock_y": surface_bedrock_y,
		"sky_height": 2000.0,
		"underground_rows": 0,
	})
	for level in range(SURFACE_LEVEL + 1, DEEPEST_LEVEL + 1):
		var cfg: Dictionary = configs[level] if level < configs.size() else {}
		var kind: String = String(cfg.get("kind", "cavern"))
		var sky_height: float = float(cfg.get("sky_height", 450.0))
		var rows: int = int(cfg.get("underground_rows", 8))
		var top_y: float = float(layout[level - 1].bedrock_y) + LEVEL_GAP
		var ground_y: float = top_y + sky_height
		## A street's floor is its road slab; a cavern's is the bedrock course under
		## its diggable rows. Both formulas reproduce what MainScene already built.
		var bedrock_y: float = (ground_y + ROAD_THICKNESS) if kind == "street" \
			else (ground_y + (rows + 1) * BLOCK + BLOCK / 2.0 + 10.0)
		layout.append({
			"level": level,
			"name": String(cfg.get("name", "Level %d" % level)),
			"kind": kind,
			"top_y": top_y,
			"ground_y": ground_y,
			"bedrock_y": bedrock_y,
			"sky_height": sky_height,
			"underground_rows": rows,
		})
	return layout


static func level_at(y: float, layout: Array) -> int:
	## Which level a world-y belongs to. Defined by the CEILINGS, which are strictly
	## increasing, so the answer can never go backwards as the player descends — a
	## flickering readout at a boundary would re-fire arrival effects on every frame.
	var level: int = SURFACE_LEVEL
	for candidate in range(SURFACE_LEVEL + 1, DEEPEST_LEVEL + 1):
		if candidate >= layout.size():
			break
		if y >= float(layout[candidate].top_y):
			level = candidate
		else:
			break
	return level


static func has_descent(level: int) -> bool:
	## Every level but the last has a way down. The bottom of the world does not.
	return level >= SURFACE_LEVEL and level < DEEPEST_LEVEL


static func descent_target_y(layout: Array, from_level: int) -> float:
	## The ground the shaft leaving `from_level` delivers the player onto.
	if not has_descent(from_level):
		return float(layout[DEEPEST_LEVEL].ground_y)
	return float(layout[from_level + 1].ground_y)


static func descent_label(from_level: int) -> String:
	return "LEVEL %d" % (from_level + 1)


static func display_name(level: int, configs: Array) -> String:
	## The name a player is shown. Distinct from `name`, which is a save-key prefix and
	## can never change. "Level 4" is a number; "Frozen Caverns" is a place.
	if level < 1 or level >= configs.size():
		return ""
	var cfg: Dictionary = configs[level]
	return String(cfg.get("display_name", cfg.get("name", "")))
